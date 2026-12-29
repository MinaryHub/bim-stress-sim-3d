import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/app_l10n.dart';
import '../engine/dxf_importer.dart';
import '../engine/file_loader.dart';
import '../engine/ifc_importer.dart';
import '../engine/smart_input_autofill.dart';
import '../models/structural_models.dart';
import '../theme/ui_tokens.dart';

String _fmtIntKg(double kg) {
  final s = kg.round().toString();
  final buf = StringBuffer();
  for (int i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return buf.toString();
}

InputDecoration _compactFieldDecoration({
  required String label,
  String? suffixText,
  String? helperText,
  bool autoFilled = false,
}) {
  final borderColor = autoFilled
      ? UiTokens.safe.withValues(alpha: 0.55)
      : UiTokens.borderHairline;
  return InputDecoration(
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    labelText: label,
    labelStyle: TextStyle(
      color: autoFilled ? UiTokens.safeText : UiTokens.textSecondary,
      fontSize: 10.5,
    ),
    suffixText: suffixText,
    suffixStyle: const TextStyle(color: UiTokens.textMuted, fontSize: 10.5),
    helperText: helperText,
    helperStyle: const TextStyle(color: UiTokens.textMuted, fontSize: 9.5),
    filled: true,
    fillColor: UiTokens.bgCanvas,
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(UiTokens.controlRadius),
      borderSide: BorderSide(color: borderColor),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(UiTokens.controlRadius),
      borderSide: const BorderSide(color: UiTokens.accent, width: 1.2),
    ),
  );
}

// ---------------------------------------------------------------------------
// 1. Auto-Filled Properties Badges Banner
// ---------------------------------------------------------------------------

class AutoFilledBadgesBanner extends StatelessWidget {
  final Key? badgeKey;
  final String title;
  final List<AutoFilledField> fields;
  final VoidCallback? onClear;

  const AutoFilledBadgesBanner({
    super.key,
    this.badgeKey,
    required this.title,
    required this.fields,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    if (fields.isEmpty) return const SizedBox.shrink();
    return Container(
      key: badgeKey,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: UiTokens.safe.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: UiTokens.safe.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                size: 14,
                color: Color(0xFF34D399),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Color(0xFF6EE7B7),
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (onClear != null)
                InkWell(
                  onTap: onClear,
                  child: const Padding(
                    padding: EdgeInsets.all(2),
                    child: Icon(
                      Icons.close_rounded,
                      size: 14,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: fields.map((f) {
              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF0E1D2F),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: const Color(0xFF34D399).withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  '✓ ${f.label}: ${f.value}',
                  style: const TextStyle(
                    color: Color(0xFFE2E8F0),
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 2. Manual Building Physical Conditions Editor
// ---------------------------------------------------------------------------

class BuildingPhysicalEditorCard extends StatefulWidget {
  final BuildingConfig config;
  final ValueChanged<BuildingConfig> onChanged;
  final List<AutoFilledField> autoFilledFields;

  const BuildingPhysicalEditorCard({
    super.key,
    required this.config,
    required this.onChanged,
    this.autoFilledFields = const [],
  });

  @override
  State<BuildingPhysicalEditorCard> createState() =>
      _BuildingPhysicalEditorCardState();
}

class _BuildingPhysicalEditorCardState
    extends State<BuildingPhysicalEditorCard> {
  late final TextEditingController _storiesCtrl;
  late final TextEditingController _storyHtCtrl;
  late final TextEditingController _baysXCtrl;
  late final TextEditingController _spanXCtrl;
  late final TextEditingController _baysYCtrl;
  late final TextEditingController _spanYCtrl;
  late final TextEditingController _slabMmCtrl;
  late final TextEditingController _liveKgM2Ctrl;

  @override
  void initState() {
    super.initState();
    _storiesCtrl = TextEditingController();
    _storyHtCtrl = TextEditingController();
    _baysXCtrl = TextEditingController();
    _spanXCtrl = TextEditingController();
    _baysYCtrl = TextEditingController();
    _spanYCtrl = TextEditingController();
    _slabMmCtrl = TextEditingController();
    _liveKgM2Ctrl = TextEditingController();
    _syncFromConfig(widget.config);
  }

  @override
  void didUpdateWidget(covariant BuildingPhysicalEditorCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.config != widget.config) {
      _syncFromConfig(widget.config);
    }
  }

  void _syncFromConfig(BuildingConfig c) {
    _storiesCtrl.text = '${c.stories}';
    _storyHtCtrl.text = c.storyHeightM.toStringAsFixed(2);
    _baysXCtrl.text = '${c.baysX}';
    _spanXCtrl.text = c.spanXM.toStringAsFixed(1);
    _baysYCtrl.text = '${c.baysY}';
    _spanYCtrl.text = c.spanYM.toStringAsFixed(1);
    _slabMmCtrl.text = c.slabThicknessMm.round().toString();
    _liveKgM2Ctrl.text =
        (c.liveLoadKNm2 * 1000.0 / 9.80665).round().toString();
  }

  @override
  void dispose() {
    _storiesCtrl.dispose();
    _storyHtCtrl.dispose();
    _baysXCtrl.dispose();
    _spanXCtrl.dispose();
    _baysYCtrl.dispose();
    _spanYCtrl.dispose();
    _slabMmCtrl.dispose();
    _liveKgM2Ctrl.dispose();
    super.dispose();
  }

  void _applyValues() {
    final c = widget.config;
    final stories =
        (int.tryParse(_storiesCtrl.text.trim()) ?? c.stories).clamp(1, 30);
    final storyHt =
        (double.tryParse(_storyHtCtrl.text.trim()) ?? c.storyHeightM)
            .clamp(2.4, 9.0);
    final baysX =
        (int.tryParse(_baysXCtrl.text.trim()) ?? c.baysX).clamp(1, 12);
    final spanX =
        (double.tryParse(_spanXCtrl.text.trim()) ?? c.spanXM).clamp(2.5, 18.0);
    final baysY =
        (int.tryParse(_baysYCtrl.text.trim()) ?? c.baysY).clamp(1, 12);
    final spanY =
        (double.tryParse(_spanYCtrl.text.trim()) ?? c.spanYM).clamp(2.5, 18.0);
    final slabMm =
        (double.tryParse(_slabMmCtrl.text.trim()) ?? c.slabThicknessMm)
            .clamp(100.0, 400.0);
    final liveKg = double.tryParse(_liveKgM2Ctrl.text.trim().replaceAll(',', ''));
    final liveKNm2 = liveKg != null
        ? (liveKg * 9.80665 / 1000.0).clamp(1.0, 25.0)
        : c.liveLoadKNm2;

    final nextSpansX = List<double>.filled(baysX, double.parse(spanX.toStringAsFixed(2)));
    final nextSpansY = List<double>.filled(baysY, double.parse(spanY.toStringAsFixed(2)));
    final nextHeights =
        List<double>.filled(stories, double.parse(storyHt.toStringAsFixed(2)));
    final nextTotalW = nextSpansX.fold(0.0, (a, b) => a + b);
    final nextTotalD = nextSpansY.fold(0.0, (a, b) => a + b);

    final clampedObjects = c.placedObjects.map((o) {
      final w = o.widthM.clamp(0.2, nextTotalW);
      final d = o.depthM.clamp(0.2, nextTotalD);
      return o.copyWith(
        floor: o.floor.clamp(1, stories),
        widthM: w,
        depthM: d,
        xM: o.xM.clamp(w * 0.5, math.max(w * 0.5, nextTotalW - w * 0.5)),
        yM: o.yM.clamp(d * 0.5, math.max(d * 0.5, nextTotalD - d * 0.5)),
      );
    }).toList();

    widget.onChanged(
      c.copyWith(
        spansX: nextSpansX,
        spansY: nextSpansY,
        storyHeights: nextHeights,
        slabThicknessMm: slabMm,
        liveLoadKNm2: double.parse(liveKNm2.toStringAsFixed(2)),
        placedObjects: clampedObjects,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.config;
    final autoKeys = widget.autoFilledFields.map((e) => e.key).toSet();
    final colCatalog = SectionSpec.columnCatalog
        .where((s) =>
            c.material.isSteel ? s.shape == SectionShape.hBeam : s.shape == SectionShape.rect)
        .toList();
    final beamCatalog = SectionSpec.beamCatalog
        .where((s) =>
            c.material.isSteel ? s.shape == SectionShape.hBeam : s.shape == SectionShape.rect)
        .toList();

    return Container(
      key: const Key('manualBuildingConditionsCard'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF0B1426),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF28426B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.tune_rounded, size: 14, color: Color(0xFF38BDF8)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tr(
                    'Enter Building Physical Properties Manually',
                    '건물 물리적 조건 직접 입력',
                  ),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('buildingStoriesField'),
                  controller: _storiesCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  onSubmitted: (_) => _applyValues(),
                  decoration: _compactFieldDecoration(
                    label: tr('Stories', '층수'),
                    suffixText: tr('F', '층'),
                    autoFilled: autoKeys.contains('stories'),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  key: const Key('buildingStoryHeightField'),
                  controller: _storyHtCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  onSubmitted: (_) => _applyValues(),
                  decoration: _compactFieldDecoration(
                    label: tr('Story Ht', '층고'),
                    suffixText: 'm',
                    autoFilled: autoKeys.contains('storyHeight'),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('buildingBaysXField'),
                  controller: _baysXCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  onSubmitted: (_) => _applyValues(),
                  decoration: _compactFieldDecoration(
                    label: tr('X Bays', '가로 칸수'),
                    autoFilled: autoKeys.contains('spanX'),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  key: const Key('buildingSpanXField'),
                  controller: _spanXCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  onSubmitted: (_) => _applyValues(),
                  decoration: _compactFieldDecoration(
                    label: tr('X Span', '가로 기둥간격'),
                    suffixText: 'm',
                    autoFilled: autoKeys.contains('spanX'),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('buildingBaysYField'),
                  controller: _baysYCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  onSubmitted: (_) => _applyValues(),
                  decoration: _compactFieldDecoration(
                    label: tr('Y Bays', '세로 칸수'),
                    autoFilled: autoKeys.contains('spanY'),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  key: const Key('buildingSpanYField'),
                  controller: _spanYCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  onSubmitted: (_) => _applyValues(),
                  decoration: _compactFieldDecoration(
                    label: tr('Y Span', '세로 기둥간격'),
                    suffixText: 'm',
                    autoFilled: autoKeys.contains('spanY'),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('buildingSlabMmField'),
                  controller: _slabMmCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  onSubmitted: (_) => _applyValues(),
                  decoration: _compactFieldDecoration(
                    label: tr('Slab Thk', '바닥 두께'),
                    suffixText: 'mm',
                    autoFilled: autoKeys.contains('slab'),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  key: const Key('buildingLiveLoadKgField'),
                  controller: _liveKgM2Ctrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  onSubmitted: (_) => _applyValues(),
                  decoration: _compactFieldDecoration(
                    label: tr('Floor Load', '바닥 설계하중'),
                    suffixText: 'kg/m²',
                    helperText: '≈ ${c.liveLoadKNm2.toStringAsFixed(1)} kN/m²',
                    autoFilled: autoKeys.contains('liveLoad'),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            tr('Building Use:', '건물 용도:'),
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: OccupancyType.values.map((o) {
              final sel = c.occupancy == o;
              return ChoiceChip(
                visualDensity: VisualDensity.compact,
                label: Text(
                  '${o.label} (${o.defaultLiveLoadKNm2.toStringAsFixed(1)})',
                  style: const TextStyle(fontSize: 10),
                ),
                selected: sel,
                selectedColor: const Color(0xFF34D399),
                labelStyle: TextStyle(
                  color: sel ? const Color(0xFF0A0F1C) : const Color(0xFFE2E8F0),
                  fontWeight: sel ? FontWeight.w800 : FontWeight.w500,
                ),
                onSelected: (_) => widget.onChanged(
                  c.copyWith(
                    occupancy: o,
                    liveLoadKNm2: o.defaultLiveLoadKNm2,
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 7),
          Text(
            tr('Structure & Material:', '구조 형식 · 재료 강도:'),
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: MaterialSpec.catalog.map((m) {
              final sel = c.material.code == m.code;
              return ChoiceChip(
                visualDensity: VisualDensity.compact,
                label: Text(
                  m.code.replaceFirst('CONC-', ''),
                  style: const TextStyle(fontSize: 10),
                ),
                selected: sel,
                selectedColor: const Color(0xFF38BDF8),
                labelStyle: TextStyle(
                  color: sel ? const Color(0xFF0A0F1C) : const Color(0xFFE2E8F0),
                  fontWeight: sel ? FontWeight.w800 : FontWeight.w500,
                ),
                onSelected: (_) {
                  final nextSystem =
                      m.isSteel ? StructuralSystem.steel : StructuralSystem.rc;
                  final nextCol = m.isSteel &&
                          c.columnSection.shape == SectionShape.rect
                      ? SectionSpec.columnByCode('H-400x400x13x21')
                      : (!m.isSteel &&
                              c.columnSection.shape == SectionShape.hBeam
                          ? SectionSpec.columnByCode('C-600x600')
                          : c.columnSection);
                  final nextBeam = m.isSteel &&
                          c.beamXSection.shape == SectionShape.rect
                      ? SectionSpec.beamByCode('H-500x200x10x16')
                      : (!m.isSteel &&
                              c.beamXSection.shape == SectionShape.hBeam
                          ? SectionSpec.beamByCode('G-400x650')
                          : c.beamXSection);
                  widget.onChanged(
                    c.copyWith(
                      material: m,
                      system: nextSystem,
                      columnSection: nextCol,
                      beamXSection: nextBeam,
                      beamYSection: nextBeam,
                    ),
                  );
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 7),
          Text(
            tr('Column & Beam Sections:', '기둥 · 보 규격:'),
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: colCatalog.map((col) {
              final sel = c.columnSection.code == col.code;
              return ChoiceChip(
                visualDensity: VisualDensity.compact,
                label: Text(col.code, style: const TextStyle(fontSize: 9.5)),
                selected: sel,
                selectedColor: const Color(0xFFA78BFA),
                labelStyle: TextStyle(
                  color: sel ? const Color(0xFF0A0F1C) : const Color(0xFFE2E8F0),
                  fontWeight: sel ? FontWeight.w800 : FontWeight.w500,
                ),
                onSelected: (_) =>
                    widget.onChanged(c.copyWith(columnSection: col)),
              );
            }).toList(),
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: beamCatalog.map((b) {
              final sel = c.beamXSection.code == b.code;
              return ChoiceChip(
                visualDensity: VisualDensity.compact,
                label: Text(b.code, style: const TextStyle(fontSize: 9.5)),
                selected: sel,
                selectedColor: const Color(0xFFF59E0B),
                labelStyle: TextStyle(
                  color: sel ? const Color(0xFF0A0F1C) : const Color(0xFFE2E8F0),
                  fontWeight: sel ? FontWeight.w800 : FontWeight.w500,
                ),
                onSelected: (_) => widget.onChanged(
                  c.copyWith(beamXSection: b, beamYSection: b),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const Key('applyManualBuildingButton'),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                backgroundColor: const Color(0xFF0EA5E9),
                foregroundColor: Colors.white,
              ),
              onPressed: _applyValues,
              icon: const Icon(Icons.check_circle_outline_rounded, size: 15),
              label: Text(
                tr('Apply Building Conditions', '건물 물리조건 적용'),
                style:
                    const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 3. Building Drawing Auto-Fill Dialog
// ---------------------------------------------------------------------------

Future<
    ({
      BuildingAutoFillResult? autoFill,
      Uint8List? imageBytes,
      String? fileName,
    })?> showBuildingDrawingAutoFillDialog(
  BuildContext context, {
  required BuildingConfig baseConfig,
}) async {
  final ctrl = TextEditingController(
    text: BuildingDrawingAutoFill.sampleGeneralNotes,
  );
  String sourceName = 'structural_notes.txt';
  String ext = '';
  Uint8List? pickedImage;
  String? pickerHint;
  String mode = 'notes';

  final res = await showDialog<
      ({
        BuildingAutoFillResult? autoFill,
        Uint8List? imageBytes,
        String? fileName,
      })>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlgState) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        insetPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
        title: Row(
          children: [
            const Icon(
              Icons.architecture_rounded,
              size: 18,
              color: Color(0xFF38BDF8),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                tr(
                  'Upload Building Drawing / Auto-Fill Specs',
                  '건물 도면 업로드 / 물리조건 자동 입력',
                ),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr(
                    'Pick a CAD/BIM/PDF/image file or paste blueprint notes. Stories, spans, slab, materials, and floor design loads will be filled in automatically.',
                    '도면 파일(PDF/DXF/IFC/MGT/이미지)을 올리거나 도면 주석·일람표 문구를 붙여넣으면 층수·스팬·슬래브·재료·바닥 하중이 자동 입력됩니다.',
                  ),
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 11,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const Key('dialogPickBuildingFileButton'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF38BDF8),
                    side: const BorderSide(color: Color(0xFF38BDF8)),
                  ),
                  onPressed: () async {
                    final picked = await pickBlueprintFileNative();
                    if (picked == null) {
                      setDlgState(() {
                        pickerHint = tr(
                          'No file selected — you can paste drawing text or use a sample below.',
                          '선택된 파일이 없습니다. 아래에 도면 내용을 붙여넣거나 샘플을 바로 적용해 보세요.',
                        );
                      });
                      return;
                    }
                    if (picked.isImage || picked.isPdf) {
                      pickedImage = picked.imageBytes;
                      sourceName = picked.name;
                      ext = picked.extension;
                      final extracted = BuildingDrawingAutoFill.fromBytesOrText(
                        bytes: picked.rawBytes,
                        text: picked.textContent,
                        base: baseConfig,
                        sourceName: picked.name,
                        extension: picked.extension,
                      );
                      if (!ctx.mounted) return;
                      Navigator.of(ctx).pop((
                        autoFill: extracted,
                        imageBytes: picked.imageBytes,
                        fileName: picked.name,
                      ));
                      return;
                    }
                    setDlgState(() {
                      sourceName = picked.name;
                      ext = picked.extension;
                      ctrl.text = picked.textContent ?? '';
                      pickerHint = tr(
                        'Loaded "${picked.name}". Tap "Auto-Fill Building" below.',
                        '"${picked.name}" 파일을 불러왔습니다. 아래 [건물 자동 입력]을 누르세요.',
                      );
                    });
                  },
                  icon: const Icon(Icons.upload_file_rounded, size: 16),
                  label: Text(
                    tr(
                      'Upload File (PDF / DXF / IFC / MGT / Image)',
                      '파일 선택 (PDF / DXF / IFC / MGT / 이미지)',
                    ),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
                if (pickerHint != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    pickerHint!,
                    style: const TextStyle(
                      color: Color(0xFF6EE7B7),
                      fontSize: 10.5,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      key: const Key('sampleBuildingNotesChip'),
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        tr('General Notes (S-001)', '구조 일반사항 (S-001)'),
                        style: const TextStyle(fontSize: 10.5),
                      ),
                      selected: mode == 'notes',
                      onSelected: (_) => setDlgState(() {
                        mode = 'notes';
                        ext = '';
                        sourceName = 'structural_notes.txt';
                        ctrl.text = BuildingDrawingAutoFill.sampleGeneralNotes;
                      }),
                    ),
                    ChoiceChip(
                      key: const Key('sampleNotesWithScheduleChip'),
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        tr('Notes + Equip Schedule', '일반사항 + 장비 일람표'),
                        style: const TextStyle(fontSize: 10.5),
                      ),
                      selected: mode == 'notes_sched',
                      onSelected: (_) => setDlgState(() {
                        mode = 'notes_sched';
                        ext = '';
                        sourceName = 'plan_and_schedule.txt';
                        ctrl.text =
                            '${BuildingDrawingAutoFill.sampleGeneralNotes}\n${EquipmentSpecAutoFill.sampleSchedule}';
                      }),
                    ),
                    ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: const Text('2D CAD .dxf', style: TextStyle(fontSize: 10.5)),
                      selected: mode == 'dxf',
                      onSelected: (_) => setDlgState(() {
                        mode = 'dxf';
                        ext = 'dxf';
                        sourceName = 'sample_blueprint.dxf';
                        ctrl.text = DxfPlanImporter.sampleKoreanBlueprintDxf;
                      }),
                    ),
                    ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: const Text('openBIM .ifc', style: TextStyle(fontSize: 10.5)),
                      selected: mode == 'ifc',
                      onSelected: (_) => setDlgState(() {
                        mode = 'ifc';
                        ext = 'ifc';
                        sourceName = 'sample_bim.ifc';
                        ctrl.text = Ifc43Importer.sampleKoreanIfc43;
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('drawingAutoFillTextField'),
                  controller: ctrl,
                  maxLines: 7,
                  style: const TextStyle(
                    color: Color(0xFFE2E8F0),
                    fontSize: 11,
                    fontFamily: 'monospace',
                  ),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: const Color(0xFF0A1020),
                    border: const OutlineInputBorder(),
                    hintText: tr(
                      'Paste drawing general notes, PDF text, or CAD file contents...',
                      '도면 일반사항, PDF 문구 또는 DXF/IFC 텍스트를 붙여넣으세요...',
                    ),
                    hintStyle: const TextStyle(
                      color: Color(0xFF64748B),
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(tr('Cancel', '취소')),
          ),
          FilledButton.icon(
            key: const Key('confirmDrawingAutoFillButton'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF0EA5E9),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              final auto = BuildingDrawingAutoFill.fromText(
                ctrl.text,
                base: baseConfig,
                sourceName: sourceName,
                extension: ext,
              );
              Navigator.of(ctx).pop((
                autoFill: auto,
                imageBytes: pickedImage,
                fileName: pickedImage != null ? sourceName : null,
              ));
            },
            icon: const Icon(Icons.auto_awesome_rounded, size: 15),
            label: Text(tr('Auto-Fill Building', '건물 자동 입력')),
          ),
        ],
      ),
    ),
  );

  ctrl.dispose();
  return res;
}

// ---------------------------------------------------------------------------
// 4. Manual Equipment / Object Physical Conditions Editor
// ---------------------------------------------------------------------------

class EquipmentPhysicalEditorCard extends StatefulWidget {
  final BuildingConfig config;
  final PlacedObjectSpec object;
  final ValueChanged<PlacedObjectSpec> onChanged;
  final List<AutoFilledField> autoFilledFields;
  final (double xM, double yM)? bestSafeSpot;
  final VoidCallback? onSnapNearColumn;

  const EquipmentPhysicalEditorCard({
    super.key,
    required this.config,
    required this.object,
    required this.onChanged,
    this.autoFilledFields = const [],
    this.bestSafeSpot,
    this.onSnapNearColumn,
  });

  @override
  State<EquipmentPhysicalEditorCard> createState() =>
      _EquipmentPhysicalEditorCardState();
}

class _EquipmentPhysicalEditorCardState
    extends State<EquipmentPhysicalEditorCard> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _weightCtrl;
  late final TextEditingController _widthCtrl;
  late final TextEditingController _depthCtrl;
  late final TextEditingController _heightCtrl;
  late final TextEditingController _posXCtrl;
  late final TextEditingController _posYCtrl;
  bool _weightInTons = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController();
    _weightCtrl = TextEditingController();
    _widthCtrl = TextEditingController();
    _depthCtrl = TextEditingController();
    _heightCtrl = TextEditingController();
    _posXCtrl = TextEditingController();
    _posYCtrl = TextEditingController();
    _syncFromObject(widget.object);
  }

  @override
  void didUpdateWidget(covariant EquipmentPhysicalEditorCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.object != widget.object) {
      _syncFromObject(widget.object);
    }
  }

  void _syncFromObject(PlacedObjectSpec o) {
    _nameCtrl.text = o.name;
    _weightCtrl.text = _weightInTons
        ? o.weightTon.toStringAsFixed(2)
        : o.weightKg.round().toString();
    _widthCtrl.text = o.widthM.toStringAsFixed(2);
    _depthCtrl.text = o.depthM.toStringAsFixed(2);
    _heightCtrl.text = o.heightM.toStringAsFixed(2);
    _posXCtrl.text = o.xM.toStringAsFixed(2);
    _posYCtrl.text = o.yM.toStringAsFixed(2);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _weightCtrl.dispose();
    _widthCtrl.dispose();
    _depthCtrl.dispose();
    _heightCtrl.dispose();
    _posXCtrl.dispose();
    _posYCtrl.dispose();
    super.dispose();
  }

  void _applyValues() {
    final o = widget.object;
    final c = widget.config;
    final name = _nameCtrl.text.trim().isEmpty ? o.name : _nameCtrl.text.trim();
    final rawW =
        double.tryParse(_weightCtrl.text.trim().replaceAll(',', ''));
    final weightKg = rawW != null
        ? (_weightInTons ? rawW * 1000.0 : rawW).clamp(5.0, 100000.0)
        : o.weightKg;
    final widthM = (double.tryParse(_widthCtrl.text.trim()) ?? o.widthM)
        .clamp(0.2, math.max(0.4, c.totalWidthX));
    final depthM = (double.tryParse(_depthCtrl.text.trim()) ?? o.depthM)
        .clamp(0.2, math.max(0.4, c.totalDepthY));
    final heightM =
        (double.tryParse(_heightCtrl.text.trim()) ?? o.heightM).clamp(0.1, 8.0);
    final xM = (double.tryParse(_posXCtrl.text.trim()) ?? o.xM)
        .clamp(widthM * 0.5, math.max(widthM * 0.5, c.totalWidthX - widthM * 0.5));
    final yM = (double.tryParse(_posYCtrl.text.trim()) ?? o.yM)
        .clamp(depthM * 0.5, math.max(depthM * 0.5, c.totalDepthY - depthM * 0.5));

    widget.onChanged(
      o.copyWith(
        name: name,
        weightKg: double.parse(weightKg.toStringAsFixed(1)),
        widthM: double.parse(widthM.toStringAsFixed(2)),
        depthM: double.parse(depthM.toStringAsFixed(2)),
        heightM: double.parse(heightM.toStringAsFixed(2)),
        xM: double.parse(xM.toStringAsFixed(2)),
        yM: double.parse(yM.toStringAsFixed(2)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.object;
    final c = widget.config;
    final autoKeys = widget.autoFilledFields.map((e) => e.key).toSet();
    final impactChoices = <(double, String)>[
      (1.0, tr('Static 1.0×', '정적 1.0×')),
      (1.25, tr('Vib 1.25×', '진동 1.25×')),
      (1.35, tr('Move 1.35×', '이동 1.35×')),
    ];

    return Container(
      key: const Key('manualEquipmentConditionsCard'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF0B1426),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFA78BFA).withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.edit_note_rounded, size: 15, color: Color(0xFFA78BFA)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tr(
                    'Enter Equipment / Object Properties Manually',
                    '물건·장비 물리적 조건 직접 입력',
                  ),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('equipNameField'),
            controller: _nameCtrl,
            style: const TextStyle(color: Colors.white, fontSize: 12),
            onSubmitted: (_) => _applyValues(),
            decoration: _compactFieldDecoration(
              label: tr('Item / Equipment Name', '물건·장비 이름'),
              autoFilled: autoKeys.contains('name'),
            ),
          ),
          const SizedBox(height: 7),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  key: const Key('equipWeightKgField'),
                  controller: _weightCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  onSubmitted: (_) => _applyValues(),
                  decoration: _compactFieldDecoration(
                    label: _weightInTons
                        ? tr('Weight (ton)', '무게 (톤)')
                        : tr('Weight (kg)', '무게 (kg)'),
                    suffixText: _weightInTons ? 't' : 'kg',
                    helperText: _weightInTons
                        ? '≈ ${_fmtIntKg(o.weightKg)} kg'
                        : '≈ ${o.weightTon.toStringAsFixed(2)} t',
                    autoFilled: autoKeys.contains('weight'),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              ActionChip(
                key: const Key('equipWeightUnitToggle'),
                visualDensity: VisualDensity.compact,
                backgroundColor: const Color(0xFF17223B),
                side: const BorderSide(color: Color(0xFF334155)),
                label: Text(
                  _weightInTons ? 'ton → kg' : 'kg → ton',
                  style: const TextStyle(color: Color(0xFF7DD3FC), fontSize: 10.5),
                ),
                onPressed: () {
                  final raw = double.tryParse(
                    _weightCtrl.text.trim().replaceAll(',', ''),
                  );
                  setState(() {
                    _weightInTons = !_weightInTons;
                    if (raw != null) {
                      final kg = _weightInTons ? raw : raw * 1000.0;
                      _weightCtrl.text = _weightInTons
                          ? (kg / 1000.0).toStringAsFixed(2)
                          : kg.round().toString();
                    }
                  });
                },
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('equipWidthMField'),
                  controller: _widthCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  onSubmitted: (_) => _applyValues(),
                  decoration: _compactFieldDecoration(
                    label: tr('Width W', '가로'),
                    suffixText: 'm',
                    autoFilled: autoKeys.contains('size'),
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: TextField(
                  key: const Key('equipDepthMField'),
                  controller: _depthCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  onSubmitted: (_) => _applyValues(),
                  decoration: _compactFieldDecoration(
                    label: tr('Depth D', '세로'),
                    suffixText: 'm',
                    autoFilled: autoKeys.contains('size'),
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: TextField(
                  key: const Key('equipHeightMField'),
                  controller: _heightCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  onSubmitted: (_) => _applyValues(),
                  decoration: _compactFieldDecoration(
                    label: tr('Height H', '높이'),
                    suffixText: 'm',
                    autoFilled: autoKeys.contains('height'),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('equipPosXField'),
                  controller: _posXCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  onSubmitted: (_) => _applyValues(),
                  decoration: _compactFieldDecoration(
                    label: tr('Pos X', '가로 위치 X'),
                    suffixText: 'm',
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  key: const Key('equipPosYField'),
                  controller: _posYCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  onSubmitted: (_) => _applyValues(),
                  decoration: _compactFieldDecoration(
                    label: tr('Pos Y', '세로 위치 Y'),
                    suffixText: 'm',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              if (widget.bestSafeSpot != null)
                ActionChip(
                  key: const Key('snapBestSafeSpotButton'),
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(Icons.star_rounded,
                      size: 13, color: Color(0xFFFACC15)),
                  label: Text(
                    tr('Best Safe Spot', '★ 최적 안전 위치'),
                    style: const TextStyle(fontSize: 10, color: Colors.white),
                  ),
                  backgroundColor: const Color(0xFF15253E),
                  side: const BorderSide(color: Color(0xFFFACC15)),
                  onPressed: () {
                    final spot = widget.bestSafeSpot!;
                    widget.onChanged(
                      o.copyWith(
                        xM: double.parse(spot.$1.toStringAsFixed(2)),
                        yM: double.parse(spot.$2.toStringAsFixed(2)),
                      ),
                    );
                  },
                ),
              ActionChip(
                key: const Key('snapNearColumnButton'),
                visualDensity: VisualDensity.compact,
                avatar: const Icon(Icons.my_location_rounded,
                    size: 13, color: Color(0xFF34D399)),
                label: Text(
                  tr('Near Column', '기둥 옆으로'),
                  style: const TextStyle(fontSize: 10, color: Colors.white),
                ),
                backgroundColor: const Color(0xFF15253E),
                side: const BorderSide(color: Color(0xFF34D399)),
                onPressed: widget.onSnapNearColumn ??
                    () => widget.onChanged(
                          EasyLoadExplainer.snapNextToColumn(c, o),
                        ),
              ),
              ActionChip(
                key: const Key('snapFloorCenterButton'),
                visualDensity: VisualDensity.compact,
                avatar: const Icon(Icons.center_focus_strong_rounded,
                    size: 13, color: Color(0xFF38BDF8)),
                label: Text(
                  tr('Floor Center', '바닥 중앙'),
                  style: const TextStyle(fontSize: 10, color: Colors.white),
                ),
                backgroundColor: const Color(0xFF15253E),
                side: const BorderSide(color: Color(0xFF38BDF8)),
                onPressed: () => widget.onChanged(
                  o.copyWith(
                    xM: double.parse((c.totalWidthX * 0.5).toStringAsFixed(2)),
                    yM: double.parse((c.totalDepthY * 0.5).toStringAsFixed(2)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            tr('Target Floor:', '놓을 층:'),
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (int f = 1; f <= c.stories; f++)
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text('${f}F', style: const TextStyle(fontSize: 10)),
                  selected: o.floor == f,
                  selectedColor: const Color(0xFFA78BFA),
                  labelStyle: TextStyle(
                    color: o.floor == f
                        ? const Color(0xFF0A0F1C)
                        : const Color(0xFFE2E8F0),
                    fontWeight:
                        o.floor == f ? FontWeight.w800 : FontWeight.w500,
                  ),
                  onSelected: (_) => widget.onChanged(o.copyWith(floor: f)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              ...impactChoices.map((ch) {
                final sel = (o.dynamicImpactFactor - ch.$1).abs() < 0.03;
                return ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(ch.$2, style: const TextStyle(fontSize: 10)),
                  selected: sel,
                  selectedColor: const Color(0xFF38BDF8),
                  labelStyle: TextStyle(
                    color:
                        sel ? const Color(0xFF0A0F1C) : const Color(0xFFE2E8F0),
                    fontWeight: sel ? FontWeight.w800 : FontWeight.w500,
                  ),
                  onSelected: (_) => widget.onChanged(
                    o.copyWith(dynamicImpactFactor: ch.$1),
                  ),
                );
              }),
              ChoiceChip(
                visualDensity: VisualDensity.compact,
                label: Text(
                  o.isLiveLoad
                      ? tr('Live Load', '사용(이동)하중')
                      : tr('Fixed Equip', '고정 설비'),
                  style: const TextStyle(fontSize: 10),
                ),
                selected: !o.isLiveLoad,
                selectedColor: const Color(0xFFF59E0B),
                labelStyle: TextStyle(
                  color: !o.isLiveLoad
                      ? const Color(0xFF0A0F1C)
                      : const Color(0xFFE2E8F0),
                  fontWeight: !o.isLiveLoad ? FontWeight.w800 : FontWeight.w500,
                ),
                onSelected: (_) => widget.onChanged(
                  o.copyWith(isLiveLoad: !o.isLiveLoad),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const Key('applyManualEquipmentButton'),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                backgroundColor: const Color(0xFFA78BFA),
                foregroundColor: const Color(0xFF0A0F1C),
              ),
              onPressed: _applyValues,
              icon: const Icon(Icons.check_rounded, size: 15),
              label: Text(
                tr('Apply Equipment Specs', '물건·장비 조건 적용'),
                style:
                    const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 5. Equipment Spec / Schedule Drawing Auto-Fill Dialog
// ---------------------------------------------------------------------------

Future<
    ({
      EquipmentAutoFillResult? single,
      List<PlacedObjectSpec>? schedule,
    })?> showEquipmentSpecAutoFillDialog(
  BuildContext context, {
  required BuildingConfig config,
  required int defaultFloor,
}) async {
  final ctrl = TextEditingController(
    text: EquipmentSpecAutoFill.sampleSpecSheet,
  );
  bool scheduleMode = false;
  String? pickerHint;

  final res = await showDialog<
      ({
        EquipmentAutoFillResult? single,
        List<PlacedObjectSpec>? schedule,
      })>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlgState) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        insetPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
        title: Row(
          children: [
            const Icon(
              Icons.precision_manufacturing_rounded,
              size: 18,
              color: Color(0xFFA78BFA),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                tr(
                  'Equipment Spec / Schedule Auto-Fill',
                  '물건·장비 제원표 / 도면 일람표 자동 입력',
                ),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr(
                    'Upload a spec sheet / schedule file or paste equipment text (weight, W×D×H, install floor).',
                    '장비 카탈로그·일람표 파일을 올리거나 무게·크기·층 문구를 붙여넣으면 물리조건이 자동 입력됩니다.',
                  ),
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 11,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const Key('dialogPickEquipmentFileButton'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFA78BFA),
                    side: const BorderSide(color: Color(0xFFA78BFA)),
                  ),
                  onPressed: () async {
                    final picked = await pickBlueprintFileNative();
                    if (picked == null) {
                      setDlgState(() {
                        pickerHint = tr(
                          'No file selected — paste spec text or try a sample below.',
                          '선택된 파일이 없습니다. 아래에 장비 제원을 붙여넣거나 샘플을 사용해 보세요.',
                        );
                      });
                      return;
                    }
                    final decoded = picked.textContent ??
                        (picked.rawBytes != null
                            ? utf8.decode(picked.rawBytes!, allowMalformed: true)
                            : '');
                    setDlgState(() {
                      ctrl.text = decoded;
                      pickerHint = tr(
                        'Loaded "${picked.name}". Tap "Auto-Fill Equipment" below.',
                        '"${picked.name}" 파일을 불러왔습니다. [장비 자동 입력]을 누르세요.',
                      );
                    });
                  },
                  icon: const Icon(Icons.upload_file_rounded, size: 16),
                  label: Text(
                    tr(
                      'Upload Spec / Schedule File (.pdf/.txt/.csv/.dxf)',
                      '제원·일람표 파일 선택 (.pdf/.txt/.csv/.dxf)',
                    ),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
                if (pickerHint != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    pickerHint!,
                    style: const TextStyle(
                      color: Color(0xFF6EE7B7),
                      fontSize: 10.5,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      key: const Key('sampleSingleEquipSpecChip'),
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        tr('Single Spec Sheet', '단일 장비 제원표'),
                        style: const TextStyle(fontSize: 10.5),
                      ),
                      selected: !scheduleMode,
                      onSelected: (_) => setDlgState(() {
                        scheduleMode = false;
                        ctrl.text = EquipmentSpecAutoFill.sampleSpecSheet;
                      }),
                    ),
                    ChoiceChip(
                      key: const Key('sampleEquipScheduleChip'),
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        tr('Equipment Schedule (3 items)', '도면 장비 일람표 (3대)'),
                        style: const TextStyle(fontSize: 10.5),
                      ),
                      selected: scheduleMode,
                      onSelected: (_) => setDlgState(() {
                        scheduleMode = true;
                        ctrl.text = EquipmentSpecAutoFill.sampleSchedule;
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('equipmentAutoFillTextField'),
                  controller: ctrl,
                  maxLines: 6,
                  style: const TextStyle(
                    color: Color(0xFFE2E8F0),
                    fontSize: 11,
                    fontFamily: 'monospace',
                  ),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: const Color(0xFF0A1020),
                    border: const OutlineInputBorder(),
                    hintText: tr(
                      'e.g. "MRI Scanner, 4,500 kg, 2200 x 1800 x 2100 mm, 3F"',
                      '예: "CNC 선반 4.2톤 2400x1600x1900 2층"',
                    ),
                    hintStyle: const TextStyle(
                      color: Color(0xFF64748B),
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(tr('Cancel', '취소')),
          ),
          FilledButton.icon(
            key: const Key('confirmEquipmentAutoFillButton'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFA78BFA),
              foregroundColor: const Color(0xFF0A0F1C),
            ),
            onPressed: () {
              final text = ctrl.text;
              final parsedSched = EquipmentSpecAutoFill.parseSchedule(
                text,
                config: config,
                defaultFloor: defaultFloor,
              );
              if (parsedSched.length >= 2 ||
                  (scheduleMode && parsedSched.isNotEmpty)) {
                Navigator.of(ctx).pop((single: null, schedule: parsedSched));
                return;
              }
              final single = EquipmentSpecAutoFill.parse(
                text,
                maxFloor: config.stories,
              );
              Navigator.of(ctx).pop((single: single, schedule: null));
            },
            icon: const Icon(Icons.auto_awesome_rounded, size: 15),
            label: Text(tr('Auto-Fill Equipment', '장비 자동 입력')),
          ),
        ],
      ),
    ),
  );

  ctrl.dispose();
  return res;
}

// ---------------------------------------------------------------------------
// 6. Plain-Language Per-Object Load Explanation Card
// ---------------------------------------------------------------------------

class EasyLoadExplanationCard extends StatefulWidget {
  final EasyLoadExplanation explanation;
  final ObjectThresholdAssessment assessment;
  final VoidCallback? onMoveToSafeSpot;
  final VoidCallback? onAddSpreaderPlate;
  final bool compact;

  const EasyLoadExplanationCard({
    super.key,
    required this.explanation,
    required this.assessment,
    this.onMoveToSafeSpot,
    this.onAddSpreaderPlate,
    this.compact = false,
  });

  @override
  State<EasyLoadExplanationCard> createState() =>
      _EasyLoadExplanationCardState();
}

class _EasyLoadExplanationCardState extends State<EasyLoadExplanationCard> {
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = !widget.compact;
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.explanation;
    final a = widget.assessment;
    final accent = switch (e.grade) {
      SimpleSafetyGrade.safe => const Color(0xFF10B981),
      SimpleSafetyGrade.caution => const Color(0xFFF59E0B),
      SimpleSafetyGrade.danger => const Color(0xFFEF4444),
    };
    final extraKg = a.additionalAllowableKg;
    final extraLabel = extraKg >= 0
        ? '+${_fmtIntKg(extraKg)} kg'
        : '-${_fmtIntKg(-extraKg)} kg';

    return Container(
      key: const Key('easyLoadExplanationCard'),
      clipBehavior: Clip.antiAlias,
      decoration: UiTokens.cardDecoration(),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 3, color: accent),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            e.grade.badge,
                            style: TextStyle(
                              color: accent,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            tr(
                              'Plain-Language Load Explanation',
                              '쉬운 하중 계산 설명서',
                            ),
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: UiTokens.textPrimary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () =>
                              setState(() => _expanded = !_expanded),
                          child: Text(
                            _expanded
                                ? tr('Collapse', '접기')
                                : tr('Show 6-Step Why', '쉬운 설명 펼치기 (6단계)'),
                            style: const TextStyle(
                              color: UiTokens.accent,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      e.headline,
                      style: TextStyle(
                        color: accent,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      e.oneLine,
                      style: const TextStyle(
                        color: UiTokens.textSecondary,
                        fontSize: 11,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: e.governingRatio.clamp(0.0, 1.0),
                        minHeight: 5,
                        backgroundColor: UiTokens.bgSubtle,
                        color: accent,
                      ),
                    ),
                    const SizedBox(height: 10),
                    // Unified 3-column hairline-divided metric bar (no nested boxes)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: UiTokens.bgSubtle,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: IntrinsicHeight(
                        child: Row(
                          children: [
                            Expanded(
                              child: _explainStatTile(
                                tr('Weight', '장비 무게'),
                                '${_fmtIntKg(e.object.weightKg)} kg',
                                '${e.object.weightTon.toStringAsFixed(2)} t',
                                UiTokens.textPrimary,
                              ),
                            ),
                            UiTokens.vDivider(height: 32),
                            Expanded(
                              child: _explainStatTile(
                                tr('Floor Pressure', '바닥 누르는 힘'),
                                '${_fmtIntKg(e.contactPressureKgM2)} kg/m²',
                                tr(
                                  'Design ${_fmtIntKg(e.designFloorLoadKgM2)} kg/m²',
                                  '설계 ${_fmtIntKg(e.designFloorLoadKgM2)} kg/m²',
                                ),
                                UiTokens.warnText,
                              ),
                            ),
                            UiTokens.vDivider(height: 32),
                            Expanded(
                              child: _explainStatTile(
                                tr('Max Safe Here', '이 자리 한계'),
                                '${_fmtIntKg(e.allowableMaxWeightKg)} kg',
                                extraLabel,
                                extraKg >= 0
                                    ? UiTokens.safeText
                                    : UiTokens.dangerText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_expanded) ...[
                      const SizedBox(height: 12),
                      for (int i = 0; i < e.steps.length; i++) ...[
                        _buildStepTile(i + 1, e.steps[i]),
                        if (i < e.steps.length - 1)
                          const Divider(
                            height: 12,
                            color: UiTokens.borderHairline,
                          ),
                      ],
                      if (e.tips.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: UiTokens.bgCanvas,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr('What to do next:', '현장에서 이렇게 하세요:'),
                                style: const TextStyle(
                                  color: UiTokens.accent,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              ...e.tips.map(
                                (tip) => Padding(
                                  padding: const EdgeInsets.only(bottom: 2),
                                  child: Text(
                                    '• $tip',
                                    style: const TextStyle(
                                      color: UiTokens.textSecondary,
                                      fontSize: 10.5,
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (widget.onMoveToSafeSpot != null)
                          TextButton.icon(
                            key: const Key('explainMoveSafeSpotButton'),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              backgroundColor:
                                  UiTokens.safe.withValues(alpha: 0.14),
                              foregroundColor: UiTokens.safeText,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                            ),
                            onPressed: widget.onMoveToSafeSpot,
                            icon: const Icon(Icons.star_rounded, size: 14),
                            label: Text(
                              tr('Move to Safe Spot', '★ 안전 위치로 이동'),
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        if (widget.onAddSpreaderPlate != null)
                          TextButton.icon(
                            key: const Key('explainSpreaderPlateButton'),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              backgroundColor: UiTokens.bgSubtle,
                              foregroundColor: UiTokens.accent,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                            ),
                            onPressed: widget.onAddSpreaderPlate,
                            icon: const Icon(Icons.layers_outlined, size: 14),
                            label: Text(
                              tr('Add Spreader Plate', '분산 철판 깔기'),
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        TextButton.icon(
                          key: const Key('copyEasyExplanationButton'),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            backgroundColor: Colors.transparent,
                            foregroundColor: UiTokens.textSecondary,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 5,
                            ),
                          ),
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(text: e.toPlainText()),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  tr(
                                    'Copied plain-language explanation.',
                                    '쉬운 하중 설명을 클립보드에 복사했습니다.',
                                  ),
                                ),
                                duration: const Duration(seconds: 2),
                              ),
                            );
                          },
                          icon: const Icon(Icons.copy_rounded, size: 13),
                          label: Text(
                            tr('Copy Easy Summary', '쉬운 설명 복사'),
                            style: const TextStyle(fontSize: 10.5),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _explainStatTile(
    String label,
    String value,
    String sub,
    Color valueColor,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: UiTokens.textMuted, fontSize: 9.5),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: valueColor,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        Text(
          sub,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: UiTokens.textMuted, fontSize: 9.5),
        ),
      ],
    );
  }

  Widget _buildStepTile(int idx, EasyExplainStep step) {
    final icon = switch (step.kind) {
      EasyExplainKind.weight => Icons.scale_rounded,
      EasyExplainKind.pressure => Icons.compress_rounded,
      EasyExplainKind.path => Icons.alt_route_rounded,
      EasyExplainKind.punching => Icons.arrow_downward_rounded,
      EasyExplainKind.deflection => Icons.waves_rounded,
      EasyExplainKind.verdict => Icons.verified_outlined,
    };
    final ratio = step.ratio;
    final badgeColor = ratio == null
        ? UiTokens.accent
        : (ratio > 1.0
            ? UiTokens.dangerText
            : (ratio >= 0.80 ? UiTokens.warnText : UiTokens.safeText));

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            margin: const EdgeInsets.only(top: 1),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: badgeColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Icon(icon, size: 13.5, color: badgeColor),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$idx. ${step.title}',
                        style: const TextStyle(
                          color: UiTokens.textPrimary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (ratio != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: badgeColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          '${(ratio * 100).toStringAsFixed(0)}%',
                          style: TextStyle(
                            color: badgeColor,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  step.body,
                  style: const TextStyle(
                    color: UiTokens.textSecondary,
                    fontSize: 11,
                    height: 1.42,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
