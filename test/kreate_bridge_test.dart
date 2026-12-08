import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:bim_stress_sim/engine/app_l10n.dart';
import 'package:bim_stress_sim/engine/fem_solver.dart';
import 'package:bim_stress_sim/engine/glb_stress_exporter.dart';
import 'package:bim_stress_sim/engine/kreate_bridge_service.dart';
import 'package:bim_stress_sim/engine/object_placement_analyzer.dart';
import 'package:bim_stress_sim/main.dart';
import 'package:bim_stress_sim/models/structural_models.dart';

void main() {
  setUp(() => AppL10n.setLang(AppLang.en));
  tearDown(() => AppL10n.setLang(AppLang.en));

  group('Kreate 3D CAD Live Bridge & glTF 2.0 (.glb) Stress Exporter', () {
    test('GlbStressExporter emits valid glTF 2.0 binary (.glb) with POSITION, NORMAL, and COLOR_0', () {
      final cfg = BuildingPresets.rcOffice5F.copyWith(
        placedObjects: [PlacedObjectPresets.catalog.first],
      );
      final res = StructuralFemSolver.solve(cfg);

      final glb = GlbStressExporter.buildGlbBytes(
        result: res,
        deformed: true,
        deformationScale: 60.0,
        includeSlabs: true,
      );

      expect(glb.length, greaterThan(4096));
      final bd = ByteData.sublistView(glb);

      // 12-byte GLB header: magic="glTF", version=2, totalLength=glb.length
      expect(bd.getUint32(0, Endian.little), equals(0x46546C67));
      expect(bd.getUint32(4, Endian.little), equals(2));
      expect(bd.getUint32(8, Endian.little), equals(glb.length));

      // JSON chunk
      final jsonLen = bd.getUint32(12, Endian.little);
      expect(bd.getUint32(16, Endian.little), equals(0x4E4F534A)); // "JSON"
      final jsonStr = utf8.decode(glb.sublist(20, 20 + jsonLen)).trim();
      final gltf = jsonDecode(jsonStr) as Map<String, dynamic>;

      expect(gltf['asset']['version'], equals('2.0'));
      final attrs =
          gltf['meshes'][0]['primitives'][0]['attributes'] as Map<String, dynamic>;
      expect(attrs.containsKey('POSITION'), isTrue);
      expect(attrs.containsKey('NORMAL'), isTrue);
      expect(attrs.containsKey('COLOR_0'), isTrue);

      // BIN chunk follows immediately
      final binHeaderOffset = 20 + jsonLen;
      final binLen = bd.getUint32(binHeaderOffset, Endian.little);
      expect(
        bd.getUint32(binHeaderOffset + 4, Endian.little),
        equals(0x004E4942), // "BIN\0"
      );
      expect(binHeaderOffset + 8 + binLen, equals(glb.length));
    });

    test('Full live Kreate bridge.json discovery & bidirectional co-design roundtrip over TCP', () async {
      const token = 'deadbeef0123456789abcdef01234567';
      final receivedMethods = <String>[];
      String? importedPath;
      String? lastRunScript;

      // Start a real loopback ServerSocket speaking Kreate's exact apps/kreate/src/bridge.rs wire protocol
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);

      server.listen((Socket client) {
        utf8.decoder
            .bind(client)
            .transform(const LineSplitter())
            .listen((line) {
          if (line.trim().isEmpty) return;
          final req = jsonDecode(line) as Map<String, dynamic>;
          if (req['token'] != token) {
            client.write('${jsonEncode({'error': 'unauthorized'})}\n');
            return;
          }
          final method = req['method'] as String;
          final params = (req['params'] as Map<String, dynamic>?) ?? const {};
          receivedMethods.add(method);

          late final Map<String, dynamic> reply;
          switch (method) {
            case 'scene':
              reply = {
                'ok': {
                  'objects': [
                    {
                      'name': 'Kreate_MRI_Unit',
                      'type': 'mesh',
                      'selected': true,
                      'dimensions': [2.4, 1.9, 2.2],
                      'location': [10.0, 6.0, 9.2], // ~3F elevation
                      'vertices': 24,
                      'faces': 12,
                    },
                    {
                      'name': 'BimStressSim_Stress_Overlay',
                      'type': 'mesh',
                      'selected': false,
                      'dimensions': [22.0, 14.0, 19.0],
                      'location': [11.0, 7.0, 9.5],
                      'vertices': 1200,
                      'faces': 600,
                    },
                  ],
                },
              };
            case 'import':
              importedPath = params['path'] as String?;
              reply = {
                'ok': {'imported': importedPath},
              };
            case 'run':
              lastRunScript = params['script'] as String?;
              reply = {
                'ok': {'atomic': params['atomic'] ?? false},
              };
            case 'undo':
              reply = {
                'ok': {'undone': true},
              };
            case 'redo':
              reply = {
                'ok': {'redone': true},
              };
            default:
              reply = {'error': 'unknown method: $method'};
          }
          client.write('${jsonEncode(reply)}\n');
        });
      });

      // Write temporary bridge.json discovery file
      final tmpDir = await Directory.systemTemp.createTemp('kreate_bridge_test_');
      addTearDown(() => tmpDir.delete(recursive: true));
      final bridgeFile = File('${tmpDir.path}${Platform.pathSeparator}bridge.json');
      await bridgeFile.writeAsString(
        jsonEncode({
          'port': server.port,
          'token': token,
          'pid': 4242,
        }),
      );

      // 1. Discover running mock Kreate via KREATE_BRIDGE_FILE
      final ep = await KreateBridgeService.discoverKreate(
        envOverride: {'KREATE_BRIDGE_FILE': bridgeFile.path},
      );
      expect(ep, isNotNull);
      expect(ep!.port, equals(server.port));
      expect(ep.pid, equals(4242));

      // 2. Pull live Kreate scene snapshot & confirm overlay filtering
      final snap = await KreateBridgeService.fetchSceneSnapshot(ep);
      expect(snap.objects.length, equals(2));
      expect(snap.userObjects.length, equals(1));
      expect(snap.userObjects.first.name, equals('Kreate_MRI_Unit'));

      // 3. Map Kreate objects -> PlacedObjectSpec on nearest floor & solve KDS 41
      final baseCfg = BuildingPresets.rcOffice5F;
      final placed = KreateBridgeService.mapKreateObjectsToPlacedObjects(
        kreateObjects: snap.objects,
        config: baseCfg,
        onlySelected: true,
      );
      expect(placed.length, equals(1));
      expect(placed.first.name, equals('Kreate_MRI_Unit'));
      expect(placed.first.floor, equals(2)); // z_bottom = 9.2 - 1.1 = 8.1m -> nearest to 2F (7.8m)

      // Custom weight is preserved across subsequent re-syncs
      final customWeightedCfg = baseCfg.copyWith(
        placedObjects: [placed.first.copyWith(weightKg: 6500)],
      );
      final resynced = KreateBridgeService.mapKreateObjectsToPlacedObjects(
        kreateObjects: snap.objects,
        config: customWeightedCfg,
      );
      expect(resynced.first.weightKg, closeTo(6500, 1e-6));

      final solved = StructuralFemSolver.solve(customWeightedCfg);
      final assessments = ObjectPlacementAnalyzer.evaluateAll(
        config: customWeightedCfg,
        currentResult: solved,
      );

      // 4. Push KDS 41 stress .glb -> Kreate ("import")
      final (glbPath, impReply) = await KreateBridgeService.pushStressGlbToKreate(
        ep: ep,
        result: solved,
        deformed: true,
      );
      expect(glbPath, endsWith('.glb'));
      expect(File(glbPath).existsSync(), isTrue);
      expect(importedPath, equals(glbPath));
      expect((impReply as Map)['imported'], equals(glbPath));

      // 5. Drop glowing critical hotspot pins -> Kreate ("run" atomic)
      await KreateBridgeService.pushCriticalHotspotMarkers(
        ep: ep,
        result: solved,
        objectAssessments: assessments,
      );
      expect(lastRunScript, contains('kreate.ops.object.add_primitive'));
      expect(lastRunScript, contains('BimStressSim_Critical_'));

      // 6. Push editable parametric CAD frame -> Kreate ("run" atomic)
      await KreateBridgeService.pushParametricBuildingFrame(
        ep: ep,
        result: solved,
      );
      expect(lastRunScript, contains('kreate.ops.material.set_properties'));

      // 7. Native Kreate Undo & Redo
      await KreateBridgeService.kreateUndo(ep);
      await KreateBridgeService.kreateRedo(ep);

      expect(
        receivedMethods,
        containsAll(['scene', 'import', 'run', 'undo', 'redo']),
      );
    });

    testWidgets('Desktop AppBar opens Kreate 3D CAD Live Link dialog cleanly', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(const BimStressSimApp(enableAutoUpdateCheck: false));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('kreateLinkButton')));
      await tester.pumpAndSettle();

      expect(find.text('Kreate 3D CAD Live Link'), findsOneWidget);
      expect(find.text('Push Stress .glb'), findsOneWidget);
      await tester.dragUntilVisible(
        find.text('Import as Floor Objects'),
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(ListView),
        ),
        const Offset(0, -180),
      );
      expect(find.text('Import as Floor Objects'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close).first);
      await tester.pumpAndSettle();
    });
  });
}
