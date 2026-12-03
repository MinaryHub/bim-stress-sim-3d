import 'dart:math' as math;
import 'dart:typed_data';

import '../models/structural_models.dart';
import 'rust_ffi_solver.dart';

/// True 2D Mindlin-Reissner 4-Node Plate/Shell Finite Element Solver for Floor Slabs.
/// Uses selective reduced integration (2x2 Gauss bending + 1x1 Gauss transverse shear)
/// to avoid shear locking, supports arbitrary rectangular SlabOpenings (stairwells/shafts),
/// models column grid supports and girder line elasticity, and integrates 3D placed objects.
class PlateSlabFemSolver {
  static PlateSlabFemResult solveFloorSlab({
    required BuildingConfig config,
    required int targetFloor,
    List<SlabOpening> openings = const [],
    int nx = 12,
    int ny = 10,
  }) {
    final floor = targetFloor.clamp(1, config.stories);
    final totalW = config.totalWidthX;
    final totalD = config.totalDepthY;
    final dx = totalW / nx;
    final dy = totalD / ny;

    final h = (config.slabThicknessMm / 1000.0).clamp(0.10, 0.60); // m
    final eKpa = config.material.elasticModulusMPa * 1000.0; // kN/m²
    final nu = config.material.poissonRatio;
    final dFlex = eKpa * h * h * h / (12.0 * (1.0 - nu * nu)); // kN·m
    final gKpa = eKpa / (2.0 * (1.0 + nu));
    final kappaGh = (5.0 / 6.0) * gKpa * h; // kN/m transverse shear rigidity

    final floorOpenings = openings
        .where((o) => o.floor == 0 || o.floor == floor)
        .toList();

    // Active element mask (elements whose center falls inside an opening are removed)
    final activeMask = List.generate(ny, (j) {
      final cy = (j + 0.5) * dy;
      return List.generate(nx, (i) {
        final cx = (i + 0.5) * dx;
        for (final op in floorOpenings) {
          if (op.containsPoint(cx, cy)) return false;
        }
        return true;
      });
    });

    final nodesX = nx + 1;
    final nodesY = ny + 1;
    final nNodes = nodesX * nodesY;
    final nDof = nNodes * 3; // [w, thetaX, thetaY] per node

    // Bandwidth: max node delta across a single Q4 element is (nodesX + 1)
    final bw = (nodesX + 2) * 3;
    final kBand = Float64List(nDof * bw);
    final rhs = Float64List(nDof);

    // Precompute single Q4 Mindlin-Reissner 12x12 element stiffness matrix (uniform dx x dy)
    final ke = _buildMindlinQ4Stiffness(dx, dy, dFlex, nu, kappaGh);

    // Distributed floor load (factored DL + LL in kN/m²)
    final combo = config.loadCombination;
    final slabSelfWeightKNm2 = h * 24.0;
    final qUniform = combo.deadFactor * (slabSelfWeightKNm2 + config.sdlKNm2) +
        combo.liveFactor * config.liveLoadKNm2;

    // Collect placed objects on this floor
    final floorObjects =
        config.placedObjects.where((o) => o.floor == floor).toList();

    final nodeHasActiveElement = List<bool>.filled(nNodes, false);

    // Assemble active Q4 plate elements
    for (int j = 0; j < ny; j++) {
      for (int i = 0; i < nx; i++) {
        if (!activeMask[j][i]) continue;
        final n0 = j * nodesX + i;
        final n1 = n0 + 1;
        final n2 = (j + 1) * nodesX + i + 1;
        final n3 = (j + 1) * nodesX + i;
        final elemNodes = [n0, n1, n2, n3];
        for (final nid in elemNodes) {
          nodeHasActiveElement[nid] = true;
        }

        final dofs = <int>[];
        for (final nid in elemNodes) {
          dofs.add(nid * 3);
          dofs.add(nid * 3 + 1);
          dofs.add(nid * 3 + 2);
        }

        for (int a = 0; a < 12; a++) {
          final row = dofs[a];
          for (int b = 0; b < 12; b++) {
            final col = dofs[b];
            if (col >= row && (col - row) < bw) {
              kBand[row * bw + (col - row)] += ke[a * 12 + b];
            }
          }
        }

        // Consistent nodal vertical load on this cell (uniform + overlapping placed objects)
        final cellArea = dx * dy;
        double cellLoadKN = qUniform * cellArea;

        final xMin = i * dx;
        final xMax = (i + 1) * dx;
        final yMin = j * dy;
        final yMax = (j + 1) * dy;

        for (final obj in floorObjects) {
          final oxMin = obj.xM - obj.widthM * 0.5;
          final oxMax = obj.xM + obj.widthM * 0.5;
          final oyMin = obj.yM - obj.depthM * 0.5;
          final oyMax = obj.yM + obj.depthM * 0.5;
          final ovX = math.max(0.0, math.min(xMax, oxMax) - math.max(xMin, oxMin));
          final ovY = math.max(0.0, math.min(yMax, oyMax) - math.max(yMin, oyMin));
          if (ovX > 1e-6 && ovY > 1e-6) {
            final factor = obj.isLiveLoad ? combo.liveFactor : combo.deadFactor;
            cellLoadKN += factor * obj.contactPressureKNm2 * ovX * ovY;
          }
        }

        // Distribute cell load equally to its 4 corner vertical DOFs (downward positive w)
        final perCorner = cellLoadKN * 0.25;
        for (final nid in elemNodes) {
          rhs[nid * 3] += perCorner;
        }
      }
    }

    // Add elastic support stiffness along main beam gridlines & strong supports at column intersections
    final xCoords = config.gridX;
    final yCoords = config.gridY;
    final beamI = config.beamXSection.iyM4;
    final avgSpan = (config.spansX.reduce((a, b) => a + b) / config.spansX.length)
        .clamp(2.5, 16.0);
    // Representative girder vertical spring stiffness per node along gridline (kN/m)
    final kBeamLine = 48.0 * eKpa * beamI / math.pow(avgSpan, 3) * 0.65;
    final kColSupport = dFlex * 1e6; // rigid vertical column support penalty

    for (int j = 0; j < nodesY; j++) {
      final py = j * dy;
      final nearGridY = _minDistToList(py, yCoords) <= dy * 0.52;
      for (int i = 0; i < nodesX; i++) {
        final nid = j * nodesX + i;
        if (!nodeHasActiveElement[nid]) {
          // Completely isolated node inside opening: pin with dummy diagonal
          for (int d = 0; d < 3; d++) {
            kBand[(nid * 3 + d) * bw] += 1e6;
          }
          continue;
        }
        final px = i * dx;
        final nearGridX = _minDistToList(px, xCoords) <= dx * 0.52;
        if (nearGridX && nearGridY) {
          // Column support point: restrain vertical w + slight rotational restraint
          kBand[(nid * 3) * bw] += kColSupport;
          kBand[(nid * 3 + 1) * bw] += dFlex * 4.0;
          kBand[(nid * 3 + 2) * bw] += dFlex * 4.0;
        } else if (nearGridX || nearGridY) {
          // Main girder line: elastic vertical spring support
          kBand[(nid * 3) * bw] += kBeamLine;
        }
      }
    }

    // Also add subtle stabilization for tiny rotational stiffness near free opening edges
    for (int d = 0; d < nDof; d++) {
      if (kBand[d * bw] < 1e-6) {
        kBand[d * bw] += 1e-3;
      }
    }

    // Solve K * u = rhs (Rust FFI native when available, Dart fallback otherwise)
    final uRust = RustFfiSolver.solveBandedSpd(
      Float64List.fromList(kBand),
      rhs,
      nDof,
      bw,
    );
    final u = uRust ?? _solveBandedDart(kBand, rhs, nDof, bw);
    final solverLabel = uRust != null
        ? 'Rust FFI Mindlin-Reissner Q4 ($nx×$ny)'
        : 'Dart Mindlin-Reissner Q4 ($nx×$ny)';

    // Extract deflection grid (mm) and nodal bending stress grid (MPa)
    final defGrid = List.generate(nodesY, (_) => List<double>.filled(nodesX, 0.0));
    final stressGrid = List.generate(nodesY, (_) => List<double>.filled(nodesX, 0.0));
    final stressCount = List.generate(nodesY, (_) => List<int>.filled(nodesX, 0));

    double maxDefMm = 0.0;
    double maxDefX = totalW * 0.5;
    double maxDefY = totalD * 0.5;
    double maxStressMpa = 0.0;

    for (int j = 0; j < nodesY; j++) {
      for (int i = 0; i < nodesX; i++) {
        final nid = j * nodesX + i;
        if (!nodeHasActiveElement[nid]) continue;
        final wMm = (u[nid * 3] * 1000.0).abs();
        defGrid[j][i] = wMm;
        if (wMm > maxDefMm) {
          maxDefMm = wMm;
          maxDefX = i * dx;
          maxDefY = j * dy;
        }
      }
    }

    // Recover element center bending moments (Mxx, Myy, Mxy) -> extreme fiber von Mises stress (MPa)
    for (int j = 0; j < ny; j++) {
      for (int i = 0; i < nx; i++) {
        if (!activeMask[j][i]) continue;
        final n0 = j * nodesX + i;
        final n1 = n0 + 1;
        final n2 = (j + 1) * nodesX + i + 1;
        final n3 = (j + 1) * nodesX + i;

        // Curvatures at element center (xi=0, eta=0):
        // d(thetaX)/dx, d(thetaY)/dy, d(thetaX)/dy + d(thetaY)/dx
        final tx0 = u[n0 * 3 + 1];
        final ty0 = u[n0 * 3 + 2];
        final tx1 = u[n1 * 3 + 1];
        final ty1 = u[n1 * 3 + 2];
        final tx2 = u[n2 * 3 + 1];
        final ty2 = u[n2 * 3 + 2];
        final tx3 = u[n3 * 3 + 1];
        final ty3 = u[n3 * 3 + 2];

        final dtxDx = ((tx1 - tx0) + (tx2 - tx3)) / (2.0 * dx);
        final dtyDy = ((ty3 - ty0) + (ty2 - ty1)) / (2.0 * dy);
        final dtxDy = ((tx3 - tx0) + (tx2 - tx1)) / (2.0 * dy);
        final dtyDx = ((ty1 - ty0) + (ty2 - ty3)) / (2.0 * dx);

        final mxx = dFlex * (dtxDx + nu * dtyDy); // kN·m/m
        final myy = dFlex * (dtyDy + nu * dtxDx);
        final mxy = dFlex * 0.5 * (1.0 - nu) * (dtxDy + dtyDx);

        // Extreme fiber bending stress sigma = 6*M / h^2 (kPa -> MPa via /1000)
        final sxx = (6.0 * mxx / (h * h)) / 1000.0;
        final syy = (6.0 * myy / (h * h)) / 1000.0;
        final sxy = (6.0 * mxy / (h * h)) / 1000.0;
        final vmMpa = math.sqrt(
          (sxx * sxx - sxx * syy + syy * syy + 3.0 * sxy * sxy).abs(),
        );

        if (vmMpa > maxStressMpa) maxStressMpa = vmMpa;
        for (final pair in [
          (j, i),
          (j, i + 1),
          (j + 1, i + 1),
          (j + 1, i),
        ]) {
          stressGrid[pair.$1][pair.$2] += vmMpa;
          stressCount[pair.$1][pair.$2] += 1;
        }
      }
    }

    for (int j = 0; j < nodesY; j++) {
      for (int i = 0; i < nodesX; i++) {
        if (stressCount[j][i] > 0) {
          stressGrid[j][i] /= stressCount[j][i];
        }
      }
    }

    final maxSpanMm = math.max(
      config.spansX.reduce(math.max),
      config.spansY.reduce(math.max),
    ) * 1000.0;
    final allowableDefMm = maxSpanMm / 240.0;

    return PlateSlabFemResult(
      floor: floor,
      nx: nx,
      ny: ny,
      totalWidthX: totalW,
      totalDepthY: totalD,
      deflectionMmGrid: defGrid,
      stressMpaGrid: stressGrid,
      activeCellMask: activeMask,
      maxDeflectionMm: maxDefMm,
      maxPlateStressMpa: maxStressMpa,
      maxDeflectionXM: maxDefX,
      maxDeflectionYM: maxDefY,
      allowableDeflectionMm: allowableDefMm,
      openingCount: floorOpenings.length,
      solverLabel: solverLabel,
    );
  }

  /// Builds 12x12 Mindlin-Reissner Q4 plate element stiffness matrix (DOF: [w, thetaX, thetaY] x 4).
  /// Uses 2x2 Gauss quadrature for bending and 1x1 reduced quadrature for shear (locking-free).
  static Float64List _buildMindlinQ4Stiffness(
    double dx,
    double dy,
    double dFlex,
    double nu,
    double kappaGh,
  ) {
    final ke = Float64List(144);
    final invSqrt3 = 1.0 / math.sqrt(3.0);
    final gauss = [-invSqrt3, invSqrt3];
    final detJ = (dx * dy) * 0.25;

    // 1. Bending stiffness (2x2 Gauss integration)
    final db = [
      dFlex,
      dFlex * nu,
      0.0,
      dFlex * nu,
      dFlex,
      0.0,
      0.0,
      0.0,
      dFlex * 0.5 * (1.0 - nu),
    ];

    for (final xi in gauss) {
      for (final eta in gauss) {
        final dNdx = [
          -(1.0 - eta) / (2.0 * dx),
          (1.0 - eta) / (2.0 * dx),
          (1.0 + eta) / (2.0 * dx),
          -(1.0 + eta) / (2.0 * dx),
        ];
        final dNdy = [
          -(1.0 - xi) / (2.0 * dy),
          -(1.0 + xi) / (2.0 * dy),
          (1.0 + xi) / (2.0 * dy),
          (1.0 - xi) / (2.0 * dy),
        ];

        // Bb (3 x 12): [0, dN/dx, 0; 0, 0, dN/dy; 0, dN/dy, dN/dx]
        final bb = Float64List(36);
        for (int a = 0; a < 4; a++) {
          final col = a * 3;
          bb[0 * 12 + col + 1] = dNdx[a];
          bb[1 * 12 + col + 2] = dNdy[a];
          bb[2 * 12 + col + 1] = dNdy[a];
          bb[2 * 12 + col + 2] = dNdx[a];
        }

        // Ke += Bb^T * Db * Bb * detJ
        for (int r = 0; r < 12; r++) {
          for (int c = r; c < 12; c++) {
            double sum = 0.0;
            for (int m = 0; m < 3; m++) {
              final bmr = bb[m * 12 + r];
              if (bmr == 0.0) continue;
              for (int p = 0; p < 3; p++) {
                sum += bmr * db[m * 3 + p] * bb[p * 12 + c];
              }
            }
            ke[r * 12 + c] += sum * detJ;
          }
        }
      }
    }

    // 2. Transverse shear stiffness (1x1 selective reduced integration at xi=0, eta=0, weight=4)
    final n0 = [0.25, 0.25, 0.25, 0.25];
    final dNdx0 = [-0.5 / dx, 0.5 / dx, 0.5 / dx, -0.5 / dx];
    final dNdy0 = [-0.5 / dy, -0.5 / dy, 0.5 / dy, 0.5 / dy];
    final bs = Float64List(24); // 2 x 12: gamma_xz = dw/dx - thetaX, gamma_yz = dw/dy - thetaY
    for (int a = 0; a < 4; a++) {
      final col = a * 3;
      bs[0 * 12 + col] = dNdx0[a];
      bs[0 * 12 + col + 1] = -n0[a];
      bs[1 * 12 + col] = dNdy0[a];
      bs[1 * 12 + col + 2] = -n0[a];
    }
    final shearWeight = 4.0 * detJ * kappaGh;
    for (int r = 0; r < 12; r++) {
      for (int c = r; c < 12; c++) {
        final s = bs[r] * bs[c] + bs[12 + r] * bs[12 + c];
        ke[r * 12 + c] += s * shearWeight;
      }
    }

    // Mirror upper triangle to lower triangle
    for (int r = 0; r < 12; r++) {
      for (int c = 0; c < r; c++) {
        ke[r * 12 + c] = ke[c * 12 + r];
      }
    }
    return ke;
  }

  static double _minDistToList(double val, List<double> coords) {
    double best = double.infinity;
    for (final c in coords) {
      final d = (val - c).abs();
      if (d < best) best = d;
    }
    return best;
  }

  static Float64List _solveBandedDart(
    Float64List aBand,
    Float64List rhs,
    int n,
    int bw,
  ) {
    final a = Float64List.fromList(aBand);
    for (int i = 0; i < n; i++) {
      final rowI = i * bw;
      final diag = a[rowI];
      final pivot = diag > 1e-12 ? math.sqrt(diag) : 1e-6;
      a[rowI] = pivot;
      final invP = 1.0 / pivot;
      final maxD = math.min(bw, n - i);
      for (int d = 1; d < maxD; d++) {
        a[rowI + d] *= invP;
      }
      for (int d = 1; d < maxD; d++) {
        final uId = a[rowI + d];
        if (uId == 0.0) continue;
        final rowJ = (i + d) * bw;
        for (int k = d; k < maxD; k++) {
          final uIk = a[rowI + k];
          if (uIk != 0.0) {
            a[rowJ + (k - d)] -= uId * uIk;
          }
        }
      }
    }
    final y = Float64List.fromList(rhs);
    for (int i = 0; i < n; i++) {
      final rowI = i * bw;
      final yi = y[i] / a[rowI];
      y[i] = yi;
      final maxD = math.min(bw, n - i);
      for (int d = 1; d < maxD; d++) {
        final uId = a[rowI + d];
        if (uId != 0.0) y[i + d] -= uId * yi;
      }
    }
    final x = Float64List(n);
    for (int i = n - 1; i >= 0; i--) {
      final rowI = i * bw;
      double sum = y[i];
      final maxD = math.min(bw, n - i);
      for (int d = 1; d < maxD; d++) {
        final uId = a[rowI + d];
        if (uId != 0.0) sum -= uId * x[i + d];
      }
      x[i] = sum / a[rowI];
    }
    return x;
  }
}
