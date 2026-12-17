import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../models/structural_models.dart';
import 'app_l10n.dart';
import 'dxf_importer.dart';
import 'ifc_importer.dart';
import 'mgt_importer.dart';
import 'object_placement_analyzer.dart';
import 'smart_building_estimator.dart';

/// One physical property that was automatically detected from a drawing /
/// spec sheet (shown to the user as an "auto-filled" badge so they can verify it).
class AutoFilledField {
  final String key;
  final String label;
  final String value;

  const AutoFilledField({
    required this.key,
    required this.label,
    required this.value,
  });
}

// ---------------------------------------------------------------------------
// Shared number helpers
// ---------------------------------------------------------------------------

double? _num(String? raw) {
  if (raw == null) return null;
  return double.tryParse(raw.replaceAll(',', '').trim());
}

/// Converts a length to meters. Explicit unit wins; otherwise values > 20 are
/// treated as millimeters (drawing convention) and values <= 20 as meters.
double _toMeters(double v, String? unit) {
  final u = (unit ?? '').toLowerCase();
  if (u == 'mm') return v / 1000.0;
  if (u == 'cm') return v / 100.0;
  if (u == 'm') return v;
  return v > 20 ? v / 1000.0 : v;
}

String _fmt(double v, [int digits = 1]) => v.toStringAsFixed(digits);

String _fmtKg(double kg) {
  final s = kg.round().toString();
  final buf = StringBuffer();
  for (int i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return buf.toString();
}

// ---------------------------------------------------------------------------
// 1. Building drawing → BuildingConfig auto-fill
// ---------------------------------------------------------------------------

class BuildingAutoFillResult {
  final BuildingConfig config;
  final List<AutoFilledField> detected;
  final String sourceName;
  final String formatLabel;
  final List<PlacedObjectSpec> embeddedEquipment;

  const BuildingAutoFillResult({
    required this.config,
    required this.detected,
    required this.sourceName,
    required this.formatLabel,
    this.embeddedEquipment = const [],
  });

  bool get hasAny => detected.isNotEmpty;
  Set<String> get detectedKeys => detected.map((f) => f.key).toSet();

  String get summary {
    if (detected.isEmpty) {
      return tr(
        'No structural numbers could be read from "$sourceName". Please confirm the values manually.',
        '"$sourceName"에서 읽을 수 있는 구조 수치가 없습니다. 아래 값을 직접 확인·입력해 주세요.',
      );
    }
    return tr(
      '${detected.length} building properties auto-filled from "$sourceName" ($formatLabel).',
      '"$sourceName"($formatLabel)에서 건물 물리조건 ${detected.length}개를 자동 입력했습니다.',
    );
  }
}

/// Reads building physical conditions (stories, spans, story height, slab,
/// material, column/beam sections, use & live load) from drawing text:
/// IFC STEP, ASCII DXF, midas .mgt, .bims project JSON, PDF text streams or
/// pasted general-notes / schedule text.
class BuildingDrawingAutoFill {
  static const String sampleGeneralNotes = '''
STRUCTURAL GENERAL NOTES (S-001)
Building use: Office / 업무시설
지상 6층, 층고 3,900mm (1F 4,500mm)
SPAN X = 7,200 x 4,  SPAN Y = 6,600 x 3
Concrete fck = 27 MPa,  Rebar SD400
Slab THK = 200
Column C1 600x600,  Girder G1 400x700
Live Load LL = 3.0 kN/m2
''';

  static BuildingAutoFillResult fromBytesOrText({
    Uint8List? bytes,
    String? text,
    required BuildingConfig base,
    String sourceName = 'drawing',
    String extension = '',
  }) {
    final ext = extension.toLowerCase();
    final buf = StringBuffer();
    if (text != null && text.trim().isNotEmpty) {
      buf.writeln(text);
    } else if (bytes != null && bytes.isNotEmpty) {
      // 7-bit ASCII numbers/units decode identically in UTF-8 & Latin-1;
      // utf8(allowMalformed: true) preserves both ASCII tags and Korean UTF-8.
      buf.writeln(utf8.decode(bytes, allowMalformed: true));
    }
    return fromText(
      buf.toString(),
      base: base,
      sourceName: sourceName,
      extension: ext,
    );
  }

  static BuildingAutoFillResult fromText(
    String text, {
    required BuildingConfig base,
    String sourceName = 'drawing',
    String extension = '',
  }) {
    final ext = extension.toLowerCase();
    final trimmed = text.trim();
    var cfg = base;
    final detected = <AutoFilledField>[];
    var formatLabel = tr('Drawing notes', '도면 주석');

    void addField(String key, String label, String value) {
      detected.removeWhere((f) => f.key == key);
      detected.add(AutoFilledField(key: key, label: label, value: value));
    }

    void diffGeometry(BuildingConfig before, BuildingConfig after) {
      if (after.stories != before.stories ||
          ext == 'ifc' ||
          ext == 'mgt' ||
          ext == 'bims' ||
          ext == 'json') {
        addField('stories', tr('Stories', '층수'), '${after.stories}F');
      }
      if (after.spansX.join(',') != before.spansX.join(',') ||
          ext.isNotEmpty) {
        addField(
          'spanX',
          tr('X spans', 'X방향 스팬'),
          '${after.baysX} × ${_fmt(after.spanXM)} m',
        );
      }
      if (after.spansY.join(',') != before.spansY.join(',') ||
          ext.isNotEmpty) {
        addField(
          'spanY',
          tr('Y spans', 'Y방향 스팬'),
          '${after.baysY} × ${_fmt(after.spanYM)} m',
        );
      }
      if (after.storyHeights.join(',') != before.storyHeights.join(',')) {
        addField(
          'storyHeight',
          tr('Story height', '층고'),
          '${_fmt(after.storyHeightM, 2)} m',
        );
      }
    }

    // --- 1a. Structured model formats -----------------------------------
    try {
      if (ext == 'ifc' ||
          (trimmed.contains('ISO-10303-21') && trimmed.contains('IFC'))) {
        final parsed = Ifc43Importer.parseStep(text, fallback: base);
        diffGeometry(base, parsed.config);
        cfg = parsed.config.copyWith(placedObjects: base.placedObjects);
        formatLabel = 'IFC ${parsed.schemaVersion}';
      } else if (ext == 'dxf' ||
          (trimmed.contains('ENTITIES') && trimmed.contains('SECTION'))) {
        final parsed = DxfPlanImporter.parseAsciiDxf(text);
        final next = cfg.copyWith(spansX: parsed.spansX, spansY: parsed.spansY);
        diffGeometry(cfg, next);
        cfg = next;
        formatLabel = 'DXF';
      } else if (ext == 'mgt' || trimmed.contains('*NODE')) {
        final parsed = MidasMgtImporter.parse(text, fallback: base);
        diffGeometry(base, parsed.config);
        cfg = parsed.config.copyWith(placedObjects: base.placedObjects);
        formatLabel = 'midas MGT';
      } else if ((ext == 'bims' || ext == 'json') && trimmed.startsWith('{')) {
        final parsed = BuildingConfig.fromJson(
          jsonDecode(trimmed) as Map<String, dynamic>,
        );
        diffGeometry(base, parsed);
        addField(
          'material',
          tr('Material', '재료'),
          parsed.material.code,
        );
        cfg = parsed;
        formatLabel = tr('Project file', '프로젝트 파일');
      } else if (ext == 'pdf') {
        formatLabel = 'PDF';
      }
    } catch (_) {
      // Fall through to text heuristics below.
    }

    // --- 1b. General-notes / schedule text heuristics -------------------
    final corpus = text;

    // Stories
    final storiesMatch = RegExp(
      r'(?:지상\s*(\d{1,2})\s*층)|(?:(?:STORIES|STOREYS|NO\.?\s*OF\s*FLOORS|층수)\s*[:=]?\s*(\d{1,2}))|(?:(\d{1,2})\s*-?\s*STOR(?:Y|EY)\b)',
      caseSensitive: false,
    ).firstMatch(corpus);
    if (storiesMatch != null) {
      final n = int.tryParse(
        storiesMatch.group(1) ?? storiesMatch.group(2) ?? storiesMatch.group(3) ?? '',
      );
      if (n != null && n >= 1 && n <= 40) {
        cfg = cfg.copyWith(stories: n);
        addField('stories', tr('Stories', '층수'), '${n}F');
      }
    }

    // Story height (typical)
    final htMatch = RegExp(
      r'(?:층고|STORY\s*HEIGHT|STOREY\s*HEIGHT|FLOOR\s*HEIGHT|FL\.?\s*HT)\s*[:=]?\s*(\d{1,2}(?:,\d{3})|\d+(?:\.\d+)?)\s*(mm|m)?',
      caseSensitive: false,
    ).firstMatch(corpus);
    if (htMatch != null) {
      final v = _num(htMatch.group(1));
      if (v != null) {
        final m = _toMeters(v, htMatch.group(2));
        if (m >= 2.4 && m <= 9.0) {
          cfg = cfg.copyWith(storyHeightM: double.parse(m.toStringAsFixed(2)));
          addField('storyHeight', tr('Story height', '층고'), '${_fmt(m, 2)} m');
        }
      }
    }

    // Spans: "SPAN X = 7,200 x 4" / "X방향 스팬 7.2m × 4" / "7200@4"
    (double, int?)? readSpan(String axis) {
      final re = RegExp(
        '(?:SPAN|스팬|경간|기둥\\s*간격|GRID)\\s*_?\\(?$axis\\)?(?:\\s*방향)?\\s*[:=]?\\s*'
        r'(\d{1,2},\d{3}|\d+(?:\.\d+)?)\s*(mm|m)?\s*(?:[x×@*]\s*(\d{1,2}))?',
        caseSensitive: false,
      );
      final m = re.firstMatch(corpus) ??
          RegExp(
            '$axis\\s*방향\\s*(?:스팬|경간)?\\s*[:=]?\\s*'
            r'(\d{1,2},\d{3}|\d+(?:\.\d+)?)\s*(mm|m)?\s*(?:[x×@*]\s*(\d{1,2}))?',
            caseSensitive: false,
          ).firstMatch(corpus);
      if (m == null) return null;
      final v = _num(m.group(1));
      if (v == null) return null;
      final meters = _toMeters(v, m.group(2));
      if (meters < 2.5 || meters > 18.0) return null;
      return (meters, int.tryParse(m.group(3) ?? ''));
    }

    var spanX = readSpan('X');
    var spanY = readSpan('Y');
    if (spanX == null || spanY == null) {
      final at = RegExp(r'(\d{4,5})\s*@\s*(\d{1,2})').allMatches(corpus).toList();
      if (spanX == null && at.isNotEmpty) {
        final v = _num(at[0].group(1))! / 1000.0;
        if (v >= 2.5 && v <= 18) spanX = (v, int.tryParse(at[0].group(2)!));
      }
      if (spanY == null && at.length > 1) {
        final v = _num(at[1].group(1))! / 1000.0;
        if (v >= 2.5 && v <= 18) spanY = (v, int.tryParse(at[1].group(2)!));
      }
    }
    if (spanX != null) {
      final bays = (spanX.$2 ?? cfg.baysX).clamp(1, 12);
      cfg = cfg.copyWith(
        spansX: List<double>.filled(bays, double.parse(spanX.$1.toStringAsFixed(2))),
      );
      addField('spanX', tr('X spans', 'X방향 스팬'), '$bays × ${_fmt(spanX.$1)} m');
    }
    if (spanY != null) {
      final bays = (spanY.$2 ?? cfg.baysY).clamp(1, 12);
      cfg = cfg.copyWith(
        spansY: List<double>.filled(bays, double.parse(spanY.$1.toStringAsFixed(2))),
      );
      addField('spanY', tr('Y spans', 'Y방향 스팬'), '$bays × ${_fmt(spanY.$1)} m');
    }

    // Structural system & material
    final isSteel = RegExp(
      r'철골|STEEL\s*(?:FRAME|STRUCTURE)|\bSS275\b|\bSM355\b|\bSM460\b|\bH-\d{3}\s*[xX×]',
      caseSensitive: false,
    ).hasMatch(corpus);
    final steelGrade = RegExp(r'\b(SS275|SM355|SM460)\b', caseSensitive: false)
        .firstMatch(corpus)
        ?.group(1)
        ?.toUpperCase();
    final fckMatch = RegExp(
      r'(?:fck|f_ck|f.ck|CONC(?:RETE)?|콘크리트)[^0-9\n]{0,12}(21|24|27|30|35|40)\s*(?:MPa)?',
      caseSensitive: false,
    ).firstMatch(corpus);

    if (isSteel && fckMatch == null) {
      final code = steelGrade ?? 'SM355';
      cfg = cfg.copyWith(
        system: StructuralSystem.steel,
        material: MaterialSpec.byCode(code),
      );
      if (!cfg.columnSection.code.startsWith('H-')) {
        cfg = cfg.copyWith(
          columnSection: SectionSpec.columnByCode('H-400x400x13x21'),
          beamXSection: SectionSpec.beamByCode('H-600x200x11x17'),
          beamYSection: SectionSpec.beamByCode('H-500x200x10x16'),
        );
      }
      addField('material', tr('Structure / material', '구조형식·재료'),
          tr('Steel $code', '철골조 $code'));
    } else if (fckMatch != null) {
      final fck = int.parse(fckMatch.group(1)!);
      final code = fck >= 35
          ? 'CONC-C35'
          : fck >= 30
              ? 'CONC-C30'
              : fck >= 27
                  ? 'CONC-C27'
                  : 'CONC-C24';
      cfg = cfg.copyWith(material: MaterialSpec.byCode(code));
      if (cfg.system == StructuralSystem.steel) {
        cfg = cfg.copyWith(
          system: StructuralSystem.rc,
          columnSection: SectionSpec.columnByCode('C-600x600'),
          beamXSection: SectionSpec.beamByCode('G-400x650'),
          beamYSection: SectionSpec.beamByCode('G-400x650'),
        );
      }
      addField('material', tr('Concrete strength', '콘크리트 강도'), 'fck $fck MPa');
    }

    // Slab thickness
    final slabMatch = RegExp(
      r'(?:SLAB\s*(?:THK|T)?|THK|슬래브(?:\s*두께)?|S1)\s*[:=\-]?\s*(?:T\s*=\s*)?(\d{3})\s*(?:mm)?',
      caseSensitive: false,
    ).firstMatch(corpus);
    if (slabMatch != null) {
      final thk = _num(slabMatch.group(1));
      if (thk != null && thk >= 100 && thk <= 400) {
        cfg = cfg.copyWith(slabThicknessMm: thk);
        addField('slab', tr('Slab thickness', '슬래브 두께'), '${thk.round()} mm');
      }
    }

    // Column section
    final colMatch = RegExp(
      r'(?:\bC\d\b|COL(?:UMN)?|기둥)[^0-9\n]{0,12}(H-)?(\d{3})\s*[xX×*]\s*(\d{3})',
      caseSensitive: false,
    ).firstMatch(corpus);
    if (colMatch != null) {
      final w = double.parse(colMatch.group(2)!);
      final d = double.parse(colMatch.group(3)!);
      final steel = colMatch.group(1) != null || cfg.system == StructuralSystem.steel;
      final candidates = SectionSpec.columnCatalog
          .where((s) => steel ? s.code.startsWith('H-') : s.code.startsWith('C-'))
          .toList();
      if (candidates.isNotEmpty) {
        candidates.sort((a, b) => ((a.heightMm - math.max(w, d)).abs())
            .compareTo((b.heightMm - math.max(w, d)).abs()));
        cfg = cfg.copyWith(columnSection: candidates.first);
        addField('column', tr('Column', '기둥 단면'),
            '${w.round()}×${d.round()} → ${candidates.first.code}');
      }
    }

    // Beam / girder section
    final beamMatch = RegExp(
      r'(?:\bG\d\b|\bB\d\b|GIRDER|BEAM|큰보|보)[^0-9\n]{0,12}(H-)?(\d{3})\s*[xX×*]\s*(\d{3})',
      caseSensitive: false,
    ).firstMatch(corpus);
    if (beamMatch != null) {
      final a = double.parse(beamMatch.group(2)!);
      final b = double.parse(beamMatch.group(3)!);
      final depth = math.max(a, b);
      final steel = beamMatch.group(1) != null || cfg.system == StructuralSystem.steel;
      final candidates = SectionSpec.beamCatalog
          .where((s) => steel ? s.code.startsWith('H-') : s.code.startsWith('G-'))
          .toList();
      if (candidates.isNotEmpty) {
        candidates.sort((x, y) =>
            (x.heightMm - depth).abs().compareTo((y.heightMm - depth).abs()));
        cfg = cfg.copyWith(
          beamXSection: candidates.first,
          beamYSection: candidates.first,
        );
        addField('beam', tr('Beam / girder', '보·거더 단면'),
            '${a.round()}×${b.round()} → ${candidates.first.code}');
      }
    }

    // Building use (occupancy)
    OccupancyType? use;
    final lower = corpus.toLowerCase();
    if (RegExp(r'전산|데이터\s*센터|data\s*center|server').hasMatch(lower)) {
      use = OccupancyType.serverRoom;
    } else if (RegExp(r'기계실|mechanical|plant\s*room').hasMatch(lower)) {
      use = OccupancyType.mechanical;
    } else if (RegExp(r'창고|공장|물류|warehouse|factory|industrial|storage').hasMatch(lower)) {
      use = OccupancyType.storage;
    } else if (RegExp(r'판매|상가|근생|근린|retail|commercial|shop').hasMatch(lower)) {
      use = OccupancyType.retail;
    } else if (RegExp(r'주거|아파트|공동주택|residential|apartment').hasMatch(lower)) {
      use = OccupancyType.residential;
    } else if (RegExp(r'업무|사무|office').hasMatch(lower)) {
      use = OccupancyType.office;
    }
    if (use != null) {
      cfg = cfg.copyWith(occupancy: use, liveLoadKNm2: use.defaultLiveLoadKNm2);
      addField('use', tr('Building use', '건물 용도'), use.label);
    }

    // Design live load (explicit value overrides the use default)
    final llMatch = RegExp(
      r'(?:\bLL\b|LIVE\s*LOAD|활하중)\s*[:=\-]?\s*(\d+(?:\.\d+)?)\s*(kN/m2|kN/m²|kPa|kgf/m2|kg/m2|kg/m²)?',
      caseSensitive: false,
    ).firstMatch(corpus);
    if (llMatch != null) {
      var ll = _num(llMatch.group(1)) ?? 2.5;
      final unit = (llMatch.group(2) ?? '').toLowerCase();
      if (unit.startsWith('kg') || ll > 50) ll = ll * 9.80665 / 1000.0;
      ll = ll.clamp(1.0, 25.0);
      cfg = cfg.copyWith(liveLoadKNm2: double.parse(ll.toStringAsFixed(2)));
      addField('liveLoad', tr('Design floor load', '바닥 설계하중'),
          '${_fmt(ll)} kN/m² (≈${(ll * 1000 / 9.80665).round()} kg/m²)');
    }

    var embeddedEquipment = const <PlacedObjectSpec>[];
    final schedHdr = RegExp(
      r'EQUIPMENT\s*SCHEDULE|EQUIP\.?\s*LIST|장비\s*일람표|기계\s*장비\s*일람|장비\s*명세',
      caseSensitive: false,
    ).firstMatch(corpus);
    if (schedHdr != null) {
      final sub = corpus.substring(schedHdr.start);
      final parsedObjs = EquipmentSpecAutoFill.parseSchedule(
        sub,
        config: cfg,
        defaultFloor: math.min(2, cfg.stories),
      );
      if (parsedObjs.isNotEmpty) {
        embeddedEquipment = parsedObjs;
        cfg = cfg.copyWith(placedObjects: [...cfg.placedObjects, ...parsedObjs]);
        addField(
          'equipmentSchedule',
          tr('Equipment schedule', '장비 일람표'),
          tr('${parsedObjs.length} items', '${parsedObjs.length}대 자동 배치'),
        );
      }
    }

    if (detected.isNotEmpty) {
      final stem = sourceName.split(RegExp(r'[/\\]')).last;
      cfg = cfg.copyWith(name: tr('My Building ($stem)', '내 건물 ($stem)'));
    }

    // Keep already placed objects inside the (possibly smaller) new building.
    final fitted = cfg.placedObjects.map((o) {
      return o.copyWith(
        floor: o.floor.clamp(1, cfg.stories),
        xM: o.xM.clamp(o.widthM * 0.5, math.max(o.widthM * 0.5, cfg.totalWidthX - o.widthM * 0.5)),
        yM: o.yM.clamp(o.depthM * 0.5, math.max(o.depthM * 0.5, cfg.totalDepthY - o.depthM * 0.5)),
      );
    }).toList();
    cfg = cfg.copyWith(placedObjects: fitted);

    return BuildingAutoFillResult(
      config: cfg,
      detected: detected,
      sourceName: sourceName,
      formatLabel: formatLabel,
      embeddedEquipment: embeddedEquipment,
    );
  }
}

// ---------------------------------------------------------------------------
// 2. Equipment spec sheet → PlacedObjectSpec auto-fill
// ---------------------------------------------------------------------------

class EquipmentAutoFillResult {
  final String? name;
  final String? category;
  final double? weightKg;
  final double? widthM;
  final double? depthM;
  final double? heightM;
  final double? impactFactor;
  final int? floor;
  final List<AutoFilledField> detected;

  const EquipmentAutoFillResult({
    this.name,
    this.category,
    this.weightKg,
    this.widthM,
    this.depthM,
    this.heightM,
    this.impactFactor,
    this.floor,
    this.detected = const [],
  });

  bool get hasAny => detected.isNotEmpty;

  PlacedObjectSpec applyTo(PlacedObjectSpec base, {int? maxFloor}) {
    return base.copyWith(
      name: name ?? base.name,
      category: category ?? base.category,
      weightKg: weightKg ?? base.weightKg,
      widthM: widthM ?? base.widthM,
      depthM: depthM ?? base.depthM,
      heightM: heightM ?? base.heightM,
      dynamicImpactFactor: impactFactor ?? base.dynamicImpactFactor,
      floor: floor != null
          ? floor!.clamp(1, maxFloor ?? 99)
          : base.floor,
    );
  }
}

class _EquipKeyword {
  final RegExp pattern;
  final String presetId;
  final double impact;
  const _EquipKeyword(this.pattern, this.presetId, this.impact);
}

/// Reads equipment physical conditions (name, weight, W×D×H, install floor,
/// vibration/moving impact) from pasted spec-sheet text, an equipment
/// schedule (one item per line), or a PDF/TXT/CSV file's text.
class EquipmentSpecAutoFill {
  static const String sampleSpecSheet = '''
Model: AHU-200 Air Handling Unit
Operating Weight: 3,850 kg
Dimensions (W x D x H): 2,800 x 1,600 x 2,100 mm
Install location: Roof / 5F
''';

  static const String sampleSchedule = '''
EQUIPMENT SCHEDULE
CH-1  Chiller        6.5 t    3200x1600x2200   5F
P-1   Pump           850 kg   1200x800x900     5F
UPS-1 UPS Battery    3,800 kg 1600x1000x2000   3F
''';

  static final List<_EquipKeyword> _keywords = [
    _EquipKeyword(RegExp(r'\bMRI\b', caseSensitive: false), 'PRESET-MRI', 1.0),
    _EquipKeyword(RegExp(r'\bCT\b', caseSensitive: false), 'PRESET-CT', 1.0),
    _EquipKeyword(RegExp(r'server|rack|서버|랙', caseSensitive: false), 'PRESET-RACK', 1.0),
    _EquipKeyword(RegExp(r'\bUPS\b', caseSensitive: false), 'PRESET-UPS', 1.0),
    _EquipKeyword(RegExp(r'\bESS\b|battery|배터리', caseSensitive: false), 'PRESET-ESS', 1.0),
    _EquipKeyword(RegExp(r'chiller|냉동기|\bAHU\b|air\s*handling|공조기', caseSensitive: false), 'PRESET-CHILLER', 1.25),
    _EquipKeyword(RegExp(r'tank|수조|물탱크|저수조', caseSensitive: false), 'PRESET-TANK', 1.0),
    _EquipKeyword(RegExp(r'forklift|지게차', caseSensitive: false), 'PRESET-FORKLIFT', 1.35),
    _EquipKeyword(RegExp(r'injection|사출', caseSensitive: false), 'PRESET-MOLD', 1.25),
    _EquipKeyword(RegExp(r'\bCNC\b|press|프레스|공작기계', caseSensitive: false), 'PRESET-CNC', 1.25),
    _EquipKeyword(RegExp(r'3D\s*printer|3D\s*프린터', caseSensitive: false), 'PRESET-3DP', 1.0),
    _EquipKeyword(RegExp(r'safe\b|vault|금고|서고', caseSensitive: false), 'PRESET-VAULT', 1.0),
  ];

  static final RegExp _vibration = RegExp(
    r'pump|compressor|generator|fan|blower|motor|rotating|vibrat|chiller|cooling\s*tower|펌프|압축기|발전기|송풍기|모터|회전|진동|냉각탑',
    caseSensitive: false,
  );
  static final RegExp _moving = RegExp(
    r'forklift|crane|hoist|truck|vehicle|moving|cart|지게차|크레인|호이스트|차량|주행|이동식',
    caseSensitive: false,
  );

  static double? _weightToKg(double v, String unit) {
    final u = unit.toLowerCase();
    if (u == 't' || u.startsWith('ton') || u == '톤') return v * 1000.0;
    if (u.startsWith('lb')) return v * 0.45359237;
    if (u == 'kn') return v * 1000.0 / 9.80665;
    return v; // kg / kgf
  }

  static EquipmentAutoFillResult parse(String text, {int? maxFloor}) {
    final detected = <AutoFilledField>[];
    final corpus = text.replaceAll('\r', '');
    if (corpus.trim().isEmpty) return const EquipmentAutoFillResult();

    // --- Weight (operating weight preferred) ---
    const numPat = r'(\d{1,3}(?:,\d{3})+(?:\.\d+)?|\d+(?:\.\d+)?)';
    const rawUnits = r'kgf|kg|tons?|tonnes?|t\b|톤|lbs?|kN';
    const unitPat = '($rawUnits)(?!\\s*(?:/|·|\\*)\\s*m)';
    const noDistAfter = '(?!\\s*(?:$rawUnits)?\\s*(?:/|·|\\*)\\s*m)';
    double? weightKg;
    final labelled = RegExp(
      '(?:운전\\s*중량|OPERATING\\s*(?:WEIGHT|WT|MASS)|OPER\\.?\\s*WT)[^0-9\\n]{0,12}$numPat$noDistAfter\\s*$unitPat?',
      caseSensitive: false,
    ).firstMatch(corpus) ??
        RegExp(
          '(?:중량|무게|자중|WEIGHT|\\bWT\\b|MASS)[^0-9\\n]{0,12}$numPat$noDistAfter\\s*$unitPat?',
          caseSensitive: false,
        ).firstMatch(corpus);
    if (labelled != null) {
      final v = _num(labelled.group(1));
      if (v != null) {
        weightKg = _weightToKg(v, labelled.group(2) ?? (v < 50 ? 't' : 'kg'));
      }
    }
    if (weightKg == null) {
      final any = RegExp('$numPat\\s*$unitPat', caseSensitive: false).firstMatch(corpus);
      if (any != null) {
        final v = _num(any.group(1));
        if (v != null) weightKg = _weightToKg(v, any.group(2)!);
      }
    }
    if (weightKg != null && (weightKg < 1 || weightKg > 200000)) weightKg = null;
    if (weightKg != null) {
      detected.add(AutoFilledField(
        key: 'weight',
        label: tr('Weight', '무게'),
        value: '${_fmtKg(weightKg)} kg (${_fmt(weightKg / 1000, 2)} t)',
      ));
    }

    // --- Dimensions ---
    double? w, d, h;
    final triple = RegExp(
      r'(\d{1,2},\d{3}|\d+(?:\.\d+)?)\s*(mm|cm|m)?\s*[xX×*]\s*(\d{1,2},\d{3}|\d+(?:\.\d+)?)\s*(mm|cm|m)?(?:\s*[xX×*]\s*(\d{1,2},\d{3}|\d+(?:\.\d+)?))?\s*(mm|cm|m)?',
    ).firstMatch(corpus);
    if (triple != null) {
      final unit = triple.group(6) ?? triple.group(4) ?? triple.group(2);
      w = _toMeters(_num(triple.group(1))!, triple.group(2) ?? unit);
      d = _toMeters(_num(triple.group(3))!, triple.group(4) ?? unit);
      final hv = _num(triple.group(5));
      if (hv != null) h = _toMeters(hv, unit);
    }
    double? labelledDim(String keys) {
      final m = RegExp(
        '(?:$keys)\\s*[:=]?\\s*(\\d{1,2},\\d{3}|\\d+(?:\\.\\d+)?)\\s*(mm|cm|m)?',
        caseSensitive: false,
      ).firstMatch(corpus);
      if (m == null) return null;
      return _toMeters(_num(m.group(1))!, m.group(2));
    }

    w ??= labelledDim(r'\bW\b|WIDTH|가로|폭');
    d ??= labelledDim(r'\bD\b|\bL\b|DEPTH|LENGTH|세로|길이|깊이');
    h ??= labelledDim(r'\bH\b|HEIGHT|높이');
    bool okLen(double? v) => v != null && v >= 0.15 && v <= 20;
    if (!okLen(w)) w = null;
    if (!okLen(d)) d = null;
    if (!okLen(h)) h = null;
    if (w != null && d != null) {
      detected.add(AutoFilledField(
        key: 'size',
        label: tr('Footprint W×D', '바닥 크기 가로×세로'),
        value: '${_fmt(w, 2)} × ${_fmt(d, 2)} m',
      ));
    }
    if (h != null) {
      detected.add(AutoFilledField(
        key: 'height',
        label: tr('Height', '높이'),
        value: '${_fmt(h, 2)} m',
      ));
    }

    // --- Floor ---
    int? floor;
    final floorMatch = RegExp(
      r'(?:설치\s*층|설치\s*위치|위치|FLOOR|LEVEL|LOCATION|INSTALL[^0-9\n]{0,12})[^0-9\n]{0,10}(\d{1,2})\s*(?:층|F\b|FL\b)?',
      caseSensitive: false,
    ).firstMatch(corpus) ??
        RegExp(r'\b(\d{1,2})\s*(?:층|F\b|FL\b)', caseSensitive: false).firstMatch(corpus);
    if (floorMatch != null) {
      final f = int.tryParse(floorMatch.group(1)!);
      if (f != null && f >= 1 && f <= (maxFloor ?? 60)) {
        floor = f;
        detected.add(AutoFilledField(
          key: 'floor',
          label: tr('Install floor', '설치 층'),
          value: '${f}F',
        ));
      }
    }

    // --- Name ---
    String? name;
    final nameMatch = RegExp(
      r'(?:장비명|품명|모델명?|MODEL|NAME|EQUIPMENT|ITEM)\s*[:=]\s*([^\n]+)',
      caseSensitive: false,
    ).firstMatch(corpus);
    if (nameMatch != null) {
      name = nameMatch.group(1)!.trim();
    } else {
      for (final line in corpus.split('\n')) {
        final t = line.trim();
        if (t.isEmpty) continue;
        if (RegExp(r'[A-Za-z가-힣]{2,}').hasMatch(t)) {
          name = t.replaceAll(RegExp(r'\s{2,}'), ' ');
          break;
        }
      }
    }
    if (name != null) {
      name = name.length > 40 ? '${name.substring(0, 40)}…' : name;
      detected.add(AutoFilledField(key: 'name', label: tr('Name', '이름'), value: name));
    }

    // --- Impact & catalog fallback ---
    double? impact;
    String? category;
    _EquipKeyword? kw;
    for (final k in _keywords) {
      if (k.pattern.hasMatch(corpus)) {
        kw = k;
        break;
      }
    }
    if (_moving.hasMatch(corpus)) {
      impact = 1.35;
    } else if (_vibration.hasMatch(corpus)) {
      impact = 1.25;
    } else if (kw != null) {
      impact = kw.impact;
    }
    if (kw != null) {
      final preset = PlacedObjectPresets.catalog.firstWhere((p) => p.id == kw!.presetId);
      category = preset.category;
      if (weightKg == null) {
        weightKg = preset.weightKg;
        detected.add(AutoFilledField(
          key: 'weight',
          label: tr('Weight (typical)', '무게 (일반 제품 기준)'),
          value: '${_fmtKg(preset.weightKg)} kg',
        ));
      }
      if (w == null || d == null) {
        w = preset.widthM;
        d = preset.depthM;
        detected.add(AutoFilledField(
          key: 'size',
          label: tr('Footprint (typical)', '바닥 크기 (일반 제품 기준)'),
          value: '${_fmt(w, 2)} × ${_fmt(d, 2)} m',
        ));
      }
      h ??= preset.heightM;
    }
    if (impact != null) {
      detected.add(AutoFilledField(
        key: 'impact',
        label: tr('Vibration / moving factor', '진동·주행 할증'),
        value: '×${impact.toStringAsFixed(2)}',
      ));
    }

    return EquipmentAutoFillResult(
      name: name,
      category: category,
      weightKg: weightKg,
      widthM: w,
      depthM: d,
      heightM: h,
      impactFactor: impact,
      floor: floor,
      detected: detected,
    );
  }

  /// Parses an equipment schedule (one item per line). Lines without a
  /// recognizable weight are skipped. Items are spread over the floor plate.
  static List<PlacedObjectSpec> parseSchedule(
    String text, {
    required BuildingConfig config,
    int defaultFloor = 1,
  }) {
    final out = <PlacedObjectSpec>[];
    final lines = text.replaceAll('\r', '').split('\n');
    int idx = 0;
    for (final line in lines) {
      final t = line.trim();
      if (t.isEmpty) continue;
      if (!RegExp(
        r'\d\s*(?:kgf|kg|tons?|tonnes?|t\b|톤|lbs?|kN)(?!\s*(?:/|·|\*)\s*m)',
        caseSensitive: false,
      ).hasMatch(t)) {
        continue;
      }
      final r = parse(t, maxFloor: config.stories);
      if (r.weightKg == null) continue;
      idx++;
      final base = PlacedObjectSpec(
        id: 'MY-${DateTime.now().microsecondsSinceEpoch % 100000}-$idx',
        name: tr('Equipment $idx', '장비 $idx'),
        category: tr('My equipment', '내 장비'),
        floor: defaultFloor.clamp(1, config.stories),
        xM: 0,
        yM: 0,
        widthM: 1.2,
        depthM: 1.0,
        weightKg: r.weightKg!,
      );
      var obj = r.applyTo(base, maxFloor: config.stories);
      // Keep the leading tag + description as name (strip numbers/units).
      final cleaned = t
          .replaceAll(RegExp(r'(\d{1,3}(?:,\d{3})+|\d+(?:\.\d+)?)\s*(kgf|kg|tons?|t\b|톤|lbs?|kN|mm|cm|m)?', caseSensitive: false), ' ')
          .replaceAll(RegExp(r'[xX×*]'), ' ')
          .replaceAll(RegExp(r'\b(F|FL)\b|층'), ' ')
          .replaceAll(RegExp(r'\s{2,}'), ' ')
          .trim();
      if (cleaned.isNotEmpty) {
        obj = obj.copyWith(name: cleaned.length > 32 ? cleaned.substring(0, 32) : cleaned);
      }
      out.add(obj);
    }
    // Spread along the floor diagonal / grid so they don't overlap.
    final n = out.length;
    final cols = math.max(1, math.sqrt(n).ceil());
    final rows = math.max(1, (n / cols).ceil());
    for (int i = 0; i < n; i++) {
      final cx = (i % cols + 0.5) / cols * config.totalWidthX;
      final cy = (i ~/ cols + 0.5) / rows * config.totalDepthY;
      final o = out[i];
      out[i] = o.copyWith(
        widthM: o.widthM.clamp(0.2, config.totalWidthX),
        depthM: o.depthM.clamp(0.2, config.totalDepthY),
        xM: double.parse(cx.toStringAsFixed(2)),
        yM: double.parse(cy.toStringAsFixed(2)),
      );
    }
    return out;
  }
}

// ---------------------------------------------------------------------------
// 3. Plain-language load explanation for a placed object
// ---------------------------------------------------------------------------

enum EasyExplainKind { weight, pressure, path, punching, deflection, verdict }

class EasyExplainStep {
  final EasyExplainKind kind;
  final String title;
  final String body;
  final double? ratio; // 0..1+ usage, null if not a ratio step

  const EasyExplainStep({
    required this.kind,
    required this.title,
    required this.body,
    this.ratio,
  });
}

class EasyLoadExplanation {
  final PlacedObjectSpec object;
  final SimpleSafetyGrade grade;
  final String headline;
  final String oneLine;
  final double governingRatio;
  final double allowableMaxWeightKg;
  final int nearestColumnSharePercent;
  final double contactPressureKgM2;
  final double designFloorLoadKgM2;
  final List<EasyExplainStep> steps;
  final List<String> tips;

  const EasyLoadExplanation({
    required this.object,
    required this.grade,
    required this.headline,
    required this.oneLine,
    required this.governingRatio,
    required this.allowableMaxWeightKg,
    this.nearestColumnSharePercent = 25,
    this.contactPressureKgM2 = 0.0,
    this.designFloorLoadKgM2 = 255.0,
    required this.steps,
    required this.tips,
  });

  /// Plain text version (for copy / share / reports).
  String toPlainText() {
    final b = StringBuffer()
      ..writeln(headline)
      ..writeln(oneLine)
      ..writeln();
    for (int i = 0; i < steps.length; i++) {
      b.writeln('${i + 1}. ${steps[i].title}');
      b.writeln('   ${steps[i].body}');
    }
    if (tips.isNotEmpty) {
      b.writeln();
      for (final t in tips) {
        b.writeln('• $t');
      }
    }
    return b.toString();
  }
}

class EasyLoadExplainer {
  static const double _carKg = 1500.0;
  static const double _personKg = 70.0;

  static SimpleSafetyGrade gradeFor(double ratio) {
    if (ratio > 1.0) return SimpleSafetyGrade.danger;
    if (ratio >= 0.80) return SimpleSafetyGrade.caution;
    return SimpleSafetyGrade.safe;
  }

  static String _pct(double r) => '${(r * 100).toStringAsFixed(0)}%';

  static String _cupAnalogy(double r) {
    if (r > 1.0) {
      return tr('like a cup that is overflowing', '물컵이 넘친 상태');
    }
    if (r >= 0.8) return tr('like a cup filled to the brim', '물컵이 거의 가득 찬 상태');
    if (r >= 0.5) return tr('like a half-full cup', '물컵이 절반쯤 찬 상태');
    return tr('like a cup with plenty of room left', '물컵에 여유가 많은 상태');
  }

  static EasyLoadExplanation explain({
    required ObjectThresholdAssessment assessment,
    required BuildingConfig config,
  }) {
    final a = assessment;
    final o = a.object;
    final grade = gradeFor(a.governingRatio);
    final effKg = o.effectiveWeightKg;
    final cars = effKg / _carKg;
    final people = (effKg / _personKg).round();
    final designKgM2 = config.liveLoadKNm2 * 1000.0 / 9.80665;
    final pressureKgM2 = o.contactPressureKgfM2;
    final pressureTimes = pressureKgM2 / math.max(designKgM2, 1.0);

    // Compute exact tributary load split across surrounding beams & corner columns
    final transfers = SmartBuildingEstimator.computeLoadPathTransfers(
      config.copyWith(placedObjects: [o]),
    );
    int xBeamPct = 50;
    int yBeamPct = 50;
    int nearColPct = 25;
    double nearColKg = effKg * 0.25;
    if (transfers.isNotEmpty) {
      final t = transfers.first;
      xBeamPct = ((t.shareBeamY0 + t.shareBeamY1) * 100).round().clamp(0, 100);
      yBeamPct = (100 - xBeamPct).clamp(0, 100);
      if (t.cornerColumnShares.isNotEmpty) {
        final nearColShare = t.cornerColumnShares.reduce(math.max);
        nearColPct = (nearColShare * 100).round().clamp(0, 100);
        nearColKg = nearColShare * effKg;
      }
    }

    final steps = <EasyExplainStep>[];

    // 1. Weight
    final impactNote = o.dynamicImpactFactor > 1.001
        ? tr(
            ' Because it vibrates or moves, we add ×${o.dynamicImpactFactor.toStringAsFixed(2)}, so the building "feels" ${_fmt(effKg / 1000, 2)} t.',
            ' 진동·이동이 있어 ×${o.dynamicImpactFactor.toStringAsFixed(2)}배 할증하면, 건물은 ${_fmt(effKg / 1000, 2)}톤으로 느낍니다.',
          )
        : '';
    steps.add(EasyExplainStep(
      kind: EasyExplainKind.weight,
      title: tr('How heavy is it?', '얼마나 무거운가요?'),
      body: tr(
        '"${o.name}" weighs ${_fmtKg(o.weightKg)} kg (${_fmt(o.weightTon, 2)} t).$impactNote '
            'That is about ${_fmt(cars, 1)} cars or $people adults standing in one spot.',
        '"${o.name}"의 무게는 ${_fmtKg(o.weightKg)}kg(${_fmt(o.weightTon, 2)}톤)입니다.$impactNote '
            '승용차 약 ${_fmt(cars, 1)}대, 성인 약 $people명이 한 자리에 모인 것과 같습니다.',
      ),
    ));

    // 2. Floor pressure
    final pressureAdvice = pressureTimes > 1.0
        ? tr(
            ' A steel spreader plate that doubles the contact area halves this pressure.',
            ' 철판(분산판)을 깔아 접촉 면적을 2배로 넓히면 이 압력은 절반으로 줄어듭니다.',
          )
        : '';
    steps.add(EasyExplainStep(
      kind: EasyExplainKind.pressure,
      title: tr('How hard does it press on the floor?', '바닥을 얼마나 세게 누르나요?'),
      body: tr(
        'It stands on ${_fmt(o.widthM, 2)} × ${_fmt(o.depthM, 2)} m (${_fmt(o.footprintAreaM2, 2)} m²), pressing ${_fmtKg(pressureKgM2)} kg per m². '
            'This floor was designed for about ${_fmtKg(designKgM2)} kg per m² spread evenly, so the spot under it carries ${_fmt(pressureTimes, 1)}× the everyday design load.$pressureAdvice',
        '바닥 접촉면 ${_fmt(o.widthM, 2)} × ${_fmt(o.depthM, 2)}m(${_fmt(o.footprintAreaM2, 2)}m²)에 1m²당 ${_fmtKg(pressureKgM2)}kg이 누릅니다. '
            '이 층 바닥은 1m²당 약 ${_fmtKg(designKgM2)}kg이 고르게 놓이는 것을 기준으로 설계되어, 장비 아래는 평소 설계하중의 ${_fmt(pressureTimes, 1)}배를 받습니다.$pressureAdvice',
      ),
      ratio: a.slabStressRatio,
    ));

    // 3. Load path (with exact tributary beam/column % split)
    steps.add(EasyExplainStep(
      kind: EasyExplainKind.path,
      title: tr('Where does the weight go?', '무게는 어디로 전달되나요?'),
      body: tr(
        '100% lands on ${o.floor}F slab → splits across surrounding beams (X-beams $xBeamPct% / Y-beams $yBeamPct%; beam ${a.supportingBeamTag}: ${_pct(a.supportingBeamRatioBefore)} → ${_pct(a.supportingBeamRatioAfter)} used) → 4 corner columns (nearest ${a.supportingColumnTag} takes $nearColPct% ≈ ${_fmtKg(nearColKg)} kg; ${_pct(a.supportingColumnRatioBefore)} → ${_pct(a.supportingColumnRatioAfter)} used) → foundation.',
        '무게 100%가 ${o.floor}층 슬래브를 거쳐 주변 보로 나뉘고(X방향 보 $xBeamPct% / Y방향 보 $yBeamPct%, 주요 보 ${a.supportingBeamTag} 사용률 ${_pct(a.supportingBeamRatioBefore)} → ${_pct(a.supportingBeamRatioAfter)}) → 모서리 4개 기둥으로 모입니다(가장 가까운 기둥 ${a.supportingColumnTag}이 $nearColPct% ≈ ${_fmtKg(nearColKg)}kg 담당, 사용률 ${_pct(a.supportingColumnRatioBefore)} → ${_pct(a.supportingColumnRatioAfter)}) → 기초로 전달됩니다.',
      ),
      ratio: math.max(a.supportingBeamRatioAfter, a.supportingColumnRatioAfter),
    ));

    // 4. Punching
    steps.add(EasyExplainStep(
      kind: EasyExplainKind.punching,
      title: tr('Could it punch through the slab?', '바닥을 뚫고 내려갈 위험은?'),
      body: tr(
        'The "punching" force that tries to push the equipment through the slab is ${_pct(a.punchingShearRatio)} of the slab\'s limit — ${_cupAnalogy(a.punchingShearRatio)}.',
        '장비가 바닥을 뚫고 내려가려는 힘(펀칭)은 바닥 한계의 ${_pct(a.punchingShearRatio)}입니다 — ${_cupAnalogy(a.punchingShearRatio)}입니다.',
      ),
      ratio: a.punchingShearRatio,
    ));

    // 5. Deflection
    steps.add(EasyExplainStep(
      kind: EasyExplainKind.deflection,
      title: tr('Will the floor sag?', '바닥이 처지지 않을까요?'),
      body: tr(
        'Floor sag after placement is ${_pct(a.deflectionRatioAfter)} of the allowed limit.',
        '배치 후 바닥 처짐은 허용 한계의 ${_pct(a.deflectionRatioAfter)}입니다.',
      ),
      ratio: a.deflectionRatioAfter,
    ));

    // 6. Verdict
    final extraKg = a.additionalAllowableKg;
    final verdictBody = a.isOverThreshold
        ? tr(
            'The weakest point (${a.governingFactorLabel}) is at ${_pct(a.governingRatio)} — over the limit. At this spot the floor can safely hold about ${_fmtKg(a.allowableMaxWeightKg)} kg, so it is ${_fmtKg(-extraKg)} kg too heavy.',
            '가장 약한 지점(${a.governingFactorLabel})이 한계의 ${_pct(a.governingRatio)}로 초과입니다. 이 위치는 약 ${_fmtKg(a.allowableMaxWeightKg)}kg까지 안전하므로 ${_fmtKg(-extraKg)}kg 무겁습니다.',
          )
        : tr(
            'The weakest point (${a.governingFactorLabel}) is at ${_pct(a.governingRatio)} of the limit. At this spot you could place up to about ${_fmtKg(a.allowableMaxWeightKg)} kg (${_fmtKg(math.max(0, extraKg))} kg more).',
            '가장 약한 지점(${a.governingFactorLabel})이 한계의 ${_pct(a.governingRatio)}입니다. 이 위치에는 약 ${_fmtKg(a.allowableMaxWeightKg)}kg까지 올릴 수 있습니다 (${_fmtKg(math.max(0, extraKg))}kg 여유).',
          );
    steps.add(EasyExplainStep(
      kind: EasyExplainKind.verdict,
      title: tr('Bottom line', '결론'),
      body: verdictBody,
      ratio: a.governingRatio,
    ));

    final tips = <String>[];
    if (grade != SimpleSafetyGrade.safe) {
      tips.add(tr(
        'Move it closer to a column — columns carry weight straight down.',
        '기둥 가까이로 옮기세요 — 기둥은 무게를 곧바로 아래로 전달합니다.',
      ));
      tips.add(tr(
        'Put a steel spreader plate under it to widen the contact area.',
        '장비 밑에 철판(분산판)을 깔아 누르는 면적을 넓히세요.',
      ));
      tips.add(tr(
        'Or choose a lower floor / ask a structural engineer for reinforcement.',
        '또는 더 낮은 층을 선택하거나 구조기술사에게 보강을 의뢰하세요.',
      ));
    } else {
      tips.add(tr(
        'Safe here. Keep the same spot when installing and avoid stacking extra items on top.',
        '이 위치는 안전합니다. 설치 시 같은 위치를 유지하고 위에 추가 적재는 피하세요.',
      ));
    }

    final headline = switch (grade) {
      SimpleSafetyGrade.safe => tr(
          '✅ "${o.name}" is safe on ${o.floor}F',
          '✅ "${o.name}" — ${o.floor}층에 안전하게 놓을 수 있습니다',
        ),
      SimpleSafetyGrade.caution => tr(
          '⚠️ "${o.name}" is close to the limit on ${o.floor}F',
          '⚠️ "${o.name}" — ${o.floor}층 한계에 가깝습니다',
        ),
      SimpleSafetyGrade.danger => tr(
          '⛔ "${o.name}" is too heavy for this spot on ${o.floor}F',
          '⛔ "${o.name}" — ${o.floor}층 이 위치에는 너무 무겁습니다',
        ),
    };
    final oneLine = tr(
      'Uses ${_pct(a.governingRatio)} of the structure\'s safe capacity at this spot (${_cupAnalogy(a.governingRatio)}).',
      '이 위치에서 구조물 안전 용량의 ${_pct(a.governingRatio)}를 사용합니다 (${_cupAnalogy(a.governingRatio)}).',
    );

    return EasyLoadExplanation(
      object: o,
      grade: grade,
      headline: headline,
      oneLine: oneLine,
      governingRatio: a.governingRatio,
      allowableMaxWeightKg: a.allowableMaxWeightKg,
      nearestColumnSharePercent: nearColPct,
      contactPressureKgM2: pressureKgM2,
      designFloorLoadKgM2: designKgM2,
      steps: steps,
      tips: tips,
    );
  }

  /// Convenience: nearest column-adjacent position for "Move next to column".
  static PlacedObjectSpec snapNextToColumn(BuildingConfig cfg, PlacedObjectSpec o) {
    final (cx, cy) = ObjectPlacementAnalyzer.nearestColumnPosition(
      cfg,
      o.xM,
      o.yM,
      o.widthM,
      o.depthM,
    );
    // Offset so the footprint sits beside (not on top of) the column.
    final offX = o.widthM * 0.5 + 0.35;
    final x = (cx + offX <= cfg.totalWidthX - o.widthM * 0.5) ? cx + offX : cx - offX;
    return o.copyWith(
      xM: double.parse(x.clamp(o.widthM * 0.5, cfg.totalWidthX - o.widthM * 0.5).toStringAsFixed(2)),
      yM: double.parse(cy.clamp(o.depthM * 0.5, cfg.totalDepthY - o.depthM * 0.5).toStringAsFixed(2)),
    );
  }
}
