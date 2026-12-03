import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';

import 'package:bim_stress_sim/engine/dxf_importer.dart';
import 'package:bim_stress_sim/engine/fem_solver.dart';
import 'package:bim_stress_sim/engine/mgt_exporter.dart';
import 'package:bim_stress_sim/engine/mgt_importer.dart';
import 'package:bim_stress_sim/models/structural_models.dart';

void main() {
  group('v2.0 Production Benchmarks & KDS 41 Code Verification', () {
    test('Closed-form simply-supported (pinned-ends) beam matches wL^2/8 and 5wL^4/(384EI)', () {
      final cfg = BuildingConfig(
        name: 'Closed-form Pin-Pin Benchmark',
        system: StructuralSystem.steel,
        spansX: const [8.0],
        spansY: const [6.0],
        storyHeights: const [4.0],
        slabThicknessMm: 150,
        material: MaterialSpec.byCode('SM355'),
        columnSection: SectionSpec.columnByCode('H-400x400x13x21'),
        beamXSection: SectionSpec.beamByCode('H-500x200x10x16'),
        beamYSection: SectionSpec.beamByCode('H-400x200x8x13'),
        supportType: SupportType.fixed,
        occupancy: OccupancyType.office,
        sdlKNm2: 2.0,
        liveLoadKNm2: 3.0,
        includeSelfWeight: true,
        loadCombination: LoadCombinationType.service,
        pointLoads: const [],
        memberOverrides: const {
          'GX1-1F': MemberOverride(memberTag: 'GX1-1F', pinnedEnds: true),
        },
      );

      final res = StructuralFemSolver.solve(cfg);
      expect(res.qaQc.equilibriumErrorPercent, lessThan(0.01));

      final gx1 = res.members.firstWhere((m) => m.tag == 'GX1-1F');
      final w = gx1.distributedLoadKNm;
      final L = gx1.lengthM;
      final expectedMoment = w * L * L / 8.0;
      final ei = cfg.material.eKNm2 * gx1.section.iyM4;
      final expectedDeflMm = (5.0 * w * math.pow(L, 4) / (384.0 * ei)) * 1000.0;

      // Exact zero end moments on pinned-ends beam
      expect(gx1.momentDiagramKNm.first.abs(), lessThan(1e-6));
      expect(gx1.momentDiagramKNm.last.abs(), lessThan(1e-6));
      expect(gx1.maxMomentKNm, closeTo(expectedMoment, expectedMoment * 0.002));
      expect(gx1.maxDeflectionMm, closeTo(expectedDeflMm, expectedDeflMm * 0.005));
    });

    test('Variable spans, story heights, line/patch/point loads preserve 0.01% equilibrium', () {
      final cfg = BuildingPresets.rcOffice5F.copyWith(
        spansX: const [5.5, 9.2, 6.4],
        spansY: const [6.2, 8.0],
        storyHeights: const [5.4, 4.0, 3.6, 3.6],
        lineLoads: const [
          LineLoadSpec(
            id: 'L1',
            label: 'Masonry Wall',
            floor: 2,
            x1M: 2.0,
            y1M: 1.0,
            x2M: 18.0,
            y2M: 12.0,
            loadKNm: 18.0,
            isLiveLoad: false,
          ),
        ],
        patchLoads: const [
          PatchLoadSpec(
            id: 'P1',
            label: 'Archive Zone',
            floor: 3,
            bayX: 1,
            bayY: 1,
            extraLoadKNm2: 6.0,
            isLiveLoad: true,
          ),
        ],
      );

      final res = StructuralFemSolver.solve(cfg);
      expect(res.qaQc.equilibriumErrorPercent, lessThan(0.01));
      expect(res.qaQc.totalLineLoadKN, greaterThan(200.0));
      expect(res.qaQc.totalPatchLoadKN, closeTo(6.0 * 9.2 * 8.0, 0.1));
      expect(res.qaQc.maxPunchingShearRatio, greaterThan(0.05));
    });

    test('KDS 41 RC long-term deflection exceeds elastic deflection and Steel LTB/PMM evaluates', () {
      final rcRes = StructuralFemSolver.solve(BuildingPresets.rcOffice5F);
      final rcBeam = rcRes.members.firstWhere((m) => m.role == MemberRole.beamX);
      expect(rcBeam.codeCheck.codeStandard, contains('KDS 41 20 00'));
      expect(rcBeam.codeCheck.longTermDeflectionMm, greaterThan(rcBeam.maxDeflectionMm));

      final steelRes = StructuralFemSolver.solve(BuildingPresets.steelCommercial4F);
      final steelCol = steelRes.members.firstWhere((m) => m.role == MemberRole.column);
      expect(steelCol.codeCheck.codeStandard, contains('KDS 41 30 00'));
      expect(steelCol.codeCheck.axialCapacityKN, greaterThan(1000.0));
      expect(steelCol.codeRatio, greaterThan(0.05));
    });

    test('Project .bims JSON, midas .mgt round-trip, DXF parser, CSV & HTML report work', () {
      final orig = BuildingPresets.rcOffice5F;
      final res = StructuralFemSolver.solve(orig);

      // 1. .bims JSON round-trip
      final jsonStr = MidasMgtExporter.generateProjectJson(orig);
      final restored = BuildingConfig.fromJson(
        jsonDecode(jsonStr) as Map<String, dynamic>,
      );
      expect(restored.spansX, equals(orig.spansX));
      expect(restored.storyHeights, equals(orig.storyHeights));
      expect(restored.lineLoads.length, equals(orig.lineLoads.length));
      expect(restored.patchLoads.length, equals(orig.patchLoads.length));

      // 2. .mgt Export -> Import round-trip
      final mgt = MidasMgtExporter.generateMgt(res);
      final mgtIn = MidasMgtImporter.parse(mgt);
      expect(mgtIn.config.spansX, equals(orig.spansX));
      expect(mgtIn.config.spansY, equals(orig.spansY));
      expect(mgtIn.config.storyHeights, equals(orig.storyHeights));
      expect(mgtIn.config.material.code, equals(orig.material.code));

      // 3. 2D CAD DXF plan import
      final dxf = DxfPlanImporter.parseAsciiDxf(
        DxfPlanImporter.sampleKoreanBlueprintDxf,
      );
      expect(dxf.spansX, equals([7.2, 9.0, 7.2]));
      expect(dxf.spansY, equals([7.8, 7.8]));

      // 4. CSV & Printable HTML Report
      final csv = MidasMgtExporter.generateMemberCsv(res);
      expect(csv, contains('KDS41_Ratio'));
      expect(csv, contains('GX1-1F'));

      final html = MidasMgtExporter.generatePrintableHtmlReport(
        res,
        baseline: BaselineSnapshot.fromResult('Before', res),
      );
      expect(html, contains('<!DOCTYPE html>'));
      expect(html, contains('보강 전/후 대안 비교'));
    });
  });
}
