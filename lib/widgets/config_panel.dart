import 'dart:convert';
import 'package:material_ui/material_ui.dart';

import '../engine/app_l10n.dart';
import '../engine/dxf_importer.dart';
import '../engine/ifc_importer.dart';
import '../engine/mgt_importer.dart';
import '../models/structural_models.dart';
import 'viewport_3d.dart';

/// Building geometry (uniform & variable spans/heights), DXF/IFC/MGT/BIMS import,
/// KDS 41 gravity & lateral loads, Q4 shear walls, RFI pins, and 3D viewport controls.
class BuildingConfigPanel extends StatelessWidget {
  final BuildingConfig config;
  final Viewport3DOptions viewOptions;
  final ValueChanged<BuildingConfig> onConfigChanged;
  final ValueChanged<Viewport3DOptions> onViewOptionsChanged;

  const BuildingConfigPanel({
    super.key,
    required this.config,
    required this.viewOptions,
    required this.onConfigChanged,
    required this.onViewOptionsChanged,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        // 1. Model Presets + Real Blueprint/Model Importers (IFC 4.3 / DXF / .mgt / .bims)
        _sectionCard(
          title: tr('Building Presets & Blueprint/BIM Import', '건축물 프리셋 및 도면·BIM 가져오기'),
          icon: Icons.apartment_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: BuildingPresets.all.map((preset) {
                  final selected = preset.name == config.name;
                  return ChoiceChip(
                    label: Text(
                      preset.name,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected
                            ? const Color(0xFF0A0F1C)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    selected: selected,
                    selectedColor: const Color(0xFF38BDF8),
                    backgroundColor: const Color(0xFF172238),
                    side: BorderSide(
                      color: selected
                          ? const Color(0xFF38BDF8)
                          : const Color(0xFF283957),
                    ),
                    onSelected: (_) => onConfigChanged(preset),
                  );
                }).toList(),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    style: _compactOutlineStyle,
                    onPressed: () => _showIfcImportDialog(context),
                    icon: const Icon(Icons.view_in_ar_rounded, size: 14),
                    label: const Text('IFC 4.3', style: TextStyle(fontSize: 11)),
                  ),
                  OutlinedButton.icon(
                    style: _compactOutlineStyle,
                    onPressed: () => _showDxfImportDialog(context),
                    icon: const Icon(Icons.grid_on_rounded, size: 14),
                    label: Text(
                      tr('DXF Plan', 'DXF 도면'),
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                  OutlinedButton.icon(
                    style: _compactOutlineStyle,
                    onPressed: () => _showMgtImportDialog(context),
                    icon: const Icon(Icons.upload_file_rounded, size: 14),
                    label: const Text('midas .mgt', style: TextStyle(fontSize: 11)),
                  ),
                  OutlinedButton.icon(
                    style: _compactOutlineStyle,
                    onPressed: () => _showJsonImportDialog(context),
                    icon: const Icon(Icons.folder_open_rounded, size: 14),
                    label: Text(
                      tr('Load .bims', '저장 .bims'),
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 2. KDS 41 Load Combination & 3D Visualization (including BMD / SFD)
        _sectionCard(
          title: tr('KDS 41 Load Combos & 3D Diagrams', 'KDS 41 하중조합 및 3D 다이어그램'),
          icon: Icons.layers_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _dropdownField<LoadCombinationType>(
                label: tr('Load Combination', '하중조합 (Load Combination)'),
                value: config.loadCombination,
                items: LoadCombinationType.values
                    .map(
                      (c) => DropdownMenuItem(
                        value: c,
                        child: Text(c.label, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) {
                    onConfigChanged(config.copyWith(loadCombination: v));
                  }
                },
              ),
              const SizedBox(height: 4),
              Text(
                config.loadCombination.description,
                style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5),
              ),
              const SizedBox(height: 10),
              _dropdownField<VisualizationMetric>(
                label: tr('3D Color Contour / Force Diagrams (BMD·SFD)', '3D 컬러 컨투어 / 부재력도 (BMD·SFD)'),
                value: viewOptions.metric,
                items: VisualizationMetric.values
                    .map(
                      (m) => DropdownMenuItem(
                        value: m,
                        child: Text(m.label, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) {
                    onViewOptionsChanged(viewOptions.copyWith(metric: v));
                  }
                },
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  _togglePill(
                    tr('Slab Contour', '슬래브 컨투어'),
                    viewOptions.showSlabs,
                    (v) => onViewOptionsChanged(viewOptions.copyWith(showSlabs: v)),
                  ),
                  _togglePill(
                    tr('Deformed Overlay', '변형도 오버레이'),
                    viewOptions.showDeformed,
                    (v) => onViewOptionsChanged(viewOptions.copyWith(showDeformed: v)),
                  ),
                  _togglePill(
                    tr('Show Internal Loads', '내부하중 표시'),
                    viewOptions.showPointLoads,
                    (v) => onViewOptionsChanged(viewOptions.copyWith(showPointLoads: v)),
                  ),
                ],
              ),
              if (viewOptions.showDeformed && !viewOptions.metric.isDiagramMode) ...[
                const SizedBox(height: 6),
                _sliderRow(
                  label: tr('Deformation Scale', '변형 배율'),
                  valueLabel: '${viewOptions.deformationScale.toStringAsFixed(0)}x',
                  value: viewOptions.deformationScale,
                  min: 10,
                  max: 250,
                  divisions: 24,
                  onChanged: (v) =>
                      onViewOptionsChanged(viewOptions.copyWith(deformationScale: v)),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 3. Internal Loads (Floor + Point + Wall Line + Bay Patch Loads)
        _sectionCard(
          title: tr('Internal Loads (Floor · Point · Line · Patch)', '내부 하중 (바닥 · 집중 · 선하중 · 구역)'),
          icon: Icons.arrow_downward_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _dropdownField<OccupancyType>(
                label: tr('Building Occupancy (KDS 41 12 00)', '건축물 용도 (KDS 41 12 00)'),
                value: config.occupancy,
                items: OccupancyType.values
                    .map(
                      (o) => DropdownMenuItem(
                        value: o,
                        child: Text(
                          '${o.label} (${o.defaultLiveLoadKNm2.toStringAsFixed(1)} kN/m²)',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) {
                    onConfigChanged(
                      config.copyWith(
                        occupancy: v,
                        liveLoadKNm2: v.defaultLiveLoadKNm2,
                      ),
                    );
                  }
                },
              ),
              const SizedBox(height: 8),
              _sliderRow(
                label: tr('Floor Live Load (LL)', '바닥 활하중 (LL)'),
                valueLabel: '${config.liveLoadKNm2.toStringAsFixed(1)} kN/m²',
                value: config.liveLoadKNm2,
                min: 0.5,
                max: 15.0,
                divisions: 29,
                onChanged: (v) => onConfigChanged(config.copyWith(liveLoadKNm2: v)),
              ),
              _sliderRow(
                label: tr('Superimposed Dead Load (SDL)', '추가 고정하중 (마감·설비 SDL)'),
                valueLabel: '${config.sdlKNm2.toStringAsFixed(1)} kN/m²',
                value: config.sdlKNm2,
                min: 0.5,
                max: 8.0,
                divisions: 15,
                onChanged: (v) => onConfigChanged(config.copyWith(sdlKNm2: v)),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      tr('Include Structure Self-Weight', '구조체 자중(Self-Weight) 자동 반영'),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: Color(0xFFE2E8F0)),
                    ),
                  ),
                  Switch(
                    value: config.includeSelfWeight,
                    activeThumbColor: const Color(0xFF38BDF8),
                    onChanged: (v) =>
                        onConfigChanged(config.copyWith(includeSelfWeight: v)),
                  ),
                ],
              ),
              const Divider(height: 14, color: Color(0xFF24344F)),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  FilledButton.tonalIcon(
                    style: _compactFilledStyle,
                    onPressed: () => _showAddPointLoadDialog(context),
                    icon: const Icon(Icons.add_location_alt_outlined, size: 14),
                    label: Text(
                      tr('Point Load', '장비 집중'),
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    style: _compactFilledStyle,
                    onPressed: () => _showAddLineLoadDialog(context),
                    icon: const Icon(Icons.linear_scale_rounded, size: 14),
                    label: Text(
                      tr('Wall Line', '벽체 선하중'),
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    style: _compactFilledStyle,
                    onPressed: () => _showAddPatchLoadDialog(context),
                    icon: const Icon(Icons.dashboard_customize_outlined, size: 14),
                    label: Text(
                      tr('Bay Patch', '구역 할증'),
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (config.pointLoads.isEmpty &&
                  config.lineLoads.isEmpty &&
                  config.patchLoads.isEmpty)
                Text(
                  tr(
                    'No special internal loads. Use the buttons above to add heavy equipment, masonry wall line loads, or server/mechanical bay patches.',
                    '특수 내부하중이 없습니다. 위 버튼으로 중량 장비, 조적벽 선하중, 전산실/기계실 구역하중을 추가하세요.',
                  ),
                  style: const TextStyle(color: Color(0xFF64748B), fontSize: 11),
                ),
              ...config.pointLoads.map(
                (pl) => _specialLoadTile(
                  color: pl.isLiveLoad
                      ? const Color(0xFFFF4D6D)
                      : const Color(0xFFFB923C),
                  title: pl.label,
                  subtitle: tr(
                    'Point ${pl.floor}F • (${pl.xM.toStringAsFixed(1)}, ${pl.yM.toStringAsFixed(1)}m) • ${pl.loadKN.toStringAsFixed(0)} kN',
                    '집중 ${pl.floor}F • (${pl.xM.toStringAsFixed(1)}, ${pl.yM.toStringAsFixed(1)}m) • ${pl.loadKN.toStringAsFixed(0)} kN',
                  ),
                  onDelete: () => onConfigChanged(
                    config.copyWith(
                      pointLoads:
                          config.pointLoads.where((e) => e.id != pl.id).toList(),
                    ),
                  ),
                ),
              ),
              ...config.lineLoads.map(
                (ll) => _specialLoadTile(
                  color: const Color(0xFFF59E0B),
                  title: ll.label,
                  subtitle: tr(
                    'Line ${ll.floor}F • L=${ll.lengthM.toStringAsFixed(1)}m • ${ll.loadKNm.toStringAsFixed(1)} kN/m',
                    '선하중 ${ll.floor}F • L=${ll.lengthM.toStringAsFixed(1)}m • ${ll.loadKNm.toStringAsFixed(1)} kN/m',
                  ),
                  onDelete: () => onConfigChanged(
                    config.copyWith(
                      lineLoads:
                          config.lineLoads.where((e) => e.id != ll.id).toList(),
                    ),
                  ),
                ),
              ),
              ...config.patchLoads.map(
                (pa) => _specialLoadTile(
                  color: const Color(0xFFC084FC),
                  title: pa.label,
                  subtitle: tr(
                    'Patch ${pa.floor}F • Bay(${pa.bayX + 1},${pa.bayY + 1}) • +${pa.extraLoadKNm2.toStringAsFixed(1)} kN/m²',
                    '구역 ${pa.floor}F • Bay(${pa.bayX + 1},${pa.bayY + 1}) • +${pa.extraLoadKNm2.toStringAsFixed(1)} kN/m²',
                  ),
                  onDelete: () => onConfigChanged(
                    config.copyWith(
                      patchLoads:
                          config.patchLoads.where((e) => e.id != pa.id).toList(),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 3b. Phase 3: Seismic/Wind Lateral, P-Delta, Core Shear Walls (Q4 Shell) & 3D RFI
        _sectionCard(
          title: tr('Seismic/Wind · P-Delta · Shear Walls · RFI', '지진·풍 횡하중 · P-Delta · 코어 전단벽 · RFI'),
          icon: Icons.waves_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sliderRow(
                label: tr('Seismic Zone Factor (KDS 41 S)', '지진구역계수 (KDS 41 S)'),
                valueLabel: '${config.lateralConfig.seismicZoneFactor.toStringAsFixed(2)} g',
                value: config.lateralConfig.seismicZoneFactor,
                min: 0.14,
                max: 0.28,
                divisions: 14,
                onChanged: (v) => onConfigChanged(
                  config.copyWith(
                    lateralConfig:
                        config.lateralConfig.copyWith(seismicZoneFactor: v),
                  ),
                ),
              ),
              _sliderRow(
                label: tr('Response Modification Factor (R)', '반응수정계수 (R)'),
                valueLabel: config.lateralConfig.responseModR.toStringAsFixed(1),
                value: config.lateralConfig.responseModR,
                min: 3.0,
                max: 8.0,
                divisions: 10,
                onChanged: (v) => onConfigChanged(
                  config.copyWith(
                    lateralConfig: config.lateralConfig.copyWith(responseModR: v),
                  ),
                ),
              ),
              _sliderRow(
                label: tr('Basic Wind Speed (V0, 26~40 m/s)', '기본풍속 (V0, 서울 26~부산 40)'),
                valueLabel: '${config.lateralConfig.basicWindSpeedMs.toStringAsFixed(0)} m/s',
                value: config.lateralConfig.basicWindSpeedMs,
                min: 22,
                max: 44,
                divisions: 22,
                onChanged: (v) => onConfigChanged(
                  config.copyWith(
                    lateralConfig:
                        config.lateralConfig.copyWith(basicWindSpeedMs: v),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      tr('Enable P-Delta 2nd-Order Effect', 'P-Delta 2차 기하비선형 효과 반영'),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: Color(0xFFE2E8F0)),
                    ),
                  ),
                  Switch(
                    value: config.lateralConfig.enablePDelta,
                    activeThumbColor: const Color(0xFF38BDF8),
                    onChanged: (v) => onConfigChanged(
                      config.copyWith(
                        lateralConfig:
                            config.lateralConfig.copyWith(enablePDelta: v),
                      ),
                    ),
                  ),
                ],
              ),
              if (!config.material.isSteel)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        tr(
                          'RC Cracked Stiffness (0.35Ig / 0.70Ig)',
                          'RC 균열단면 유효강성 (보 0.35Ig · 기둥 0.70Ig)',
                        ),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: Color(0xFFE2E8F0)),
                      ),
                    ),
                    Switch(
                      value: config.lateralConfig.useCrackedRcStiffness,
                      activeThumbColor: const Color(0xFF38BDF8),
                      onChanged: (v) => onConfigChanged(
                        config.copyWith(
                          lateralConfig: config.lateralConfig
                              .copyWith(useCrackedRcStiffness: v),
                        ),
                      ),
                    ),
                  ],
                ),
              _sliderRow(
                label: tr(
                  'Winkler Soil Spring (ks, 0=Rigid)',
                  'Winkler 지반스프링 (ks, 0=강접 기초)',
                ),
                valueLabel: config.lateralConfig.hasWinklerSoilSpring
                    ? '${config.lateralConfig.soilSpringKsMNm3.toStringAsFixed(0)} MN/m³'
                    : tr('Rigid', '강접(Rigid)'),
                value: config.lateralConfig.soilSpringKsMNm3.clamp(0.0, 60.0),
                min: 0.0,
                max: 60.0,
                divisions: 12,
                onChanged: (v) => onConfigChanged(
                  config.copyWith(
                    lateralConfig:
                        config.lateralConfig.copyWith(soilSpringKsMNm3: v),
                  ),
                ),
              ),
              if (!config.material.isSteel)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        tr(
                          'RC Monolithic Slab T-Beam Effective Flange',
                          'RC 슬래브 일체화 T형보 유효폭 강성 (KDS 41)',
                        ),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFFE2E8F0),
                        ),
                      ),
                    ),
                    Switch(
                      key: const Key('enableTBeamFlangeSwitch'),
                      value: config.lateralConfig.enableTBeamFlange,
                      activeThumbColor: const Color(0xFF38BDF8),
                      onChanged: (v) => onConfigChanged(
                        config.copyWith(
                          lateralConfig: config.lateralConfig
                              .copyWith(enableTBeamFlange: v),
                        ),
                      ),
                    ),
                  ],
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      tr(
                        'Floor In-Plane Rigid Diaphragm Coupling',
                        '층별 면내 강막(Rigid Diaphragm) 구속',
                      ),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFFE2E8F0),
                      ),
                    ),
                  ),
                  Switch(
                    key: const Key('enableRigidDiaphragmSwitch'),
                    value: config.lateralConfig.enableRigidDiaphragm,
                    activeThumbColor: const Color(0xFF38BDF8),
                    onChanged: (v) => onConfigChanged(
                      config.copyWith(
                        lateralConfig: config.lateralConfig
                            .copyWith(enableRigidDiaphragm: v),
                      ),
                    ),
                  ),
                ],
              ),
              _sliderRow(
                label: tr(
                  'Beam-Column Joint Rigid End Zone (0~1.0)',
                  '보-기둥 접합부 패널존 강역 계수 (0~1.0)',
                ),
                valueLabel:
                    '${(config.lateralConfig.rigidZoneFactor * 100).toStringAsFixed(0)}%',
                value: config.lateralConfig.rigidZoneFactor.clamp(0.0, 1.0),
                min: 0.0,
                max: 1.0,
                divisions: 10,
                onChanged: (v) => onConfigChanged(
                  config.copyWith(
                    lateralConfig:
                        config.lateralConfig.copyWith(rigidZoneFactor: v),
                  ),
                ),
              ),
              const Divider(height: 14, color: Color(0xFF24344F)),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  FilledButton.tonalIcon(
                    style: _compactFilledStyle,
                    onPressed: () {
                      final nextIdx = config.shearWalls.length + 1;
                      final isY = nextIdx.isEven;
                      final newWall = ShearWallSpec(
                        id: 'SW-$nextIdx',
                        label: isY
                            ? tr('Core Shear Wall (Y)', '코어 전단벽 (Y)')
                            : tr('Core Shear Wall (X)', '코어 전단벽 (X)'),
                        axis: isY ? WallAxis.alongY : WallAxis.alongX,
                        gridLineIndex:
                            isY ? (config.baysX ~/ 2) : (config.baysY ~/ 2),
                        bayIndex: isY
                            ? (config.baysY ~/ 2).clamp(0, config.baysY - 1)
                            : (config.baysX ~/ 2).clamp(0, config.baysX - 1),
                        fromFloor: 1,
                        toFloor: config.stories,
                        thicknessMm: 300,
                      );
                      onConfigChanged(
                        config.copyWith(
                          shearWalls: [...config.shearWalls, newWall],
                        ),
                      );
                    },
                    icon: const Icon(Icons.view_column_rounded, size: 14),
                    label: Text(
                      tr('Add Shear Wall', '전단벽 추가'),
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    style: _compactFilledStyle,
                    onPressed: () => _showAddRfiDialog(context),
                    icon: const Icon(Icons.flag_outlined, size: 14),
                    label: Text(
                      tr('3D RFI Pin', '3D RFI 핀'),
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ...config.shearWalls.map(
                (w) => _specialLoadTile(
                  color: const Color(0xFF38BDF8),
                  title: '${w.label} (${w.thicknessMm.toStringAsFixed(0)}mm)',
                  subtitle:
                      'Q4 Shell • ${w.fromFloor}F~${w.toFloor}F • Grid ${w.gridLineIndex + 1}, Bay ${w.bayIndex + 1}',
                  onDelete: () => onConfigChanged(
                    config.copyWith(
                      shearWalls:
                          config.shearWalls.where((e) => e.id != w.id).toList(),
                    ),
                  ),
                ),
              ),
              ...config.rfiPins.map(
                (r) => _specialLoadTile(
                  color: r.resolved
                      ? const Color(0xFF10B981)
                      : const Color(0xFFFACC15),
                  title: '${r.id}: ${r.title}',
                  subtitle:
                      '${r.floor}F • (${r.xM.toStringAsFixed(1)}, ${r.yM.toStringAsFixed(1)}m) • ${r.resolved ? tr('Resolved', '해결됨') : tr('Open', '검토중')}',
                  onDelete: () => onConfigChanged(
                    config.copyWith(
                      rfiPins:
                          config.rfiPins.where((e) => e.id != r.id).toList(),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 4. Geometry (Uniform + Variable Spans/Story Heights) & Section/Material
        _sectionCard(
          title: tr('Frame Geometry · Sections · KDS Material', '골조 형상(가변 경간) · 단면 · KDS 재료'),
          icon: Icons.architecture_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      config.hasVariableSpans
                          ? tr(
                              'Variable spans/heights active (${config.baysX}×${config.baysY}, ${config.stories}F)',
                              '가변 스팬/층고 적용 중 (${config.baysX}×${config.baysY}, ${config.stories}F)',
                            )
                          : tr(
                              'Uniform grid (${config.baysX}×${config.baysY}, ${config.stories}F)',
                              '균일 그리드 (${config.baysX}×${config.baysY}, ${config.stories}F)',
                            ),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    style: _compactOutlineStyle,
                    onPressed: () => _showVariableGridDialog(context),
                    icon: const Icon(Icons.edit_note_rounded, size: 14),
                    label: Text(
                      tr('Custom Spans', '개별 스팬·층고'),
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _sliderRow(
                label: tr('Stories', '지상 층수 (Stories)'),
                valueLabel: tr(
                  '${config.stories}F (${config.totalHeightZ.toStringAsFixed(1)}m)',
                  '${config.stories}층 (${config.totalHeightZ.toStringAsFixed(1)}m)',
                ),
                value: config.stories.toDouble(),
                min: 1,
                max: 8,
                divisions: 7,
                onChanged: (v) =>
                    onConfigChanged(config.copyWith(stories: v.round())),
              ),
              _sliderRow(
                label: tr('X-Direction Bays', 'X 방향 경간 수'),
                valueLabel: tr(
                  '${config.baysX} bays (${config.totalWidthX.toStringAsFixed(1)}m)',
                  '${config.baysX}경간 (${config.totalWidthX.toStringAsFixed(1)}m)',
                ),
                value: config.baysX.toDouble(),
                min: 1,
                max: 5,
                divisions: 4,
                onChanged: (v) =>
                    onConfigChanged(config.copyWith(baysX: v.round())),
              ),
              _sliderRow(
                label: tr('Y-Direction Bays', 'Y 방향 경간 수'),
                valueLabel: tr(
                  '${config.baysY} bays (${config.totalDepthY.toStringAsFixed(1)}m)',
                  '${config.baysY}경간 (${config.totalDepthY.toStringAsFixed(1)}m)',
                ),
                value: config.baysY.toDouble(),
                min: 1,
                max: 4,
                divisions: 3,
                onChanged: (v) =>
                    onConfigChanged(config.copyWith(baysY: v.round())),
              ),
              _sliderRow(
                label: tr('Default X Span (Uniform)', '기준 X 스팬 (일괄)'),
                valueLabel: '${config.spanXM.toStringAsFixed(1)} m',
                value: config.spanXM,
                min: 4.0,
                max: 12.0,
                divisions: 16,
                onChanged: (v) => onConfigChanged(config.copyWith(spanXM: v)),
              ),
              _sliderRow(
                label: tr('Default Y Span (Uniform)', '기준 Y 스팬 (일괄)'),
                valueLabel: '${config.spanYM.toStringAsFixed(1)} m',
                value: config.spanYM,
                min: 4.0,
                max: 12.0,
                divisions: 16,
                onChanged: (v) => onConfigChanged(config.copyWith(spanYM: v)),
              ),
              _sliderRow(
                label: tr('Slab Thickness (Punching Shear)', '슬래브 두께 (펀칭전단 영향)'),
                valueLabel: '${config.slabThicknessMm.toStringAsFixed(0)} mm',
                value: config.slabThicknessMm,
                min: 120,
                max: 300,
                divisions: 18,
                onChanged: (v) =>
                    onConfigChanged(config.copyWith(slabThicknessMm: v)),
              ),
              if (!config.material.isSteel)
                _sliderRow(
                  label: tr('RC Rebar Ratio (SD400 ρ)', 'RC 철근비 (SD400 ρ)'),
                  valueLabel: '${(config.rcRebarRatio * 100).toStringAsFixed(2)}%',
                  value: config.rcRebarRatio,
                  min: 0.008,
                  max: 0.030,
                  divisions: 22,
                  onChanged: (v) =>
                      onConfigChanged(config.copyWith(rcRebarRatio: v)),
                ),
              const SizedBox(height: 8),
              _dropdownField<MaterialSpec>(
                label: tr('Structural Material (KS DB)', '구조 재료 (KS DB)'),
                value: config.material,
                items: MaterialSpec.catalog
                    .map(
                      (m) => DropdownMenuItem(
                        value: m,
                        child: Text(m.name, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) {
                    onConfigChanged(
                      config.copyWith(
                        material: v,
                        system: v.isSteel
                            ? StructuralSystem.steel
                            : StructuralSystem.rc,
                      ),
                    );
                  }
                },
              ),
              const SizedBox(height: 8),
              _dropdownField<SectionSpec>(
                label: tr('Default Column Section', '기본 기둥 단면 (Column)'),
                value: config.columnSection,
                items: SectionSpec.columnCatalog
                    .map(
                      (s) => DropdownMenuItem(
                        value: s,
                        child: Text(s.label, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) {
                    onConfigChanged(config.copyWith(columnSection: v));
                  }
                },
              ),
              const SizedBox(height: 8),
              _dropdownField<SectionSpec>(
                label: tr('Default X-Girder Section (Beam-X)', '기본 X-거더 단면 (Beam-X)'),
                value: config.beamXSection,
                items: SectionSpec.beamCatalog
                    .map(
                      (s) => DropdownMenuItem(
                        value: s,
                        child: Text(s.label, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) {
                    onConfigChanged(config.copyWith(beamXSection: v));
                  }
                },
              ),
              const SizedBox(height: 8),
              _dropdownField<SectionSpec>(
                label: tr('Default Y-Beam Section (Beam-Y)', '기본 Y-보 단면 (Beam-Y)'),
                value: config.beamYSection,
                items: SectionSpec.beamCatalog
                    .map(
                      (s) => DropdownMenuItem(
                        value: s,
                        child: Text(s.label, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) {
                    onConfigChanged(config.copyWith(beamYSection: v));
                  }
                },
              ),
              const SizedBox(height: 8),
              _dropdownField<SupportType>(
                label: tr('Foundation Support Condition', '기초 지점 경계조건'),
                value: config.supportType,
                items: SupportType.values
                    .map((s) => DropdownMenuItem(value: s, child: Text(s.label)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) {
                    onConfigChanged(config.copyWith(supportType: v));
                  }
                },
              ),
              if (config.memberOverrides.isNotEmpty) ...[
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        tr(
                          'Custom member overrides: ${config.memberOverrides.length} active',
                          '개별 편집 부재: ${config.memberOverrides.length}개 적용 중',
                        ),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 11),
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: () =>
                          onConfigChanged(config.copyWith(memberOverrides: const {})),
                      child: Text(
                        tr('Reset All', '모두 초기화'),
                        style: const TextStyle(fontSize: 11, color: Color(0xFFF87171)),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  static final ButtonStyle _compactOutlineStyle = OutlinedButton.styleFrom(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    visualDensity: VisualDensity.compact,
    side: const BorderSide(color: Color(0xFF2E4266)),
    foregroundColor: const Color(0xFFCBD5E1),
  );

  static final ButtonStyle _compactFilledStyle = FilledButton.styleFrom(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    visualDensity: VisualDensity.compact,
  );

  Widget _specialLoadTile({
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onDelete,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 5),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF0E1627),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF23324D)),
      ),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 26,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  subtitle,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10),
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.delete_outline, size: 16, color: Color(0xFFF87171)),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }

  Future<void> _showVariableGridDialog(BuildContext context) async {
    final xCtrl = TextEditingController(
      text: config.spansX.map((e) => e.toStringAsFixed(1)).join(', '),
    );
    final yCtrl = TextEditingController(
      text: config.spansY.map((e) => e.toStringAsFixed(1)).join(', '),
    );
    final zCtrl = TextEditingController(
      text: config.storyHeights.map((e) => e.toStringAsFixed(1)).join(', '),
    );

    List<double>? parseList(String raw, double minV, double maxV, int maxCount) {
      final parts = raw
          .split(RegExp(r'[,\s]+'))
          .where((s) => s.trim().isNotEmpty)
          .toList();
      if (parts.isEmpty) return null;
      final out = <double>[];
      for (final p in parts.take(maxCount)) {
        final v = double.tryParse(p);
        if (v == null || v < minV || v > maxV) return null;
        out.add(v);
      }
      return out;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF131D33),
        title: Text(
          tr('Custom Variable Spans & Story Heights', '비정형 가변 스팬 · 층고 개별 편집'),
          style: const TextStyle(color: Colors.white, fontSize: 15.5),
        ),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                tr(
                  'Enter comma-separated bay spans and story heights in meters (e.g., 1F lobby 5.4m, typical 3.9m).',
                  '쉼표(,)로 구분해 경간별·층별 치수(m)를 입력하세요. (예: 1층 로비 5.4m, 기준층 3.9m)',
                ),
                style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: xCtrl,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  labelText: tr('X-Direction Spans (m, max 6 bays)', 'X 방향 경간 스팬들 (m, 최대 6경간)'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: yCtrl,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  labelText: tr('Y-Direction Spans (m, max 5 bays)', 'Y 방향 경간 스팬들 (m, 최대 5경간)'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: zCtrl,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  labelText: tr('Story Heights 1F → NF (m, max 10F)', '1F → NF 층고 목록 (m, 최대 10층)'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Cancel', '취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Apply & Solve', '적용 및 재해석')),
          ),
        ],
      ),
    );

    if (ok == true) {
      final sx = parseList(xCtrl.text, 2.5, 16.0, 6);
      final sy = parseList(yCtrl.text, 2.5, 16.0, 5);
      final sz = parseList(zCtrl.text, 2.5, 8.0, 10);
      if (sx != null && sy != null && sz != null) {
        onConfigChanged(
          config.copyWith(
            spansX: sx,
            spansY: sy,
            storyHeights: sz,
            memberOverrides: const {},
          ),
        );
      } else if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'Invalid input format. Enter comma-separated numbers in meters.',
                '입력 형식이 올바르지 않습니다. 숫자(m)를 쉼표로 구분해 주세요.',
              ),
            ),
          ),
        );
      }
    }
    xCtrl.dispose();
    yCtrl.dispose();
    zCtrl.dispose();
  }

  Future<void> _showDxfImportDialog(BuildContext context) async {
    final ctrl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF131D33),
        title: Text(
          tr('Import 2D CAD Blueprint (.dxf) Grid', '2D CAD 설계도 (.dxf) 구조 그리드 불러오기'),
          style: const TextStyle(color: Colors.white, fontSize: 15),
        ),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr(
                  'Paste ASCII DXF content or load the built-in sample structural floor plan (unequal spans in mm).',
                  'ASCII DXF 도면 내용을 붙여넣거나, 내장 한국 건축구조 평면도 샘플(mm 단위 부등경간)을 바로 불러올 수 있습니다.',
                ),
                style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () =>
                    ctrl.text = DxfPlanImporter.sampleKoreanBlueprintDxf,
                icon: const Icon(Icons.auto_fix_high_rounded, size: 15),
                label: Text(
                  tr(
                    'Load Sample Structural DXF (7.2 / 9.0 / 7.2m)',
                    '샘플 한국 구조평면도 DXF 채우기 (7.2 / 9.0 / 7.2m)',
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: ctrl,
                maxLines: 7,
                style: const TextStyle(
                  color: Colors.white,
                  fontFamily: 'monospace',
                  fontSize: 11,
                ),
                decoration: const InputDecoration(
                  hintText: '0\nSECTION\n2\nENTITIES...',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Cancel', '취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: Text(tr('Parse DXF & Build 3D', 'DXF 파싱 및 3D 생성')),
          ),
        ],
      ),
    );
    ctrl.dispose();

    if (text != null && text.trim().isNotEmpty) {
      try {
        final dxf = DxfPlanImporter.parseAsciiDxf(text);
        onConfigChanged(DxfPlanImporter.applyToConfig(config, dxf));
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(dxf.summary)));
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('DXF parse error: $e', 'DXF 파싱 오류: $e'))),
          );
        }
      }
    }
  }

  Future<void> _showIfcImportDialog(BuildContext context) async {
    final ctrl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF131D33),
        title: Text(
          tr('Import openBIM IFC 4.3 STEP (.ifc)', 'openBIM IFC 4.3 STEP (.ifc) 불러오기'),
          style: const TextStyle(color: Colors.white, fontSize: 15),
        ),
        content: SizedBox(
          width: 430,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr(
                  'Paste IFC 4 / IFC 4.3 STEP text exported from Revit/Archicad/Tekla to automatically extract stories, grids, and core shear walls.',
                  'Revit/Archicad/Tekla에서 내보낸 IFC 4 / IFC 4.3 STEP 텍스트를 붙여넣으면 층고·그리드·코어 전단벽을 자동 추출합니다.',
                ),
                style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => ctrl.text = Ifc43Importer.sampleKoreanIfc43,
                icon: const Icon(Icons.auto_fix_high_rounded, size: 15),
                label: Text(
                  tr(
                    'Load Sample 5F Office IFC 4.3 (with Core Walls)',
                    '샘플 강남 업무빌딩 IFC 4.3 채우기 (5F + 코어벽)',
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: ctrl,
                maxLines: 7,
                style: const TextStyle(
                  color: Colors.white,
                  fontFamily: 'monospace',
                  fontSize: 11,
                ),
                decoration: const InputDecoration(
                  hintText: 'ISO-10303-21;\nHEADER;\nFILE_SCHEMA((\'IFC4X3_ADD2\'));...',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Cancel', '취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: Text(tr('Parse IFC & Build 3D', 'IFC 파싱 및 3D 모델링')),
          ),
        ],
      ),
    );
    ctrl.dispose();

    if (text != null && text.trim().isNotEmpty) {
      try {
        final imported = Ifc43Importer.parseStep(text, fallback: config);
        onConfigChanged(imported.config);
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(imported.summary)));
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('IFC parse error: $e', 'IFC 파싱 오류: $e'))),
          );
        }
      }
    }
  }

  Future<void> _showAddRfiDialog(BuildContext context) async {
    final titleCtrl = TextEditingController(
      text: tr('Beam-Column Joint Section Review', '보-기둥 접합부 단면 검토 요청'),
    );
    int floor = (config.stories / 2).ceil().clamp(1, config.stories);
    double xM = config.totalWidthX * 0.5;
    double yM = config.totalDepthY * 0.5;

    final added = await showDialog<RfiPinSpec>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          backgroundColor: const Color(0xFF131D33),
          title: Text(
            tr('Add ISO 19650 3D RFI Pin', 'ISO 19650 3D RFI 질의 핀 추가'),
            style: const TextStyle(color: Colors.white, fontSize: 15),
          ),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: tr('RFI Issue Title', 'RFI 이슈 제목'),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                _sliderRow(
                  label: tr('Floor', '위치 층'),
                  valueLabel: '${floor}F',
                  value: floor.toDouble(),
                  min: 1,
                  max: config.stories.toDouble(),
                  divisions: config.stories > 1 ? config.stories - 1 : 1,
                  onChanged: (v) => setModalState(() => floor = v.round()),
                ),
                _sliderRow(
                  label: tr('X Coordinate', 'X 좌표'),
                  valueLabel: '${xM.toStringAsFixed(1)} m',
                  value: xM,
                  min: 0,
                  max: config.totalWidthX,
                  divisions: 20,
                  onChanged: (v) => setModalState(() => xM = v),
                ),
                _sliderRow(
                  label: tr('Y Coordinate', 'Y 좌표'),
                  valueLabel: '${yM.toStringAsFixed(1)} m',
                  value: yM,
                  min: 0,
                  max: config.totalDepthY,
                  divisions: 20,
                  onChanged: (v) => setModalState(() => yM = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('Cancel', '취소')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                ctx,
                RfiPinSpec(
                  id: 'RFI-${(config.rfiPins.length + 1).toString().padLeft(2, '0')}',
                  title: titleCtrl.text.trim().isEmpty
                      ? tr('Drawing Coordination RFI', '도면 정합성 질의')
                      : titleCtrl.text.trim(),
                  floor: floor,
                  xM: xM,
                  yM: yM,
                ),
              ),
              child: Text(tr('Add 3D Pin', '3D 핀 등록')),
            ),
          ],
        ),
      ),
    );
    titleCtrl.dispose();
    if (added != null) {
      onConfigChanged(config.copyWith(rfiPins: [...config.rfiPins, added]));
    }
  }

  Future<void> _showMgtImportDialog(BuildContext context) async {
    final ctrl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF131D33),
        title: Text(
          tr('Import midas Gen (.mgt) Model', 'midas Gen (.mgt) 모델 가져오기'),
          style: const TextStyle(color: Colors.white, fontSize: 15),
        ),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                tr(
                  'Paste midas Gen .mgt text (*NODE, *MATERIAL, *SECTION, *CONSTRAINT) to restore 3D frame geometry and properties.',
                  'midas Gen에서 내보낸 .mgt 텍스트(*NODE, *MATERIAL, *SECTION, *CONSTRAINT)를 붙여넣으면 3D 골조와 물성을 자동 복원합니다.',
                ),
                style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: ctrl,
                maxLines: 8,
                style: const TextStyle(
                  color: Colors.white,
                  fontFamily: 'monospace',
                  fontSize: 11,
                ),
                decoration: const InputDecoration(
                  hintText: '*NODE\n  1, 0.0, 0.0, 0.0\n...',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Cancel', '취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: Text(tr('Import .mgt', '.mgt 불러오기')),
          ),
        ],
      ),
    );
    ctrl.dispose();

    if (text != null && text.trim().isNotEmpty) {
      try {
        final imported = MidasMgtImporter.parse(text, fallback: config);
        onConfigChanged(imported.config);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr(
                  'midas .mgt restored (${imported.parsedNodes} nodes, ${imported.parsedElements} elements)',
                  'midas .mgt 복원 완료 (절점 ${imported.parsedNodes}개, 요소 ${imported.parsedElements}개)',
                ),
              ),
            ),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('.mgt parse error: $e', '.mgt 파싱 오류: $e'))),
          );
        }
      }
    }
  }

  Future<void> _showJsonImportDialog(BuildContext context) async {
    final ctrl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF131D33),
        title: Text(
          tr('Import Project (.bims JSON)', '프로젝트 (.bims JSON) 불러오기'),
          style: const TextStyle(color: Colors.white, fontSize: 15),
        ),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: ctrl,
            maxLines: 8,
            style: const TextStyle(
              color: Colors.white,
              fontFamily: 'monospace',
              fontSize: 11,
            ),
            decoration: const InputDecoration(
              hintText: '{ "schemaVersion": "2.0", ... }',
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Cancel', '취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: Text(tr('Import', '불러오기')),
          ),
        ],
      ),
    );
    ctrl.dispose();

    if (text != null && text.trim().isNotEmpty) {
      try {
        final map = jsonDecode(text) as Map<String, dynamic>;
        final loaded = BuildingConfig.fromJson(map);
        onConfigChanged(loaded);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr(
                  'Loaded project "${loaded.name}".',
                  '프로젝트 "${loaded.name}"을 불러왔습니다.',
                ),
              ),
            ),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('JSON parse error: $e', 'JSON 파싱 오류: $e'))),
          );
        }
      }
    }
  }

  Future<void> _showAddPointLoadDialog(BuildContext context) async {
    final nameCtrl = TextEditingController(
      text: tr('Heavy Equipment Point Load', '중량 장비 집중하중'),
    );
    int floor = (config.stories / 2).ceil().clamp(1, config.stories);
    double xM = config.totalWidthX * 0.5;
    double yM = config.totalDepthY * 0.5;
    double loadKN = 120.0;
    bool isLive = true;

    final added = await showDialog<PointLoadSpec>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          backgroundColor: const Color(0xFF131D33),
          title: Text(
            tr('Add Equipment Point Load', '내부 장비 집중하중 추가'),
            style: const TextStyle(color: Colors.white, fontSize: 15.5),
          ),
          content: SizedBox(
            width: 340,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                    decoration: InputDecoration(
                      labelText: tr('Equipment / Load Label', '장비 / 하중 명칭'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _sliderRow(
                    label: tr('Target Floor', '적용 층'),
                    valueLabel: '${floor}F',
                    value: floor.toDouble(),
                    min: 1,
                    max: config.stories.toDouble(),
                    divisions: config.stories > 1 ? config.stories - 1 : 1,
                    onChanged: (v) => setModalState(() => floor = v.round()),
                  ),
                  _sliderRow(
                    label: tr('Load Magnitude (P)', '하중 크기 (P)'),
                    valueLabel: '${loadKN.toStringAsFixed(0)} kN',
                    value: loadKN,
                    min: 20,
                    max: 400,
                    divisions: 38,
                    onChanged: (v) => setModalState(() => loadKN = v),
                  ),
                  _sliderRow(
                    label: tr('X Coordinate', 'X 좌표'),
                    valueLabel: '${xM.toStringAsFixed(1)} m',
                    value: xM,
                    min: 0,
                    max: config.totalWidthX,
                    divisions: 20,
                    onChanged: (v) => setModalState(() => xM = v),
                  ),
                  _sliderRow(
                    label: tr('Y Coordinate', 'Y 좌표'),
                    valueLabel: '${yM.toStringAsFixed(1)} m',
                    value: yM,
                    min: 0,
                    max: config.totalDepthY,
                    divisions: 20,
                    onChanged: (v) => setModalState(() => yM = v),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          isLive
                              ? tr('Live Load (LL, factor 1.6)', '활하중(LL, 계수 1.6)')
                              : tr('Fixed Equipment (DL, factor 1.2)', '고정장비(DL, 계수 1.2)'),
                          style: const TextStyle(color: Colors.white, fontSize: 12),
                        ),
                      ),
                      Switch(
                        value: isLive,
                        onChanged: (v) => setModalState(() => isLive = v),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('Cancel', '취소')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                ctx,
                PointLoadSpec(
                  id: 'PL-${DateTime.now().millisecondsSinceEpoch % 10000}',
                  label: nameCtrl.text.trim().isEmpty
                      ? tr('Equipment Point Load', '장비 집중하중')
                      : nameCtrl.text.trim(),
                  floor: floor,
                  xM: xM,
                  yM: yM,
                  loadKN: loadKN,
                  isLiveLoad: isLive,
                ),
              ),
              child: Text(tr('Add', '추가')),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    if (added != null) {
      onConfigChanged(config.copyWith(pointLoads: [...config.pointLoads, added]));
    }
  }

  Future<void> _showAddLineLoadDialog(BuildContext context) async {
    final nameCtrl = TextEditingController(
      text: tr('Masonry Wall / Partition Line Load', '조적벽·칸막이 선하중'),
    );
    int floor = (config.stories / 2).ceil().clamp(1, config.stories);
    bool alongX = true;
    double offsetFrac = 0.5;
    double loadKNm = 15.0;

    final added = await showDialog<LineLoadSpec>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          backgroundColor: const Color(0xFF131D33),
          title: Text(
            tr('Add Wall / Partition Line Load', '벽체·칸막이 선하중(Line Load) 추가'),
            style: const TextStyle(color: Colors.white, fontSize: 15),
          ),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: tr('Wall / Line Load Label', '벽체 / 선하중 명칭'),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                _sliderRow(
                  label: tr('Target Floor', '적용 층'),
                  valueLabel: '${floor}F',
                  value: floor.toDouble(),
                  min: 1,
                  max: config.stories.toDouble(),
                  divisions: config.stories > 1 ? config.stories - 1 : 1,
                  onChanged: (v) => setModalState(() => floor = v.round()),
                ),
                _sliderRow(
                  label: tr('Line Load Magnitude (w)', '선하중 크기 (w)'),
                  valueLabel: '${loadKNm.toStringAsFixed(1)} kN/m',
                  value: loadKNm,
                  min: 3,
                  max: 45,
                  divisions: 42,
                  onChanged: (v) => setModalState(() => loadKNm = v),
                ),
                _sliderRow(
                  label: alongX
                      ? tr('Y Position Ratio', 'Y 위치 비율')
                      : tr('X Position Ratio', 'X 위치 비율'),
                  valueLabel: '${(offsetFrac * 100).toStringAsFixed(0)}%',
                  value: offsetFrac,
                  min: 0.0,
                  max: 1.0,
                  divisions: 10,
                  onChanged: (v) => setModalState(() => offsetFrac = v),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      alongX
                          ? tr('Direction: Horizontal Wall (X)', '방향: X축 가로 벽체')
                          : tr('Direction: Vertical Wall (Y)', '방향: Y축 세로 벽체'),
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                    Switch(
                      value: alongX,
                      onChanged: (v) => setModalState(() => alongX = v),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('Cancel', '취소')),
            ),
            FilledButton(
              onPressed: () {
                final x1 = alongX ? 0.0 : config.totalWidthX * offsetFrac;
                final y1 = alongX ? config.totalDepthY * offsetFrac : 0.0;
                final x2 = alongX
                    ? config.totalWidthX
                    : config.totalWidthX * offsetFrac;
                final y2 = alongX
                    ? config.totalDepthY * offsetFrac
                    : config.totalDepthY;
                Navigator.pop(
                  ctx,
                  LineLoadSpec(
                    id: 'LL-${DateTime.now().millisecondsSinceEpoch % 10000}',
                    label: nameCtrl.text.trim().isEmpty
                        ? tr('Wall Line Load', '벽체 선하중')
                        : nameCtrl.text.trim(),
                    floor: floor,
                    x1M: x1,
                    y1M: y1,
                    x2M: x2,
                    y2M: y2,
                    loadKNm: loadKNm,
                    isLiveLoad: false,
                  ),
                );
              },
              child: Text(tr('Add', '추가')),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    if (added != null) {
      onConfigChanged(config.copyWith(lineLoads: [...config.lineLoads, added]));
    }
  }

  Future<void> _showAddPatchLoadDialog(BuildContext context) async {
    final nameCtrl = TextEditingController(
      text: tr('Mech / Archive Bay Surcharge', '기계실·서고 구역 할증'),
    );
    int floor = (config.stories / 2).ceil().clamp(1, config.stories);
    int bayX = 0;
    int bayY = 0;
    double extraQ = 4.0;

    final added = await showDialog<PatchLoadSpec>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          backgroundColor: const Color(0xFF131D33),
          title: Text(
            tr('Add Local Bay Patch Load', '특정 구역(Bay) 부분 면하중 추가'),
            style: const TextStyle(color: Colors.white, fontSize: 15),
          ),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: tr('Zone / Bay Label', '구역 명칭'),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                _sliderRow(
                  label: tr('Target Floor', '적용 층'),
                  valueLabel: '${floor}F',
                  value: floor.toDouble(),
                  min: 1,
                  max: config.stories.toDouble(),
                  divisions: config.stories > 1 ? config.stories - 1 : 1,
                  onChanged: (v) => setModalState(() => floor = v.round()),
                ),
                _sliderRow(
                  label: tr('X Bay Index (Bay X)', 'X 경간 번호 (Bay X)'),
                  valueLabel: tr('Bay ${bayX + 1}', '${bayX + 1}번 경간'),
                  value: bayX.toDouble(),
                  min: 0,
                  max: (config.baysX - 1).toDouble(),
                  divisions: config.baysX > 1 ? config.baysX - 1 : 1,
                  onChanged: (v) => setModalState(() => bayX = v.round()),
                ),
                _sliderRow(
                  label: tr('Y Bay Index (Bay Y)', 'Y 경간 번호 (Bay Y)'),
                  valueLabel: tr('Bay ${bayY + 1}', '${bayY + 1}번 경간'),
                  value: bayY.toDouble(),
                  min: 0,
                  max: (config.baysY - 1).toDouble(),
                  divisions: config.baysY > 1 ? config.baysY - 1 : 1,
                  onChanged: (v) => setModalState(() => bayY = v.round()),
                ),
                _sliderRow(
                  label: tr('Extra Live Load Surcharge', '추가 활하중 할증'),
                  valueLabel: '+${extraQ.toStringAsFixed(1)} kN/m²',
                  value: extraQ,
                  min: 1.0,
                  max: 12.0,
                  divisions: 22,
                  onChanged: (v) => setModalState(() => extraQ = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('Cancel', '취소')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                ctx,
                PatchLoadSpec(
                  id: 'PA-${DateTime.now().millisecondsSinceEpoch % 10000}',
                  label: nameCtrl.text.trim().isEmpty
                      ? tr('Bay Patch Load', '구역 할증')
                      : nameCtrl.text.trim(),
                  floor: floor,
                  bayX: bayX,
                  bayY: bayY,
                  extraLoadKNm2: extraQ,
                  isLiveLoad: true,
                ),
              ),
              child: Text(tr('Add', '추가')),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    if (added != null) {
      onConfigChanged(config.copyWith(patchLoads: [...config.patchLoads, added]));
    }
  }

  Widget _sectionCard({
    required String title,
    required IconData icon,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF111A2E),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF1F2F4D)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: const Color(0xFF38BDF8)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _dropdownField<T>({
    required String label,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11)),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF0C1322),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF263858)),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              value: value,
              isExpanded: true,
              isDense: true,
              dropdownColor: const Color(0xFF142038),
              style: const TextStyle(color: Colors.white, fontSize: 12),
              items: items,
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }

  Widget _sliderRow({
    required String label,
    required String valueLabel,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11.5),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              valueLabel,
              style: const TextStyle(
                color: Color(0xFF38BDF8),
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        SliderTheme(
          data: const SliderThemeData(
            trackHeight: 3,
            thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: RoundSliderOverlayShape(overlayRadius: 12),
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions > 0 ? divisions : 1,
            activeColor: const Color(0xFF38BDF8),
            inactiveColor: const Color(0xFF23334F),
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }

  Widget _togglePill(String label, bool active, ValueChanged<bool> onChanged) {
    return FilterChip(
      label: Text(label, style: const TextStyle(fontSize: 11)),
      selected: active,
      selectedColor: const Color(0xFF0EA5E9).withValues(alpha: 0.25),
      checkmarkColor: const Color(0xFF38BDF8),
      backgroundColor: const Color(0xFF0C1322),
      side: BorderSide(
        color: active ? const Color(0xFF38BDF8) : const Color(0xFF263858),
      ),
      labelStyle: TextStyle(
        color: active ? const Color(0xFF7DD3FC) : const Color(0xFF94A3B8),
      ),
      visualDensity: VisualDensity.compact,
      onSelected: onChanged,
    );
  }
}
