import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../models/structural_models.dart';
import 'app_l10n.dart';
import 'glb_stress_exporter.dart';
import 'stress_colormap.dart';

/// Discovered live Kreate local TCP bridge endpoint (`bridge.json` / `bridges/<pid>.json`).
class KreateEndpoint {
  final String host;
  final int port;
  final String token;
  final int? pid;
  final String sourceFile;

  const KreateEndpoint({
    this.host = '127.0.0.1',
    required this.port,
    required this.token,
    this.pid,
    required this.sourceFile,
  });

  String get displayLabel =>
      pid != null ? '$host:$port (PID $pid)' : '$host:$port';
}

/// Summary of one 3D mesh object open inside a live Kreate document.
class KreateObjectSummary {
  final String name;
  final String kind;
  final bool selected;
  final List<double> dimensionsM; // [dx, dy, dz] in meters
  final List<double> locationM; // [x, y, z] center in meters (Z-up)
  final int vertexCount;
  final int faceCount;

  const KreateObjectSummary({
    required this.name,
    required this.kind,
    required this.selected,
    required this.dimensionsM,
    required this.locationM,
    required this.vertexCount,
    required this.faceCount,
  });

  double get widthM => dimensionsM.isNotEmpty ? dimensionsM[0].abs() : 1.0;
  double get depthM => dimensionsM.length > 1 ? dimensionsM[1].abs() : 1.0;
  double get heightM => dimensionsM.length > 2 ? dimensionsM[2].abs() : 1.0;

  double get xM => locationM.isNotEmpty ? locationM[0] : 0.0;
  double get yM => locationM.length > 1 ? locationM[1] : 0.0;
  double get zM => locationM.length > 2 ? locationM[2] : 0.0;

  bool get isBimStressSimOverlay =>
      name.startsWith('BimStressSim_') || name.startsWith('BIM_Stress_');
}

/// Live Kreate scene snapshot with deterministic geometry fingerprint for Live Watch sync.
class KreateSceneSnapshot {
  final List<KreateObjectSummary> objects;
  final int fingerprint;

  const KreateSceneSnapshot({
    required this.objects,
    required this.fingerprint,
  });

  List<KreateObjectSummary> get userObjects =>
      objects.where((o) => !o.isBimStressSimOverlay).toList();
}

/// Bidirectional client for MinaryHub's `Kreate` 3D CAD application (`apps/kreate/src/bridge.rs`).
///
/// Wire protocol (line-delimited JSON over loopback TCP):
/// ```text
/// → {"token": "<hex>", "method": "scene"|"mesh"|"import"|"run"|"undo"|"redo"|"capture", "params": {...}}
/// ← {"ok": {...}}   or   {"error": "..."}
/// ```
class KreateBridgeService {
  KreateBridgeService._();

  /// Returns Kreate's default `bridge.json` discovery path on Windows, macOS, and Linux.
  static String? defaultBridgeInfoPath({Map<String, String>? envOverride}) {
    final env = envOverride ?? Platform.environment;
    final explicit = env['KREATE_BRIDGE_FILE']?.trim();
    if (explicit != null && explicit.isNotEmpty) {
      return explicit;
    }

    if (Platform.isWindows) {
      final appData = env['APPDATA'];
      if (appData != null && appData.isNotEmpty) {
        return '$appData${Platform.pathSeparator}Kreate${Platform.pathSeparator}bridge.json';
      }
      return null;
    }

    final xdg = env['XDG_CONFIG_HOME'];
    if (xdg != null && xdg.isNotEmpty) {
      return '$xdg/kreate/bridge.json';
    }
    final home = env['HOME'];
    if (home != null && home.isNotEmpty) {
      return '$home/.config/kreate/bridge.json';
    }
    return null;
  }

  /// Parses a single `bridge.json` file and probes live TCP reachability.
  static Future<KreateEndpoint?> parseAndProbeEndpointFile(
    String path, {
    Duration probeTimeout = const Duration(milliseconds: 300),
  }) async {
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      final text = await file.readAsString();
      final raw = jsonDecode(text);
      if (raw is! Map<String, dynamic>) return null;
      final port = (raw['port'] as num?)?.toInt();
      final token = raw['token'] as String?;
      final pid = (raw['pid'] as num?)?.toInt();
      final host = (raw['host'] as String?)?.trim();
      if (port == null || port <= 0 || token == null || token.isEmpty) {
        return null;
      }

      final targetHost = (host != null && host.isNotEmpty) ? host : '127.0.0.1';
      final reachable = await probeTcp(targetHost, port, timeout: probeTimeout);
      if (!reachable) return null;

      return KreateEndpoint(
        host: targetHost,
        port: port,
        token: token,
        pid: pid,
        sourceFile: file.absolute.path,
      );
    } catch (_) {
      return null;
    }
  }

  /// Probes whether a TCP server responds on `[host]:[port]`.
  static Future<bool> probeTcp(
    String host,
    int port, {
    Duration timeout = const Duration(milliseconds: 300),
  }) async {
    try {
      final sock = await Socket.connect(host, port, timeout: timeout);
      sock.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Auto-discovers a live running `Kreate` instance on the current machine.
  /// Checks `KREATE_BRIDGE_PID`, `bridge.json`, and `bridges/<pid>.json` (newest first).
  static Future<KreateEndpoint?> discoverKreate({
    String? explicitBridgeFile,
    Map<String, String>? envOverride,
  }) async {
    final env = envOverride ?? Platform.environment;
    final infoPath =
        explicitBridgeFile ?? defaultBridgeInfoPath(envOverride: env);
    if (infoPath == null) return null;

    final infoFile = File(infoPath);
    final dir = infoFile.parent;
    final bridgesDir = Directory('${dir.path}${Platform.pathSeparator}bridges');

    final explicitPid = env['KREATE_BRIDGE_PID']?.trim();
    if (explicitPid != null && explicitPid.isNotEmpty) {
      final pidFile =
          '${bridgesDir.path}${Platform.pathSeparator}$explicitPid.json';
      final ep = await parseAndProbeEndpointFile(pidFile);
      if (ep != null) return ep;
    }

    final primary = await parseAndProbeEndpointFile(infoPath);
    if (primary != null) return primary;

    if (await bridgesDir.exists()) {
      final candidates = <MapEntry<DateTime, String>>[];
      await for (final entity in bridgesDir.list()) {
        if (entity is File && entity.path.endsWith('.json')) {
          try {
            final stat = await entity.stat();
            candidates.add(MapEntry(stat.modified, entity.path));
          } catch (_) {}
        }
      }
      candidates.sort((a, b) => b.key.compareTo(a.key));
      for (final c in candidates) {
        final ep = await parseAndProbeEndpointFile(c.value);
        if (ep != null) return ep;
      }
    }

    return null;
  }

  /// Executes a single line-delimited JSON-RPC call against a live `KreateEndpoint`.
  static Future<dynamic> callKreate(
    KreateEndpoint ep,
    String method, [
    Map<String, dynamic> params = const {},
    Duration timeout = const Duration(seconds: 25),
  ]) async {
    Socket? socket;
    try {
      socket = await Socket.connect(
        ep.host,
        ep.port,
        timeout: const Duration(seconds: 3),
      );
      final req = jsonEncode({
        'token': ep.token,
        'method': method,
        'params': params,
      });
      socket.write('$req\n');
      await socket.flush();

      final line = await utf8.decoder
          .bind(socket)
          .transform(const LineSplitter())
          .first
          .timeout(timeout);

      final decoded = jsonDecode(line);
      if (decoded is! Map<String, dynamic>) {
        throw Exception(
          tr('Invalid JSON response from Kreate.', 'Kreate 응답 JSON 형식이 올바르지 않습니다.'),
        );
      }
      if (decoded.containsKey('ok')) {
        return decoded['ok'];
      }
      if (decoded.containsKey('error')) {
        throw Exception(decoded['error'].toString());
      }
      throw Exception(
        tr('Kreate response missing ok/error field.', 'Kreate 응답에 ok/error 필드가 없습니다.'),
      );
    } on TimeoutException {
      throw Exception(
        tr(
          'Kreate bridge request timed out ($method).',
          'Kreate 브리지 응답 시간이 초과되었습니다 ($method).',
        ),
      );
    } on SocketException catch (e) {
      throw Exception(
        tr(
          'Failed to connect to Kreate (${ep.host}:${ep.port}): ${e.message}',
          'Kreate 소켓 연결 실패 (${ep.host}:${ep.port}): ${e.message}',
        ),
      );
    } finally {
      socket?.destroy();
    }
  }

  /// Queries open mesh objects in Kreate and computes a deterministic geometry fingerprint.
  static Future<KreateSceneSnapshot> fetchSceneSnapshot(
    KreateEndpoint ep,
  ) async {
    final res = await callKreate(ep, 'scene', const {'compact': false});
    final objects = <KreateObjectSummary>[];
    int fp = 0x811C9DC5; // FNV-1a 32-bit seed

    void mix(int v) {
      fp ^= (v & 0xFFFFFFFF);
      fp = (fp * 0x01000193) & 0xFFFFFFFF;
    }

    if (res is Map<String, dynamic> && res['objects'] is List) {
      for (final item in (res['objects'] as List)) {
        if (item is! Map<String, dynamic>) continue;
        final kind = (item['type'] as String?) ?? 'mesh';
        if (kind != 'mesh') continue;

        final name = (item['name'] as String?) ?? 'Object';
        final selected = (item['selected'] as bool?) ?? false;
        final dims = _readVec3(item['dimensions']);
        final loc = _readVec3(item['location']);
        final verts = (item['vertices'] as num?)?.toInt() ?? 0;
        final faces = (item['faces'] as num?)?.toInt() ?? 0;

        final summary = KreateObjectSummary(
          name: name,
          kind: kind,
          selected: selected,
          dimensionsM: dims,
          locationM: loc,
          vertexCount: verts,
          faceCount: faces,
        );
        objects.add(summary);

        // Ignore our own overlay/marker helpers when computing CAD change fingerprint
        if (!summary.isBimStressSimOverlay) {
          for (final cu in name.codeUnits) {
            mix(cu);
          }
          mix(verts);
          mix(faces);
          for (final v in [...dims, ...loc]) {
            mix((v * 10000).round());
          }
        }
      }
    }

    return KreateSceneSnapshot(objects: objects, fingerprint: fp);
  }

  /// Converts Kreate 3D mesh objects into [PlacedObjectSpec] equipment loads on matching building floors.
  ///
  /// Preserves user-edited weights (`weightKg`) if an object with the same Kreate name was already placed.
  static List<PlacedObjectSpec> mapKreateObjectsToPlacedObjects({
    required List<KreateObjectSummary> kreateObjects,
    required BuildingConfig config,
    bool onlySelected = false,
  }) {
    final candidates = kreateObjects
        .where((o) => !o.isBimStressSimOverlay)
        .where((o) => !onlySelected || o.selected)
        .toList();
    if (candidates.isEmpty) return config.placedObjects;

    final zLevels = config.gridZ;
    final totalW = config.totalWidthX;
    final totalD = config.totalDepthY;

    // Preserve previous custom weights by object name when re-syncing
    final prevByName = <String, PlacedObjectSpec>{
      for (final existing in config.placedObjects) existing.name: existing,
    };

    // Determine coordinate shift: if Kreate scene is centered around origin (negative coords),
    // shift smoothly into [0..totalW, 0..totalD] building coordinates.
    final hasNegativeXy = candidates.any((o) => o.xM < -0.05 || o.yM < -0.05);
    final shiftX = hasNegativeXy ? totalW * 0.5 : 0.0;
    final shiftY = hasNegativeXy ? totalD * 0.5 : 0.0;

    final out = <PlacedObjectSpec>[];
    for (int i = 0; i < candidates.length; i++) {
      final obj = candidates[i];
      final w = obj.widthM.clamp(0.4, math.min(totalW * 0.8, 12.0));
      final d = obj.depthM.clamp(0.4, math.min(totalD * 0.8, 12.0));
      final h = obj.heightM.clamp(0.3, 6.0);

      final xClamped =
          (obj.xM + shiftX).clamp(w * 0.5, math.max(w * 0.5, totalW - w * 0.5));
      final yClamped =
          (obj.yM + shiftY).clamp(d * 0.5, math.max(d * 0.5, totalD - d * 0.5));

      // Map bottom Z coordinate to the nearest structural floor (1..stories)
      final bottomZ = obj.zM - h * 0.5;
      int bestFloor = 1;
      double bestDist = double.infinity;
      for (int f = 1; f <= config.stories; f++) {
        final dist = (bottomZ - zLevels[f]).abs();
        if (dist < bestDist) {
          bestDist = dist;
          bestFloor = f;
        }
      }

      final prev = prevByName[obj.name];
      // Default density ~450 kg/m³ for industrial equipment when newly imported
      final estWeightKg = prev?.weightKg ?? (w * d * h * 450.0).clamp(250.0, 25000.0);

      out.add(
        PlacedObjectSpec(
          id: prev?.id ?? 'KR-${(i + 1).toString().padLeft(2, '0')}',
          name: obj.name,
          category: prev?.category ?? 'Kreate CAD',
          floor: bestFloor,
          xM: double.parse(xClamped.toStringAsFixed(2)),
          yM: double.parse(yClamped.toStringAsFixed(2)),
          widthM: double.parse(w.toStringAsFixed(2)),
          depthM: double.parse(d.toStringAsFixed(2)),
          heightM: double.parse(h.toStringAsFixed(2)),
          weightKg: double.parse(estWeightKg.toStringAsFixed(0)),
          isLiveLoad: prev?.isLiveLoad ?? true,
        ),
      );
    }

    return out;
  }

  /// Fits building envelope (stories, X/Y bay spans) from Kreate scene overall bounding box.
  static BuildingConfig fitBuildingEnvelopeFromKreate({
    required List<KreateObjectSummary> kreateObjects,
    required BuildingConfig fallback,
  }) {
    final userObjs = kreateObjects.where((o) => !o.isBimStressSimOverlay).toList();
    if (userObjs.isEmpty) return fallback;

    double minX = double.infinity;
    double maxX = double.negativeInfinity;
    double minY = double.infinity;
    double maxY = double.negativeInfinity;
    double minZ = double.infinity;
    double maxZ = double.negativeInfinity;

    for (final o in userObjs) {
      minX = math.min(minX, o.xM - o.widthM * 0.5);
      maxX = math.max(maxX, o.xM + o.widthM * 0.5);
      minY = math.min(minY, o.yM - o.depthM * 0.5);
      maxY = math.max(maxY, o.yM + o.depthM * 0.5);
      minZ = math.min(minZ, o.zM - o.heightM * 0.5);
      maxZ = math.max(maxZ, o.zM + o.heightM * 0.5);
    }

    final totalW = (maxX - minX).clamp(6.0, 48.0);
    final totalD = (maxY - minY).clamp(6.0, 36.0);
    final totalH = (maxZ - minZ).clamp(3.2, 36.0);

    final baysX = (totalW / 7.5).round().clamp(1, 5);
    final baysY = (totalD / 7.0).round().clamp(1, 4);
    final stories = (totalH / 3.8).round().clamp(1, 8);

    final spanX = double.parse((totalW / baysX).clamp(4.0, 12.0).toStringAsFixed(1));
    final spanY = double.parse((totalD / baysY).clamp(4.0, 12.0).toStringAsFixed(1));
    final storyH = double.parse((totalH / stories).clamp(3.0, 6.0).toStringAsFixed(1));

    return fallback.copyWith(
      name: tr('Kreate Live Sync (${stories}F)', 'Kreate 실시간 연동 (${stories}F)'),
      spansX: List.filled(baysX, spanX),
      spansY: List.filled(baysY, spanY),
      storyHeights: List.filled(stories, storyH),
      memberOverrides: const {},
    );
  }

  /// Exports a KDS 41 vertex-colored 3D stress `.glb` and imports it straight into live Kreate.
  static Future<(String glbPath, dynamic reply)> pushStressGlbToKreate({
    required KreateEndpoint ep,
    required SimulationResult result,
    bool deformed = false,
    double deformationScale = 60.0,
    bool includeSlabs = true,
  }) async {
    final fileName = deformed
        ? 'bim_stress_sim_deformed_overlay.glb'
        : 'bim_stress_sim_stress_overlay.glb';
    final path =
        '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName';
    final absPath = await GlbStressExporter.writeGlbFile(
      outputPath: path,
      result: result,
      deformed: deformed,
      deformationScale: deformationScale,
      includeSlabs: includeSlabs,
      meshName: deformed
          ? 'BimStressSim_Deformed_Overlay'
          : 'BimStressSim_Stress_Overlay',
    );
    final reply = await callKreate(ep, 'import', {'path': absPath});
    return (absPath, reply);
  }

  /// Generates a Kreate operator script (`kreate.ops.*`) placing glowing 3D critical-stress
  /// hotspot spheres & inverted pointer cones at the governing member and over-limit objects.
  static String buildCriticalHotspotScript({
    required SimulationResult result,
    List<ObjectThresholdAssessment> objectAssessments = const [],
  }) {
    final buf = StringBuffer();
    final crit = result.criticalMember;
    if (crit != null) {
      final n1 = result.nodes[crit.startNodeId];
      final n2 = result.nodes[crit.endNodeId];
      final hx = 0.5 * (n1.x + n2.x);
      final hy = 0.5 * (n1.y + n2.y);
      final hz = 0.5 * (n1.z + n2.z);
      final pct = (crit.codeRatio * 100).toStringAsFixed(0);
      final isOver = crit.codeRatio > 1.0;
      final col = isOver ? '(1.0, 0.14, 0.10)' : '(0.98, 0.68, 0.10)';

      buf.writeln(
        'kreate.ops.object.add_primitive(shape="uv_sphere", size=0.70, segments=20, rings=12, location=(${hx.toStringAsFixed(4)}, ${hy.toStringAsFixed(4)}, ${hz.toStringAsFixed(4)}))',
      );
      buf.writeln(
        'kreate.ops.object.rename(name="BimStressSim_Critical_${crit.tag}_${pct}pct")',
      );
      buf.writeln(
        'kreate.ops.material.set_properties(color=$col, metallic=0.15, roughness=0.22)',
      );

      // Inverted pointer cone hovering above the critical member midpoint
      buf.writeln(
        'kreate.ops.object.add_primitive(shape="cone", size=1.10, segments=18, location=(${hx.toStringAsFixed(4)}, ${hy.toStringAsFixed(4)}, ${(hz + 1.15).toStringAsFixed(4)}), rotation=(3.141593, 0.0, 0.0))',
      );
      buf.writeln(
        'kreate.ops.object.rename(name="BimStressSim_CriticalPin_${crit.tag}")',
      );
      buf.writeln(
        'kreate.ops.object.set_dimensions(dimensions=(0.65, 0.65, 1.10))',
      );
      buf.writeln(
        'kreate.ops.material.set_properties(color=(1.0, 0.78, 0.12), metallic=0.18, roughness=0.24)',
      );
    }

    // Add pins for placed objects exceeding 85% threshold proximity
    final zLevels = result.config.gridZ;
    for (final a in objectAssessments.where((e) => e.proximityPercent >= 85)) {
      final fIdx = a.object.floor.clamp(1, zLevels.length - 1);
      final zTop = zLevels[fIdx] + a.object.heightM + 0.55;
      final safeId = a.object.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final pct = a.proximityPercent.toStringAsFixed(0);
      final col = a.isOverThreshold ? '(1.0, 0.12, 0.16)' : '(0.98, 0.55, 0.12)';
      buf.writeln(
        'kreate.ops.object.add_primitive(shape="uv_sphere", size=0.55, segments=16, rings=10, location=(${a.object.xM.toStringAsFixed(4)}, ${a.object.yM.toStringAsFixed(4)}, ${zTop.toStringAsFixed(4)}))',
      );
      buf.writeln(
        'kreate.ops.object.rename(name="BimStressSim_ObjAlert_${safeId}_${pct}pct")',
      );
      buf.writeln(
        'kreate.ops.material.set_properties(color=$col, metallic=0.12, roughness=0.25)',
      );
    }

    return buf.toString();
  }

  /// Drops critical KDS 41 stress hotspot pins inside a live Kreate viewport (`atomic: true`).
  static Future<dynamic> pushCriticalHotspotMarkers({
    required KreateEndpoint ep,
    required SimulationResult result,
    List<ObjectThresholdAssessment> objectAssessments = const [],
  }) async {
    final script = buildCriticalHotspotScript(
      result: result,
      objectAssessments: objectAssessments,
    );
    if (script.trim().isEmpty) {
      throw Exception(
        tr('No critical markers to send.', '전송할 위험 지점 마커가 없습니다.'),
      );
    }
    return callKreate(ep, 'run', {'script': script, 'atomic': true});
  }

  /// Generates a Kreate native editable CAD operator script (`kreate.ops.*`) creating
  /// individual named columns, beams, shear walls, and placed objects colored by KDS 41 ratio.
  static String buildParametricBuildingFrameScript(SimulationResult result) {
    final buf = StringBuffer();
    final cfg = result.config;

    // Limit native editable primitives to keep atomic undo smooth on large models
    for (final m in result.members) {
      final n1 = result.nodes[m.startNodeId];
      final n2 = result.nodes[m.endNodeId];
      final cx = 0.5 * (n1.x + n2.x);
      final cy = 0.5 * (n1.y + n2.y);
      final cz = 0.5 * (n1.z + n2.z);
      final dx = (n2.x - n1.x).abs();
      final dy = (n2.y - n1.y).abs();
      final dz = (n2.z - n1.z).abs();

      final double sx;
      final double sy;
      final double sz;
      if (m.role == MemberRole.column) {
        sx = m.section.widthM.clamp(0.25, 1.2);
        sy = m.section.heightM.clamp(0.25, 1.2);
        sz = dz.clamp(1.0, 12.0);
      } else if (dx >= dy) {
        sx = dx.clamp(1.0, 20.0);
        sy = m.section.widthM.clamp(0.20, 1.0);
        sz = m.section.heightM.clamp(0.25, 1.4);
      } else {
        sx = m.section.widthM.clamp(0.20, 1.0);
        sy = dy.clamp(1.0, 20.0);
        sz = m.section.heightM.clamp(0.25, 1.4);
      }

      final c = StressColormap.sample(m.codeRatio);
      final safeTag = m.tag.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      buf.writeln(
        'kreate.ops.object.add_primitive(shape="cube", size=1.0, location=(${cx.toStringAsFixed(4)}, ${cy.toStringAsFixed(4)}, ${cz.toStringAsFixed(4)}))',
      );
      buf.writeln('kreate.ops.object.rename(name="BimStressSim_$safeTag")');
      buf.writeln(
        'kreate.ops.object.set_dimensions(dimensions=(${sx.toStringAsFixed(4)}, ${sy.toStringAsFixed(4)}, ${sz.toStringAsFixed(4)}))',
      );
      buf.writeln(
        'kreate.ops.material.set_properties(color=(${c.r.toStringAsFixed(3)}, ${c.g.toStringAsFixed(3)}, ${c.b.toStringAsFixed(3)}), metallic=${cfg.material.isSteel ? '0.78' : '0.08'}, roughness=${cfg.material.isSteel ? '0.32' : '0.68'})',
      );
    }

    // Core shear walls
    for (final w in result.shearWalls) {
      final cx = 0.5 * (w.x0 + w.x1);
      final cy = 0.5 * (w.y0 + w.y1);
      final cz = 0.5 * (w.z0 + w.z1);
      final thk = (w.thicknessMm / 1000.0).clamp(0.18, 0.60);
      final sx = w.axis == WallAxis.alongX ? (w.x1 - w.x0).abs() : thk;
      final sy = w.axis == WallAxis.alongY ? (w.y1 - w.y0).abs() : thk;
      final sz = (w.z1 - w.z0).abs();
      final c = StressColormap.sample(w.utilizationRatio);
      final safeId = '${w.wallId}_${w.floor}F'.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

      buf.writeln(
        'kreate.ops.object.add_primitive(shape="cube", size=1.0, location=(${cx.toStringAsFixed(4)}, ${cy.toStringAsFixed(4)}, ${cz.toStringAsFixed(4)}))',
      );
      buf.writeln('kreate.ops.object.rename(name="BimStressSim_Wall_$safeId")');
      buf.writeln(
        'kreate.ops.object.set_dimensions(dimensions=(${sx.toStringAsFixed(4)}, ${sy.toStringAsFixed(4)}, ${sz.toStringAsFixed(4)}))',
      );
      buf.writeln(
        'kreate.ops.material.set_properties(color=(${c.r.toStringAsFixed(3)}, ${c.g.toStringAsFixed(3)}, ${c.b.toStringAsFixed(3)}), metallic=0.10, roughness=0.62)',
      );
    }

    return buf.toString();
  }

  /// Pushes native editable CAD columns, beams, and shear walls directly into Kreate (`atomic: true`).
  static Future<dynamic> pushParametricBuildingFrame({
    required KreateEndpoint ep,
    required SimulationResult result,
  }) async {
    final script = buildParametricBuildingFrameScript(result);
    return callKreate(ep, 'run', {'script': script, 'atomic': true});
  }

  /// Triggers Kreate's native Undo step via bridge.
  static Future<dynamic> kreateUndo(KreateEndpoint ep) =>
      callKreate(ep, 'undo', const {});

  /// Triggers Kreate's native Redo step via bridge.
  static Future<dynamic> kreateRedo(KreateEndpoint ep) =>
      callKreate(ep, 'redo', const {});

  /// Captures a PNG screenshot of Kreate's live 3D CAD viewport.
  static Future<dynamic> captureKreateViewport(
    KreateEndpoint ep, {
    String? savePath,
  }) =>
      callKreate(
        ep,
        'capture',
        savePath != null ? {'path': savePath} : const {},
      );

  static List<double> _readVec3(dynamic val) {
    if (val is List && val.length >= 3) {
      return [
        (val[0] as num?)?.toDouble() ?? 0.0,
        (val[1] as num?)?.toDouble() ?? 0.0,
        (val[2] as num?)?.toDouble() ?? 0.0,
      ];
    }
    return const [0.0, 0.0, 0.0];
  }
}
