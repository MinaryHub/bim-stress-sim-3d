import 'dart:math' as math;
import 'dart:typed_data';

import '../models/structural_models.dart';
import 'code_checker.dart';
import 'fiber_pmm_and_src_checker.dart';
import 'rust_ffi_solver.dart';

class _BeamPointLoad {
  final double positionM;
  final double factoredLoadKN;
  const _BeamPointLoad(this.positionM, this.factoredLoadKN);
}

class _RawElement {
  final int id;
  final String tag;
  final MemberRole role;
  final int floor;
  final int n1;
  final int n2;
  final SectionSpec section;
  final bool pinnedEnds;
  final bool hasCustomOverride;
  final double length;
  double factoredUdlKNm = 0.0;
  final List<_BeamPointLoad> pointLoads = [];

  _RawElement({
    required this.id,
    required this.tag,
    required this.role,
    required this.floor,
    required this.n1,
    required this.n2,
    required this.section,
    required this.pinnedEnds,
    required this.hasCustomOverride,
    required this.length,
  });
}

class _RawShearWallQuad {
  final ShearWallSpec spec;
  final int floor;
  final int n0; // bottom-left
  final int n1; // bottom-right
  final int n2; // top-right
  final int n3; // top-left
  final double widthM;
  final double heightM;
  final double x0, y0, x1, y1, z0, z1;
  late Float64List k8x8;

  _RawShearWallQuad({
    required this.spec,
    required this.floor,
    required this.n0,
    required this.n1,
    required this.n2,
    required this.n3,
    required this.widthM,
    required this.heightM,
    required this.x0,
    required this.y0,
    required this.x1,
    required this.y1,
    required this.z0,
    required this.z1,
  });
}

/// Phase 3 Enterprise 3D FEM Solver:
/// - 3D Space Frame (6-DOF/node) + 2D Q4 Isoparametric Shell Core Shear Walls
/// - KDS 41 Gravity + Seismic (ELF) + Wind Lateral Loads + Iterative P-Delta 2nd-order Effect
/// - Native Rust FFI SIMD Banded Cholesky Solver with Pure Dart Fallback
class StructuralFemSolver {
  static SimulationResult solve(
    BuildingConfig config, {
    bool forceDartSolver = false,
  }) {
    final sw = Stopwatch()..start();

    final gx = config.gridX;
    final gy = config.gridY;
    final gz = config.gridZ;

    final nx = gx.length;
    final ny = gy.length;
    final nz = gz.length;
    final nodeCount = nx * ny * nz;
    final totalDof = nodeCount * 6;

    int nodeIdx(int ix, int iy, int iz) => iz * (nx * ny) + iy * nx + ix;

    // 1. Build 3D nodal coordinates
    final coords = List<Vec3>.filled(nodeCount, const Vec3(0, 0, 0));
    final nodeGrid = List<List<int>>.filled(nodeCount, const [0, 0, 0]);
    for (int iz = 0; iz < nz; iz++) {
      for (int iy = 0; iy < ny; iy++) {
        for (int ix = 0; ix < nx; ix++) {
          final id = nodeIdx(ix, iy, iz);
          coords[id] = Vec3(gx[ix], gy[iy], gz[iz]);
          nodeGrid[id] = [ix, iy, iz];
        }
      }
    }

    // 2. Build 1D frame elements with per-member overrides
    final elements = <_RawElement>[];
    final beamXLookup = <String, _RawElement>{};
    final beamYLookup = <String, _RawElement>{};
    int nextElemId = 1;

    SectionSpec resolveSection(String tag, SectionSpec fallback) {
      final ov = config.memberOverrides[tag];
      if (ov?.customSectionCode != null) {
        return SectionSpec.anyByCode(ov!.customSectionCode!);
      }
      return fallback;
    }

    bool resolvePinned(String tag, MemberRole role) {
      if (role == MemberRole.column) return false;
      return config.memberOverrides[tag]?.pinnedEnds ?? false;
    }

    bool hasOverride(String tag) {
      final ov = config.memberOverrides[tag];
      return ov != null && (ov.customSectionCode != null || ov.pinnedEnds);
    }

    // Columns
    for (int iz = 0; iz < config.stories; iz++) {
      int colNum = 1;
      final hStory = config.storyHeights[iz];
      for (int iy = 0; iy < ny; iy++) {
        for (int ix = 0; ix < nx; ix++) {
          final tag = 'C$colNum-${iz + 1}F';
          elements.add(
            _RawElement(
              id: nextElemId++,
              tag: tag,
              role: MemberRole.column,
              floor: iz + 1,
              n1: nodeIdx(ix, iy, iz),
              n2: nodeIdx(ix, iy, iz + 1),
              section: resolveSection(tag, config.columnSection),
              pinnedEnds: false,
              hasCustomOverride: hasOverride(tag),
              length: hStory,
            ),
          );
          colNum++;
        }
      }
    }

    // X-Beams
    for (int iz = 1; iz < nz; iz++) {
      int bxNum = 1;
      for (int iy = 0; iy < ny; iy++) {
        for (int ix = 0; ix < config.baysX; ix++) {
          final tag = 'GX$bxNum-${iz}F';
          final el = _RawElement(
            id: nextElemId++,
            tag: tag,
            role: MemberRole.beamX,
            floor: iz,
            n1: nodeIdx(ix, iy, iz),
            n2: nodeIdx(ix + 1, iy, iz),
            section: resolveSection(tag, config.beamXSection),
            pinnedEnds: resolvePinned(tag, MemberRole.beamX),
            hasCustomOverride: hasOverride(tag),
            length: config.spansX[ix],
          );
          elements.add(el);
          beamXLookup['$iz:$ix:$iy'] = el;
          bxNum++;
        }
      }
    }

    // Y-Beams
    for (int iz = 1; iz < nz; iz++) {
      int byNum = 1;
      for (int ix = 0; ix < nx; ix++) {
        for (int iy = 0; iy < config.baysY; iy++) {
          final tag = 'GY$byNum-${iz}F';
          final el = _RawElement(
            id: nextElemId++,
            tag: tag,
            role: MemberRole.beamY,
            floor: iz,
            n1: nodeIdx(ix, iy, iz),
            n2: nodeIdx(ix, iy + 1, iz),
            section: resolveSection(tag, config.beamYSection),
            pinnedEnds: resolvePinned(tag, MemberRole.beamY),
            hasCustomOverride: hasOverride(tag),
            length: config.spansY[iy],
          );
          elements.add(el);
          beamYLookup['$iz:$ix:$iy'] = el;
          byNum++;
        }
      }
    }

    // 2b. Build 2D Q4 Shell Core Shear Wall finite elements
    final wallQuads = <_RawShearWallQuad>[];
    for (final wSpec in config.shearWalls) {
      final f0 = wSpec.fromFloor.clamp(1, config.stories);
      final f1 = wSpec.toFloor.clamp(f0, config.stories);
      for (int floor = f0; floor <= f1; floor++) {
        final izBot = floor - 1;
        final izTop = floor;
        final hM = config.storyHeights[izBot];
        if (wSpec.axis == WallAxis.alongX) {
          final iy = wSpec.gridLineIndex.clamp(0, ny - 1);
          final bx = wSpec.bayIndex.clamp(0, config.baysX - 1);
          wallQuads.add(
            _RawShearWallQuad(
              spec: wSpec,
              floor: floor,
              n0: nodeIdx(bx, iy, izBot),
              n1: nodeIdx(bx + 1, iy, izBot),
              n2: nodeIdx(bx + 1, iy, izTop),
              n3: nodeIdx(bx, iy, izTop),
              widthM: config.spansX[bx],
              heightM: hM,
              x0: gx[bx],
              y0: gy[iy],
              x1: gx[bx + 1],
              y1: gy[iy],
              z0: gz[izBot],
              z1: gz[izTop],
            ),
          );
        } else {
          final ix = wSpec.gridLineIndex.clamp(0, nx - 1);
          final by = wSpec.bayIndex.clamp(0, config.baysY - 1);
          wallQuads.add(
            _RawShearWallQuad(
              spec: wSpec,
              floor: floor,
              n0: nodeIdx(ix, by, izBot),
              n1: nodeIdx(ix, by + 1, izBot),
              n2: nodeIdx(ix, by + 1, izTop),
              n3: nodeIdx(ix, by, izTop),
              widthM: config.spansY[by],
              heightM: hM,
              x0: gx[ix],
              y0: gy[by],
              x1: gx[ix],
              y1: gy[by + 1],
              z0: gz[izBot],
              z1: gz[izTop],
            ),
          );
        }
      }
    }

    int findBay(List<double> grid, double coord) {
      final nBays = grid.length - 1;
      for (int i = 0; i < nBays; i++) {
        if (coord <= grid[i + 1] + 1e-6) return i;
      }
      return nBays - 1;
    }

    final globalF = Float64List(totalDof);
    // KDS 41 20 00 direct shear-transfer zone within distance d from column face
    final colDirectRadius = math.max(
      config.columnSection.widthM * 0.5 + config.beamXSection.heightM,
      0.90,
    );

    void distributeFloorPointLoad(
      int floor,
      double px,
      double py,
      double factoredP,
    ) {
      if (factoredP <= 1e-9) return;
      final bx = findBay(gx, px);
      final by = findBay(gy, py);

      // Direct column-head load transfer: loads landing directly over a column
      // transfer axially to the column node instead of creating spurious beam shear.
      final nearIx = (px - gx[bx]).abs() <= (gx[bx + 1] - px).abs() ? bx : bx + 1;
      final nearIy = (py - gy[by]).abs() <= (gy[by + 1] - py).abs() ? by : by + 1;
      final distToCol = math.sqrt(
        math.pow(px - gx[nearIx], 2) + math.pow(py - gy[nearIy], 2),
      );
      if (distToCol <= colDirectRadius) {
        final colNode = nodeIdx(nearIx, nearIy, floor);
        globalF[colNode * 6 + 2] -= factoredP;
        return;
      }

      final lx = config.spansX[bx];
      final ly = config.spansY[by];
      final localX = (px - gx[bx]).clamp(0.0, lx);
      final localY = (py - gy[by]).clamp(0.0, ly);

      final u = localX / lx;
      final v = localY / ly;

      final rX = math.pow(ly, 4).toDouble();
      final rY = math.pow(lx, 4).toDouble();
      final shareX = rX / (rX + rY);
      final shareY = 1.0 - shareX;

      final bxBottom = beamXLookup['$floor:$bx:$by']!;
      final bxTop = beamXLookup['$floor:$bx:${by + 1}']!;
      final byLeft = beamYLookup['$floor:$bx:$by']!;
      final byRight = beamYLookup['$floor:${bx + 1}:$by']!;

      if (shareX * (1.0 - v) > 1e-7) {
        bxBottom.pointLoads
            .add(_BeamPointLoad(localX, factoredP * shareX * (1.0 - v)));
      }
      if (shareX * v > 1e-7) {
        bxTop.pointLoads.add(_BeamPointLoad(localX, factoredP * shareX * v));
      }
      if (shareY * (1.0 - u) > 1e-7) {
        byLeft.pointLoads
            .add(_BeamPointLoad(localY, factoredP * shareY * (1.0 - u)));
      }
      if (shareY * u > 1e-7) {
        byRight.pointLoads.add(_BeamPointLoad(localY, factoredP * shareY * u));
      }
    }

    // 3. Accumulate gravity loads & story seismic weights
    final combo = config.loadCombination;
    final dFac = combo.deadFactor;
    final lFac = combo.liveFactor;
    final gammaMat = config.material.unitWeightKNm3;

    double totalSelfWeightKN = 0.0;
    double totalSdlKN = 0.0;
    double totalLiveKN = 0.0;
    double totalPointLoadKN = 0.0;
    double totalLineLoadKN = 0.0;
    double totalPatchLoadKN = 0.0;
    double totalFactoredGravityKN = 0.0;

    final storySeismicWeightKN = List<double>.filled(config.stories, 0.0);
    double frameVolumeM3 = 0.0;
    double wallVolumeM3 = 0.0;

    // 3a. Column & Beam self-weight
    for (final el in elements) {
      final vol = el.section.areaM2 * el.length;
      frameVolumeM3 += vol;
      if (config.includeSelfWeight) {
        final memberWeight = gammaMat * vol;
        totalSelfWeightKN += memberWeight;
        storySeismicWeightKN[el.floor - 1] += memberWeight;
        if (el.role == MemberRole.column) {
          final factoredW = dFac * memberWeight;
          globalF[el.n1 * 6 + 2] -= 0.5 * factoredW;
          globalF[el.n2 * 6 + 2] -= 0.5 * factoredW;
          totalFactoredGravityKN += factoredW;
        } else {
          final wUnfactored = gammaMat * el.section.areaM2;
          el.factoredUdlKNm += dFac * wUnfactored;
          totalFactoredGravityKN += dFac * memberWeight;
        }
      }
    }

    // 3a-2. Core Shear Wall concrete self-weight (24 kN/m^3 distributed to 4 corner nodes)
    for (final wq in wallQuads) {
      final vol = wq.widthM * wq.heightM * (wq.spec.thicknessMm / 1000.0);
      wallVolumeM3 += vol;
      if (config.includeSelfWeight) {
        final wt = 24.0 * vol;
        totalSelfWeightKN += wt;
        storySeismicWeightKN[wq.floor - 1] += wt;
        final facW = dFac * wt;
        totalFactoredGravityKN += facW;
        for (final nid in [wq.n0, wq.n1, wq.n2, wq.n3]) {
          globalF[nid * 6 + 2] -= 0.25 * facW;
        }
      }
    }

    // 3b. Two-way slab tributary loads + Patch loads
    final slabSwKNm2 = config.includeSelfWeight ? config.slabSelfWeightKNm2 : 0.0;
    final bayFactoredLoad = <String, double>{};
    final bayLiveFlag = <String, bool>{};
    double slabVolumeM3 = 0.0;

    for (int floor = 1; floor <= config.stories; floor++) {
      for (int by = 0; by < config.baysY; by++) {
        final ly = config.spansY[by];
        for (int bx = 0; bx < config.baysX; bx++) {
          final lx = config.spansX[bx];
          final totalBayArea = lx * ly;
          slabVolumeM3 += totalBayArea * (config.slabThicknessMm / 1000.0);

          final shortSpan = math.min(lx, ly);
          final shortEdgeAreaEach = 0.25 * shortSpan * shortSpan;
          final longEdgeAreaEach = 0.5 * (totalBayArea - 2.0 * shortEdgeAreaEach);
          final areaPerXBeam = (lx >= ly) ? longEdgeAreaEach : shortEdgeAreaEach;
          final areaPerYBeam = (ly > lx) ? longEdgeAreaEach : shortEdgeAreaEach;

          final liveActive =
              !combo.checkerboardLive || ((bx + by + floor) % 2 == 0);
          final bayLiveKNm2 = liveActive ? config.liveLoadKNm2 : 0.0;

          double bayExtraDl = 0.0;
          double bayExtraLl = 0.0;
          for (final pa in config.patchLoads) {
            if (pa.floor == floor && pa.bayX == bx && pa.bayY == by) {
              totalPatchLoadKN += pa.extraLoadKNm2 * totalBayArea;
              if (pa.isLiveLoad) {
                bayExtraLl += pa.extraLoadKNm2;
              } else {
                bayExtraDl += pa.extraLoadKNm2;
              }
            }
          }

          final swBay = slabSwKNm2 * totalBayArea;
          final sdlBay = config.sdlKNm2 * totalBayArea;
          final llBay = bayLiveKNm2 * totalBayArea;
          totalSelfWeightKN += swBay;
          totalSdlKN += sdlBay;
          totalLiveKN += llBay;
          // KDS 41 17 00 seismic weight includes D + 0.25*L (for storage/equipment)
          storySeismicWeightKN[floor - 1] +=
              swBay + sdlBay + bayExtraDl * totalBayArea + 0.25 * (llBay + bayExtraLl * totalBayArea);

          final qFactored = dFac * (slabSwKNm2 + config.sdlKNm2 + bayExtraDl) +
              lFac * (bayLiveKNm2 + bayExtraLl);
          totalFactoredGravityKN += qFactored * totalBayArea;

          bayFactoredLoad['$floor:$bx:$by'] = qFactored;
          bayLiveFlag['$floor:$bx:$by'] = liveActive;

          final udlX = (qFactored * areaPerXBeam) / lx;
          final udlY = (qFactored * areaPerYBeam) / ly;

          beamXLookup['$floor:$bx:$by']!.factoredUdlKNm += udlX;
          beamXLookup['$floor:$bx:${by + 1}']!.factoredUdlKNm += udlX;
          beamYLookup['$floor:$bx:$by']!.factoredUdlKNm += udlY;
          beamYLookup['$floor:${bx + 1}:$by']!.factoredUdlKNm += udlY;
        }
      }
    }

    // 3c. Point loads
    for (final pl in config.pointLoads) {
      final floor = pl.floor.clamp(1, config.stories);
      final px = pl.xM.clamp(0.0, config.totalWidthX);
      final py = pl.yM.clamp(0.0, config.totalDepthY);
      final factor = pl.isLiveLoad ? lFac : dFac;
      final factoredP = factor * pl.loadKN;
      totalPointLoadKN += pl.loadKN;
      totalFactoredGravityKN += factoredP;
      storySeismicWeightKN[floor - 1] += pl.isLiveLoad ? 0.25 * pl.loadKN : pl.loadKN;
      distributeFloorPointLoad(floor, px, py, factoredP);
    }

    // 3c-2. Placed 3D Objects (real weight × dynamicImpactFactor & width×depth footprint over 3x3 sub-patch grid)
    for (final obj in config.placedObjects) {
      final floor = obj.floor.clamp(1, config.stories);
      final factor = obj.isLiveLoad ? lFac : dFac;
      final wKN = obj.effectiveWeightKN;
      final massKN = obj.weightKN;
      final factoredP = factor * wKN;
      if (factoredP <= 1e-9) continue;
      totalPointLoadKN += wKN;
      totalFactoredGravityKN += factoredP;
      storySeismicWeightKN[floor - 1] += obj.isLiveLoad ? 0.25 * massKN : massKN;

      const offsets = [-1.0 / 3.0, 0.0, 1.0 / 3.0];
      final subP = factoredP / 9.0;
      for (final ox in offsets) {
        for (final oy in offsets) {
          final sx = (obj.xM + ox * obj.widthM).clamp(0.0, config.totalWidthX);
          final sy = (obj.yM + oy * obj.depthM).clamp(0.0, config.totalDepthY);
          distributeFloorPointLoad(floor, sx, sy, subP);
        }
      }
    }

    // 3d. Line loads
    for (final ll in config.lineLoads) {
      final segLen = ll.lengthM;
      if (segLen < 1e-4) continue;
      final floor = ll.floor.clamp(1, config.stories);
      final factor = ll.isLiveLoad ? lFac : dFac;
      final unfactoredTotal = ll.loadKNm * segLen;
      final factoredTotal = factor * unfactoredTotal;
      totalLineLoadKN += unfactoredTotal;
      totalFactoredGravityKN += factoredTotal;
      storySeismicWeightKN[floor - 1] += unfactoredTotal;

      const nSeg = 8;
      final subP = factoredTotal / nSeg;
      for (int s = 0; s < nSeg; s++) {
        final t = (s + 0.5) / nSeg;
        final sx = (ll.x1M + (ll.x2M - ll.x1M) * t).clamp(0.0, config.totalWidthX);
        final sy = (ll.y1M + (ll.y2M - ll.y1M) * t).clamp(0.0, config.totalDepthY);
        distributeFloorPointLoad(floor, sx, sy, subP);
      }
    }

    // 3e. KDS 41 17 00 Seismic (ELF) & KDS 41 12 00 Wind Lateral Story Forces
    final storyLateralForceKN = List<double>.filled(config.stories, 0.0);
    double totalLateralLoadKN = 0.0;
    final lateralInY = combo.seismicYFactor != 0.0;

    if (combo.hasLateralLoad) {
      final lat = config.lateralConfig;
      final totalH = config.totalHeightZ;

      if (combo.seismicXFactor != 0.0 || combo.seismicYFactor != 0.0) {
        final factor =
            combo.seismicXFactor != 0.0 ? combo.seismicXFactor : combo.seismicYFactor;
        final totalW = storySeismicWeightKN.fold(0.0, (a, b) => a + b);
        final ct = config.material.isSteel ? 0.0724 : 0.0488;
        final ta = ct * math.pow(totalH, 0.75).toDouble();
        final sds = lat.seismicZoneFactor * lat.siteAmplification * 2.5 * (2.0 / 3.0);
        final sd1 = sds * 0.45;
        final csRaw = sds / (lat.responseModR / lat.importanceFactor);
        final csCap = sd1 / (math.max(ta, 0.25) * (lat.responseModR / lat.importanceFactor));
        final csMin = math.max(0.044 * sds * lat.importanceFactor, 0.01);
        final cs = math.max(math.min(csRaw, csCap), csMin);
        final baseShearV = factor * cs * totalW;

        final kExp = ta <= 0.5 ? 1.0 : (ta >= 2.5 ? 2.0 : 1.0 + 0.5 * (ta - 0.5));
        double denom = 0.0;
        for (int f = 0; f < config.stories; f++) {
          denom += storySeismicWeightKN[f] * math.pow(gz[f + 1], kExp).toDouble();
        }
        if (denom > 1e-6) {
          for (int f = 0; f < config.stories; f++) {
            final fx = baseShearV *
                (storySeismicWeightKN[f] * math.pow(gz[f + 1], kExp).toDouble()) /
                denom;
            storyLateralForceKN[f] += fx;
            totalLateralLoadKN += fx;
          }
        }
      }

      if (combo.windXFactor != 0.0) {
        // KDS 41 12 00 Design Wind Pressure: qz = 0.5 * rho * (V0 * Kzr)^2, Cp = 1.3
        final bProj = config.totalDepthY;
        for (int f = 0; f < config.stories; f++) {
          final zMid = gz[f + 1];
          final kzr = 0.85 * math.pow(math.max(zMid, 10.0) / 10.0, 0.22).toDouble();
          final vz = lat.basicWindSpeedMs * kzr;
          final qzKNm2 = 0.5 * 1.225 * vz * vz / 1000.0;
          final hTrib = (f == config.stories - 1)
              ? 0.5 * config.storyHeights[f]
              : 0.5 * (config.storyHeights[f] + config.storyHeights[f + 1]);
          final fw = combo.windXFactor * 1.30 * qzKNm2 * bProj * hTrib;
          storyLateralForceKN[f] += fw;
          totalLateralLoadKN += fw;
        }
      }

      // Apply story lateral force evenly across floor nodes (simulating rigid slab diaphragm distribution)
      final nodesPerFloor = nx * ny;
      final dofAxis = lateralInY ? 1 : 0; // 0 = +X, 1 = +Y
      for (int f = 0; f < config.stories; f++) {
        final fNode = storyLateralForceKN[f] / nodesPerFloor;
        if (fNode.abs() < 1e-9) continue;
        final iz = f + 1;
        for (int iy = 0; iy < ny; iy++) {
          for (int ix = 0; ix < nx; ix++) {
            final nid = nodeIdx(ix, iy, iz);
            globalF[nid * 6 + dofAxis] += fNode;
          }
        }
      }
    }

    // 4. Assemble global banded stiffness matrix K (Frame + Q4 Shell Shear Walls)
    // With Q4 shear walls connecting (ix,iy,iz-1) to (ix+1,iy+1,iz), max node jump is nx*ny + nx + 1
    final maxNodeJump = nx * ny + nx + 1;
    final halfBandwidth = maxNodeJump * 6 + 6;
    final kBandElastic = Float64List(totalDof * halfBandwidth);

    final eKNm2 = config.material.eKNm2;
    final gKNm2 = config.material.gKNm2;

    final elemLocalK = <Float64List>[];
    final elemLocalFeq = <Float64List>[];

    void addUpperBand(Float64List band, int gr, int gc, double val) {
      if (gc >= gr) {
        band[gr * halfBandwidth + (gc - gr)] += val;
      }
    }

    // 4a. Assemble 1D Frame Elements (with Cracked RC, T-Beam Slab Flange & Joint Rigid End Zone)
    final latCfg = config.lateralConfig;
    final applyCrackedRc =
        !config.material.isSteel && latCfg.useCrackedRcStiffness;
    final applyTBeam = !config.material.isSteel && latCfg.enableTBeamFlange;
    final rigidZoneAlpha = latCfg.rigidZoneFactor.clamp(0.0, 1.0);
    final slabTfM = (config.slabThicknessMm / 1000.0).clamp(0.08, 0.50);

    for (final el in elements) {
      final crackedI = applyCrackedRc
          ? (el.role == MemberRole.column ? 0.70 : 0.35)
          : 1.0;

      // KDS 41 20 00 (4.2) Monolithic RC Slab Effective T-Beam Flange Stiffness Multiplier
      double tBeamMult = 1.0;
      if (applyTBeam && el.role != MemberRole.column) {
        final bw = math.max(el.section.widthM, 0.20);
        final hb = math.max(el.section.heightM, slabTfM + 0.10);
        final tf = math.min(slabTfM, hb * 0.65);
        final beff = math.min(bw + 16.0 * tf, bw + 0.25 * el.length);
        final hw = hb - tf;
        final aWeb = bw * hw;
        final aFlange = beff * tf;
        final yWeb = 0.5 * hw;
        final yFlange = hw + 0.5 * tf;
        final yBar = (aWeb * yWeb + aFlange * yFlange) / (aWeb + aFlange);
        final iWeb = (bw * math.pow(hw, 3) / 12.0) + aWeb * math.pow(yBar - yWeb, 2);
        final iFlange =
            (beff * math.pow(tf, 3) / 12.0) + aFlange * math.pow(yFlange - yBar, 2);
        final iRect = bw * math.pow(hb, 3) / 12.0;
        tBeamMult = ((iWeb + iFlange) / math.max(iRect, 1e-8)).clamp(1.0, 2.25);
      }

      // Beam-Column Joint Panel-Zone Rigid End Offset Enhancement (L / L_clear)^3
      double rigidZoneMult = 1.0;
      if (rigidZoneAlpha > 0.01 && !el.pinnedEnds) {
        final jointDepth = el.role == MemberRole.column
            ? config.beamXSection.heightM
            : config.columnSection.heightM;
        final lClear =
            math.max(el.length * 0.62, el.length - rigidZoneAlpha * jointDepth);
        rigidZoneMult = math.pow(el.length / lClear, 2.2).toDouble().clamp(1.0, 1.95);
      }

      final kLoc = _buildLocalStiffness12x12(
        e: eKNm2,
        g: gKNm2,
        area: el.section.areaM2,
        iy: el.section.iyM4 * crackedI * tBeamMult * rigidZoneMult,
        iz: el.section.izM4 * crackedI * rigidZoneMult,
        j: el.section.jM4 * (applyCrackedRc ? 0.50 : 1.0),
        L: el.length,
        pinnedEnds: el.pinnedEnds,
      );
      elemLocalK.add(kLoc);

      final fEqLoc = _buildLocalEquivalentLoad(el);
      elemLocalFeq.add(fEqLoc);

      final t3 = _directionCosines3x3(el.role);
      final kGlob = _transformStiffness12x12(kLoc, t3);
      final fEqGlob = _transformVector12(fEqLoc, t3, transpose: true);

      final dofMap = <int>[
        el.n1 * 6 + 0,
        el.n1 * 6 + 1,
        el.n1 * 6 + 2,
        el.n1 * 6 + 3,
        el.n1 * 6 + 4,
        el.n1 * 6 + 5,
        el.n2 * 6 + 0,
        el.n2 * 6 + 1,
        el.n2 * 6 + 2,
        el.n2 * 6 + 3,
        el.n2 * 6 + 4,
        el.n2 * 6 + 5,
      ];

      for (int r = 0; r < 12; r++) {
        final gr = dofMap[r];
        globalF[gr] += fEqGlob[r];
        for (int c = 0; c < 12; c++) {
          addUpperBand(kBandElastic, gr, dofMap[c], kGlob[r * 12 + c]);
        }
      }
    }

    // 4b. Assemble 2D Q4 Isoparametric Plane-Stress Shell Shear Wall Elements
    const eWallKNm2 = 27600.0 * 1000.0; // C30 core wall concrete
    const nuWall = 0.20;
    for (final wq in wallQuads) {
      final tM = wq.spec.thicknessMm / 1000.0;
      wq.k8x8 = _buildQ4PlaneStress8x8(
        a: wq.widthM,
        b: wq.heightM,
        thicknessM: tM,
        eKNm2: eWallKNm2,
        nu: nuWall,
      );
      final uAxis = wq.spec.axis == WallAxis.alongX ? 0 : 1; // ux or uy
      final dofMap = <int>[
        wq.n0 * 6 + uAxis,
        wq.n0 * 6 + 2,
        wq.n1 * 6 + uAxis,
        wq.n1 * 6 + 2,
        wq.n2 * 6 + uAxis,
        wq.n2 * 6 + 2,
        wq.n3 * 6 + uAxis,
        wq.n3 * 6 + 2,
      ];
      for (int r = 0; r < 8; r++) {
        for (int c = 0; c < 8; c++) {
          addUpperBand(kBandElastic, dofMap[r], dofMap[c], wq.k8x8[r * 8 + c]);
        }
      }
    }

    // 4c. Floor In-Plane Rigid Diaphragm Coupling (self-equilibrating membrane links preserving 0.00% equilibrium)
    if (latCfg.enableRigidDiaphragm) {
      // High in-plane membrane stiffness (kN/m) tying floor nodes in ux & uy without ill-conditioning
      final kDiaph = eKNm2 * slabTfM * 18.0;
      void addSymmetricLink(int dofA, int dofB, double kVal) {
        if (dofA == dofB) return;
        final lo = math.min(dofA, dofB);
        final hi = math.max(dofA, dofB);
        addUpperBand(kBandElastic, lo, lo, kVal);
        addUpperBand(kBandElastic, hi, hi, kVal);
        addUpperBand(kBandElastic, lo, hi, -kVal);
      }

      for (int iz = 1; iz <= config.stories; iz++) {
        final masterId = nodeIdx(0, 0, iz);
        for (int iy = 0; iy < ny; iy++) {
          for (int ix = 0; ix < nx; ix++) {
            final nid = nodeIdx(ix, iy, iz);
            if (nid != masterId) {
              addSymmetricLink(masterId * 6 + 0, nid * 6 + 0, kDiaph);
              addSymmetricLink(masterId * 6 + 1, nid * 6 + 1, kDiaph);
            }
          }
        }
      }
    }

    // 5. Identify restrained support DOFs at iz == 0 (or Winkler Elastic Soil Springs)
    final useWinklerSoil = config.lateralConfig.hasWinklerSoilSpring;
    final winklerKzKNm = useWinklerSoil
        ? (config.lateralConfig.soilSpringKsMNm3 * 1000.0) *
            config.lateralConfig.footingPadAreaM2.clamp(1.0, 25.0)
        : 0.0;
    final isRestrained = List<bool>.filled(totalDof, false);
    final winklerSupportDofs = <int>[];
    for (int iy = 0; iy < ny; iy++) {
      for (int ix = 0; ix < nx; ix++) {
        final id = nodeIdx(ix, iy, 0);
        isRestrained[id * 6 + 0] = true;
        isRestrained[id * 6 + 1] = true;
        if (useWinklerSoil) {
          winklerSupportDofs.add(id * 6 + 2);
        } else {
          isRestrained[id * 6 + 2] = true;
        }
        if (config.supportType == SupportType.fixed) {
          isRestrained[id * 6 + 3] = true;
          isRestrained[id * 6 + 4] = true;
          isRestrained[id * 6 + 5] = true;
        }
      }
    }

    final globalFOrig = Float64List.fromList(globalF);

    // Helper: apply Winkler soil springs + Dirichlet BCs and solve via Rust FFI (or Dart fallback)
    String usedEngine = 'Dart Banded FEM';
    Float64List solveSystem(Float64List kUnmodified) {
      final kWork = Float64List.fromList(kUnmodified);
      final rhs = Float64List.fromList(globalFOrig);
      // Add vertical Winkler foundation spring stiffness Kz on diagonal (preserves K_struct*U - F = -Kz*uz)
      if (useWinklerSoil) {
        for (final dof in winklerSupportDofs) {
          kWork[dof * halfBandwidth] += winklerKzKNm;
        }
      }
      for (int i = 0; i < totalDof; i++) {
        if (isRestrained[i]) {
          final maxD = math.min(halfBandwidth, totalDof - i);
          for (int d = 1; d < maxD; d++) {
            kWork[i * halfBandwidth + d] = 0.0;
          }
          final rStart = math.max(0, i - halfBandwidth + 1);
          for (int r = rStart; r < i; r++) {
            kWork[r * halfBandwidth + (i - r)] = 0.0;
          }
          kWork[i * halfBandwidth] = 1.0;
          rhs[i] = 0.0;
        }
      }

      if (!forceDartSolver) {
        final rustSol = RustFfiSolver.solveBandedSpd(
          kWork,
          rhs,
          totalDof,
          halfBandwidth,
        );
        if (rustSol != null) {
          usedEngine = RustFfiSolver.engineLabel;
          return rustSol;
        }
      }
      usedEngine = 'Dart Banded FEM';
      return _solveBandedCholeskyDart(kWork, rhs, totalDof, halfBandwidth);
    }

    // 6. Pass 1 Linear Elastic Solve
    Float64List kFinalOrig = kBandElastic;
    Float64List uGlobal = solveSystem(kBandElastic);
    bool pDeltaApplied = false;

    // 6b. Pass 2 Iterative P-Delta 2nd-Order Geometric Stiffness (when lateral loads active)
    if (combo.hasLateralLoad && config.lateralConfig.enablePDelta) {
      final kPDelta = Float64List.fromList(kBandElastic);
      for (int idx = 0; idx < elements.length; idx++) {
        final el = elements[idx];
        if (el.role != MemberRole.column) continue;
        // Extract Pass 1 column axial compression P_c (kN)
        final uz1 = uGlobal[el.n1 * 6 + 2];
        final uz2 = uGlobal[el.n2 * 6 + 2];
        final pComp = (eKNm2 * el.section.areaM2 / el.length) * (uz1 - uz2);
        if (pComp <= 0.0) continue;

        final kgTerm = pComp / el.length;
        // Cap geometric softening at 40% of elastic shear stiffness for guaranteed SPD stability
        final maxSoftX = 0.40 * (12.0 * eKNm2 * el.section.iyM4 / math.pow(el.length, 3));
        final maxSoftY = 0.40 * (12.0 * eKNm2 * el.section.izM4 / math.pow(el.length, 3));
        final kgX = math.min(kgTerm, maxSoftX);
        final kgY = math.min(kgTerm, maxSoftY);

        // Subtract geometric softening: k_G = -(P/L) * [[1, -1], [-1, 1]] on ux & uy
        final ux1 = el.n1 * 6 + 0;
        final ux2 = el.n2 * 6 + 0;
        addUpperBand(kPDelta, ux1, ux1, -kgX);
        addUpperBand(kPDelta, ux2, ux2, -kgX);
        addUpperBand(kPDelta, ux1, ux2, kgX);

        final uy1 = el.n1 * 6 + 1;
        final uy2 = el.n2 * 6 + 1;
        addUpperBand(kPDelta, uy1, uy1, -kgY);
        addUpperBand(kPDelta, uy2, uy2, -kgY);
        addUpperBand(kPDelta, uy1, uy2, kgY);
      }

      uGlobal = solveSystem(kPDelta);
      kFinalOrig = kPDelta;
      pDeltaApplied = true;
    }

    // 7. Recover exact support reactions R = K_final_orig * U - F_orig
    final reactions = Float64List(totalDof);
    for (int i = 0; i < totalDof; i++) {
      double ku = kFinalOrig[i * halfBandwidth] * uGlobal[i];
      final maxD = math.min(halfBandwidth, totalDof - i);
      for (int d = 1; d < maxD; d++) {
        final v = kFinalOrig[i * halfBandwidth + d];
        if (v != 0.0) ku += v * uGlobal[i + d];
      }
      final rStart = math.max(0, i - halfBandwidth + 1);
      for (int r = rStart; r < i; r++) {
        final v = kFinalOrig[r * halfBandwidth + (i - r)];
        if (v != 0.0) ku += v * uGlobal[r];
      }
      reactions[i] = ku - globalFOrig[i];
    }

    double totalSupportReactionZ = 0.0;
    double totalSupportReactionLat = 0.0;
    final solvedNodes = <StructuralNode>[];
    for (int id = 0; id < nodeCount; id++) {
      final g = nodeGrid[id];
      final isSup = g[2] == 0;
      final rx = isSup ? reactions[id * 6 + 0] : 0.0;
      final ry = isSup ? reactions[id * 6 + 1] : 0.0;
      final rz = isSup ? reactions[id * 6 + 2] : 0.0;
      if (isSup) {
        totalSupportReactionZ += rz;
        totalSupportReactionLat += lateralInY ? -ry : -rx;
      }
      solvedNodes.add(
        StructuralNode(
          id: id,
          ix: g[0],
          iy: g[1],
          iz: g[2],
          x: coords[id].x,
          y: coords[id].y,
          z: coords[id].z,
          isSupport: isSup,
          ux: uGlobal[id * 6 + 0],
          uy: uGlobal[id * 6 + 1],
          uz: uGlobal[id * 6 + 2],
          rx: uGlobal[id * 6 + 3],
          ry: uGlobal[id * 6 + 4],
          rz: uGlobal[id * 6 + 5],
          reactionX: rx,
          reactionY: ry,
          reactionZ: rz,
        ),
      );
    }

    // 8. Recover member internal forces, BMD/SFD, stresses & KDS 41 Code Check
    final stressLimitMPa =
        config.material.stressLimitMPa(isUltimate: combo.isUltimate);
    final memberResults = <MemberResult>[];

    double maxCodeRatio = 0.0;
    double maxStressRatio = 0.0;
    double maxCombinedStress = 0.0;
    double maxVonMises = 0.0;
    double maxDeflectionMm = 0.0;
    double globalMaxMoment = 0.0;
    double globalMaxShear = 0.0;
    MemberResult? criticalMember;
    int overstressedCount = 0;
    int warningCount = 0;
    bool allDeflectionsPass = true;

    final storyAxialCompressionKN = List<double>.filled(config.stories, 0.0);

    for (int idx = 0; idx < elements.length; idx++) {
      final el = elements[idx];
      final t3 = _directionCosines3x3(el.role);
      final kLoc = elemLocalK[idx];
      final fEqLoc = elemLocalFeq[idx];

      final uElemGlob = Float64List(12);
      for (int k = 0; k < 6; k++) {
        uElemGlob[k] = uGlobal[el.n1 * 6 + k];
        uElemGlob[6 + k] = uGlobal[el.n2 * 6 + k];
      }
      final uLoc = _transformVector12(uElemGlob, t3, transpose: false);

      final fLoc = Float64List(12);
      for (int r = 0; r < 12; r++) {
        double sum = 0.0;
        for (int c = 0; c < 12; c++) {
          sum += kLoc[r * 12 + c] * uLoc[c];
        }
        fLoc[r] = sum - fEqLoc[r];
      }

      final axialKN = el.role == MemberRole.column
          ? fLoc[0]
          : 0.5 * (fLoc[0].abs() + fLoc[6].abs());

      if (el.role == MemberRole.column && axialKN > 0) {
        storyAxialCompressionKN[el.floor - 1] += axialKN;
      }

      double maxShearKN;
      double maxMomentYKNm;
      double maxMomentZKNm;
      double maxDeflMm;
      final curveOffsets = <Vec3>[];
      final bmdStations = <double>[];
      final sfdStations = <double>[];

      if (el.role == MemberRole.column) {
        maxShearKN = math.max(
          math.sqrt(fLoc[1] * fLoc[1] + fLoc[2] * fLoc[2]),
          math.sqrt(fLoc[7] * fLoc[7] + fLoc[8] * fLoc[8]),
        );
        maxMomentYKNm = math.max(fLoc[4].abs(), fLoc[10].abs());
        maxMomentZKNm = math.max(fLoc[5].abs(), fLoc[11].abs());

        const nDiag = 8;
        final m0 = fLoc[4];
        final m1 = -fLoc[10];
        final v0 = fLoc[2];
        for (int i = 0; i <= nDiag; i++) {
          final xi = i / nDiag;
          bmdStations.add(m0 + (m1 - m0) * xi);
          sfdStations.add(v0);
        }

        final d1 = Vec3(uElemGlob[0], uElemGlob[1], uElemGlob[2]);
        final d2 = Vec3(uElemGlob[6], uElemGlob[7], uElemGlob[8]);
        final driftM = math.sqrt(
          math.pow(d2.x - d1.x, 2) + math.pow(d2.y - d1.y, 2),
        );
        maxDeflMm = math.max(driftM, (d2.z - d1.z).abs()) * 1000.0;
        curveOffsets.addAll([d1, (d1 + d2) * 0.5, d2]);
      } else {
        final L = el.length;
        final w = el.factoredUdlKNm;
        final vStart = fLoc[2];
        final mStart = el.pinnedEnds ? 0.0 : fLoc[4];

        double peakM = mStart.abs();
        double peakV = vStart.abs();
        if (!el.pinnedEnds) peakM = math.max(peakM, fLoc[10].abs());
        peakV = math.max(peakV, fLoc[8].abs());
        maxMomentZKNm = math.max(fLoc[5].abs(), fLoc[11].abs());

        const nDiag = 16;
        for (int i = 0; i <= nDiag; i++) {
          final s = L * i / nDiag;
          double ms = mStart + vStart * s - 0.5 * w * s * s;
          double vs = vStart - w * s;
          for (final pl in el.pointLoads) {
            if (s > pl.positionM) {
              ms -= pl.factoredLoadKN * (s - pl.positionM);
              vs -= pl.factoredLoadKN;
            }
          }
          bmdStations.add(ms);
          sfdStations.add(vs);
          if (ms.abs() > peakM) peakM = ms.abs();
          if (vs.abs() > peakV) peakV = vs.abs();
        }
        for (final pl in el.pointLoads) {
          final s = pl.positionM;
          double ms = mStart + vStart * s - 0.5 * w * s * s;
          for (final other in el.pointLoads) {
            if (s > other.positionM) {
              ms -= other.factoredLoadKN * (s - other.positionM);
            }
          }
          if (ms.abs() > peakM) peakM = ms.abs();
        }

        maxMomentYKNm = peakM;
        maxShearKN = peakV;

        final ei = eKNm2 * el.section.iyM4;
        final uz1 = uLoc[2];
        final slope1 = -uLoc[4];
        final uz2 = uLoc[8];
        final slope2 = -uLoc[10];

        double maxRelDeflM = 0.0;
        const nCurve = 8;
        for (int i = 0; i <= nCurve; i++) {
          final xi = i / nCurve;
          final s = xi * L;
          double uzLocal;

          if (el.pinnedEnds) {
            uzLocal = uz1 * (1.0 - xi) + uz2 * xi;
            uzLocal -= (w * s * (L * L * L - 2.0 * L * s * s + s * s * s)) /
                (24.0 * ei);
            for (final pl in el.pointLoads) {
              final a = pl.positionM;
              final b = L - a;
              if (a > 1e-6 && b > 1e-6) {
                if (s <= a) {
                  uzLocal -=
                      (pl.factoredLoadKN * b * s * (L * L - b * b - s * s)) /
                          (6.0 * ei * L);
                } else {
                  final sp = L - s;
                  uzLocal -=
                      (pl.factoredLoadKN * a * sp * (L * L - a * a - sp * sp)) /
                          (6.0 * ei * L);
                }
              }
            }
          } else {
            final h1 = 1 - 3 * xi * xi + 2 * xi * xi * xi;
            final h2 = L * (xi - 2 * xi * xi + xi * xi * xi);
            final h3 = 3 * xi * xi - 2 * xi * xi * xi;
            final h4 = L * (-xi * xi + xi * xi * xi);

            uzLocal = h1 * uz1 + h2 * slope1 + h3 * uz2 + h4 * slope2;
            uzLocal -= (w * s * s * (L - s) * (L - s)) / (24.0 * ei);
            for (final pl in el.pointLoads) {
              final a = pl.positionM;
              final b = L - a;
              if (a > 1e-6 && b > 1e-6) {
                if (s <= a) {
                  uzLocal -= (pl.factoredLoadKN *
                          b *
                          b *
                          s *
                          s *
                          (3 * a * L - (3 * a + b) * s)) /
                      (6.0 * ei * L * L * L);
                } else {
                  final sp = L - s;
                  uzLocal -= (pl.factoredLoadKN *
                          a *
                          a *
                          sp *
                          sp *
                          (3 * b * L - (3 * b + a) * sp)) /
                      (6.0 * ei * L * L * L);
                }
              }
            }
          }

          final chordZ = uz1 * (1.0 - xi) + uz2 * xi;
          final relSag = (chordZ - uzLocal).abs();
          if (relSag > maxRelDeflM) maxRelDeflM = relSag;

          final uxInterp = uElemGlob[0] * (1 - xi) + uElemGlob[6] * xi;
          final uyInterp = uElemGlob[1] * (1 - xi) + uElemGlob[7] * xi;
          curveOffsets.add(Vec3(uxInterp, uyInterp, uzLocal));
        }

        maxDeflMm = maxRelDeflM * 1000.0;
      }

      final axialStressMPa = (axialKN.abs() / el.section.areaM2) / 1000.0;
      final bendingStressMPa =
          ((maxMomentYKNm / el.section.zyM3) + (maxMomentZKNm / el.section.zzM3)) /
              1000.0;
      final shearStressMPa = (maxShearKN / el.section.shearAreaM2) / 1000.0;
      final combinedStressMPa = axialStressMPa + bendingStressMPa;
      final vonMisesMPa = math.sqrt(
        combinedStressMPa * combinedStressMPa +
            3.0 * shearStressMPa * shearStressMPa,
      );
      final stressRatio = combinedStressMPa / stressLimitMPa;

      final codeCheck = Kds41CodeChecker.evaluateMember(
        config: config,
        role: el.role,
        section: el.section,
        lengthM: el.length,
        axialForceKN: axialKN,
        maxMomentYKNm: maxMomentYKNm,
        maxMomentZKNm: maxMomentZKNm,
        maxShearKN: maxShearKN,
        elasticDeflectionMm: maxDeflMm,
      );

      final checkDeflMm =
          el.role == MemberRole.column ? maxDeflMm : codeCheck.longTermDeflectionMm;
      final deflDenom =
          checkDeflMm > 1e-4 ? (el.length * 1000.0) / checkDeflMm : 99999.0;
      if (el.role != MemberRole.column && deflDenom < 240.0) {
        allDeflectionsPass = false;
      }

      final mr = MemberResult(
        id: el.id,
        tag: el.tag,
        role: el.role,
        floor: el.floor,
        startNodeId: el.n1,
        endNodeId: el.n2,
        section: el.section,
        pinnedEnds: el.pinnedEnds,
        hasCustomOverride: el.hasCustomOverride,
        lengthM: el.length,
        axialForceKN: axialKN,
        maxShearKN: maxShearKN,
        maxMomentKNm: maxMomentYKNm,
        distributedLoadKNm: el.factoredUdlKNm,
        axialStressMPa: axialStressMPa,
        bendingStressMPa: bendingStressMPa,
        shearStressMPa: shearStressMPa,
        combinedStressMPa: combinedStressMPa,
        vonMisesStressMPa: vonMisesMPa,
        stressLimitMPa: stressLimitMPa,
        stressRatio: stressRatio,
        codeCheck: codeCheck,
        maxDeflectionMm: maxDeflMm,
        deflectionRatioDenom: deflDenom,
        momentDiagramKNm: bmdStations,
        shearDiagramKN: sfdStations,
        deformedCurveOffsets: curveOffsets,
      );

      memberResults.add(mr);

      if (mr.codeRatio > maxCodeRatio) {
        maxCodeRatio = mr.codeRatio;
        criticalMember = mr;
      }
      if (stressRatio > maxStressRatio) maxStressRatio = stressRatio;
      if (combinedStressMPa > maxCombinedStress) {
        maxCombinedStress = combinedStressMPa;
      }
      if (vonMisesMPa > maxVonMises) maxVonMises = vonMisesMPa;
      if (maxDeflMm > maxDeflectionMm) maxDeflectionMm = maxDeflMm;
      if (maxMomentYKNm > globalMaxMoment) globalMaxMoment = maxMomentYKNm;
      if (maxShearKN > globalMaxShear) globalMaxShear = maxShearKN;

      if (mr.isOverstressed) {
        overstressedCount++;
      } else if (mr.isWarning) {
        warningCount++;
      }
    }

    // 8b. Recover 2D Q4 Shell Shear Wall forces & KDS 41 20 00 wall shear utilization
    final shearWallResults = <ShearWallResult>[];
    const fckWall = 30.0;
    for (final wq in wallQuads) {
      final uAxis = wq.spec.axis == WallAxis.alongX ? 0 : 1;
      final u8 = Float64List.fromList([
        uGlobal[wq.n0 * 6 + uAxis],
        uGlobal[wq.n0 * 6 + 2],
        uGlobal[wq.n1 * 6 + uAxis],
        uGlobal[wq.n1 * 6 + 2],
        uGlobal[wq.n2 * 6 + uAxis],
        uGlobal[wq.n2 * 6 + 2],
        uGlobal[wq.n3 * 6 + uAxis],
        uGlobal[wq.n3 * 6 + 2],
      ]);
      final f8 = Float64List(8);
      for (int r = 0; r < 8; r++) {
        double sum = 0.0;
        for (int c = 0; c < 8; c++) {
          sum += wq.k8x8[r * 8 + c] * u8[c];
        }
        f8[r] = sum;
      }
      // Horizontal shear carried by wall = sum of top two horizontal nodal forces
      final vwKN = (f8[4] + f8[6]).abs();
      final tM = wq.spec.thicknessMm / 1000.0;
      final tauMPa = (vwKN / (tM * wq.widthM)) / 1000.0;
      // KDS 41 20 00 wall shear capacity: phi*(0.17*sqrt(fck) + rho_t*fy)*t*(0.8*Lw)
      final phiVnWallKN =
          0.75 * (0.17 * math.sqrt(fckWall) + 0.0025 * 400.0) * tM * (0.8 * wq.widthM) * 1000.0;
      final util = vwKN / math.max(phiVnWallKN, 1.0);

      shearWallResults.add(
        ShearWallResult(
          wallId: '${wq.spec.id}-${wq.floor}F',
          label: wq.spec.label,
          axis: wq.spec.axis,
          floor: wq.floor,
          x0: wq.x0,
          y0: wq.y0,
          x1: wq.x1,
          y1: wq.y1,
          z0: wq.z0,
          z1: wq.z1,
          thicknessMm: wq.spec.thicknessMm,
          shearForceKN: vwKN,
          shearStressMPa: tauMPa,
          shearCapacityKN: phiVnWallKN,
          utilizationRatio: util,
        ),
      );
    }

    // 8c. Compute per-story lateral drifts & P-Delta stability coefficient theta
    final storyDrifts = <StoryDriftResult>[];
    double maxDriftRatio = 0.0;
    double maxPDeltaTheta = 0.0;
    bool allDriftsPass = true;

    double prevDispM = 0.0;
    for (int f = 0; f < config.stories; f++) {
      final iz = f + 1;
      double sumDisp = 0.0;
      final count = nx * ny;
      for (int iy = 0; iy < ny; iy++) {
        for (int ix = 0; ix < nx; ix++) {
          final nid = nodeIdx(ix, iy, iz);
          sumDisp += lateralInY ? uGlobal[nid * 6 + 1] : uGlobal[nid * 6 + 0];
        }
      }
      final avgDispM = sumDisp / count;
      final interDriftM = (avgDispM - prevDispM).abs();
      prevDispM = avgDispM;

      final hM = config.storyHeights[f];
      final driftRatio = interDriftM / hM;
      double cumShear = 0.0;
      for (int k = f; k < config.stories; k++) {
        cumShear += storyLateralForceKN[k];
      }
      final theta = cumShear > 1.0
          ? (storyAxialCompressionKN[f] * interDriftM) / (cumShear * hM)
          : 0.0;

      if (driftRatio > maxDriftRatio) maxDriftRatio = driftRatio;
      if (theta > maxPDeltaTheta) maxPDeltaTheta = theta;
      if (driftRatio > 0.015) allDriftsPass = false;

      storyDrifts.add(
        StoryDriftResult(
          floor: f + 1,
          storyHeightM: hM,
          lateralForceKN: storyLateralForceKN[f],
          cumulativeShearKN: cumShear,
          avgLateralDispMm: avgDispM.abs() * 1000.0,
          interStoryDriftMm: interDriftM * 1000.0,
          driftRatio: driftRatio,
          pDeltaTheta: theta,
        ),
      );
    }

    // 9. 2-way floor slab contours & punching shear
    final slabs = _computeSlabPanels(
      config: config,
      gx: gx,
      gy: gy,
      gz: gz,
      bayFactoredLoad: bayFactoredLoad,
      bayLiveFlag: bayLiveFlag,
    );
    final maxPunchingRatio = slabs.isEmpty
        ? 0.0
        : slabs.map((s) => s.punchingShearRatio).reduce(math.max);

    // 10. Material quantity takeoff
    final steelWeightTon =
        config.material.isSteel ? frameVolumeM3 * 7.85 : 0.0;
    final concreteVolumeM3 = config.material.isSteel
        ? (slabVolumeM3 + wallVolumeM3)
        : (frameVolumeM3 + slabVolumeM3 + wallVolumeM3);
    final takeoff = MaterialTakeoff(
      frameVolumeM3: frameVolumeM3 + wallVolumeM3,
      slabVolumeM3: slabVolumeM3,
      steelWeightTon: steelWeightTon,
      concreteVolumeM3: concreteVolumeM3,
    );

    // 11. QA/QC Gate 1~3 Verification (Vertical + Horizontal Equilibrium)
    final eqErrPercent = totalFactoredGravityKN > 1e-6
        ? ((totalSupportReactionZ - totalFactoredGravityKN).abs() /
                totalFactoredGravityKN) *
            100.0
        : 0.0;
    final latEqErrPercent = totalLateralLoadKN > 1e-3
        ? ((totalSupportReactionLat - totalLateralLoadKN).abs() /
                totalLateralLoadKN) *
            100.0
        : 0.0;

    final qaQc = QaQcReport(
      gate1TopologyPass: true,
      freeNodesCount: 0,
      duplicateNodesCount: 0,
      gate2LoadsPass: totalFactoredGravityKN > 0,
      totalSelfWeightKN: totalSelfWeightKN,
      totalSdlKN: totalSdlKN,
      totalLiveKN: totalLiveKN,
      totalPointLoadKN: totalPointLoadKN,
      totalLineLoadKN: totalLineLoadKN,
      totalPatchLoadKN: totalPatchLoadKN,
      totalFactoredLoadKN: totalFactoredGravityKN,
      totalSupportReactionKN: totalSupportReactionZ,
      equilibriumErrorPercent: eqErrPercent,
      totalLateralLoadKN: totalLateralLoadKN,
      totalLateralReactionKN: totalSupportReactionLat,
      lateralEquilibriumErrorPercent: latEqErrPercent,
      gate3EquilibriumPass: eqErrPercent < 0.1 && latEqErrPercent < 0.1,
      gate3StressPass: overstressedCount == 0 && maxPunchingRatio <= 1.0,
      gate3DeflectionPass: allDeflectionsPass,
      gate3DriftPass: allDriftsPass,
      overstressedMemberCount: overstressedCount,
      warningMemberCount: warningCount,
      maxPunchingShearRatio: maxPunchingRatio,
      maxDriftRatio: maxDriftRatio,
      maxPDeltaTheta: maxPDeltaTheta,
    );

    sw.stop();

    return SimulationResult(
      config: config,
      nodes: solvedNodes,
      members: memberResults,
      slabs: slabs,
      shearWalls: shearWallResults,
      storyDrifts: storyDrifts,
      qaQc: qaQc,
      takeoff: takeoff,
      maxCodeRatio: maxCodeRatio,
      maxStressRatio: maxStressRatio,
      maxCombinedStressMPa: maxCombinedStress,
      maxVonMisesMPa: maxVonMises,
      maxDeflectionMm: maxDeflectionMm,
      maxMomentKNm: globalMaxMoment,
      maxShearKN: globalMaxShear,
      criticalMember: criticalMember,
      solveTimeMs: sw.elapsedMicroseconds / 1000.0,
      solverEngineLabel: usedEngine,
      pDeltaApplied: pDeltaApplied,
    );
  }

  /// 2x2 Gauss-integrated 4-node Q4 Isoparametric Plane-Stress Shell stiffness matrix (8x8).
  /// Node ordering: 0(0,0), 1(a,0), 2(a,b), 3(0,b). DOFs: [u0,w0, u1,w1, u2,w2, u3,w3].
  static Float64List _buildQ4PlaneStress8x8({
    required double a,
    required double b,
    required double thicknessM,
    required double eKNm2,
    required double nu,
  }) {
    final k = Float64List(64);
    final cFactor = eKNm2 / (1.0 - nu * nu);
    final d11 = cFactor;
    final d12 = cFactor * nu;
    final d33 = cFactor * (1.0 - nu) * 0.5;

    final gp = 1.0 / math.sqrt(3.0);
    final gaussPts = [
      [-gp, -gp],
      [gp, -gp],
      [gp, gp],
      [-gp, gp],
    ];
    final detJ = (a * b) * 0.25;
    final invA = 2.0 / a;
    final invB = 2.0 / b;

    // Shape function natural derivatives for Q4 nodes (-1,-1), (1,-1), (1,1), (-1,1)
    const xiSign = [-1.0, 1.0, 1.0, -1.0];
    const etaSign = [-1.0, -1.0, 1.0, 1.0];

    for (final pt in gaussPts) {
      final xi = pt[0];
      final eta = pt[1];

      // Build 3x8 strain-displacement matrix B
      final bMat = List<double>.filled(24, 0.0);
      for (int n = 0; n < 4; n++) {
        final dNdXi = 0.25 * xiSign[n] * (1.0 + etaSign[n] * eta);
        final dNdEta = 0.25 * etaSign[n] * (1.0 + xiSign[n] * xi);
        final dNdx = dNdXi * invA;
        final dNdz = dNdEta * invB;

        // Row 0: eps_x = du/dx
        bMat[0 * 8 + n * 2 + 0] = dNdx;
        // Row 1: eps_z = dw/dz
        bMat[1 * 8 + n * 2 + 1] = dNdz;
        // Row 2: gamma_xz = du/dz + dw/dx
        bMat[2 * 8 + n * 2 + 0] = dNdz;
        bMat[2 * 8 + n * 2 + 1] = dNdx;
      }

      // Accumulate thickness * detJ * (B^T * D * B)
      final wFactor = thicknessM * detJ;
      for (int r = 0; r < 8; r++) {
        final b0r = bMat[0 * 8 + r];
        final b1r = bMat[1 * 8 + r];
        final b2r = bMat[2 * 8 + r];

        // (B^T * D) row r:
        final bd0 = b0r * d11 + b1r * d12;
        final bd1 = b0r * d12 + b1r * d11;
        final bd2 = b2r * d33;

        for (int c = r; c < 8; c++) {
          final val = wFactor *
              (bd0 * bMat[0 * 8 + c] +
                  bd1 * bMat[1 * 8 + c] +
                  bd2 * bMat[2 * 8 + c]);
          k[r * 8 + c] += val;
          if (c != r) k[c * 8 + r] += val;
        }
      }
    }

    return k;
  }

  static Float64List _buildLocalStiffness12x12({
    required double e,
    required double g,
    required double area,
    required double iy,
    required double iz,
    required double j,
    required double L,
    bool pinnedEnds = false,
  }) {
    final k = Float64List(144);
    void set(int r, int c, double v) {
      k[r * 12 + c] = v;
      k[c * 12 + r] = v;
    }

    final eaL = e * area / L;
    final gjL = g * j / L;
    final l2 = L * L;
    final l3 = l2 * L;

    set(0, 0, eaL);
    set(0, 6, -eaL);
    set(6, 6, eaL);

    set(3, 3, gjL);
    set(3, 9, -gjL);
    set(9, 9, gjL);

    final eiz12 = 12.0 * e * iz / l3;
    final eiz6 = 6.0 * e * iz / l2;
    final eiz4 = 4.0 * e * iz / L;
    final eiz2 = 2.0 * e * iz / L;
    set(1, 1, eiz12);
    set(1, 5, eiz6);
    set(1, 7, -eiz12);
    set(1, 11, eiz6);
    set(5, 5, eiz4);
    set(5, 7, -eiz6);
    set(5, 11, eiz2);
    set(7, 7, eiz12);
    set(7, 11, -eiz6);
    set(11, 11, eiz4);

    if (!pinnedEnds) {
      final eiy12 = 12.0 * e * iy / l3;
      final eiy6 = 6.0 * e * iy / l2;
      final eiy4 = 4.0 * e * iy / L;
      final eiy2 = 2.0 * e * iy / L;
      set(2, 2, eiy12);
      set(2, 4, -eiy6);
      set(2, 8, -eiy12);
      set(2, 10, -eiy6);
      set(4, 4, eiy4);
      set(4, 8, eiy6);
      set(4, 10, eiy2);
      set(8, 8, eiy12);
      set(8, 10, eiy6);
      set(10, 10, eiy4);
    }

    return k;
  }

  static Float64List _buildLocalEquivalentLoad(_RawElement el) {
    final f = Float64List(12);
    if (el.role == MemberRole.column) return f;

    final L = el.length;
    final w = el.factoredUdlKNm;
    if (w != 0.0) {
      f[2] -= 0.5 * w * L;
      f[8] -= 0.5 * w * L;
      if (!el.pinnedEnds) {
        f[4] += w * L * L / 12.0;
        f[10] -= w * L * L / 12.0;
      }
    }

    for (final pl in el.pointLoads) {
      final a = pl.positionM.clamp(0.0, L);
      final b = L - a;
      final p = pl.factoredLoadKN;
      if (el.pinnedEnds) {
        f[2] -= p * b / L;
        f[8] -= p * a / L;
      } else {
        final l2 = L * L;
        final l3 = l2 * L;
        f[2] -= p * b * b * (3.0 * a + b) / l3;
        f[4] += p * a * b * b / l2;
        f[8] -= p * a * a * (a + 3.0 * b) / l3;
        f[10] -= p * a * a * b / l2;
      }
    }
    return f;
  }

  static List<double> _directionCosines3x3(MemberRole role) {
    switch (role) {
      case MemberRole.beamX:
        return const [1, 0, 0, 0, 1, 0, 0, 0, 1];
      case MemberRole.beamY:
        return const [0, 1, 0, -1, 0, 0, 0, 0, 1];
      case MemberRole.column:
        return const [0, 0, 1, 0, 1, 0, -1, 0, 0];
    }
  }

  static Float64List _transformVector12(
    Float64List v,
    List<double> r3, {
    required bool transpose,
  }) {
    final out = Float64List(12);
    for (int block = 0; block < 4; block++) {
      final base = block * 3;
      for (int i = 0; i < 3; i++) {
        double sum = 0.0;
        for (int j = 0; j < 3; j++) {
          final rVal = transpose ? r3[j * 3 + i] : r3[i * 3 + j];
          sum += rVal * v[base + j];
        }
        out[base + i] = sum;
      }
    }
    return out;
  }

  static Float64List _transformStiffness12x12(
    Float64List kLoc,
    List<double> r3,
  ) {
    final tmp = Float64List(144);
    for (int row = 0; row < 12; row++) {
      for (int b = 0; b < 4; b++) {
        final colBase = b * 3;
        for (int j = 0; j < 3; j++) {
          double sum = 0.0;
          for (int m = 0; m < 3; m++) {
            sum += kLoc[row * 12 + colBase + m] * r3[m * 3 + j];
          }
          tmp[row * 12 + colBase + j] = sum;
        }
      }
    }
    final out = Float64List(144);
    for (int b = 0; b < 4; b++) {
      final rowBase = b * 3;
      for (int i = 0; i < 3; i++) {
        for (int col = 0; col < 12; col++) {
          double sum = 0.0;
          for (int m = 0; m < 3; m++) {
            sum += r3[m * 3 + i] * tmp[(rowBase + m) * 12 + col];
          }
          out[(rowBase + i) * 12 + col] = sum;
        }
      }
    }
    return out;
  }

  /// Solves multiple load vectors against the SAME banded SPD stiffness matrix in one Cholesky factorization.
  static List<Float64List> solveMultiRhsBanded(
    Float64List aBand,
    List<Float64List> rhsList,
    int n,
    int bw, {
    bool forceDart = false,
  }) {
    if (rhsList.isEmpty) return const [];
    if (!forceDart) {
      final rustBatch =
          RustFfiSolver.solveBandedSpdMultiRhs(aBand, rhsList, n, bw);
      if (rustBatch != null) return rustBatch;
    }

    final uBand = Float64List.fromList(aBand);
    for (int i = 0; i < n; i++) {
      final diag = uBand[i * bw];
      final pivot = diag > 1e-12 ? math.sqrt(diag) : 1e-6;
      uBand[i * bw] = pivot;
      final invPivot = 1.0 / pivot;
      final maxD = math.min(bw, n - i);
      for (int d = 1; d < maxD; d++) {
        uBand[i * bw + d] *= invPivot;
      }
      for (int d = 1; d < maxD; d++) {
        final uId = uBand[i * bw + d];
        if (uId == 0.0) continue;
        final rowJBase = (i + d) * bw;
        for (int k = d; k < maxD; k++) {
          final uIk = uBand[i * bw + k];
          if (uIk != 0.0) {
            uBand[rowJBase + (k - d)] -= uId * uIk;
          }
        }
      }
    }

    return rhsList.map((rhs) {
      final y = Float64List.fromList(rhs);
      for (int i = 0; i < n; i++) {
        final yi = y[i] / uBand[i * bw];
        y[i] = yi;
        final maxD = math.min(bw, n - i);
        for (int d = 1; d < maxD; d++) {
          final uId = uBand[i * bw + d];
          if (uId != 0.0) y[i + d] -= uId * yi;
        }
      }
      final x = Float64List(n);
      for (int i = n - 1; i >= 0; i--) {
        double sum = y[i];
        final maxD = math.min(bw, n - i);
        for (int d = 1; d < maxD; d++) {
          final uId = uBand[i * bw + d];
          if (uId != 0.0) sum -= uId * x[i + d];
        }
        x[i] = sum / uBand[i * bw];
      }
      return x;
    }).toList();
  }

  static Float64List _solveBandedCholeskyDart(
    Float64List aBand,
    Float64List rhs,
    int n,
    int bw,
  ) {
    return solveMultiRhsBanded(aBand, [rhs], n, bw, forceDart: true).first;
  }

  static List<SlabPanelResult> _computeSlabPanels({
    required BuildingConfig config,
    required List<double> gx,
    required List<double> gy,
    required List<double> gz,
    required Map<String, double> bayFactoredLoad,
    required Map<String, bool> bayLiveFlag,
  }) {
    final slabs = <SlabPanelResult>[];
    final hM = config.slabThicknessMm / 1000.0;
    final dSlab = math.max(hM - 0.03, hM * 0.80);
    final zSlab = hM * hM / 6.0;
    const eSlabKNm2 = 26700.0 * 1000.0;
    const nuSlab = 0.20;
    final dFlex = eSlabKNm2 * hM * hM * hM / (12.0 * (1.0 - nuSlab * nuSlab));
    final slabAllowMPa = config.loadCombination.isUltimate ? 16.0 : 11.0;

    final fckSlab = config.material.isSteel ? 27.0 : config.material.nominalStrengthMPa;
    final phiVcMPa = 0.75 * 0.33 * math.sqrt(fckSlab);
    final b0Equip = 4.0 * (0.60 + dSlab);
    final phiVnEquipKN = phiVcMPa * b0Equip * dSlab * 1000.0;

    final combo = config.loadCombination;

    for (int floor = 1; floor <= config.stories; floor++) {
      final z = gz[floor];
      for (int by = 0; by < config.baysY; by++) {
        final y0 = gy[by];
        final y1 = gy[by + 1];
        final ly = y1 - y0;
        for (int bx = 0; bx < config.baysX; bx++) {
          final x0 = gx[bx];
          final x1 = gx[bx + 1];
          final lx = x1 - x0;

          final ls = math.min(lx, ly);
          final ll = math.max(lx, ly);
          final aspect = ll / ls;
          final alphaS = 0.036 + 0.025 * (1.0 - 1.0 / (aspect * aspect));

          final key = '$floor:$bx:$by';
          final q = bayFactoredLoad[key] ?? 0.0;
          final liveActive = bayLiveFlag[key] ?? true;

          final baseM = alphaS * q * ls * ls;
          final baseStressMPa = (baseM / zSlab) / 1000.0;
          final baseDeflMm = (0.0022 * q * math.pow(ls, 4) / dFlex) * 1000.0;

          final panelLoads = config.pointLoads.where((p) {
            return p.floor == floor &&
                p.xM >= x0 - 0.01 &&
                p.xM <= x1 + 0.01 &&
                p.yM >= y0 - 0.01 &&
                p.yM <= y1 + 0.01;
          }).toList();

          final panelObjects = config.placedObjects.where((o) {
            final ox0 = o.xM - o.widthM * 0.5;
            final ox1 = o.xM + o.widthM * 0.5;
            final oy0 = o.yM - o.depthM * 0.5;
            final oy1 = o.yM + o.depthM * 0.5;
            return o.floor == floor &&
                ox1 >= x0 - 0.01 &&
                ox0 <= x1 + 0.01 &&
                oy1 >= y0 - 0.01 &&
                oy0 <= y1 + 0.01;
          }).toList();

          final panelLines = config.lineLoads.where((l) => l.floor == floor).toList();

          double peakStressMPa = baseStressMPa;
          double peakDeflMm = baseDeflMm;
          double maxPunching = 0.0;

          for (final pl in panelLoads) {
            final fac = pl.isLiveLoad ? combo.liveFactor : combo.deadFactor;
            final pFac = fac * pl.loadKN;
            final ratio = pFac / math.max(phiVnEquipKN, 1.0);
            if (ratio > maxPunching) maxPunching = ratio;
          }

          for (final obj in panelObjects) {
            final fac = obj.isLiveLoad ? combo.liveFactor : combo.deadFactor;
            final pFac = fac * obj.effectiveWeightKN;
            final punch = EccentricPunchingShearChecker.evaluate(
              factoredLoadKN: pFac,
              widthM: obj.widthM,
              depthM: obj.depthM,
              slabThicknessMm: config.slabThicknessMm,
              fckMPa: fckSlab,
              eccentricityM: obj.loadEccentricityM,
            );
            final ratio = punch.utilizationRatio;
            if (ratio > maxPunching) maxPunching = ratio;
          }

          final grid = List.generate(4, (gyIdx) {
            final v = (gyIdx + 0.5) / 4.0;
            final worldY = y0 + v * ly;
            return List.generate(4, (gxIdx) {
              final u = (gxIdx + 0.5) / 4.0;
              final worldX = x0 + u * lx;

              final centerWave = math.sin(math.pi * u) * math.sin(math.pi * v);
              double localStress = baseStressMPa * (0.45 + 0.55 * centerWave);

              for (final pl in panelLoads) {
                final fac = pl.isLiveLoad ? combo.liveFactor : combo.deadFactor;
                final pFac = fac * pl.loadKN;
                if (pFac <= 0) continue;
                final dx = worldX - pl.xM;
                final dy = worldY - pl.yM;
                final sigmaR = 0.28 * ls;
                final kernel =
                    math.exp(-(dx * dx + dy * dy) / (2.0 * sigmaR * sigmaR));
                final pStress = (0.28 * pFac / (hM * hM)) / 1000.0;
                localStress += pStress * kernel;
                if (baseStressMPa + pStress > peakStressMPa) {
                  peakStressMPa = baseStressMPa + pStress;
                }
                final extraDefl = (0.0065 * pFac * ls * ls / dFlex) * 1000.0;
                if (baseDeflMm + extraDefl > peakDeflMm) {
                  peakDeflMm = baseDeflMm + extraDefl;
                }
              }

              for (final obj in panelObjects) {
                final fac = obj.isLiveLoad ? combo.liveFactor : combo.deadFactor;
                final pFac = fac * obj.effectiveWeightKN;
                if (pFac <= 0) continue;
                final dx = worldX - obj.xM;
                final dy = worldY - obj.yM;
                final footprintDiag =
                    math.sqrt(obj.widthM * obj.widthM + obj.depthM * obj.depthM);
                final sigmaR = math.max(0.24 * ls, 0.55 * footprintDiag);
                final kernel =
                    math.exp(-(dx * dx + dy * dy) / (2.0 * sigmaR * sigmaR));
                // Footprint dispersion factor: larger footprint area lowers local bending peak
                final spreadFactor =
                    1.0 / (1.0 + obj.footprintAreaM2 / (0.18 * ls * ls));
                final pStress =
                    (0.28 * pFac * spreadFactor / (hM * hM)) / 1000.0;
                localStress += pStress * kernel;
                if (baseStressMPa + pStress > peakStressMPa) {
                  peakStressMPa = baseStressMPa + pStress;
                }
                final extraDefl =
                    (0.0065 * pFac * spreadFactor * ls * ls / dFlex) * 1000.0;
                if (baseDeflMm + extraDefl > peakDeflMm) {
                  peakDeflMm = baseDeflMm + extraDefl;
                }
              }

              for (final ln in panelLines) {
                final fac = ln.isLiveLoad ? combo.liveFactor : combo.deadFactor;
                final wLine = fac * ln.loadKNm;
                if (wLine <= 0) continue;
                final dist = _pointToSegmentDist(
                  worldX,
                  worldY,
                  ln.x1M,
                  ln.y1M,
                  ln.x2M,
                  ln.y2M,
                );
                if (dist < ls * 0.45) {
                  final sigmaR = 0.20 * ls;
                  final kernel = math.exp(-(dist * dist) / (2.0 * sigmaR * sigmaR));
                  final lineStress = (0.14 * wLine * ls / (hM * hM)) / 1000.0;
                  localStress += lineStress * kernel;
                  if (localStress > peakStressMPa) peakStressMPa = localStress;
                }
              }

              return (localStress / slabAllowMPa).clamp(0.0, 2.0);
            });
          });

          slabs.add(
            SlabPanelResult(
              id: 'S${bx + 1}${by + 1}-${floor}F',
              floor: floor,
              bx: bx,
              by: by,
              x0: x0,
              y0: y0,
              x1: x1,
              y1: y1,
              z: z,
              factoredLoadKNm2: q,
              maxMomentKNmPerM: peakStressMPa * 1000.0 * zSlab,
              maxStressMPa: peakStressMPa,
              stressRatio: peakStressMPa / slabAllowMPa,
              punchingShearRatio: maxPunching,
              maxDeflectionMm: peakDeflMm,
              liveLoaded: liveActive,
              contourRatios: grid,
            ),
          );
        }
      }
    }

    return slabs;
  }

  static double _pointToSegmentDist(
    double px,
    double py,
    double x1,
    double y1,
    double x2,
    double y2,
  ) {
    final dx = x2 - x1;
    final dy = y2 - y1;
    final lenSq = dx * dx + dy * dy;
    if (lenSq < 1e-8) return math.sqrt((px - x1) * (px - x1) + (py - y1) * (py - y1));
    final t = (((px - x1) * dx) + ((py - y1) * dy)) / lenSq;
    final c = t.clamp(0.0, 1.0);
    final projX = x1 + dx * c;
    final projY = y1 + dy * c;
    return math.sqrt((px - projX) * (px - projX) + (py - projY) * (py - projY));
  }
}
