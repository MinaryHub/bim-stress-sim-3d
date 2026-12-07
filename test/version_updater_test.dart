import 'package:flutter_test/flutter_test.dart';

import 'package:bim_stress_sim/engine/auto_updater_io.dart';
import 'package:bim_stress_sim/engine/fem_solver.dart';
import 'package:bim_stress_sim/engine/version_manager.dart';
import 'package:bim_stress_sim/models/structural_models.dart';

void main() {
  group('Version Management & Auto-Updater Verification', () {
    test('SemVer parses tags and compares versions accurately', () {
      expect(SemVer.parse('v3.1.0') > SemVer.parse('3.0.0'), isTrue);
      expect(SemVer.parse('v3.0.1') > SemVer.parse('v3.0.0'), isTrue);
      expect(SemVer.parse('v4.0.0') > SemVer.parse('v3.9.9'), isTrue);
      expect(SemVer.parse('3.1.0+4'), equals(const SemVer(3, 1, 0)));
      expect(SemVer.parse('v3.0.0') < SemVer.parse('v3.1.0'), isTrue);
    });

    test('AutoUpdaterService detects newer GitHub release and matches OS asset', () {
      expect(AppVersionInfo.githubOwner, equals('MinaryHub'));
      final mockJson = <String, dynamic>{
        'tag_name': 'v3.2.0',
        'name': 'BIM StressSim 3D v3.2.0',
        'body': 'New solver optimization',
        'html_url': 'https://github.com/MinaryHub/bim-stress-sim-3d/releases/tag/v3.2.0',
        'published_at': '2026-12-03T10:00:00Z',
        'assets': [
          {
            'name': 'BIM-StressSim-3D-v3.2.0-windows-x64.zip',
            'browser_download_url': 'https://example.com/win.zip',
            'size': 12500000,
          },
          {
            'name': 'BIM-StressSim-3D-v3.2.0-linux-x64.tar.gz',
            'browser_download_url': 'https://example.com/linux.tar.gz',
            'size': 10200000,
          },
          {
            'name': 'BIM-StressSim-3D-v3.2.0-macos-universal.zip',
            'browser_download_url': 'https://example.com/macos.zip',
            'size': 54000000,
          },
          {
            'name': 'BIM-StressSim-3D-v3.2.0-android.apk',
            'browser_download_url': 'https://example.com/app.apk',
            'size': 51000000,
          },
        ],
      };

      final upd = AutoUpdaterService.parseReleaseJson(
        mockJson,
        overrideCurrentVersion: '3.1.0',
      );
      expect(upd.success, isTrue);
      expect(upd.hasUpdate, isTrue);
      expect(upd.latestVersion, equals('3.2.0'));
      expect(upd.matchedAsset, isNotNull);
      expect(upd.matchedAsset!.name, contains('linux'));

      final upToDate = AutoUpdaterService.parseReleaseJson(
        mockJson,
        overrideCurrentVersion: '3.2.0',
      );
      expect(upToDate.hasUpdate, isFalse);
    });

    test('ISO 19650 ProjectRevisionManager increments P01->P02, promotes C01, and restores config', () {
      final r1 = StructuralFemSolver.solve(BuildingPresets.rcOffice5F);
      final list = <ProjectRevision>[];

      final rev1 = ProjectRevisionManager.createRevision(
        existing: list,
        result: r1,
        note: '초기안',
        status: Iso19650Status.wip,
      );
      list.add(rev1);
      expect(rev1.revisionCode, equals('P01'));
      expect(rev1.isoFileName, contains('-S0-P01.bims'));

      final r2 = StructuralFemSolver.solve(BuildingPresets.steelCommercial4F);
      final rev2 = ProjectRevisionManager.createRevision(
        existing: list,
        result: r2,
        note: '철골 대안 검토',
        status: Iso19650Status.shared,
      );
      list.add(rev2);
      expect(rev2.revisionCode, equals('P02'));
      expect(rev2.isoFileName, contains('-S3-P02.bims'));

      final pubCode = ProjectRevisionManager.nextRevisionCode(
        list,
        Iso19650Status.published,
      );
      expect(pubCode, equals('C01'));

      // Restore rev1 config cleanly
      final decoded = rev1.decodeConfig();
      expect(decoded.name, equals(BuildingPresets.rcOffice5F.name));
      expect(decoded.spansX, equals(BuildingPresets.rcOffice5F.spansX));
    });
  });
}
