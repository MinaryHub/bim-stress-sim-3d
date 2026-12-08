import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import '../models/structural_models.dart';
import 'stress_colormap.dart';

/// Pure-Dart glTF 2.0 Binary (`.glb`) exporter for KDS 41 3D structural stress meshes.
///
/// Output follows Kreate's exact glTF 2.0 import contract (`crates/kreate-io/src/gltf_import.rs`):
/// - Coordinate system: glTF standard Y-up right-handed (`glTF = (x, z, -y)` from Z-up BIM meters),
///   so Kreate's importer transforms it back cleanly to exact `(x, y, z)` Z-up world meters.
/// - Per-vertex `COLOR_0` (`VEC4`, float32 linear RGBA) multiplied by white PBR `baseColorFactor`.
/// - Includes 3D solid beams/columns (optionally deformed), floor slabs, Q4 shear walls, and placed objects.
class GlbStressExporter {
  GlbStressExporter._();

  /// Builds a complete binary glTF 2.0 (`.glb`) buffer representing the solved 3D BIM structure.
  static Uint8List buildGlbBytes({
    required SimulationResult result,
    bool deformed = false,
    double deformationScale = 60.0,
    bool includeSlabs = true,
    bool includePlacedObjects = true,
    String meshName = 'BimStressSim_Stress_Overlay',
  }) {
    final builder = _GlbMeshBuilder();
    final cfg = result.config;

    // 1. Structural frame members (Columns & Beams) as oriented 3D prisms
    for (final m in result.members) {
      final n1 = result.nodes[m.startNodeId];
      final n2 = result.nodes[m.endNodeId];
      final dispScale = deformed ? deformationScale : 0.0;

      final p1 = _Vec3(
        n1.x + n1.ux * dispScale,
        n1.y + n1.uy * dispScale,
        n1.z + n1.uz * dispScale,
      );
      final p2 = _Vec3(
        n2.x + n2.ux * dispScale,
        n2.y + n2.uy * dispScale,
        n2.z + n2.uz * dispScale,
      );

      final color = StressColormap.sample(m.codeRatio);
      final rgba = _srgbToLinearRgba(color.r, color.g, color.b, 1.0);
      builder.addMemberPrism(
        p1: p1,
        p2: p2,
        widthM: m.section.widthM.clamp(0.18, 1.2),
        heightM: m.section.heightM.clamp(0.18, 1.4),
        isVertical: m.role == MemberRole.column,
        rgba: rgba,
      );
    }

    // 2. Floor slabs colored by local slab stress / utilization
    if (includeSlabs && result.slabs.isNotEmpty) {
      final slabThk = (cfg.slabThicknessMm / 1000.0).clamp(0.10, 0.40);
      for (final s in result.slabs) {
        final cx = 0.5 * (s.x0 + s.x1);
        final cy = 0.5 * (s.y0 + s.y1);
        final sx = (s.x1 - s.x0).abs().clamp(0.5, 50.0);
        final sy = (s.y1 - s.y0).abs().clamp(0.5, 50.0);
        final zDrop = deformed
            ? -(s.maxDeflectionMm / 1000.0) * deformationScale * 0.35
            : 0.0;
        final cz = s.z - 0.5 * slabThk + zDrop;
        final color = StressColormap.sample(s.stressRatio);
        final rgba = _srgbToLinearRgba(color.r, color.g, color.b, 0.86);
        builder.addAxisAlignedBox(
          cx: cx,
          cy: cy,
          cz: cz,
          sx: sx,
          sy: sy,
          sz: slabThk,
          rgba: rgba,
        );
      }
    }

    // 3. 2D Q4 Shell Core Shear Walls
    for (final w in result.shearWalls) {
      final cx = 0.5 * (w.x0 + w.x1);
      final cy = 0.5 * (w.y0 + w.y1);
      final cz = 0.5 * (w.z0 + w.z1);
      final thk = (w.thicknessMm / 1000.0).clamp(0.15, 0.80);
      final sx = w.axis == WallAxis.alongX
          ? (w.x1 - w.x0).abs().clamp(0.5, 40.0)
          : thk;
      final sy = w.axis == WallAxis.alongY
          ? (w.y1 - w.y0).abs().clamp(0.5, 40.0)
          : thk;
      final sz = (w.z1 - w.z0).abs().clamp(1.0, 20.0);
      final color = StressColormap.sample(w.utilizationRatio);
      final rgba = _srgbToLinearRgba(color.r, color.g, color.b, 0.92);
      builder.addAxisAlignedBox(
        cx: cx,
        cy: cy,
        cz: cz,
        sx: sx,
        sy: sy,
        sz: sz,
        rgba: rgba,
      );
    }

    // 4. Placed 3D Heavy Objects (Equipment)
    if (includePlacedObjects && cfg.placedObjects.isNotEmpty) {
      final zLevels = cfg.gridZ;
      final eqRgba = _srgbToLinearRgba(0.22, 0.74, 0.97, 1.0);
      for (final obj in cfg.placedObjects) {
        final floorIdx = obj.floor.clamp(1, zLevels.length - 1);
        final floorZ = zLevels[floorIdx];
        builder.addAxisAlignedBox(
          cx: obj.xM,
          cy: obj.yM,
          cz: floorZ + 0.5 * obj.heightM,
          sx: obj.widthM.clamp(0.25, 20.0),
          sy: obj.depthM.clamp(0.25, 20.0),
          sz: obj.heightM.clamp(0.25, 10.0),
          rgba: eqRgba,
        );
      }
    }

    return builder.encodeGlb(meshName: meshName);
  }

  /// Writes the `.glb` binary directly to [outputPath] and returns the absolute file path.
  static Future<String> writeGlbFile({
    required String outputPath,
    required SimulationResult result,
    bool deformed = false,
    double deformationScale = 60.0,
    bool includeSlabs = true,
    bool includePlacedObjects = true,
    String meshName = 'BimStressSim_Stress_Overlay',
  }) async {
    final bytes = buildGlbBytes(
      result: result,
      deformed: deformed,
      deformationScale: deformationScale,
      includeSlabs: includeSlabs,
      includePlacedObjects: includePlacedObjects,
      meshName: meshName,
    );
    final file = File(outputPath);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
    return file.absolute.path;
  }

  static List<double> _srgbToLinearRgba(double r, double g, double b, double a) {
    double toLin(double c) {
      final cl = c.clamp(0.0, 1.0);
      return cl <= 0.04045
          ? cl / 12.92
          : math.pow((cl + 0.055) / 1.055, 2.4).toDouble();
    }

    return [toLin(r), toLin(g), toLin(b), a.clamp(0.0, 1.0)];
  }
}

class _Vec3 {
  final double x;
  final double y;
  final double z;
  const _Vec3(this.x, this.y, this.z);

  _Vec3 operator +(_Vec3 o) => _Vec3(x + o.x, y + o.y, z + o.z);
  _Vec3 operator -(_Vec3 o) => _Vec3(x - o.x, y - o.y, z - o.z);
  _Vec3 operator *(double s) => _Vec3(x * s, y * s, z * s);

  double get length => math.sqrt(x * x + y * y + z * z);

  _Vec3 normalized() {
    final l = length;
    if (l < 1e-9) return const _Vec3(0, 0, 1);
    return _Vec3(x / l, y / l, z / l);
  }

  _Vec3 cross(_Vec3 o) => _Vec3(
        y * o.z - z * o.y,
        z * o.x - x * o.z,
        x * o.y - y * o.x,
      );
}

class _GlbMeshBuilder {
  // Stored already in glTF Y-up coordinates: (x, z, -y)
  final List<double> _positions = [];
  final List<double> _normals = [];
  final List<double> _colors = [];
  final List<int> _indices = [];

  double _minX = double.infinity;
  double _minY = double.infinity;
  double _minZ = double.infinity;
  double _maxX = double.negativeInfinity;
  double _maxY = double.negativeInfinity;
  double _maxZ = double.negativeInfinity;

  /// Converts Z-up BIM meter coordinates to glTF 2.0 Y-up right-handed coordinates.
  static _Vec3 _toGltf(_Vec3 v) => _Vec3(v.x, v.z, -v.y);

  void addAxisAlignedBox({
    required double cx,
    required double cy,
    required double cz,
    required double sx,
    required double sy,
    required double sz,
    required List<double> rgba,
  }) {
    final hx = sx * 0.5;
    final hy = sy * 0.5;
    final hz = sz * 0.5;
    final corners = [
      _Vec3(cx - hx, cy - hy, cz - hz), // 0
      _Vec3(cx + hx, cy - hy, cz - hz), // 1
      _Vec3(cx + hx, cy + hy, cz - hz), // 2
      _Vec3(cx - hx, cy + hy, cz - hz), // 3
      _Vec3(cx - hx, cy - hy, cz + hz), // 4
      _Vec3(cx + hx, cy - hy, cz + hz), // 5
      _Vec3(cx + hx, cy + hy, cz + hz), // 6
      _Vec3(cx - hx, cy + hy, cz + hz), // 7
    ];
    _addHexahedron(corners, rgba);
  }

  void addMemberPrism({
    required _Vec3 p1,
    required _Vec3 p2,
    required double widthM,
    required double heightM,
    required bool isVertical,
    required List<double> rgba,
  }) {
    final dir = p2 - p1;
    if (dir.length < 1e-4) return;
    final axis = dir.normalized();
    final ref = isVertical ? const _Vec3(1, 0, 0) : const _Vec3(0, 0, 1);
    var side = axis.cross(ref);
    if (side.length < 1e-5) {
      side = axis.cross(const _Vec3(0, 1, 0));
    }
    side = side.normalized();
    final up = side.cross(axis).normalized();

    final hw = widthM * 0.5;
    final hh = heightM * 0.5;
    final u = side * hw;
    final v = up * hh;

    // 8 corners of the oriented beam/column prism
    final c = [
      p1 - u - v, // 0
      p1 + u - v, // 1
      p1 + u + v, // 2
      p1 - u + v, // 3
      p2 - u - v, // 4
      p2 + u - v, // 5
      p2 + u + v, // 6
      p2 - u + v, // 7
    ];
    _addHexahedron(c, rgba);
  }

  void _addHexahedron(List<_Vec3> c, List<double> rgba) {
    // 6 quads with consistent CCW outward winding
    const faces = [
      [0, 3, 2, 1], // bottom / start cap
      [4, 5, 6, 7], // top / end cap
      [0, 1, 5, 4], // -Y / -v face
      [2, 3, 7, 6], // +Y / +v face
      [1, 2, 6, 5], // +X / +u face
      [3, 0, 4, 7], // -X / -u face
    ];
    for (final f in faces) {
      _addQuad(c[f[0]], c[f[1]], c[f[2]], c[f[3]], rgba);
    }
  }

  void _addQuad(_Vec3 a, _Vec3 b, _Vec3 c, _Vec3 d, List<double> rgba) {
    final ga = _toGltf(a);
    final gb = _toGltf(b);
    final gc = _toGltf(c);
    final gd = _toGltf(d);
    final normal = (gb - ga).cross(gc - ga).normalized();

    final baseIndex = _positions.length ~/ 3;
    for (final p in [ga, gb, gc, gd]) {
      _positions
        ..add(p.x)
        ..add(p.y)
        ..add(p.z);
      _normals
        ..add(normal.x)
        ..add(normal.y)
        ..add(normal.z);
      _colors.addAll(rgba);

      if (p.x < _minX) _minX = p.x;
      if (p.y < _minY) _minY = p.y;
      if (p.z < _minZ) _minZ = p.z;
      if (p.x > _maxX) _maxX = p.x;
      if (p.y > _maxY) _maxY = p.y;
      if (p.z > _maxZ) _maxZ = p.z;
    }

    _indices.addAll([
      baseIndex,
      baseIndex + 1,
      baseIndex + 2,
      baseIndex,
      baseIndex + 2,
      baseIndex + 3,
    ]);
  }

  Uint8List encodeGlb({required String meshName}) {
    final vertexCount = _positions.length ~/ 3;
    final indexCount = _indices.length;

    // Fallback empty unit triangle if somehow empty
    if (vertexCount == 0) {
      addAxisAlignedBox(
        cx: 0,
        cy: 0,
        cz: 0.5,
        sx: 1,
        sy: 1,
        sz: 1,
        rgba: const [0.2, 0.7, 1.0, 1.0],
      );
    }

    final posBytes = Float32List.fromList(_positions);
    final nrmBytes = Float32List.fromList(_normals);
    final colBytes = Float32List.fromList(_colors);
    final idxBytes = Uint32List.fromList(_indices);

    final posByteLen = posBytes.lengthInBytes;
    final nrmByteLen = nrmBytes.lengthInBytes;
    final colByteLen = colBytes.lengthInBytes;
    final idxByteLen = idxBytes.lengthInBytes;

    final nrmOffset = posByteLen;
    final colOffset = nrmOffset + nrmByteLen;
    final idxOffset = colOffset + colByteLen;
    final rawBinLen = idxOffset + idxByteLen;
    final paddedBinLen = (rawBinLen + 3) & ~3;

    final binBuf = Uint8List(paddedBinLen);
    binBuf.setRange(0, posByteLen, posBytes.buffer.asUint8List());
    binBuf.setRange(nrmOffset, nrmOffset + nrmByteLen, nrmBytes.buffer.asUint8List());
    binBuf.setRange(colOffset, colOffset + colByteLen, colBytes.buffer.asUint8List());
    binBuf.setRange(idxOffset, idxOffset + idxByteLen, idxBytes.buffer.asUint8List());

    final gltfJson = {
      'asset': {
        'version': '2.0',
        'generator': 'BIM StressSim 3D (MinaryHub)',
      },
      'scene': 0,
      'scenes': [
        {
          'name': 'BIM_Stress_Scene',
          'nodes': [0],
        },
      ],
      'nodes': [
        {
          'name': meshName,
          'mesh': 0,
        },
      ],
      'materials': [
        {
          'name': 'KDS41_Stress_VertexColor',
          'pbrMetallicRoughness': {
            'baseColorFactor': [1.0, 1.0, 1.0, 1.0],
            'metallicFactor': 0.12,
            'roughnessFactor': 0.48,
          },
          'doubleSided': true,
        },
      ],
      'meshes': [
        {
          'name': meshName,
          'primitives': [
            {
              'attributes': {
                'POSITION': 0,
                'NORMAL': 1,
                'COLOR_0': 2,
              },
              'indices': 3,
              'material': 0,
              'mode': 4,
            },
          ],
        },
      ],
      'buffers': [
        {'byteLength': paddedBinLen},
      ],
      'bufferViews': [
        {
          'buffer': 0,
          'byteOffset': 0,
          'byteLength': posByteLen,
          'target': 34962,
        },
        {
          'buffer': 0,
          'byteOffset': nrmOffset,
          'byteLength': nrmByteLen,
          'target': 34962,
        },
        {
          'buffer': 0,
          'byteOffset': colOffset,
          'byteLength': colByteLen,
          'target': 34962,
        },
        {
          'buffer': 0,
          'byteOffset': idxOffset,
          'byteLength': idxByteLen,
          'target': 34963,
        },
      ],
      'accessors': [
        {
          'bufferView': 0,
          'componentType': 5126, // FLOAT
          'count': _positions.length ~/ 3,
          'type': 'VEC3',
          'min': [_minX, _minY, _minZ],
          'max': [_maxX, _maxY, _maxZ],
        },
        {
          'bufferView': 1,
          'componentType': 5126, // FLOAT
          'count': _normals.length ~/ 3,
          'type': 'VEC3',
        },
        {
          'bufferView': 2,
          'componentType': 5126, // FLOAT
          'count': _colors.length ~/ 4,
          'type': 'VEC4',
        },
        {
          'bufferView': 3,
          'componentType': 5125, // UNSIGNED_INT
          'count': indexCount,
          'type': 'SCALAR',
        },
      ],
    };

    final rawJsonBytes = utf8.encode(jsonEncode(gltfJson));
    final paddedJsonLen = (rawJsonBytes.length + 3) & ~3;
    final jsonChunk = Uint8List(paddedJsonLen);
    jsonChunk.setRange(0, rawJsonBytes.length, rawJsonBytes);
    // glTF 2.0 spec: pad JSON chunk with ASCII spaces (0x20)
    for (int i = rawJsonBytes.length; i < paddedJsonLen; i++) {
      jsonChunk[i] = 0x20;
    }

    final totalLength = 12 + 8 + paddedJsonLen + 8 + paddedBinLen;
    final out = ByteData(totalLength);
    final bytes = out.buffer.asUint8List();

    // 12-byte GLB header
    out.setUint32(0, 0x46546C67, Endian.little); // "glTF"
    out.setUint32(4, 2, Endian.little); // version 2
    out.setUint32(8, totalLength, Endian.little);

    // JSON chunk header + payload
    out.setUint32(12, paddedJsonLen, Endian.little);
    out.setUint32(16, 0x4E4F534A, Endian.little); // "JSON"
    bytes.setRange(20, 20 + paddedJsonLen, jsonChunk);

    // BIN chunk header + payload
    final binChunkStart = 20 + paddedJsonLen;
    out.setUint32(binChunkStart, paddedBinLen, Endian.little);
    out.setUint32(binChunkStart + 4, 0x004E4942, Endian.little); // "BIN\0"
    bytes.setRange(binChunkStart + 8, binChunkStart + 8 + paddedBinLen, binBuf);

    return bytes;
  }
}
