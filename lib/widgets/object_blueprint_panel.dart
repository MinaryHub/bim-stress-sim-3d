import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/app_l10n.dart';
import '../engine/dxf_importer.dart';
import '../engine/file_loader.dart';
import '../engine/ifc_importer.dart';
import '../engine/mgt_importer.dart';
import '../engine/object_placement_analyzer.dart';
import '../engine/pdf_blueprint_parser.dart';
import '../engine/smart_input_autofill.dart';
import '../engine/stress_colormap.dart';
import '../models/structural_models.dart';
import '../theme/ui_tokens.dart';
import 'place_and_explain_widgets.dart';

/// Unified "Blueprint Specs & 3D Object Placement Threshold Simulator" panel.
/// Lets users:
/// 1. Import a building blueprint (.pdf/.dxf/.ifc/.mgt/.bims/image) OR enter specs manually / auto-fill from notes.
/// 2. Place any physical 3D object manually or from a catalog/spec-sheet with custom floor, weight (kg/ton), and size (W×D×H).
/// 3. See exact KDS 41 critical threshold proximity (%) PLUS plain-language load explanations.
class ObjectBlueprintPanel extends StatefulWidget {
  final BuildingConfig config;
  final SimulationResult result;
  final Uint8List? blueprintImageBytes;
  final String? blueprintFileName;
  final ValueChanged<BuildingConfig> onConfigChanged;
  final void Function(Uint8List? bytes, String? fileName)
      onBlueprintImageChanged;
  final VoidCallback? onFocus3DView;

  const ObjectBlueprintPanel({
    super.key,
    required this.config,
    required this.result,
    required this.blueprintImageBytes,
    required this.blueprintFileName,
    required this.onConfigChanged,
    required this.onBlueprintImageChanged,
    this.onFocus3DView,
  });

  @override
  State<ObjectBlueprintPanel> createState() => _ObjectBlueprintPanelState();
}

class _ObjectBlueprintPanelState extends State<ObjectBlueprintPanel> {
  String? _selectedObjectId;
  List<ExtractedBlueprintSpec> _autoExtractedSpecs = const [];
  bool _showManualBuildingForm = false;
  bool _showManualEquipmentForm = false;
  List<AutoFilledField> _buildingAutoFilled = const [];
  List<AutoFilledField> _equipmentAutoFilled = const [];

  PlacedObjectSpec? get _activeObject {
    final objs = widget.config.placedObjects;
    if (objs.isEmpty) return null;
    if (_selectedObjectId != null) {
      for (final o in objs) {
        if (o.id == _selectedObjectId) return o;
      }
    }
    return objs.last;
  }

  void _updateActiveObject(PlacedObjectSpec updated) {
    final next = widget.config.placedObjects
        .map((o) => o.id == updated.id ? updated : o)
        .toList();
    widget.onConfigChanged(widget.config.copyWith(placedObjects: next));
  }

  void _placePresetObject(PlacedObjectSpec preset) {
    HapticFeedback.mediumImpact();
    final cfg = widget.config;
    final id = 'OBJ-${DateTime.now().millisecondsSinceEpoch % 10000}';
    final floor = preset.floor.clamp(1, cfg.stories);
    final placed = preset.copyWith(
      id: id,
      floor: floor,
      xM: cfg.totalWidthX * 0.5,
      yM: cfg.totalDepthY * 0.5,
      widthM: preset.widthM.clamp(0.3, cfg.totalWidthX),
      depthM: preset.depthM.clamp(0.3, cfg.totalDepthY),
    );
    setState(() => _selectedObjectId = id);
    widget.onConfigChanged(
      cfg.copyWith(placedObjects: [...cfg.placedObjects, placed]),
    );
  }

  void _addCustomObject({int? targetFloor}) {
    HapticFeedback.mediumImpact();
    final cfg = widget.config;
    final nextNum = cfg.placedObjects.length + 1;
    final id = 'MY-${DateTime.now().microsecondsSinceEpoch % 100000}-$nextNum';
    final f = (targetFloor ?? math.min(3, cfg.stories)).clamp(1, cfg.stories);
    final custom = PlacedObjectSpec(
      id: id,
      name: tr('My Equipment #$nextNum', '내 장비·물건 #$nextNum'),
      category: tr('Custom', '사용자 입력'),
      floor: f,
      xM: double.parse((cfg.totalWidthX * 0.5).toStringAsFixed(2)),
      yM: double.parse((cfg.totalDepthY * 0.5).toStringAsFixed(2)),
      widthM: math.min(1.4, cfg.totalWidthX * 0.5),
      depthM: math.min(1.2, cfg.totalDepthY * 0.5),
      heightM: 1.6,
      weightKg: 2500,
    );
    setState(() {
      _selectedObjectId = id;
      _showManualEquipmentForm = true;
      _equipmentAutoFilled = const [];
    });
    widget.onConfigChanged(
      cfg.copyWith(placedObjects: [...cfg.placedObjects, custom]),
    );
  }

  Future<void> _openEquipAutoFill(
    PlacedObjectSpec? activeObj,
    int targetFloor,
  ) async {
    final res = await showEquipmentSpecAutoFillDialog(
      context,
      config: widget.config,
      defaultFloor: targetFloor,
    );
    if (!mounted || res == null) return;

    if (res.schedule != null && res.schedule!.isNotEmpty) {
      final sched = res.schedule!;
      setState(() {
        _selectedObjectId = sched.last.id;
        _showManualEquipmentForm = true;
        _equipmentAutoFilled = [
          AutoFilledField(
            key: 'schedule',
            label: tr('Schedule Items', '일람표 인식'),
            value: tr('${sched.length} items placed', '${sched.length}대 자동 배치'),
          ),
        ];
      });
      widget.onConfigChanged(
        widget.config.copyWith(
          placedObjects: [...widget.config.placedObjects, ...sched],
        ),
      );
      _snack(
        tr(
          'Auto-placed ${sched.length} items from equipment schedule.',
          '장비 일람표에서 ${sched.length}대의 물건·장비를 자동 배치했습니다.',
        ),
      );
      return;
    }

    final single = res.single;
    if (single == null || !single.hasAny) {
      _snack(
        tr(
          'Could not read weight/size from text. Enter them directly below.',
          '문구에서 제원을 찾지 못했습니다. 아래 직접 입력을 이용해 주세요.',
        ),
      );
      return;
    }

    final cfg = widget.config;
    final baseObj = activeObj ??
        PlacedObjectSpec(
          id: 'MY-${DateTime.now().microsecondsSinceEpoch % 100000}',
          name: tr('Equipment', '장비'),
          floor: targetFloor.clamp(1, cfg.stories),
          xM: cfg.totalWidthX * 0.5,
          yM: cfg.totalDepthY * 0.5,
          widthM: 1.4,
          depthM: 1.2,
          weightKg: 2000,
        );
    final applied = single.applyTo(baseObj, maxFloor: cfg.stories);
    final w = applied.widthM.clamp(0.2, cfg.totalWidthX);
    final d = applied.depthM.clamp(0.2, cfg.totalDepthY);
    final nextObj = applied.copyWith(
      widthM: w,
      depthM: d,
      xM: applied.xM.clamp(w * 0.5, math.max(w * 0.5, cfg.totalWidthX - w * 0.5)),
      yM: applied.yM.clamp(d * 0.5, math.max(d * 0.5, cfg.totalDepthY - d * 0.5)),
    );
    final list = List<PlacedObjectSpec>.from(cfg.placedObjects);
    final idx = list.indexWhere((o) => o.id == nextObj.id);
    if (idx >= 0) {
      list[idx] = nextObj;
    } else {
      list.add(nextObj);
    }
    setState(() {
      _selectedObjectId = nextObj.id;
      _equipmentAutoFilled = single.detected;
      _showManualEquipmentForm = true;
    });
    widget.onConfigChanged(cfg.copyWith(placedObjects: list));
    _snack(
      tr(
        'Auto-filled ${single.detected.length} equipment specs for "${nextObj.name}".',
        '"${nextObj.name}" 제원 ${single.detected.length}건을 자동 입력했습니다.',
      ),
    );
  }

  void _removeObject(String id) {
    HapticFeedback.selectionClick();
    final next = widget.config.placedObjects.where((o) => o.id != id).toList();
    setState(() {
      if (_selectedObjectId == id) {
        _selectedObjectId = next.isEmpty ? null : next.last.id;
      }
    });
    widget.onConfigChanged(widget.config.copyWith(placedObjects: next));
  }

  Future<void> _pickBlueprintFile() async {
    HapticFeedback.selectionClick();
    final picked = await pickBlueprintFileNative();
    if (!mounted) return;
    if (picked == null) {
      _showBlueprintImportFallbackDialog();
      return;
    }

    if (picked.isPdf) {
      final extracted = BlueprintScheduleParser.extractSpecsFromBytesOrText(
        bytes: picked.rawBytes,
        sourceFileName: picked.name,
      );
      final auto = BuildingDrawingAutoFill.fromBytesOrText(
        bytes: picked.rawBytes,
        base: widget.config,
        sourceName: picked.name,
        extension: picked.extension,
      );
      setState(() {
        if (extracted.isNotEmpty) {
          _autoExtractedSpecs = extracted;
        }
        if (auto.hasAny) {
          _buildingAutoFilled = auto.detected;
          _showManualBuildingForm = true;
          if (auto.embeddedEquipment.isNotEmpty) {
            _selectedObjectId = auto.embeddedEquipment.last.id;
          }
        }
      });
      if (auto.hasAny) {
        widget.onConfigChanged(auto.config);
      }
      widget.onBlueprintImageChanged(picked.imageBytes, picked.name);
      _snack(
        auto.hasAny
            ? auto.summary
            : (extracted.isNotEmpty
                ? tr(
                    'PDF blueprint (${picked.name}) loaded · ${extracted.length} structural specs auto-detected',
                    'PDF 도면(${picked.name}) 로드 완료 · 구조 사양 ${extracted.length}건 자동 인식됨',
                  )
                : tr(
                    'PDF blueprint (${picked.name}) loaded (2-point scale calibration ready)',
                    'PDF 도면(${picked.name}) 로드 완료 (2점 축척 보정 가능)',
                  )),
      );
      return;
    }

    if (picked.isImage && picked.imageBytes != null) {
      widget.onBlueprintImageChanged(picked.imageBytes, picked.name);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Blueprint image (${picked.name}) linked to 2D floor plan overlay.',
              '도면 이미지(${picked.name})가 2D 평면 배치도에 연동되었습니다.',
            ),
          ),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    final text = picked.textContent ?? '';
    final extracted = BlueprintScheduleParser.extractSpecsFromBytesOrText(
      text: text,
      sourceFileName: picked.name,
    );
    if (extracted.isNotEmpty) {
      setState(() {
        _autoExtractedSpecs = extracted;
      });
    }
    _applyImportedBlueprintText(picked.extension, picked.name, text);
  }

  void _applyImportedBlueprintText(String ext, String fileName, String text) {
    try {
      final auto = BuildingDrawingAutoFill.fromText(
        text,
        base: widget.config,
        sourceName: fileName,
        extension: ext,
      );
      if (auto.hasAny) {
        setState(() {
          _buildingAutoFilled = auto.detected;
          if (auto.embeddedEquipment.isNotEmpty) {
            _selectedObjectId = auto.embeddedEquipment.last.id;
          }
        });
      }

      if (ext == 'dxf') {
        final parsed = DxfPlanImporter.parseAsciiDxf(text);
        widget.onConfigChanged(auto.config);
        widget.onBlueprintImageChanged(widget.blueprintImageBytes, fileName);
        _snack(
          tr(
            'DXF blueprint ($fileName) applied: ${parsed.summary}',
            'DXF 도면($fileName) 반영 완료: ${parsed.summary}',
          ),
        );
      } else if (ext == 'ifc') {
        final parsed = Ifc43Importer.parseStep(text, fallback: widget.config);
        widget.onConfigChanged(auto.config);
        widget.onBlueprintImageChanged(widget.blueprintImageBytes, fileName);
        _snack(
          tr(
            'IFC 4.3 BIM ($fileName) applied: ${parsed.summary}',
            'IFC 4.3 BIM($fileName) 반영 완료: ${parsed.summary}',
          ),
        );
      } else if (ext == 'mgt') {
        final parsed = MidasMgtImporter.parse(text, fallback: widget.config);
        widget.onConfigChanged(auto.config);
        widget.onBlueprintImageChanged(widget.blueprintImageBytes, fileName);
        _snack(
          tr(
            'midas .mgt ($fileName) applied: ${parsed.parsedNodes} nodes, ${parsed.parsedElements} members',
            'midas .mgt($fileName) 반영 완료: 절점 ${parsed.parsedNodes}개, 부재 ${parsed.parsedElements}개',
          ),
        );
      } else if (ext == 'bims' || ext == 'json') {
        final map = jsonDecode(text) as Map<String, dynamic>;
        widget.onConfigChanged(BuildingConfig.fromJson(map));
        widget.onBlueprintImageChanged(widget.blueprintImageBytes, fileName);
        _snack(
          tr('Project file ($fileName) loaded.', '프로젝트 파일($fileName) 불러오기 완료'),
        );
      } else if (auto.hasAny) {
        widget.onConfigChanged(auto.config);
        widget.onBlueprintImageChanged(widget.blueprintImageBytes, fileName);
        _snack(auto.summary);
      } else {
        _snack(
          tr(
            'Please choose a supported format (.pdf, .dxf, .ifc, .mgt, .bims, .png, .jpg).',
            '지원 형식(.pdf, .dxf, .ifc, .mgt, .bims, .png, .jpg)을 선택하세요.',
          ),
        );
      }
    } catch (e) {
      _snack(tr('Blueprint parsing failed: $e', '도면 파싱 실패: $e'));
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _showBlueprintImportFallbackDialog() async {
    final res = await showBuildingDrawingAutoFillDialog(
      context,
      baseConfig: widget.config,
    );
    if (!mounted || res == null) return;
    if (res.imageBytes != null || res.fileName != null) {
      widget.onBlueprintImageChanged(res.imageBytes, res.fileName);
    }
    final auto = res.autoFill;
    if (auto != null) {
      setState(() {
        _buildingAutoFilled = auto.detected;
        _showManualBuildingForm = true;
        if (auto.embeddedEquipment.isNotEmpty) {
          _selectedObjectId = auto.embeddedEquipment.last.id;
        }
      });
      widget.onConfigChanged(auto.config);
      _snack(auto.summary);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cfg = widget.config;
    final activeObj = _activeObject;
    final assessment = activeObj == null
        ? null
        : ObjectPlacementAnalyzer.assess(
            config: cfg,
            currentResult: widget.result,
            target: activeObj,
          );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Building Blueprint Upload + Clickable Linked Blueprint Specs
          _buildBlueprintSpecCard(cfg),
          const SizedBox(height: 10),

          // 2. Object Placement Studio (Presets + 2D Blueprint Floor Plan + Weight & Size)
          _buildObjectPlacementCard(cfg, activeObj),
          const SizedBox(height: 10),

          // 3. Real-Time Threshold Proximity Dashboard
          if (assessment != null)
            _buildThresholdDashboard(cfg, assessment)
          else
            _buildEmptyAssessmentPrompt(),
        ],
      ),
    );
  }

  Widget _buildBlueprintSpecCard(BuildingConfig cfg) {
    final beamCatalog = cfg.material.isSteel
        ? SectionSpec.beamCatalog
            .where((s) => s.shape == SectionShape.hBeam)
            .toList()
        : SectionSpec.beamCatalog
            .where((s) => s.shape == SectionShape.rect)
            .toList();
    final colCatalog = cfg.material.isSteel
        ? SectionSpec.columnCatalog
            .where((s) => s.shape == SectionShape.hBeam)
            .toList()
        : SectionSpec.columnCatalog
            .where((s) => s.shape == SectionShape.rect)
            .toList();

    return _card(
      title: tr(
        '1. Import Blueprint & Apply Structural Specs',
        '1. 건물 도면 불러오기 & 도면 사양 클릭 반영',
      ),
      icon: Icons.architecture_rounded,
      accent: const Color(0xFF38BDF8),
      trailing: widget.blueprintFileName != null
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: const Color(0xFF10B981).withValues(alpha: 0.5),
                ),
              ),
              child: Text(
                widget.blueprintFileName!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF34D399),
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0EA5E9),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 9),
                  ),
                  onPressed: _pickBlueprintFile,
                  icon: const Icon(Icons.upload_file_rounded, size: 16),
                  label: Text(
                    tr(
                      'Import File (PDF/DXF/IFC/Image)',
                      '도면 파일 넣기 (DXF/IFC/이미지)',
                    ),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFCBD5E1),
                  side: const BorderSide(color: Color(0xFF334155)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                ),
                onPressed: _showBlueprintImportFallbackDialog,
                child: Text(
                  tr('Text/Sample', '텍스트/샘플'),
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('proManualBuildingToggle'),
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                backgroundColor: _showManualBuildingForm
                    ? const Color(0xFF0EA5E9).withValues(alpha: 0.16)
                    : const Color(0xFF13203A),
                side: BorderSide(
                  color: _showManualBuildingForm
                      ? const Color(0xFF38BDF8)
                      : const Color(0xFF28426B),
                ),
                foregroundColor: const Color(0xFFE2E8F0),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              ),
              onPressed: () => setState(
                () => _showManualBuildingForm = !_showManualBuildingForm,
              ),
              icon: Icon(
                _showManualBuildingForm
                    ? Icons.expand_less_rounded
                    : Icons.tune_rounded,
                size: 15,
              ),
              label: Text(
                tr(
                  'Enter Building Physical Specs Manually (${cfg.stories}F · ${(cfg.liveLoadKNm2 * 1000 / 9.80665).round()} kg/m²)',
                  '건물 물리적 조건 직접 입력 (${cfg.stories}층 · ${(cfg.liveLoadKNm2 * 1000 / 9.80665).round()} kg/m²)',
                ),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          if (_buildingAutoFilled.isNotEmpty) ...[
            const SizedBox(height: 8),
            AutoFilledBadgesBanner(
              badgeKey: const Key('proBuildingAutoFillBadges'),
              title: tr(
                'Auto-Filled Building Properties',
                '도면에서 자동 입력된 건물 조건',
              ),
              fields: _buildingAutoFilled,
              onClear: () => setState(() => _buildingAutoFilled = const []),
            ),
          ],
          if (_showManualBuildingForm) ...[
            const SizedBox(height: 8),
            BuildingPhysicalEditorCard(
              config: cfg,
              autoFilledFields: _buildingAutoFilled,
              onChanged: widget.onConfigChanged,
            ),
          ],
          if (widget.blueprintImageBytes != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                const Icon(
                  Icons.image_outlined,
                  size: 14,
                  color: Color(0xFF34D399),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    tr(
                      'Uploaded blueprint image is overlaid on the 2D floor plan below.',
                      '업로드된 도면 이미지가 아래 2D 배치도 배경에 표시됩니다.',
                    ),
                    style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5),
                  ),
                ),
                TextButton(
                  onPressed: () => widget.onBlueprintImageChanged(null, null),
                  child: Text(
                    tr('Clear Image', '이미지 해제'),
                    style: const TextStyle(fontSize: 10.5),
                  ),
                ),
              ],
            ),
          ],
          if (_autoExtractedSpecs.isNotEmpty) ...[
            const SizedBox(height: 10),
            _subLabel(
              tr(
                'Auto-Detected Blueprint Specs (Tap to Apply)',
                '도면(PDF/DXF)에서 자동 인식된 구조 사양 (클릭하여 즉시 반영)',
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _autoExtractedSpecs
                  .map(
                    (spec) => ActionChip(
                      avatar: const Icon(
                        Icons.auto_awesome_rounded,
                        size: 13,
                        color: Color(0xFF38BDF8),
                      ),
                      label: Text(
                        spec.label,
                        style: const TextStyle(fontSize: 10.5, color: Colors.white),
                      ),
                      backgroundColor: const Color(0xFF172540),
                      side: const BorderSide(color: Color(0xFF38BDF8)),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        widget.onConfigChanged(spec.applyTo(cfg));
                        _snack(
                          tr(
                            'Applied blueprint spec: ${spec.label}',
                            '도면 사양 반영: ${spec.label}',
                          ),
                        );
                      },
                    ),
                  )
                  .toList(),
            ),
          ],
          const SizedBox(height: 10),
          _subLabel(
            tr('Structural Drawing Templates (1-Tap Apply)', '실무 건축도면 템플릿 (원클릭 반영)'),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 54,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: BlueprintSpecTemplate.templates.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (_, idx) {
                final tpl = BlueprintSpecTemplate.templates[idx];
                final selected = cfg.name == tpl.config.name;
                return InkWell(
                  borderRadius: BorderRadius.circular(UiTokens.controlRadius),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    widget.onConfigChanged(
                      tpl.config.copyWith(placedObjects: cfg.placedObjects),
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? UiTokens.accentSolid.withValues(alpha: 0.16)
                          : UiTokens.bgSubtle,
                      borderRadius:
                          BorderRadius.circular(UiTokens.controlRadius),
                      border: Border.all(
                        color: selected
                            ? UiTokens.accent.withValues(alpha: 0.55)
                            : UiTokens.borderHairline,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '${tpl.code} • ${tpl.title}',
                          style: TextStyle(
                            color: selected
                                ? UiTokens.accent
                                : UiTokens.textPrimary,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          tpl.subtitle,
                          style: const TextStyle(
                            color: UiTokens.textMuted,
                            fontSize: 9.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          _subLabel(
            tr('Linked Structural Schedule — Tap to Apply', '도면 연계 구조 사양표 — 눌러서 즉시 반영'),
          ),
          const SizedBox(height: 6),
          // Material Spec Chips
          _specRow(
            tr('Material', '재료 강도'),
            MaterialSpec.catalog.map((m) {
              final active = cfg.material.code == m.code;
              return _specChip(m.code.replaceFirst('CONC-', ''), active, () {
                final nextSystem =
                    m.isSteel ? StructuralSystem.steel : StructuralSystem.rc;
                final nextCol = m.isSteel && cfg.columnSection.shape == SectionShape.rect
                    ? SectionSpec.columnByCode('H-400x400x13x21')
                    : (!m.isSteel && cfg.columnSection.shape == SectionShape.hBeam
                        ? SectionSpec.columnByCode('C-600x600')
                        : cfg.columnSection);
                final nextBeam = m.isSteel && cfg.beamXSection.shape == SectionShape.rect
                    ? SectionSpec.beamByCode('H-500x200x10x16')
                    : (!m.isSteel && cfg.beamXSection.shape == SectionShape.hBeam
                        ? SectionSpec.beamByCode('G-400x650')
                        : cfg.beamXSection);
                widget.onConfigChanged(
                  cfg.copyWith(
                    material: m,
                    system: nextSystem,
                    columnSection: nextCol,
                    beamXSection: nextBeam,
                    beamYSection: nextBeam,
                  ),
                );
              });
            }).toList(),
          ),
          const SizedBox(height: 6),
          // Slab Thickness Chips
          _specRow(
            tr('Slab (S1)', '슬래브 (S1)'),
            [150.0, 180.0, 210.0, 250.0, 300.0].map((t) {
              final active = (cfg.slabThicknessMm - t).abs() < 1.0;
              return _specChip('${t.toInt()}mm', active, () {
                widget.onConfigChanged(cfg.copyWith(slabThicknessMm: t));
              });
            }).toList(),
          ),
          const SizedBox(height: 6),
          // Girder Spec Chips
          _specRow(
            tr('Girder (G1)', '주보 (G1)'),
            beamCatalog.map((b) {
              final active = cfg.beamXSection.code == b.code;
              return _specChip(b.code, active, () {
                widget.onConfigChanged(
                  cfg.copyWith(beamXSection: b, beamYSection: b),
                );
              });
            }).toList(),
          ),
          const SizedBox(height: 6),
          // Column Spec Chips
          _specRow(
            tr('Column (C1)', '기둥 (C1)'),
            colCatalog.map((c) {
              final active = cfg.columnSection.code == c.code;
              return _specChip(c.code, active, () {
                widget.onConfigChanged(cfg.copyWith(columnSection: c));
              });
            }).toList(),
          ),
          const SizedBox(height: 6),
          // Design Live Load Occupancy Chips
          _specRow(
            tr('Live Load', '설계활하중'),
            OccupancyType.values.map((o) {
              final active = cfg.occupancy == o &&
                  (cfg.liveLoadKNm2 - o.defaultLiveLoadKNm2).abs() < 0.1;
              final shortName = o.label.split(' ').first;
              return _specChip(
                '$shortName ${o.defaultLiveLoadKNm2.toStringAsFixed(1)}',
                active,
                () {
                  widget.onConfigChanged(
                    cfg.copyWith(
                      occupancy: o,
                      liveLoadKNm2: o.defaultLiveLoadKNm2,
                    ),
                  );
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 6),
          // Story & Span quick spec chips
          _specRow(
            tr('Floor/Span', '층수/스팬'),
            [
              for (final s in [3, 5, 7, 10])
                _specChip('${s}F', cfg.stories == s, () {
                  widget.onConfigChanged(cfg.copyWith(stories: s));
                }),
              for (final sp in [6.0, 7.2, 8.4, 9.6])
                _specChip(
                  '${sp.toStringAsFixed(1)}m',
                  (cfg.spanXM - sp).abs() < 0.15,
                  () {
                    widget.onConfigChanged(
                      cfg.copyWith(spanXM: sp, spanYM: sp),
                    );
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildObjectPlacementCard(
    BuildingConfig cfg,
    PlacedObjectSpec? activeObj,
  ) {
    final targetFloor = activeObj?.floor ?? math.min(3, cfg.stories);

    return _card(
      title: tr(
        '2. Place Heavy Object on Floor (Weight · Size · XY)',
        '2. 특정 층 사물 배치 (중량 · 사이즈 · 평면 위치)',
      ),
      icon: Icons.inventory_2_rounded,
      accent: const Color(0xFFF59E0B),
      trailing: widget.onFocus3DView != null
          ? TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF38BDF8),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: widget.onFocus3DView,
              icon: const Icon(Icons.view_in_ar_rounded, size: 14),
              label: Text(
                tr('View 3D', '3D 보기'),
                style: const TextStyle(fontSize: 11),
              ),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              FilledButton.tonalIcon(
                key: const Key('proAddCustomObjectButton'),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  backgroundColor:
                      const Color(0xFFF59E0B).withValues(alpha: 0.22),
                  foregroundColor: const Color(0xFFFDE68A),
                  side: const BorderSide(color: Color(0xFFF59E0B)),
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                ),
                onPressed: () => _addCustomObject(targetFloor: targetFloor),
                icon: const Icon(Icons.add_box_rounded, size: 15),
                label: Text(
                  tr('+ Add My Item', '+ 내 물건·장비 추가'),
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                ),
              ),
              OutlinedButton.icon(
                key: const Key('proEquipAutoFillButton'),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: const Color(0xFF7DD3FC),
                  side: const BorderSide(color: Color(0xFF38BDF8)),
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                ),
                onPressed: () => _openEquipAutoFill(activeObj, targetFloor),
                icon: const Icon(Icons.description_outlined, size: 14),
                label: Text(
                  tr('Spec/Drawing Auto-Fill', '장비 도면·제원 자동입력'),
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ),
              OutlinedButton.icon(
                key: const Key('proManualEquipToggle'),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  backgroundColor: _showManualEquipmentForm
                      ? const Color(0xFFA78BFA).withValues(alpha: 0.16)
                      : const Color(0xFF13203A),
                  foregroundColor: const Color(0xFFE2E8F0),
                  side: BorderSide(
                    color: _showManualEquipmentForm
                        ? const Color(0xFFA78BFA)
                        : const Color(0xFF334155),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                ),
                onPressed: () {
                  if (!_showManualEquipmentForm && activeObj == null) {
                    _addCustomObject(targetFloor: targetFloor);
                  } else {
                    setState(
                      () => _showManualEquipmentForm = !_showManualEquipmentForm,
                    );
                  }
                },
                icon: Icon(
                  _showManualEquipmentForm
                      ? Icons.expand_less_rounded
                      : Icons.edit_note_rounded,
                  size: 15,
                ),
                label: Text(
                  tr('Direct Input', '직접입력'),
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          if (_equipmentAutoFilled.isNotEmpty) ...[
            const SizedBox(height: 8),
            AutoFilledBadgesBanner(
              badgeKey: const Key('proEquipmentAutoFillBadges'),
              title: tr(
                'Auto-Filled Equipment Properties',
                '제원표·도면에서 자동 입력된 장비 조건',
              ),
              fields: _equipmentAutoFilled,
              onClear: () => setState(() => _equipmentAutoFilled = const []),
            ),
          ],
          if (_showManualEquipmentForm && activeObj != null) ...[
            const SizedBox(height: 8),
            EquipmentPhysicalEditorCard(
              config: cfg,
              object: activeObj,
              autoFilledFields: _equipmentAutoFilled,
              onChanged: (next) {
                setState(() => _selectedObjectId = next.id);
                _updateActiveObject(next);
              },
            ),
          ],
          const SizedBox(height: 8),
          _subLabel(tr('1-Tap Equipment / Object Presets', '사물 / 장비 원클릭 배치')),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: PlacedObjectPresets.catalog.map((p) {
              return ActionChip(
                backgroundColor: const Color(0xFF152036),
                side: const BorderSide(color: Color(0xFF283B5E)),
                visualDensity: VisualDensity.compact,
                avatar: const Icon(
                  Icons.add_box_outlined,
                  size: 14,
                  color: Color(0xFFF59E0B),
                ),
                label: Text(
                  '${p.name} (${p.weightTon.toStringAsFixed(1)}t)',
                  style: const TextStyle(
                    color: Color(0xFFE2E8F0),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onPressed: () => _placePresetObject(p),
              );
            }).toList(),
          ),
          if (cfg.placedObjects.isNotEmpty) ...[
            const SizedBox(height: 10),
            _subLabel(
              tr(
                'Placed Objects (${cfg.placedObjects.length})',
                '배치된 사물 목록 (${cfg.placedObjects.length}개)',
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: cfg.placedObjects.map((o) {
                final selected = activeObj?.id == o.id;
                return InputChip(
                  selected: selected,
                  selectedColor:
                      const Color(0xFFF59E0B).withValues(alpha: 0.24),
                  backgroundColor: const Color(0xFF152036),
                  side: BorderSide(
                    color: selected
                        ? const Color(0xFFF59E0B)
                        : const Color(0xFF283B5E),
                  ),
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    '${o.floor}F • ${o.name} (${o.weightTon.toStringAsFixed(1)}t)',
                    style: TextStyle(
                      color: selected ? Colors.white : const Color(0xFFCBD5E1),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: () => setState(() => _selectedObjectId = o.id),
                  onDeleted: () => _removeObject(o.id),
                  deleteIconColor: const Color(0xFF94A3B8),
                );
              }).toList(),
            ),
          ],
          if (activeObj != null) ...[
            const SizedBox(height: 12),
            // Floor Selector Chips
            Row(
              children: [
                Text(
                  tr('Floor:', '배치 층:'),
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (int f = 1; f <= cfg.stories; f++)
                          Padding(
                            padding: const EdgeInsets.only(right: 5),
                            child: _specChip('${f}F', activeObj.floor == f, () {
                              _updateActiveObject(activeObj.copyWith(floor: f));
                            }, activeColor: const Color(0xFFF59E0B)),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            // 2D Interactive Floor Plan Placer
            Row(
              children: [
                Expanded(
                  child: _subLabel(
                    tr(
                      '${targetFloor}F 2D Floor Plan (Tap/Drag to Move)',
                      '${targetFloor}F 평면 도면 배치 (탭·드래그로 위치 이동)',
                    ),
                  ),
                ),
                Text(
                  'X=${activeObj.xM.toStringAsFixed(1)}m, Y=${activeObj.yM.toStringAsFixed(1)}m',
                  style: const TextStyle(
                    color: Color(0xFF38BDF8),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _InteractiveFloorPlanPlacer(
              config: cfg,
              result: widget.result,
              floor: targetFloor,
              activeObject: activeObj,
              blueprintImageBytes: widget.blueprintImageBytes,
              onPositionChanged: (x, y) {
                _updateActiveObject(activeObj.copyWith(xM: x, yM: y));
              },
            ),
            const SizedBox(height: 10),
            // Weight Control (kg / ton / kN)
            Row(
              children: [
                Text(
                  tr('Object Weight:', '사물 중량:'),
                  style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11.5),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${activeObj.weightKg.toStringAsFixed(0)} kg (${activeObj.weightTon.toStringAsFixed(2)}t • ${activeObj.weightKN.toStringAsFixed(1)} kN)',
                    textAlign: TextAlign.right,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFF59E0B),
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
            Slider(
              value: activeObj.weightKg.clamp(100.0, 25000.0),
              min: 100,
              max: 25000,
              divisions: 249,
              activeColor: const Color(0xFFF59E0B),
              onChanged: (v) {
                _updateActiveObject(
                  activeObj.copyWith(weightKg: (v / 100).round() * 100.0),
                );
              },
            ),
            Wrap(
              spacing: 5,
              runSpacing: 4,
              children: [
                for (final delta in [-2000.0, -500.0, 500.0, 2000.0, 5000.0])
                  _specChip(
                    '${delta > 0 ? "+" : ""}${(delta / 1000).toStringAsFixed(delta % 1000 == 0 ? 0 : 1)}t',
                    false,
                    () {
                      final nextW =
                          (activeObj.weightKg + delta).clamp(100.0, 50000.0);
                      _updateActiveObject(activeObj.copyWith(weightKg: nextW));
                    },
                  ),
              ],
            ),
            const SizedBox(height: 10),
            // Size Controls (Width × Depth × Height)
            _sizeSliderRow(
              tr('Width (W)', '가로 크기 (W)'),
              '${activeObj.widthM.toStringAsFixed(1)} m',
              activeObj.widthM.clamp(0.4, 6.0),
              0.4,
              6.0,
              (v) => _updateActiveObject(
                activeObj.copyWith(widthM: (v * 10).round() / 10.0),
              ),
            ),
            _sizeSliderRow(
              tr('Depth (D)', '세로 크기 (D)'),
              '${activeObj.depthM.toStringAsFixed(1)} m',
              activeObj.depthM.clamp(0.4, 6.0),
              0.4,
              6.0,
              (v) => _updateActiveObject(
                activeObj.copyWith(depthM: (v * 10).round() / 10.0),
              ),
            ),
            _sizeSliderRow(
              tr('Height (H)', '높이 (H)'),
              '${activeObj.heightM.toStringAsFixed(1)} m',
              activeObj.heightM.clamp(0.3, 3.5),
              0.3,
              3.5,
              (v) => _updateActiveObject(
                activeObj.copyWith(heightM: (v * 10).round() / 10.0),
              ),
            ),
            const SizedBox(height: 6),
            // Footprint Area & Ground Contact Pressure Summary
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF131D33),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF24344F)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _miniStat(
                      tr('Footprint Area', '접지 면적'),
                      '${activeObj.footprintAreaM2.toStringAsFixed(2)} m²',
                      const Color(0xFF38BDF8),
                    ),
                  ),
                  Expanded(
                    child: _miniStat(
                      tr('Contact Press.', '접지 면압'),
                      '${activeObj.contactPressureKNm2.toStringAsFixed(1)} kN/m²',
                      const Color(0xFFF59E0B),
                    ),
                  ),
                  Expanded(
                    child: _miniStat(
                      tr('Area Load', '평당 하중'),
                      '${activeObj.contactPressureKgfM2.toStringAsFixed(0)} kg/m²',
                      const Color(0xFFA78BFA),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildThresholdDashboard(
    BuildingConfig cfg,
    ObjectThresholdAssessment a,
  ) {
    final color = StressColormap.statusColor(a.governingRatio);
    final easyExplanation = EasyLoadExplainer.explain(
      assessment: a,
      config: cfg,
    );
    final marginText = a.isOverThreshold
        ? tr(
            'Over limit by ${(a.proximityPercent - 100.0).toStringAsFixed(1)}%!',
            '임계치 ${(a.proximityPercent - 100.0).toStringAsFixed(1)}% 초과!',
          )
        : tr(
            '${a.remainingMarginPercent.toStringAsFixed(1)}% margin to limit',
            '임계치까지 여유 ${a.remainingMarginPercent.toStringAsFixed(1)}%',
          );

    return _card(
      title: tr(
        '3. Real-Time Threshold Diagnosis (${a.object.floor}F • ${a.object.name})',
        '3. 임계치 근접도 실시간 진단 (${a.object.floor}F • ${a.object.name})',
      ),
      icon: Icons.speed_rounded,
      accent: color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Main Threshold Proximity Meter
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: color.withValues(alpha: 0.65)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            a.verdictLabel,
                            style: TextStyle(
                              color: color,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            tr(
                              'Governing: ${a.governingFactorLabel}',
                              '지배 항목: ${a.governingFactorLabel}',
                            ),
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFFCBD5E1),
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${a.proximityPercent.toStringAsFixed(1)}%',
                          style: TextStyle(
                            color: color,
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Text(
                          marginText,
                          style: TextStyle(
                            color: color,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: a.governingRatio.clamp(0.0, 1.0),
                    minHeight: 10,
                    backgroundColor: const Color(0xFF0F172A),
                    color: color,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Exact Allowable Max Weight Reverse-Calculation Box
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF131D33),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF24344F)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _miniStat(
                    tr('Current Weight', '현재 배치 중량'),
                    '${a.object.weightKg.toStringAsFixed(0)} kg',
                    Colors.white,
                  ),
                ),
                Expanded(
                  child: _miniStat(
                    tr('Max Allowable (100%)', '임계치(100%) 한계'),
                    '${a.allowableMaxWeightKg.toStringAsFixed(0)} kg',
                    const Color(0xFF38BDF8),
                  ),
                ),
                Expanded(
                  child: _miniStat(
                    a.additionalAllowableKg >= 0
                        ? tr('Remaining Margin', '추가 가능 여유')
                        : tr('Overload Amount', '초과 중량'),
                    '${a.additionalAllowableKg >= 0 ? "+" : ""}${a.additionalAllowableKg.toStringAsFixed(0)} kg',
                    a.additionalAllowableKg >= 0
                        ? const Color(0xFF10B981)
                        : const Color(0xFFEF4444),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          EasyLoadExplanationCard(
            explanation: easyExplanation,
            assessment: a,
            compact: true,
            onMoveToSafeSpot: () {
              HapticFeedback.selectionClick();
              final pos = ObjectPlacementAnalyzer.nearestColumnPosition(
                cfg,
                a.object.xM,
                a.object.yM,
                a.object.widthM,
                a.object.depthM,
              );
              _updateActiveObject(a.object.copyWith(xM: pos.$1, yM: pos.$2));
            },
            onAddSpreaderPlate: () {
              HapticFeedback.selectionClick();
              _updateActiveObject(
                a.object.copyWith(
                  widthM: (a.object.widthM + 0.6).clamp(0.4, cfg.totalWidthX),
                  depthM: (a.object.depthM + 0.6).clamp(0.4, cfg.totalDepthY),
                ),
              );
            },
          ),
          const SizedBox(height: 10),

          // 4 Structural Threshold Breakdown Bars (Before -> After)
          _subLabel(
            tr(
              '4 Key Structural Threshold Ratios (Before → After)',
              '4대 구조 임계치 항목별 근접률 (배치 전 → 후)',
            ),
          ),
          const SizedBox(height: 6),
          _thresholdBar(
            tr(
              'Slab Punching Shear (φVn=${a.punchingCapacityKN.toStringAsFixed(0)} kN)',
              '슬래브 펀칭전단 (φVn=${a.punchingCapacityKN.toStringAsFixed(0)} kN)',
            ),
            a.punchingShearRatio,
            '0% → ${(a.punchingShearRatio * 100).toStringAsFixed(1)}%',
          ),
          const SizedBox(height: 7),
          _thresholdBar(
            tr(
              'Local Slab Flexure (${a.designLiveLoadRatio.toStringAsFixed(1)}× Design Live Load)',
              '슬래브 국부 휨·면압 (설계활하중 대비 ${a.designLiveLoadRatio.toStringAsFixed(1)}배)',
            ),
            a.slabStressRatio,
            '${(a.slabStressBeforeRatio * 100).toStringAsFixed(0)}% → ${(a.slabStressRatio * 100).toStringAsFixed(1)}%',
          ),
          const SizedBox(height: 7),
          _thresholdBar(
            tr(
              'Supporting Beam KDS 41 (${a.supportingBeamTag})',
              '지지 보 KDS 41 (${a.supportingBeamTag})',
            ),
            a.supportingBeamRatioAfter,
            '${(a.supportingBeamRatioBefore * 100).toStringAsFixed(0)}% → ${(a.supportingBeamRatioAfter * 100).toStringAsFixed(1)}%',
          ),
          const SizedBox(height: 7),
          _thresholdBar(
            tr(
              'Supporting Column PMM (${a.supportingColumnTag})',
              '지지 기둥 PMM (${a.supportingColumnTag})',
            ),
            a.supportingColumnRatioAfter,
            '${(a.supportingColumnRatioBefore * 100).toStringAsFixed(0)}% → ${(a.supportingColumnRatioAfter * 100).toStringAsFixed(1)}%',
          ),
          const SizedBox(height: 10),

          // Engineering Advice
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: const Color(0xFF0B1221),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFF1E2D4A)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lightbulb_outline_rounded, size: 15, color: color),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    a.engineeringAdvice,
                    style: const TextStyle(
                      color: Color(0xFFCBD5E1),
                      fontSize: 11,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // One-Tap Optimization Buttons
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF38BDF8),
                    side: BorderSide(
                      color: const Color(0xFF38BDF8).withValues(alpha: 0.55),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    final pos = ObjectPlacementAnalyzer.nearestColumnPosition(
                      cfg,
                      a.object.xM,
                      a.object.yM,
                      a.object.widthM,
                      a.object.depthM,
                    );
                    _updateActiveObject(
                      a.object.copyWith(xM: pos.$1, yM: pos.$2),
                    );
                  },
                  icon: const Icon(Icons.my_location_rounded, size: 15),
                  label: Text(
                    tr('Move Near Column', '기둥 인접부 이동'),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF10B981),
                    side: BorderSide(
                      color: const Color(0xFF10B981).withValues(alpha: 0.55),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    _updateActiveObject(
                      a.object.copyWith(
                        widthM: (a.object.widthM + 0.6).clamp(0.4, 6.0),
                        depthM: (a.object.depthM + 0.6).clamp(0.4, 6.0),
                      ),
                    );
                  },
                  icon: const Icon(Icons.open_in_full_rounded, size: 14),
                  label: Text(
                    tr('Spreader Plate +0.6m', '하중분산판 +0.6m'),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyAssessmentPrompt() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF10192D),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF24344F)),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.speed_rounded,
            color: Color(0xFF38BDF8),
            size: 28,
          ),
          const SizedBox(height: 6),
          Text(
            tr(
              'Place an object to calculate structural thresholds immediately',
              '사물을 배치하면 임계치 근접도가 즉시 계산됩니다',
            ),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            tr(
              'Pick a preset above (MRI, Server Rack, CNC, Water Tank) or select a structural blueprint template first.',
              '위에서 MRI · 서버랙 · CNC · 수조 프리셋 중 하나를 누르거나 건물 도면 사양을 먼저 선택해 보세요.',
            ),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFF59E0B),
              foregroundColor: const Color(0xFF0A0F1C),
            ),
            onPressed: () =>
                _placePresetObject(PlacedObjectPresets.catalog.first),
            icon: const Icon(Icons.add_box_rounded, size: 16),
            label: Text(
              tr(
                'Quick Test: Place MRI Scanner (4.5t • 2.2×1.8m)',
                'MRI 장비 (4.5t • 2.2×1.8m) 바로 배치해보기',
              ),
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card({
    required String title,
    required IconData icon,
    required Color accent,
    Widget? trailing,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: UiTokens.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: accent),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: UiTokens.textPrimary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 11),
          child,
        ],
      ),
    );
  }

  Widget _subLabel(String text) {
    return Text(
      text,
      style: const TextStyle(
        color: UiTokens.textSecondary,
        fontSize: 10.5,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  Widget _specRow(String label, List<Widget> chips) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 58,
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              label,
              style: const TextStyle(
                color: UiTokens.textMuted,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        Expanded(
          child: Wrap(spacing: 5, runSpacing: 5, children: chips),
        ),
      ],
    );
  }

  Widget _specChip(
    String label,
    bool active,
    VoidCallback onTap, {
    Color activeColor = UiTokens.accentSolid,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
        decoration: BoxDecoration(
          color: active
              ? activeColor.withValues(alpha: 0.18)
              : UiTokens.bgSubtle,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: active
                ? activeColor.withValues(alpha: 0.6)
                : UiTokens.borderHairline,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? Colors.white : UiTokens.textSecondary,
            fontSize: 10.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _sizeSliderRow(
    String label,
    String valLabel,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) {
    return Row(
      children: [
        SizedBox(
          width: 78,
          child: Text(
            label,
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            ),
            child: Slider(
              value: value,
              min: min,
              max: max,
              activeColor: const Color(0xFF38BDF8),
              onChanged: onChanged,
            ),
          ),
        ),
        SizedBox(
          width: 44,
          child: Text(
            valLabel,
            textAlign: TextAlign.right,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }

  Widget _miniStat(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 9.5),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: color,
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Widget _thresholdBar(String label, double ratio, String deltaText) {
    final color = StressColormap.statusColor(ratio);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(color: Color(0xFFCBD5E1), fontSize: 10.5),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              deltaText,
              style: TextStyle(
                color: color,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: ratio.clamp(0.0, 1.0),
            minHeight: 6,
            backgroundColor: const Color(0xFF1E293B),
            color: color,
          ),
        ),
      ],
    );
  }
}

/// Interactive 2D Structural Blueprint Floor Plan for tap/drag object placement.
class _InteractiveFloorPlanPlacer extends StatelessWidget {
  final BuildingConfig config;
  final SimulationResult result;
  final int floor;
  final PlacedObjectSpec activeObject;
  final Uint8List? blueprintImageBytes;
  final void Function(double xM, double yM) onPositionChanged;

  const _InteractiveFloorPlanPlacer({
    required this.config,
    required this.result,
    required this.floor,
    required this.activeObject,
    required this.blueprintImageBytes,
    required this.onPositionChanged,
  });

  void _updateFromLocalOffset(Offset pos, Size size) {
    const pad = 22.0;
    final drawW = math.max(size.width - pad * 2, 10.0);
    final drawH = math.max(size.height - pad * 2, 10.0);
    final totalX = math.max(config.totalWidthX, 1.0);
    final totalY = math.max(config.totalDepthY, 1.0);
    final scale = math.min(drawW / totalX, drawH / totalY);
    final ox = (size.width - totalX * scale) * 0.5;
    final oy = (size.height - totalY * scale) * 0.5;

    final wx = ((pos.dx - ox) / scale).clamp(0.0, totalX);
    final wy = (totalY - (pos.dy - oy) / scale).clamp(0.0, totalY);
    onPositionChanged(
      (wx * 10).round() / 10.0,
      (wy * 10).round() / 10.0,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 175,
      decoration: BoxDecoration(
        color: const Color(0xFF0A1120),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF283B5E)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = Size(constraints.maxWidth, constraints.maxHeight);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _updateFromLocalOffset(d.localPosition, size),
              onPanUpdate: (d) => _updateFromLocalOffset(d.localPosition, size),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (blueprintImageBytes != null)
                    Opacity(
                      opacity: 0.35,
                      child: Image.memory(
                        blueprintImageBytes!,
                        fit: BoxFit.contain,
                      ),
                    ),
                  CustomPaint(
                    painter: _FloorPlanBlueprintPainter(
                      config: config,
                      result: result,
                      floor: floor,
                      activeObject: activeObject,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _FloorPlanBlueprintPainter extends CustomPainter {
  final BuildingConfig config;
  final SimulationResult result;
  final int floor;
  final PlacedObjectSpec activeObject;

  _FloorPlanBlueprintPainter({
    required this.config,
    required this.result,
    required this.floor,
    required this.activeObject,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 24.0;
    final drawW = math.max(size.width - pad * 2, 10.0);
    final drawH = math.max(size.height - pad * 2, 10.0);
    final totalX = math.max(config.totalWidthX, 1.0);
    final totalY = math.max(config.totalDepthY, 1.0);
    final scale = math.min(drawW / totalX, drawH / totalY);
    final ox = (size.width - totalX * scale) * 0.5;
    final oy = (size.height - totalY * scale) * 0.5;

    Offset toScreen(double xM, double yM) =>
        Offset(ox + xM * scale, oy + (totalY - yM) * scale);

    // 1. High-resolution bilinearly interpolated 10x10 slab stress heatmap + iso-stress contours
    const subN = 10;
    for (final s in result.slabs) {
      if (s.floor != floor) continue;
      final dx = (s.x1 - s.x0) / subN;
      final dy = (s.y1 - s.y0) / subN;

      double sampleSlab(double u, double v) {
        final gxF = (u * 3.0).clamp(0.0, 3.0);
        final gyF = (v * 3.0).clamp(0.0, 3.0);
        final ix0 = gxF.floor().clamp(0, 2);
        final iy0 = gyF.floor().clamp(0, 2);
        final tx = gxF - ix0;
        final ty = gyF - iy0;
        final r00 = s.contourRatios[iy0][ix0];
        final r10 = s.contourRatios[iy0][ix0 + 1];
        final r01 = s.contourRatios[iy0 + 1][ix0];
        final r11 = s.contourRatios[iy0 + 1][ix0 + 1];
        final top = r00 * (1.0 - tx) + r10 * tx;
        final bot = r01 * (1.0 - tx) + r11 * tx;
        return top * (1.0 - ty) + bot * ty;
      }

      final vals = List.generate(
        subN + 1,
        (iy) => List.generate(subN + 1, (ix) => sampleSlab(ix / subN, iy / subN)),
      );

      for (int iy = 0; iy < subN; iy++) {
        for (int ix = 0; ix < subN; ix++) {
          final xA = s.x0 + ix * dx;
          final yA = s.y0 + iy * dy;
          final avgR = 0.25 *
              (vals[iy][ix] +
                  vals[iy][ix + 1] +
                  vals[iy + 1][ix + 1] +
                  vals[iy + 1][ix]);
          final rect = Rect.fromPoints(
            toScreen(xA, yA + dy),
            toScreen(xA + dx, yA),
          );
          canvas.drawRect(
            rect,
            Paint()..color = StressColormap.sample(avgR).withValues(alpha: 0.28),
          );
        }
      }

      // Iso-stress contour lines (등응력선)
      for (final level in const [0.35, 0.55, 0.75, 0.95]) {
        final isoPaint = Paint()
          ..color = StressColormap.sample(level).withValues(alpha: 0.72)
          ..strokeWidth = level >= 0.75 ? 1.1 : 0.7;
        for (int iy = 0; iy < subN; iy++) {
          for (int ix = 0; ix < subN; ix++) {
            final v0 = vals[iy][ix];
            final v1 = vals[iy][ix + 1];
            final v2 = vals[iy + 1][ix + 1];
            final v3 = vals[iy + 1][ix];
            final xA = s.x0 + ix * dx;
            final yA = s.y0 + iy * dy;
            final p0 = toScreen(xA, yA);
            final p1 = toScreen(xA + dx, yA);
            final p2 = toScreen(xA + dx, yA + dy);
            final p3 = toScreen(xA, yA + dy);

            final hits = <Offset>[];
            void check(double va, double vb, Offset pa, Offset pb) {
              if ((va < level && vb >= level) || (vb < level && va >= level)) {
                final d = (vb - va).abs();
                final t = d < 1e-6 ? 0.5 : (level - va) / (vb - va);
                hits.add(Offset.lerp(pa, pb, t.clamp(0.0, 1.0))!);
              }
            }

            check(v0, v1, p0, p1);
            check(v1, v2, p1, p2);
            check(v2, v3, p2, p3);
            check(v3, v0, p3, p0);
            if (hits.length >= 2) {
              canvas.drawLine(hits[0], hits[1], isoPaint);
            }
          }
        }
      }
    }

    // 2. Subtle architectural 1.5m sub-grid + double-line structural girders
    final subPaint = Paint()
      ..color = const Color(0xFF334155).withValues(alpha: 0.22)
      ..strokeWidth = 0.5;
    for (double x = 0; x <= totalX + 0.01; x += 2.0) {
      canvas.drawLine(toScreen(x, 0), toScreen(x, totalY), subPaint);
    }
    for (double y = 0; y <= totalY + 0.01; y += 2.0) {
      canvas.drawLine(toScreen(0, y), toScreen(totalX, y), subPaint);
    }

    final gx = config.gridX;
    final gy = config.gridY;
    final girderOuter = Paint()
      ..color = const Color(0xFF475569).withValues(alpha: 0.78)
      ..strokeWidth = 3.2;
    final girderCenter = Paint()
      ..color = const Color(0xFF94A3B8).withValues(alpha: 0.45)
      ..strokeWidth = 0.7;
    for (final x in gx) {
      final a = toScreen(x, 0);
      final b = toScreen(x, totalY);
      canvas.drawLine(a, b, girderOuter);
      canvas.drawLine(a, b, girderCenter);
    }
    for (final y in gy) {
      final a = toScreen(0, y);
      final b = toScreen(totalX, y);
      canvas.drawLine(a, b, girderOuter);
      canvas.drawLine(a, b, girderCenter);
    }

    // 3. Core Shear Walls on this floor (thick cyan architectural wall bars)
    for (final sw in result.shearWalls) {
      if (sw.floor != floor) continue;
      final a = toScreen(sw.x0, sw.y0);
      final b = toScreen(sw.x1, sw.y1);
      canvas.drawLine(
        a,
        b,
        Paint()
          ..color = const Color(0xFF38BDF8).withValues(alpha: 0.85)
          ..strokeWidth = 5.0
          ..strokeCap = StrokeCap.square,
      );
    }

    // 4. Grid bubbles + real architectural span dimensions
    for (int i = 0; i < gx.length; i++) {
      final p = toScreen(gx[i], 0);
      _drawText(canvas, 'X${i + 1}', Offset(p.dx, p.dy + 11), bold: true);
      if (i < gx.length - 1) {
        final mid = toScreen((gx[i] + gx[i + 1]) * 0.5, totalY);
        _drawText(
          canvas,
          '${config.spansX[i].toStringAsFixed(1)}m',
          Offset(mid.dx, mid.dy - 9),
          color: const Color(0xFF64748B),
        );
      }
    }
    for (int j = 0; j < gy.length; j++) {
      final p = toScreen(0, gy[j]);
      _drawText(
        canvas,
        String.fromCharCode(65 + (j % 26)),
        Offset(p.dx - 12, p.dy),
        bold: true,
      );
      if (j < gy.length - 1) {
        final mid = toScreen(totalX, (gy[j] + gy[j + 1]) * 0.5);
        _drawText(
          canvas,
          '${config.spansY[j].toStringAsFixed(1)}m',
          Offset(mid.dx + 12, mid.dy),
          color: const Color(0xFF64748B),
        );
      }
    }

    // 5. Structural Columns (solid concrete/steel blocks with crisp outline)
    for (final x in gx) {
      for (final y in gy) {
        final c = toScreen(x, y);
        final r = Rect.fromCenter(center: c, width: 6.5, height: 6.5);
        canvas.drawRect(r, Paint()..color = const Color(0xFF38BDF8));
        canvas.drawRect(
          r,
          Paint()
            ..color = const Color(0xFF0A1120)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0,
        );
      }
    }

    // 6. Existing point loads on this floor (bullseye markers)
    for (final pl in config.pointLoads) {
      if (pl.floor != floor) continue;
      final pt = toScreen(pl.xM, pl.yM);
      canvas.drawCircle(
        pt,
        4.5,
        Paint()..color = const Color(0xFFFF4D6D).withValues(alpha: 0.3),
      );
      canvas.drawCircle(
        pt,
        2.2,
        Paint()..color = const Color(0xFFFF4D6D),
      );
    }

    // 7. Placed Objects + KDS 41 b0 punching shear dashed ring + crosshair coordinate guides
    final dSlabM = math.max((config.slabThicknessMm / 1000.0) - 0.03, 0.14);
    for (final obj in config.placedObjects) {
      if (obj.floor != floor) continue;
      final isSel = obj.id == activeObject.id;
      final x0 = (obj.xM - obj.widthM * 0.5).clamp(0.0, totalX);
      final x1 = (obj.xM + obj.widthM * 0.5).clamp(0.0, totalX);
      final y0 = (obj.yM - obj.depthM * 0.5).clamp(0.0, totalY);
      final y1 = (obj.yM + obj.depthM * 0.5).clamp(0.0, totalY);
      final rect = Rect.fromPoints(toScreen(x0, y1), toScreen(x1, y0));
      final col = isSel ? const Color(0xFFF59E0B) : const Color(0xFF38BDF8);

      // Crosshair coordinate guides for selected object
      if (isSel) {
        final guidePaint = Paint()
          ..color = col.withValues(alpha: 0.35)
          ..strokeWidth = 0.8;
        final centerScr = toScreen(obj.xM, obj.yM);
        canvas.drawLine(
          Offset(ox, centerScr.dy),
          Offset(ox + totalX * scale, centerScr.dy),
          guidePaint,
        );
        canvas.drawLine(
          Offset(centerScr.dx, oy),
          Offset(centerScr.dx, oy + totalY * scale),
          guidePaint,
        );

        // KDS 41 b0 punching shear critical perimeter (d/2 outside footprint)
        final bx0 = (x0 - dSlabM * 0.5).clamp(0.0, totalX);
        final bx1 = (x1 + dSlabM * 0.5).clamp(0.0, totalX);
        final by0 = (y0 - dSlabM * 0.5).clamp(0.0, totalY);
        final by1 = (y1 + dSlabM * 0.5).clamp(0.0, totalY);
        final punchRect = Rect.fromPoints(toScreen(bx0, by1), toScreen(bx1, by0));
        canvas.drawRect(
          punchRect,
          Paint()..color = col.withValues(alpha: 0.14),
        );
        canvas.drawRect(
          punchRect,
          Paint()
            ..color = col.withValues(alpha: 0.72)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0,
        );
      }

      // Equipment footprint box with diagonal CAD hatch
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(3)),
        Paint()..color = col.withValues(alpha: isSel ? 0.50 : 0.25),
      );
      canvas.save();
      canvas.clipRect(rect);
      final hatchPaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.22)
        ..strokeWidth = 0.7;
      for (double s = -rect.height; s < rect.width + rect.height; s += 5.5) {
        canvas.drawLine(
          Offset(rect.left + s, rect.bottom),
          Offset(rect.left + s + rect.height, rect.top),
          hatchPaint,
        );
      }
      canvas.restore();

      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(3)),
        Paint()
          ..color = col
          ..style = PaintingStyle.stroke
          ..strokeWidth = isSel ? 2.0 : 1.2,
      );
      _drawText(
        canvas,
        '${obj.weightTon.toStringAsFixed(1)}t',
        rect.center,
        color: Colors.white,
        bold: true,
      );
    }
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset center, {
    Color color = const Color(0xFF94A3B8),
    bool bold = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: 8.5,
          fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
          fontFamily: 'Roboto',
          fontFamilyFallback: const [
            'Noto Sans KR',
            'Malgun Gothic',
            'Apple SD Gothic Neo',
          ],
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _FloorPlanBlueprintPainter oldDelegate) => true;
}
