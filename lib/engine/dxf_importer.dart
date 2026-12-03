import '../models/structural_models.dart';

class DxfImportResult {
  final List<double> spansX;
  final List<double> spansY;
  final int parsedLines;
  final String summary;

  const DxfImportResult({
    required this.spansX,
    required this.spansY,
    required this.parsedLines,
    required this.summary,
  });
}

/// 2D CAD ASCII DXF structural plan parser extracting architectural X/Y structural grid bays.
class DxfPlanImporter {
  /// Parses ASCII DXF LINE entities (in mm or meters, auto-detected) into structural X/Y spans.
  static DxfImportResult parseAsciiDxf(String dxfText) {
    final rawLines = dxfText.split(RegExp(r'\r?\n')).map((l) => l.trim()).toList();
    final xCoords = <double>[];
    final yCoords = <double>[];
    int lineCount = 0;

    int i = 0;
    while (i < rawLines.length - 1) {
      if (rawLines[i] == '0' && rawLines[i + 1].toUpperCase() == 'LINE') {
        i += 2;
        double? x1, y1, x2, y2;
        while (i < rawLines.length - 1 && rawLines[i] != '0') {
          final code = rawLines[i];
          final val = rawLines[i + 1];
          switch (code) {
            case '10':
              x1 = double.tryParse(val);
              break;
            case '20':
              y1 = double.tryParse(val);
              break;
            case '11':
              x2 = double.tryParse(val);
              break;
            case '21':
              y2 = double.tryParse(val);
              break;
          }
          i += 2;
        }
        if (x1 != null && y1 != null && x2 != null && y2 != null) {
          lineCount++;
          // Vertical grid lines (constant X) define X coordinates
          if ((x1 - x2).abs() < 1e-2 && (y1 - y2).abs() > 0.5) {
            xCoords.add(x1);
          }
          // Horizontal grid lines (constant Y) define Y coordinates
          if ((y1 - y2).abs() < 1e-2 && (x1 - x2).abs() > 0.5) {
            yCoords.add(y1);
          }
        }
      } else {
        i++;
      }
    }

    if (xCoords.length < 2 || yCoords.length < 2) {
      throw const FormatException(
        'DXF 파일에서 직교 구조 그리드선(LINE)을 충분히 찾지 못했습니다.',
      );
    }

    // Auto-detect mm vs meter CAD drawing units
    final maxCoord = [
      ...xCoords.map((e) => e.abs()),
      ...yCoords.map((e) => e.abs()),
    ].reduce((a, b) => a > b ? a : b);
    final unitScale = maxCoord > 500.0 ? 0.001 : 1.0; // mm -> m

    List<double> toSpans(List<double> raw) {
      final scaled = raw.map((v) => v * unitScale).toList()..sort();
      final unique = <double>[];
      for (final v in scaled) {
        if (unique.isEmpty || (v - unique.last).abs() > 0.25) {
          unique.add(v);
        }
      }
      final spans = <double>[];
      for (int k = 0; k < unique.length - 1; k++) {
        final d = (unique[k + 1] - unique[k]).clamp(2.5, 16.0);
        spans.add(double.parse(d.toStringAsFixed(2)));
      }
      return spans.take(6).toList();
    }

    final spansX = toSpans(xCoords);
    final spansY = toSpans(yCoords);

    return DxfImportResult(
      spansX: spansX,
      spansY: spansY,
      parsedLines: lineCount,
      summary:
          'DXF ${unitScale < 0.01 ? "mm" : "m"} 도면 인식 ($lineCount개 선분) → '
          'X경간 [${spansX.join(", ")}m] × Y경간 [${spansY.join(", ")}m]',
    );
  }

  /// Built-in realistic Korean structural blueprint ASCII DXF sample (mm units, irregular bays).
  static const String sampleKoreanBlueprintDxf = '''
0
SECTION
2
ENTITIES
0
LINE
8
S-GRID
10
0
20
0
11
0
21
15600
0
LINE
8
S-GRID
10
7200
20
0
11
7200
21
15600
0
LINE
8
S-GRID
10
16200
20
0
11
16200
21
15600
0
LINE
8
S-GRID
10
23400
20
0
11
23400
21
15600
0
LINE
8
S-GRID
10
0
20
0
11
23400
21
0
0
LINE
8
S-GRID
10
0
20
7800
11
23400
21
7800
0
LINE
8
S-GRID
10
0
20
15600
11
23400
21
15600
0
ENDSEC
0
EOF
''';

  /// Applies parsed DXF plan geometry onto an existing BuildingConfig.
  static BuildingConfig applyToConfig(
    BuildingConfig base,
    DxfImportResult dxf, {
    String? title,
  }) {
    return base.copyWith(
      name: title ?? 'DXF 도면 기반 모델 (${dxf.spansX.length}×${dxf.spansY.length} 경간)',
      spansX: dxf.spansX,
      spansY: dxf.spansY,
      memberOverrides: const {},
    );
  }
}
