import '../models/structural_models.dart';

class IfcImportResult {
  final BuildingConfig config;
  final String schemaVersion;
  final int parsedStoreys;
  final int parsedColumns;
  final int parsedBeams;
  final int parsedWalls;
  final String summary;

  const IfcImportResult({
    required this.config,
    required this.schemaVersion,
    required this.parsedStoreys,
    required this.parsedColumns,
    required this.parsedBeams,
    required this.parsedWalls,
    required this.summary,
  });
}

/// openBIM IFC 4 / IFC 4.3 STEP Part 21 structural model parser.
/// Extracts IFCPROJECT, IFCBUILDINGSTOREY elevations, IFCCARTESIANPOINT structural grid,
/// IFCCOLUMN, IFCBEAM, and IFCWALL core shear walls into a live BuildingConfig.
class Ifc43Importer {
  static IfcImportResult parseStep(String ifcText, {BuildingConfig? fallback}) {
    final base = fallback ?? BuildingPresets.rcOffice5F;
    final lines = ifcText.split(RegExp(r'\r?\n'));

    String schema = 'IFC4X3';
    String? projectName;
    double unitScale = 1.0; // auto-adjust if MILLI metre

    final storeyElevations = <double>[];
    final xCoords = <double>[];
    final yCoords = <double>[];
    int colCount = 0;
    int beamCount = 0;
    int wallCount = 0;
    bool isSteelHint = false;

    final schemaRe = RegExp(r"FILE_SCHEMA\s*\(\s*\(\s*'([^']+)'", caseSensitive: false);
    final projRe = RegExp(r"IFCPROJECT\s*\([^,]*,[^,]*,\s*'([^']*)'", caseSensitive: false);
    final storeyRe = RegExp(
      r'IFCBUILDINGSTOREY\s*\(([^;]+)\)',
      caseSensitive: false,
    );
    final pointRe = RegExp(
      r'IFCCARTESIANPOINT\s*\(\s*\(\s*([-\d.eE+]+)\s*,\s*([-\d.eE+]+)(?:\s*,\s*([-\d.eE+]+))?\s*\)\s*\)',
      caseSensitive: false,
    );

    for (final raw in lines) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      final upper = line.toUpperCase();

      final sm = schemaRe.firstMatch(line);
      if (sm != null) schema = sm.group(1) ?? schema;

      if (upper.contains('IFCSIUNIT') &&
          upper.contains('.LENGTHUNIT.') &&
          upper.contains('.MILLI.')) {
        unitScale = 0.001;
      }

      final pm = projRe.firstMatch(line);
      if (pm != null && (pm.group(1)?.isNotEmpty ?? false)) {
        projectName = pm.group(1);
      }

      if (upper.contains('IFCMATERIAL') &&
          (upper.contains('STEEL') || upper.contains('SM355') || upper.contains('SS275'))) {
        isSteelHint = true;
      }

      if (upper.contains('IFCCOLUMN(')) colCount++;
      if (upper.contains('IFCBEAM(')) beamCount++;
      if (upper.contains('IFCWALL(') || upper.contains('IFCWALLSTANDARDCASE(')) {
        wallCount++;
      }

      final stMatch = storeyRe.firstMatch(line);
      if (stMatch != null) {
        // Elevation is the last numeric argument in IFCBUILDINGSTOREY
        final args = stMatch.group(1)!.split(',');
        final elev = double.tryParse(args.last.trim());
        if (elev != null) storeyElevations.add(elev);
      }

      final ptMatch = pointRe.firstMatch(line);
      if (ptMatch != null) {
        final x = double.tryParse(ptMatch.group(1)!);
        final y = double.tryParse(ptMatch.group(2)!);
        if (x != null && y != null) {
          xCoords.add(x);
          yCoords.add(y);
        }
      }
    }

    if (xCoords.length < 2 || yCoords.length < 2) {
      throw const FormatException(
        'IFC 파일에서 유효한 IFCCARTESIANPOINT 구조 그리드 좌표를 찾지 못했습니다.',
      );
    }

    // Auto-detect mm if unit wasn't explicitly marked but coords > 500
    final maxRaw = [
      ...xCoords.map((e) => e.abs()),
      ...yCoords.map((e) => e.abs()),
    ].reduce((a, b) => a > b ? a : b);
    if (unitScale == 1.0 && maxRaw > 500.0) {
      unitScale = 0.001;
    }

    List<double> uniqueSpans(List<double> raw, double fallbackSpan, int maxBays) {
      final scaled = raw.map((v) => v * unitScale).toList()..sort();
      final uniq = <double>[];
      for (final v in scaled) {
        if (uniq.isEmpty || (v - uniq.last).abs() > 0.35) {
          uniq.add(v);
        }
      }
      if (uniq.length < 2) return [fallbackSpan];
      final out = <double>[];
      for (int i = 0; i < uniq.length - 1; i++) {
        final d = (uniq[i + 1] - uniq[i]).clamp(2.5, 16.0);
        out.add(double.parse(d.toStringAsFixed(2)));
      }
      return out.take(maxBays).toList();
    }

    final spansX = uniqueSpans(xCoords, 7.2, 6);
    final spansY = uniqueSpans(yCoords, 7.2, 5);
    final storyHeights = storeyElevations.length >= 2
        ? uniqueSpans(storeyElevations, 3.9, 10)
        : [4.5, 3.9, 3.9, 3.9];

    // If IFC contains IFCWALL entities, automatically create a central core shear wall
    final walls = <ShearWallSpec>[];
    if (wallCount > 0) {
      final midY = spansY.length ~/ 2;
      final midX = spansX.length ~/ 2;
      walls.add(
        ShearWallSpec(
          id: 'SW-IFC-1',
          label: 'IFC 코어 전단벽 (X)',
          axis: WallAxis.alongX,
          gridLineIndex: midY,
          bayIndex: midX.clamp(0, spansX.length - 1),
          fromFloor: 1,
          toFloor: storyHeights.length,
          thicknessMm: 300,
        ),
      );
    }

    final mat = isSteelHint
        ? MaterialSpec.byCode('SM355')
        : MaterialSpec.byCode('CONC-C30');

    final cfg = base.copyWith(
      name: projectName ?? 'openBIM $schema 모델',
      system: isSteelHint ? StructuralSystem.steel : StructuralSystem.rc,
      spansX: spansX,
      spansY: spansY,
      storyHeights: storyHeights,
      material: mat,
      columnSection: isSteelHint
          ? SectionSpec.columnByCode('H-400x400x13x21')
          : SectionSpec.columnByCode('C-600x600'),
      beamXSection: isSteelHint
          ? SectionSpec.beamByCode('H-500x200x10x16')
          : SectionSpec.beamByCode('G-400x650'),
      beamYSection: isSteelHint
          ? SectionSpec.beamByCode('H-400x200x8x13')
          : SectionSpec.beamByCode('G-400x650'),
      shearWalls: walls,
      memberOverrides: const {},
    );

    return IfcImportResult(
      config: cfg,
      schemaVersion: schema,
      parsedStoreys: storyHeights.length,
      parsedColumns: colCount,
      parsedBeams: beamCount,
      parsedWalls: wallCount,
      summary:
          '$schema 임포트 완료 (${storyHeights.length}F, X[${spansX.join(", ")}m] × Y[${spansY.join(", ")}m], 벽체 $wallCount개)',
    );
  }

  /// Realistic built-in openBIM IFC 4.3 STEP sample (6-story RC office with core shear wall).
  static const String sampleKoreanIfc43 = r'''
ISO-10303-21;
HEADER;
FILE_DESCRIPTION(('ViewDefinition [StructuralAnalysisView]'),'2;1');
FILE_NAME('gangnam_office_tower.ifc','2026-12-03T00:00:00',('BIM Manager'),('K-Struct'),'Revit 2025','IFC4X3','');
FILE_SCHEMA(('IFC4X3_ADD2'));
ENDSEC;
DATA;
#1=IFCSIUNIT(*,.LENGTHUNIT.,.MILLI.,.METRE.);
#2=IFCPROJECT('0x8A1',#3,'강남 업무빌딩 openBIM (IFC 4.3)',$,$,$,$,$,$);
#10=IFCMATERIAL('CONC-C30',$);
#20=IFCBUILDINGSTOREY('S0',#3,'GL',$,$,$,$,$,.ELEMENT.,0.0);
#21=IFCBUILDINGSTOREY('S1',#3,'2F',$,$,$,$,$,.ELEMENT.,5200.0);
#22=IFCBUILDINGSTOREY('S2',#3,'3F',$,$,$,$,$,.ELEMENT.,9200.0);
#23=IFCBUILDINGSTOREY('S3',#3,'4F',$,$,$,$,$,.ELEMENT.,13200.0);
#24=IFCBUILDINGSTOREY('S4',#3,'5F',$,$,$,$,$,.ELEMENT.,17200.0);
#25=IFCBUILDINGSTOREY('S5',#3,'RF',$,$,$,$,$,.ELEMENT.,21200.0);
#30=IFCCARTESIANPOINT((0.0,0.0,0.0));
#31=IFCCARTESIANPOINT((7500.0,0.0,0.0));
#32=IFCCARTESIANPOINT((16500.0,0.0,0.0));
#33=IFCCARTESIANPOINT((24000.0,0.0,0.0));
#34=IFCCARTESIANPOINT((0.0,7200.0,0.0));
#35=IFCCARTESIANPOINT((0.0,14400.0,0.0));
#40=IFCCOLUMN('C1',#3,'C-600x600',$,$,$,$,$,.COLUMN.);
#41=IFCBEAM('B1',#3,'G-400x650',$,$,$,$,$,.BEAM.);
#42=IFCWALL('W1',#3,'CORE-WALL-300',$,$,$,$,$,.SHEAR.);
ENDSEC;
END-ISO-10303-21;
''';
}
