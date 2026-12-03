import 'dart:convert';
import 'dart:typed_data';

import '../models/structural_models.dart';

/// Clickable structural specification item auto-extracted from PDF / DXF drawings.
class ExtractedBlueprintSpec {
  final String id;
  final String category;
  final String label;
  final String valueText;
  final String detail;
  final String? materialCode;
  final double? slabThicknessMm;
  final String? columnSectionName;
  final String? beamSectionName;
  final double? liveLoadKNm2;

  const ExtractedBlueprintSpec({
    required this.id,
    required this.category,
    required this.label,
    required this.valueText,
    required this.detail,
    this.materialCode,
    this.slabThicknessMm,
    this.columnSectionName,
    this.beamSectionName,
    this.liveLoadKNm2,
  });

  BuildingConfig applyTo(BuildingConfig cfg) {
    var next = cfg;
    if (materialCode != null) {
      next = next.copyWith(material: MaterialSpec.byCode(materialCode!));
    }
    if (slabThicknessMm != null) {
      next = next.copyWith(slabThicknessMm: slabThicknessMm);
    }
    if (columnSectionName != null) {
      final matched = SectionSpec.columnCatalog.where(
        (s) => s.label.contains(columnSectionName!) || s.code == columnSectionName,
      );
      if (matched.isNotEmpty) {
        next = next.copyWith(columnSection: matched.first);
      }
    }
    if (beamSectionName != null) {
      final matched = SectionSpec.beamCatalog.where(
        (s) => s.label.contains(beamSectionName!) || s.code == beamSectionName,
      );
      if (matched.isNotEmpty) {
        next = next.copyWith(
          beamXSection: matched.first,
          beamYSection: matched.first,
        );
      }
    }
    if (liveLoadKNm2 != null) {
      next = next.copyWith(liveLoadKNm2: liveLoadKNm2);
    }
    return next;
  }
}

/// Extracts structural schedule specifications (columns, beams, slab thickness,
/// concrete grade, live loads) from raw PDF text streams or DXF TEXT/MTEXT.
class BlueprintScheduleParser {
  static List<ExtractedBlueprintSpec> extractSpecsFromBytesOrText({
    Uint8List? bytes,
    String? text,
    required String sourceFileName,
  }) {
    final corpus = text ??
        (bytes != null ? latin1.decode(bytes, allowInvalid: true) : '');
    if (corpus.trim().isEmpty) return const [];

    final specs = <ExtractedBlueprintSpec>[];

    // 1. Concrete compressive strength (fck = 24 / 27 / 30 / 35 MPa)
    final fckMatch = RegExp(
      r'(?:fck|f_ck|CONC|콘크리트)\s*[:=\-]?\s*(24|27|30|35|40)',
      caseSensitive: false,
    ).firstMatch(corpus);
    if (fckMatch != null) {
      final fck = int.tryParse(fckMatch.group(1)!) ?? 27;
      final matKey = fck >= 30 ? 'CONC-C30' : (fck >= 27 ? 'CONC-C27' : 'CONC-C24');
      specs.add(
        ExtractedBlueprintSpec(
          id: 'AUTO-MAT',
          category: '도면 자동인식·재료',
          label: '콘크리트 fck=${fck}MPa',
          valueText: '${fck}MPa ($sourceFileName)',
          detail: '도면 주석에서 자동 추출된 콘크리트 설계기준강도',
          materialCode: matKey,
        ),
      );
    }

    // 2. Slab thickness (THK 150 / 180 / 200 / 250 / SLAB T=210)
    final slabMatch = RegExp(
      r'(?:THK|T\s*=|SLAB|S1|슬래브)\s*[:=\-]?\s*(150|160|180|200|210|220|240|250|300)',
      caseSensitive: false,
    ).firstMatch(corpus);
    if (slabMatch != null) {
      final thk = double.tryParse(slabMatch.group(1)!) ?? 180.0;
      specs.add(
        ExtractedBlueprintSpec(
          id: 'AUTO-SLAB',
          category: '도면 자동인식·슬래브',
          label: '슬래브 두께 ${thk.toStringAsFixed(0)}mm',
          valueText: 'THK ${thk.toStringAsFixed(0)}mm',
          detail: '도면 슬래브 일람표에서 자동 추출된 바닥판 두께',
          slabThicknessMm: thk,
        ),
      );
    }

    // 3. Column section (C1 600x600, C2 700x700)
    final colMatch = RegExp(
      r'(?:C\d|COL|기둥)[^0-9]{0,12}(\d{3})\s*[xX×*]\s*(\d{3})',
      caseSensitive: false,
    ).firstMatch(corpus);
    if (colMatch != null) {
      final w = int.tryParse(colMatch.group(1)!) ?? 600;
      final d = int.tryParse(colMatch.group(2)!) ?? 600;
      final secName = w >= 700
          ? '700×700'
          : (w >= 600 ? '600×600' : '500×500');
      specs.add(
        ExtractedBlueprintSpec(
          id: 'AUTO-COL',
          category: '도면 자동인식·기둥',
          label: '기둥 단면 $w×$d',
          valueText: secName,
          detail: '도면 기둥 일람표에서 추출된 기둥 단면',
          columnSectionName: secName,
        ),
      );
    }

    // 4. Beam / Girder section (G1 400x700, B1 400x600)
    final beamMatch = RegExp(
      r'(?:G\d|B\d|BEAM|GIRDER|보)[^0-9]{0,12}(\d{3})\s*[xX×*]\s*(\d{3})',
      caseSensitive: false,
    ).firstMatch(corpus);
    if (beamMatch != null) {
      final w = int.tryParse(beamMatch.group(1)!) ?? 400;
      final h = int.tryParse(beamMatch.group(2)!) ?? 600;
      final secName = h >= 700
          ? '400×700'
          : (h >= 600 ? '400×600' : '350×550');
      specs.add(
        ExtractedBlueprintSpec(
          id: 'AUTO-BEAM',
          category: '도면 자동인식·보',
          label: '보/거더 단면 $w×$h',
          valueText: secName,
          detail: '도면 보 일람표에서 추출된 거더 단면',
          beamSectionName: secName,
        ),
      );
    }

    // 5. Design live load (LL = 5.0 kN/m2)
    final llMatch = RegExp(
      r'(?:LL|LIVE\s*LOAD|활하중)\s*[:=\-]?\s*(\d+(?:\.\d+)?)',
      caseSensitive: false,
    ).firstMatch(corpus);
    if (llMatch != null) {
      final ll = (double.tryParse(llMatch.group(1)!) ?? 2.5).clamp(1.5, 20.0);
      specs.add(
        ExtractedBlueprintSpec(
          id: 'AUTO-LL',
          category: '도면 자동인식·활하중',
          label: '설계 활하중 ${ll.toStringAsFixed(1)} kN/m²',
          valueText: '${ll.toStringAsFixed(1)} kN/m²',
          detail: '도면 하중표에서 자동 추출된 층 설계 활하중',
          liveLoadKNm2: ll,
        ),
      );
    }

    return specs;
  }
}
