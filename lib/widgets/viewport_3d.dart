import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/stress_colormap.dart';
import '../models/structural_models.dart';
import 'mobile_sheets.dart';

class Viewport3DOptions {
  final VisualizationMetric metric;
  final bool showSlabs;
  final bool showDeformed;
  final double deformationScale;
  final bool showPointLoads;
  final bool showGridLabels;
  final int? floorFilter;

  const Viewport3DOptions({
    this.metric = VisualizationMetric.codeCheckRatio,
    this.showSlabs = true,
    this.showDeformed = true,
    this.deformationScale = 80.0,
    this.showPointLoads = true,
    this.showGridLabels = true,
    this.floorFilter,
  });

  Viewport3DOptions copyWith({
    VisualizationMetric? metric,
    bool? showSlabs,
    bool? showDeformed,
    double? deformationScale,
    bool? showPointLoads,
    bool? showGridLabels,
    int? floorFilter,
    bool clearFloorFilter = false,
  }) {
    return Viewport3DOptions(
      metric: metric ?? this.metric,
      showSlabs: showSlabs ?? this.showSlabs,
      showDeformed: showDeformed ?? this.showDeformed,
      deformationScale: deformationScale ?? this.deformationScale,
      showPointLoads: showPointLoads ?? this.showPointLoads,
      showGridLabels: showGridLabels ?? this.showGridLabels,
      floorFilter: clearFloorFilter ? null : (floorFilter ?? this.floorFilter),
    );
  }
}

/// Interactive 3D CAD/CAE Structural Stress & BMD/SFD Viewport (Desktop Mouse + Mobile Touch).
class StructuralViewport3D extends StatefulWidget {
  final SimulationResult result;
  final Viewport3DOptions options;
  final int? selectedMemberId;
  final ValueChanged<int?> onSelectMember;
  final ValueChanged<Viewport3DOptions> onOptionsChanged;
  final void Function(String memberTag, MemberOverride? override)?
      onMemberOverrideChanged;
  final ValueChanged<LoadCombinationType>? onQuickLoadComboChanged;
  final VoidCallback? onOpenMemberSheet;
  final bool immersiveMode;
  final VoidCallback? onToggleImmersiveMode;

  const StructuralViewport3D({
    super.key,
    required this.result,
    required this.options,
    required this.selectedMemberId,
    required this.onSelectMember,
    required this.onOptionsChanged,
    this.onMemberOverrideChanged,
    this.onQuickLoadComboChanged,
    this.onOpenMemberSheet,
    this.immersiveMode = false,
    this.onToggleImmersiveMode,
  });

  @override
  State<StructuralViewport3D> createState() => _StructuralViewport3DState();
}

class _StructuralViewport3DState extends State<StructuralViewport3D>
    with SingleTickerProviderStateMixin {
  double _yaw = -0.68;
  double _pitch = 0.44;
  double _zoom = 1.0;
  Offset _pan = Offset.zero;

  double _baseZoom = 1.0;
  Offset _lastFocal = Offset.zero;
  bool _animateDeform = false;
  late final AnimationController _animCtrl;

  final List<_HitSegment> _hitSegments = [];

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    super.dispose();
  }

  void _setCameraPreset(double yaw, double pitch) {
    HapticFeedback.selectionClick();
    setState(() {
      _yaw = yaw;
      _pitch = pitch;
      _pan = Offset.zero;
    });
  }

  void _resetCamera() {
    HapticFeedback.lightImpact();
    setState(() {
      _yaw = -0.68;
      _pitch = 0.44;
      _zoom = 1.0;
      _pan = Offset.zero;
    });
  }

  void _toggleAnimation() {
    HapticFeedback.selectionClick();
    setState(() {
      _animateDeform = !_animateDeform;
      if (_animateDeform) {
        _animCtrl.repeat(reverse: true);
      } else {
        _animCtrl.stop();
        _animCtrl.value = 1.0;
      }
    });
  }

  void _handleTap(TapUpDetails details, bool isCompact) {
    final pos = details.localPosition;
    int? bestId;
    double bestDist = isCompact ? 26.0 : 18.0;
    double bestDepth = double.infinity;

    for (final seg in _hitSegments) {
      final d = _distPointToSegment(pos, seg.a, seg.b);
      if (d < bestDist || (d < 10.0 && seg.depth < bestDepth)) {
        if (d < bestDist) {
          bestDist = d;
          bestDepth = seg.depth;
          bestId = seg.memberId;
        }
      }
    }
    if (bestId != null) {
      HapticFeedback.selectionClick();
    }
    widget.onSelectMember(bestId);
  }

  void _showGestureGuide(BuildContext context) {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => const MobileGestureGuideSheet(),
    );
  }

  static double _distPointToSegment(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final lenSq = ab.dx * ab.dx + ab.dy * ab.dy;
    if (lenSq < 1e-6) return (p - a).distance;
    final t = (((p.dx - a.dx) * ab.dx) + ((p.dy - a.dy) * ab.dy)) / lenSq;
    final clamped = t.clamp(0.0, 1.0);
    final proj = Offset(a.dx + ab.dx * clamped, a.dy + ab.dy * clamped);
    return (p - proj).distance;
  }

  @override
  Widget build(BuildContext context) {
    final res = widget.result;
    final cfg = res.config;
    final isCompact = MediaQuery.of(context).size.width < 700;
    final isImmersive = isCompact && widget.immersiveMode;

    final selectedMember = widget.selectedMemberId == null
        ? null
        : res.members.cast<MemberResult?>().firstWhere(
              (m) => m?.id == widget.selectedMemberId,
              orElse: () => null,
            );

    return Container(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0.0, -0.15),
          radius: 1.15,
          colors: [
            Color(0xFF121C30),
            Color(0xFF0A0F1C),
          ],
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: Listener(
              onPointerSignal: (event) {
                if (event is PointerScrollEvent) {
                  setState(() {
                    final factor = event.scrollDelta.dy > 0 ? 0.90 : 1.11;
                    _zoom = (_zoom * factor).clamp(0.45, 3.2);
                  });
                }
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => _handleTap(d, isCompact),
                onDoubleTap: _resetCamera,
                onScaleStart: (details) {
                  _baseZoom = _zoom;
                  _lastFocal = details.localFocalPoint;
                },
                onScaleUpdate: (details) {
                  setState(() {
                    final delta = details.localFocalPoint - _lastFocal;
                    _lastFocal = details.localFocalPoint;
                    if (details.pointerCount >= 2) {
                      _zoom = (_baseZoom * details.scale).clamp(0.45, 3.2);
                      _pan += delta;
                    } else {
                      _yaw += delta.dx * 0.0085;
                      _pitch = (_pitch + delta.dy * 0.0075).clamp(-1.35, 1.48);
                    }
                  });
                },
                child: AnimatedBuilder(
                  animation: _animCtrl,
                  builder: (context, _) {
                    final animFactor = _animateDeform
                        ? (0.15 + 0.85 * Curves.easeInOutSine.transform(_animCtrl.value))
                        : 1.0;
                    return CustomPaint(
                      painter: _Structural3DPainter(
                        result: res,
                        options: widget.options,
                        yaw: _yaw,
                        pitch: _pitch,
                        zoom: _zoom,
                        pan: _pan,
                        selectedMemberId: widget.selectedMemberId,
                        deformAnimFactor: animFactor,
                        hitSegmentsOut: _hitSegments,
                      ),
                      size: Size.infinite,
                    );
                  },
                ),
              ),
            ),
          ),

          if (isImmersive)
            Positioned(
              top: 12,
              right: 12,
              child: SafeArea(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xE60E1729),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: const Color(0xFF38BDF8).withValues(alpha: 0.6)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _iconBtn(Icons.refresh_rounded, '카메라 리셋', _resetCamera),
                      const SizedBox(width: 2),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF38BDF8),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: widget.onToggleImmersiveMode,
                        icon: const Icon(Icons.fullscreen_exit_rounded, size: 17),
                        label: const Text(
                          '전체화면 종료',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          if (!isImmersive) ...[
            Positioned(
              top: 10,
              left: 12,
              right: isCompact ? 12 : null,
              child: _buildKpiHud(context, res, isCompact),
            ),

            if (isCompact)
              Positioned(
                top: 66,
                left: 12,
                right: 12,
                child: _buildMobileQuickViewBar(cfg),
              ),

            Positioned(
              top: isCompact ? 106 : 12,
              right: 12,
              child: _buildCameraControls(cfg),
            ),

            if (!isCompact || selectedMember == null)
              Positioned(
                bottom: 12,
                left: 12,
                child: _buildColorLegend(res, widget.options.metric, isCompact),
              ),

            if (isCompact && selectedMember != null)
              Positioned(
                bottom: 12,
                left: 12,
                right: 80,
                child: _buildMobileMemberDock(selectedMember),
              ),

            if (!isCompact)
              Positioned(
                bottom: 12,
                right: 12,
                child: selectedMember != null
                    ? _buildMemberInspectorCard(selectedMember, isCompact)
                    : _buildViewportHintCard(isCompact),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildMobileQuickViewBar(BuildingConfig cfg) {
    final opts = widget.options;
    final isSeismic = cfg.loadCombination == LoadCombinationType.ulsSeismicX;

    return SizedBox(
      height: 32,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _quickPill(
            '검토비',
            opts.metric == VisualizationMetric.codeCheckRatio,
            () => widget.onOptionsChanged(
              opts.copyWith(metric: VisualizationMetric.codeCheckRatio),
            ),
          ),
          _quickPill(
            'BMD 3D',
            opts.metric == VisualizationMetric.bmd,
            () => widget.onOptionsChanged(
              opts.copyWith(metric: VisualizationMetric.bmd),
            ),
            activeColor: const Color(0xFFD946EF),
          ),
          _quickPill(
            'SFD 3D',
            opts.metric == VisualizationMetric.sfd,
            () => widget.onOptionsChanged(
              opts.copyWith(metric: VisualizationMetric.sfd),
            ),
            activeColor: const Color(0xFFF59E0B),
          ),
          _quickPill(
            '처짐',
            opts.metric == VisualizationMetric.deflection,
            () => widget.onOptionsChanged(
              opts.copyWith(metric: VisualizationMetric.deflection),
            ),
            activeColor: const Color(0xFFA78BFA),
          ),
          if (widget.onQuickLoadComboChanged != null)
            _quickPill(
              '지진 Ex',
              isSeismic,
              () => widget.onQuickLoadComboChanged!(
                isSeismic
                    ? LoadCombinationType.ulsGravity
                    : LoadCombinationType.ulsSeismicX,
              ),
              activeColor: const Color(0xFFEF4444),
              icon: Icons.waves_rounded,
            ),
          _quickPill(
            '변형',
            opts.showDeformed,
            () => widget.onOptionsChanged(
              opts.copyWith(showDeformed: !opts.showDeformed),
            ),
            activeColor: const Color(0xFF10B981),
          ),
          _quickPill(
            '슬래브',
            opts.showSlabs,
            () => widget.onOptionsChanged(
              opts.copyWith(showSlabs: !opts.showSlabs),
            ),
            activeColor: const Color(0xFF0EA5E9),
          ),
          _quickPill(
            '하중표시',
            opts.showPointLoads,
            () => widget.onOptionsChanged(
              opts.copyWith(showPointLoads: !opts.showPointLoads),
            ),
            activeColor: const Color(0xFFFB923C),
          ),
        ],
      ),
    );
  }

  Widget _quickPill(
    String label,
    bool active,
    VoidCallback onTap, {
    Color activeColor = const Color(0xFF0EA5E9),
    IconData? icon,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: active
                ? activeColor.withValues(alpha: 0.24)
                : const Color(0xD90E1729),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: active
                  ? activeColor.withValues(alpha: 0.85)
                  : const Color(0xFF24344F),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 12.5,
                  color: active ? Colors.white : const Color(0xFF94A3B8),
                ),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  color: active ? Colors.white : const Color(0xFFCBD5E1),
                  fontSize: 11,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMobileMemberDock(MemberResult m) {
    final c = StressColormap.statusColor(m.codeRatio);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xF20E1729),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.withValues(alpha: 0.8), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.4),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 32,
            decoration: BoxDecoration(
              color: c,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${m.tag} • ${m.section.code}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'KDS ${m.codeRatio.toStringAsFixed(3)} • M=${m.maxMomentKNm.toStringAsFixed(0)} kN·m',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF0EA5E9),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: widget.onOpenMemberSheet,
            child: const Text(
              '상세·보강',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 4),
          InkWell(
            onTap: () => widget.onSelectMember(null),
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.close, size: 16, color: Color(0xFF94A3B8)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiHud(BuildContext context, SimulationResult res, bool isCompact) {
    final statusColor = StressColormap.statusColor(res.maxCodeRatio);
    final statusText = StressColormap.statusLabel(res.maxCodeRatio);

    if (isCompact) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0xD90E1729),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFF24344F)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: statusColor.withValues(alpha: 0.65)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    res.maxCodeRatio <= 1.0
                        ? Icons.verified_rounded
                        : Icons.warning_amber_rounded,
                    size: 13,
                    color: statusColor,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    res.maxCodeRatio.toStringAsFixed(2),
                    style: TextStyle(
                      color: statusColor,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _kpiChip(
                    'σ_comb',
                    '${res.maxCombinedStressMPa.toStringAsFixed(1)} MPa',
                    const Color(0xFF38BDF8),
                  ),
                  _kpiChip(
                    '처짐',
                    '${res.maxDeflectionMm.toStringAsFixed(2)} mm',
                    const Color(0xFFA78BFA),
                  ),
                ],
              ),
            ),
            _iconBtn(
              Icons.help_outline_rounded,
              '터치 제스처 가이드',
              () => _showGestureGuide(context),
            ),
            if (widget.onToggleImmersiveMode != null)
              _iconBtn(
                Icons.fullscreen_rounded,
                '전체화면 3D 집중 보기',
                widget.onToggleImmersiveMode!,
              ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xD90E1729),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF24344F)),
      ),
      child: Wrap(
        spacing: 15,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: statusColor.withValues(alpha: 0.65)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  res.maxCodeRatio <= 1.0
                      ? Icons.verified_rounded
                      : Icons.warning_amber_rounded,
                  size: 14,
                  color: statusColor,
                ),
                const SizedBox(width: 4),
                Text(
                  statusText,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          _kpiChip('KDS 41 최대비', res.maxCodeRatio.toStringAsFixed(3), statusColor),
          _kpiChip(
            '최대 σ_comb',
            '${res.maxCombinedStressMPa.toStringAsFixed(1)} MPa',
            const Color(0xFF38BDF8),
          ),
          _kpiChip(
            '최대 처짐',
            '${res.maxDeflectionMm.toStringAsFixed(2)} mm',
            const Color(0xFFA78BFA),
          ),
          _kpiChip(
            res.pDeltaApplied ? '${res.solverEngineLabel} • P-Δ' : res.solverEngineLabel,
            '${res.solveTimeMs.toStringAsFixed(1)} ms',
            res.solverEngineLabel.contains('Rust')
                ? const Color(0xFFFB923C)
                : const Color(0xFF94A3B8),
          ),
        ],
      ),
    );
  }

  Widget _kpiChip(String label, String value, Color valueColor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10),
        ),
        Text(
          value,
          style: TextStyle(
            color: valueColor,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Widget _buildCameraControls(BuildingConfig cfg) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: const Color(0xD90E1729),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF24344F)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _camBtn('ISO', () => _setCameraPreset(-0.68, 0.44)),
              _camBtn('정면', () => _setCameraPreset(0.0, 0.05)),
              _camBtn('측면', () => _setCameraPreset(-math.pi / 2, 0.05)),
              _camBtn('평면', () => _setCameraPreset(0.0, 1.46)),
              const SizedBox(width: 2),
              _iconBtn(
                Icons.zoom_in_rounded,
                '확대',
                () => setState(() => _zoom = (_zoom * 1.18).clamp(0.45, 3.2)),
              ),
              _iconBtn(
                Icons.zoom_out_rounded,
                '축소',
                () => setState(() => _zoom = (_zoom * 0.85).clamp(0.45, 3.2)),
              ),
              _iconBtn(
                _animateDeform ? Icons.pause_circle_outline : Icons.play_circle_outline,
                '하중 변형 애니메이션',
                _toggleAnimation,
                active: _animateDeform,
              ),
              _iconBtn(Icons.refresh_rounded, '카메라 리셋', _resetCamera),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xD90E1729),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF24344F)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                '층 필터:',
                style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
              ),
              const SizedBox(width: 6),
              DropdownButton<int?>(
                value: widget.options.floorFilter != null &&
                        widget.options.floorFilter! <= cfg.stories
                    ? widget.options.floorFilter
                    : null,
                isDense: true,
                underline: const SizedBox.shrink(),
                dropdownColor: const Color(0xFF131D33),
                style: const TextStyle(color: Colors.white, fontSize: 11.5),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('전체 층'),
                  ),
                  for (int f = 1; f <= cfg.stories; f++)
                    DropdownMenuItem<int?>(
                      value: f,
                      child: Text('${f}F 단면'),
                    ),
                ],
                onChanged: (val) {
                  widget.onOptionsChanged(
                    val == null
                        ? widget.options.copyWith(clearFloorFilter: true)
                        : widget.options.copyWith(floorFilter: val),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _camBtn(String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        child: Text(
          label,
          style: const TextStyle(
            color: Color(0xFFE2E8F0),
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _iconBtn(
    IconData icon,
    String tooltip,
    VoidCallback onTap, {
    bool active = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Icon(
            icon,
            size: 16,
            color: active ? const Color(0xFF38BDF8) : const Color(0xFFCBD5E1),
          ),
        ),
      ),
    );
  }

  Widget _buildColorLegend(
    SimulationResult res,
    VisualizationMetric metric,
    bool isCompact,
  ) {
    final barW = isCompact ? 176.0 : 210.0;
    final isRatioMetric = metric == VisualizationMetric.codeCheckRatio ||
        metric == VisualizationMetric.stressRatio;

    final maxVal = switch (metric) {
      VisualizationMetric.codeCheckRatio => 1.0,
      VisualizationMetric.stressRatio => 1.0,
      VisualizationMetric.combinedStress =>
        math.max(res.maxCombinedStressMPa, 10.0),
      VisualizationMetric.vonMises => math.max(res.maxVonMisesMPa, 10.0),
      VisualizationMetric.deflection => math.max(res.maxDeflectionMm, 5.0),
      VisualizationMetric.bmd => math.max(res.maxMomentKNm, 20.0),
      VisualizationMetric.sfd => math.max(res.maxShearKN, 20.0),
    };

    String fmt(double frac) {
      final v = maxVal * frac;
      return isRatioMetric ? v.toStringAsFixed(2) : v.toStringAsFixed(1);
    }

    return Container(
      padding: EdgeInsets.symmetric(horizontal: isCompact ? 8 : 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xD90E1729),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF24344F)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: barW,
            child: Text(
              metric.unit.isEmpty ? metric.label : '${metric.label} [${metric.unit}]',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFFE2E8F0),
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 5),
          Container(
            width: barW,
            height: 9,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(5),
              gradient: LinearGradient(
                colors: metric == VisualizationMetric.bmd
                    ? const [Color(0xFF38BDF8), Color(0xFFE879F9), Color(0xFFF43F5E)]
                    : metric == VisualizationMetric.sfd
                        ? const [Color(0xFF10B981), Color(0xFFF59E0B), Color(0xFFEF4444)]
                        : StressColormap.stops,
                stops: metric.isDiagramMode ? null : StressColormap.positions,
              ),
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            width: barW,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(fmt(0.0), style: _legendStyle),
                Text(fmt(0.50), style: _legendStyle),
                Text(
                  isRatioMetric ? '1.00+' : fmt(1.0),
                  style: _legendStyle.copyWith(
                    color: const Color(0xFFF87171),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static const _legendStyle = TextStyle(
    color: Color(0xFF94A3B8),
    fontSize: 9.5,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  Widget _buildViewportHintCard(bool isCompact) {
    if (isCompact) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xCC0E1729),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF24344F)),
      ),
      child: const Text(
        '드래그: 3D 회전 • 휠: 확대/축소 • 부재 클릭: KDS 41 상세검토 및 단면 직접 교체',
        style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
      ),
    );
  }

  Widget _buildMemberInspectorCard(MemberResult m, bool isCompact) {
    final c = StressColormap.statusColor(m.codeRatio);
    final cc = m.codeCheck;
    final catalog = m.role == MemberRole.column
        ? SectionSpec.columnCatalog
        : SectionSpec.beamCatalog;
    final currentOv = widget.result.config.memberOverrides[m.tag];

    return Container(
      width: isCompact ? 245 : 300,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: const Color(0xF00E1729),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.withValues(alpha: 0.85), width: 1.3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${m.tag} (${m.section.code})${m.pinnedEnds ? " [Pin]" : ""}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                ),
              ),
              InkWell(
                onTap: () => widget.onSelectMember(null),
                child: const Icon(Icons.close, size: 16, color: Color(0xFF94A3B8)),
              ),
            ],
          ),
          Text(
            '${cc.codeStandard} • ${cc.governingMode}',
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 10.5),
          ),
          const Divider(height: 10, color: Color(0xFF24344F)),
          _inspectorRow(
            'KDS 41 설계검토비',
            '${m.codeRatio.toStringAsFixed(3)} (${StressColormap.statusLabel(m.codeRatio)})',
            c,
          ),
          _inspectorRow(
            '휨 / 전단 / PMM비',
            '${cc.flexureRatio.toStringAsFixed(2)} / ${cc.shearRatio.toStringAsFixed(2)} / ${cc.pmmRatio.toStringAsFixed(2)}',
            Colors.white,
          ),
          _inspectorRow(
            '탄성 σ_comb / VM',
            '${m.combinedStressMPa.toStringAsFixed(1)} / ${m.vonMisesStressMPa.toStringAsFixed(1)} MPa',
            const Color(0xFFCBD5E1),
          ),
          _inspectorRow(
            '모멘트 / 전단력',
            '${m.maxMomentKNm.toStringAsFixed(1)} kN·m / ${m.maxShearKN.toStringAsFixed(1)} kN',
            const Color(0xFF38BDF8),
          ),
          _inspectorRow(
            '탄성 / 장기 처짐',
            '${m.maxDeflectionMm.toStringAsFixed(2)} / ${cc.longTermDeflectionMm.toStringAsFixed(2)} mm',
            const Color(0xFFA78BFA),
          ),
          if (widget.onMemberOverrideChanged != null) ...[
            const Divider(height: 12, color: Color(0xFF24344F)),
            Row(
              children: [
                const Text(
                  '개별 단면:',
                  style: TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0A101D),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFF283A5A)),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: catalog.any((s) => s.code == m.section.code)
                            ? m.section.code
                            : catalog.first.code,
                        isExpanded: true,
                        isDense: true,
                        dropdownColor: const Color(0xFF142038),
                        style: const TextStyle(color: Colors.white, fontSize: 11),
                        items: catalog
                            .map(
                              (s) => DropdownMenuItem(
                                value: s.code,
                                child: Text(s.code, overflow: TextOverflow.ellipsis),
                              ),
                            )
                            .toList(),
                        onChanged: (code) {
                          if (code == null) return;
                          final nextOv = (currentOv ?? MemberOverride(memberTag: m.tag))
                              .copyWith(customSectionCode: code);
                          widget.onMemberOverrideChanged!(m.tag, nextOv);
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (m.role != MemberRole.column)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      '양단 힌지 (End Release)',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 10.5),
                    ),
                  ),
                  Switch(
                    value: m.pinnedEnds,
                    activeThumbColor: const Color(0xFF38BDF8),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onChanged: (v) {
                      final nextOv = (currentOv ?? MemberOverride(memberTag: m.tag))
                          .copyWith(pinnedEnds: v);
                      widget.onMemberOverrideChanged!(m.tag, nextOv);
                    },
                  ),
                ],
              ),
            if (m.hasCustomOverride)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  onPressed: () => widget.onMemberOverrideChanged!(m.tag, null),
                  child: const Text(
                    '개별 설정 초기화',
                    style: TextStyle(fontSize: 10.5, color: Color(0xFFF87171)),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _inspectorRow(String k, String v, Color valColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(k, style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5)),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              v,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: valColor,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HitSegment {
  final int memberId;
  final Offset a;
  final Offset b;
  final double depth;
  const _HitSegment(this.memberId, this.a, this.b, this.depth);
}

class _ProjectedPoint {
  final Offset screen;
  final double depth;
  const _ProjectedPoint(this.screen, this.depth);
}

class _DrawCommand {
  final double depth;
  final void Function(Canvas canvas) draw;
  const _DrawCommand(this.depth, this.draw);
}

class _Structural3DPainter extends CustomPainter {
  final SimulationResult result;
  final Viewport3DOptions options;
  final double yaw;
  final double pitch;
  final double zoom;
  final Offset pan;
  final int? selectedMemberId;
  final double deformAnimFactor;
  final List<_HitSegment> hitSegmentsOut;

  _Structural3DPainter({
    required this.result,
    required this.options,
    required this.yaw,
    required this.pitch,
    required this.zoom,
    required this.pan,
    required this.selectedMemberId,
    required this.deformAnimFactor,
    required this.hitSegmentsOut,
  });

  @override
  void paint(Canvas canvas, Size size) {
    hitSegmentsOut.clear();
    if (size.width <= 1 || size.height <= 1) return;

    final cfg = result.config;
    final gx = cfg.gridX;
    final gy = cfg.gridY;
    final gz = cfg.gridZ;

    final center = Vec3(
      cfg.totalWidthX * 0.5,
      cfg.totalDepthY * 0.5,
      cfg.totalHeightZ * 0.48,
    );
    final diag = math.sqrt(
      cfg.totalWidthX * cfg.totalWidthX +
          cfg.totalDepthY * cfg.totalDepthY +
          cfg.totalHeightZ * cfg.totalHeightZ,
    );
    final camDist = diag * 1.95;
    final baseScale =
        math.min(size.width, size.height) * 0.68 * zoom / math.max(diag, 5.0);
    final screenCenter = Offset(size.width * 0.5, size.height * 0.54) + pan;

    final cosY = math.cos(yaw);
    final sinY = math.sin(yaw);
    final cosP = math.cos(pitch);
    final sinP = math.sin(pitch);

    _ProjectedPoint project(Vec3 world) {
      final p = world - center;
      final x1 = p.x * cosY - p.y * sinY;
      final y1 = p.x * sinY + p.y * cosY;
      final z1 = p.z;
      final y2 = y1 * cosP - z1 * sinP;
      final z2 = y1 * sinP + z1 * cosP;

      final persp = camDist / math.max(camDist + y2, diag * 0.35);
      final sx = screenCenter.dx + x1 * baseScale * persp;
      final sy = screenCenter.dy - z2 * baseScale * persp;
      return _ProjectedPoint(Offset(sx, sy), y2);
    }

    // 1. Variable ground structural grid
    _drawGroundGrid(canvas, gx, gy, cfg, project);

    final commands = <_DrawCommand>[];

    // 2a. Base supports
    for (final node in result.nodes.where((n) => n.isSupport)) {
      final pt = project(Vec3(node.x, node.y, node.z));
      commands.add(
        _DrawCommand(pt.depth + 0.2, (c) {
          final p = Paint()..color = const Color(0xFF38BDF8).withValues(alpha: 0.75);
          if (cfg.supportType == SupportType.fixed) {
            c.drawRect(Rect.fromCenter(center: pt.screen, width: 9, height: 5), p);
          } else {
            final path = Path()
              ..moveTo(pt.screen.dx, pt.screen.dy)
              ..lineTo(pt.screen.dx - 5, pt.screen.dy + 8)
              ..lineTo(pt.screen.dx + 5, pt.screen.dy + 8)
              ..close();
            c.drawPath(path, p);
          }
        }),
      );
    }

    // 2b. Floor Slab 4x4 Stress Contour Quads + Patch Load Highlights
    if (options.showSlabs) {
      for (final slab in result.slabs) {
        if (options.floorFilter != null && slab.floor != options.floorFilter) {
          continue;
        }
        final hasPatch = cfg.patchLoads.any(
          (pa) =>
              pa.floor == slab.floor &&
              pa.bayX == slab.bx &&
              pa.bayY == slab.by,
        );
        final dx = (slab.x1 - slab.x0) / 4.0;
        final dy = (slab.y1 - slab.y0) / 4.0;
        for (int gyIdx = 0; gyIdx < 4; gyIdx++) {
          for (int gxIdx = 0; gxIdx < 4; gxIdx++) {
            final xA = slab.x0 + gxIdx * dx;
            final xB = xA + dx;
            final yA = slab.y0 + gyIdx * dy;
            final yB = yA + dy;

            final p00 = project(Vec3(xA, yA, slab.z));
            final p10 = project(Vec3(xB, yA, slab.z));
            final p11 = project(Vec3(xB, yB, slab.z));
            final p01 = project(Vec3(xA, yB, slab.z));
            final avgDepth =
                (p00.depth + p10.depth + p11.depth + p01.depth) * 0.25 + 0.08;

            final ratioVal = slab.contourRatios[gyIdx][gxIdx];
            final baseC = StressColormap.sample(ratioVal);
            final fillColor = options.metric.isDiagramMode
                ? const Color(0xFF1E293B).withValues(alpha: 0.16)
                : baseC.withValues(alpha: hasPatch ? 0.38 : 0.26);
            final borderColor = hasPatch
                ? const Color(0xFFC084FC).withValues(alpha: 0.45)
                : baseC.withValues(alpha: 0.15);

            commands.add(
              _DrawCommand(avgDepth, (c) {
                final path = Path()
                  ..moveTo(p00.screen.dx, p00.screen.dy)
                  ..lineTo(p10.screen.dx, p10.screen.dy)
                  ..lineTo(p11.screen.dx, p11.screen.dy)
                  ..lineTo(p01.screen.dx, p01.screen.dy)
                  ..close();
                c.drawPath(path, Paint()..color = fillColor);
                c.drawPath(
                  path,
                  Paint()
                    ..color = borderColor
                    ..style = PaintingStyle.stroke
                    ..strokeWidth = hasPatch ? 0.9 : 0.6,
                );
              }),
            );
          }
        }
      }
    }

    // 2c. 3D Structural Members + Deformed Curves + Optional BMD/SFD 3D Diagram Overlays
    final defScale = (options.showDeformed && !options.metric.isDiagramMode)
        ? options.deformationScale * deformAnimFactor
        : 0.0;
    final diagHeightWorld = math.min(cfg.storyHeightM * 0.42, 1.8);

    for (final m in result.members) {
      if (options.floorFilter != null && m.floor != options.floorFilter) {
        continue;
      }
      final n1 = result.nodes[m.startNodeId];
      final n2 = result.nodes[m.endNodeId];
      final w1 = Vec3(n1.x, n1.y, n1.z);
      final w2 = Vec3(n2.x, n2.y, n2.z);

      final p1 = project(w1);
      final p2 = project(w2);
      final avgDepth = (p1.depth + p2.depth) * 0.5;

      final tNorm = _metricNormalized(m);
      final baseColor = options.metric.isDiagramMode
          ? const Color(0xFF64748B)
          : StressColormap.sample(tNorm);
      final isSelected = m.id == selectedMemberId;
      final isColumn = m.role == MemberRole.column;
      final strokeW =
          (isColumn ? 5.0 : 4.0) * (0.75 + 0.25 * zoom).clamp(0.7, 1.8);

      hitSegmentsOut.add(_HitSegment(m.id, p1.screen, p2.screen, avgDepth));

      final deformedPts = <Offset>[];
      if (defScale > 0 && m.deformedCurveOffsets.length >= 2) {
        final count = m.deformedCurveOffsets.length;
        for (int i = 0; i < count; i++) {
          final frac = i / (count - 1);
          final basePos = Vec3(
            w1.x + (w2.x - w1.x) * frac,
            w1.y + (w2.y - w1.y) * frac,
            w1.z + (w2.z - w1.z) * frac,
          );
          final disp = m.deformedCurveOffsets[i] * defScale;
          deformedPts.add(project(basePos + disp).screen);
        }
      }

      // Build 3D BMD / SFD polygon if in Diagram mode
      Path? diagPath;
      Color? diagFill;
      Color? diagStroke;
      if (options.metric.isDiagramMode) {
        final vals = options.metric == VisualizationMetric.bmd
            ? m.momentDiagramKNm
            : m.shearDiagramKN;
        final maxRef = options.metric == VisualizationMetric.bmd
            ? math.max(result.maxMomentKNm, 10.0)
            : math.max(result.maxShearKN, 10.0);

        if (vals.length >= 2) {
          // Offset direction: vertical (-Z for positive sagging moment on beams, +X for columns)
          final dirVec = isColumn
              ? const Vec3(1, 0, 0)
              : (options.metric == VisualizationMetric.bmd
                  ? const Vec3(0, 0, -1) // draw sagging moment downward (standard engineering convention)
                  : const Vec3(0, 0, 1));
          final poly = Path();
          final firstBase = project(w1).screen;
          poly.moveTo(firstBase.dx, firstBase.dy);
          for (int i = 0; i < vals.length; i++) {
            final frac = i / (vals.length - 1);
            final basePos = Vec3(
              w1.x + (w2.x - w1.x) * frac,
              w1.y + (w2.y - w1.y) * frac,
              w1.z + (w2.z - w1.z) * frac,
            );
            final amp = (vals[i] / maxRef).clamp(-1.1, 1.1) * diagHeightWorld;
            final pt = project(basePos + dirVec * amp).screen;
            poly.lineTo(pt.dx, pt.dy);
          }
          final lastBase = project(w2).screen;
          poly.lineTo(lastBase.dx, lastBase.dy);
          poly.close();

          diagPath = poly;
          final isBmd = options.metric == VisualizationMetric.bmd;
          diagFill = (isBmd ? const Color(0xFFE879F9) : const Color(0xFF10B981))
              .withValues(alpha: isSelected ? 0.55 : 0.28);
          diagStroke = (isBmd ? const Color(0xFFF0ABFC) : const Color(0xFF34D399))
              .withValues(alpha: isSelected ? 0.95 : 0.72);
        }
      }

      commands.add(
        _DrawCommand(avgDepth, (c) {
          if (diagPath != null && diagFill != null && diagStroke != null) {
            c.drawPath(diagPath, Paint()..color = diagFill);
            c.drawPath(
              diagPath,
              Paint()
                ..color = diagStroke
                ..style = PaintingStyle.stroke
                ..strokeWidth = isSelected ? 1.8 : 1.0,
            );
          }

          if (defScale > 0 && deformedPts.length >= 2) {
            c.drawLine(
              p1.screen,
              p2.screen,
              Paint()
                ..color = const Color(0xFF475569).withValues(alpha: 0.35)
                ..strokeWidth = 1.1,
            );
          }

          if (isSelected) {
            final glowPaint = Paint()
              ..color = Colors.white.withValues(alpha: 0.48)
              ..strokeWidth = strokeW + 6.0
              ..strokeCap = StrokeCap.round
              ..style = PaintingStyle.stroke;
            _drawPolylineOrLine(c, deformedPts, p1.screen, p2.screen, glowPaint);
          }

          final casingPaint = Paint()
            ..color = const Color(0xFF070B14).withValues(alpha: 0.85)
            ..strokeWidth = strokeW + 2.0
            ..strokeCap = StrokeCap.round
            ..style = PaintingStyle.stroke;
          _drawPolylineOrLine(c, deformedPts, p1.screen, p2.screen, casingPaint);

          final memberPaint = Paint()
            ..color = isSelected ? Colors.white : baseColor
            ..strokeWidth = strokeW
            ..strokeCap = StrokeCap.round
            ..style = PaintingStyle.stroke;
          _drawPolylineOrLine(c, deformedPts, p1.screen, p2.screen, memberPaint);

          // Draw hollow pin-release circles near ends of pinned beams
          if (m.pinnedEnds) {
            final pin1 = Offset.lerp(p1.screen, p2.screen, 0.08)!;
            final pin2 = Offset.lerp(p1.screen, p2.screen, 0.92)!;
            for (final pin in [pin1, pin2]) {
              c.drawCircle(pin, 3.6, Paint()..color = const Color(0xFF0A0F1C));
              c.drawCircle(
                pin,
                3.6,
                Paint()
                  ..color = const Color(0xFF38BDF8)
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = 1.4,
              );
            }
          }
        }),
      );
    }

    // 2d. Internal Point Loads & Line Loads
    if (options.showPointLoads) {
      // Point Loads
      for (final pl in cfg.pointLoads) {
        if (options.floorFilter != null && pl.floor != options.floorFilter) {
          continue;
        }
        final zTip = gz[pl.floor.clamp(1, cfg.stories)];
        final arrowH = math.max(1.6, cfg.storyHeightM * 0.55);
        final tip = project(Vec3(pl.xM, pl.yM, zTip));
        final tail = project(Vec3(pl.xM, pl.yM, zTip + arrowH));

        commands.add(
          _DrawCommand(tip.depth - 0.5, (c) {
            final arrowColor = pl.isLiveLoad
                ? const Color(0xFFFF4D6D)
                : const Color(0xFFFB923C);
            c.drawCircle(
              tip.screen,
              8.0,
              Paint()..color = arrowColor.withValues(alpha: 0.25),
            );
            c.drawCircle(
              tip.screen,
              4.0,
              Paint()
                ..color = arrowColor
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.6,
            );
            _drawArrow(c, tail.screen, tip.screen, arrowColor, 2.8);
            _drawPillBadge(
              c,
              tail.screen - const Offset(0, 10),
              '${pl.loadKN.toStringAsFixed(0)} kN',
              arrowColor,
            );
          }),
        );
      }

      // Wall / Partition Line Loads (curtain of downward orange arrows)
      for (final ll in cfg.lineLoads) {
        if (options.floorFilter != null && ll.floor != options.floorFilter) {
          continue;
        }
        final zTip = gz[ll.floor.clamp(1, cfg.stories)];
        final arrowH = 1.25;
        final aTip = project(Vec3(ll.x1M, ll.y1M, zTip));
        final bTip = project(Vec3(ll.x2M, ll.y2M, zTip));
        final aTop = project(Vec3(ll.x1M, ll.y1M, zTip + arrowH));
        final bTop = project(Vec3(ll.x2M, ll.y2M, zTip + arrowH));
        final avgDepth = (aTip.depth + bTip.depth) * 0.5 - 0.35;

        commands.add(
          _DrawCommand(avgDepth, (c) {
            const lineCol = Color(0xFFF59E0B);
            final curtain = Path()
              ..moveTo(aTop.screen.dx, aTop.screen.dy)
              ..lineTo(bTop.screen.dx, bTop.screen.dy)
              ..lineTo(bTip.screen.dx, bTip.screen.dy)
              ..lineTo(aTip.screen.dx, aTip.screen.dy)
              ..close();
            c.drawPath(curtain, Paint()..color = lineCol.withValues(alpha: 0.18));
            c.drawLine(
              aTop.screen,
              bTop.screen,
              Paint()
                ..color = lineCol
                ..strokeWidth = 1.8,
            );
            for (int k = 0; k <= 4; k++) {
              final f = k / 4.0;
              final topPt = Offset.lerp(aTop.screen, bTop.screen, f)!;
              final tipPt = Offset.lerp(aTip.screen, bTip.screen, f)!;
              _drawArrow(c, topPt, tipPt, lineCol, 1.5);
            }
            final midTop = Offset.lerp(aTop.screen, bTop.screen, 0.5)!;
            _drawPillBadge(
              c,
              midTop - const Offset(0, 9),
              '${ll.loadKNm.toStringAsFixed(0)} kN/m',
              lineCol,
            );
          }),
        );
      }
    }

    // 2e. 2D Q4 Shell Core Shear Walls
    for (final sw in result.shearWalls) {
      if (options.floorFilter != null && sw.floor != options.floorFilter) {
        continue;
      }
      final w0 = project(Vec3(sw.x0, sw.y0, sw.z0));
      final w1 = project(Vec3(sw.x1, sw.y1, sw.z0));
      final w2 = project(Vec3(sw.x1, sw.y1, sw.z1));
      final w3 = project(Vec3(sw.x0, sw.y0, sw.z1));
      final avgDepth = (w0.depth + w1.depth + w2.depth + w3.depth) * 0.25 + 0.04;
      final wallColor = sw.utilizationRatio > 0.05
          ? StressColormap.sample(sw.utilizationRatio)
          : const Color(0xFF38BDF8);

      commands.add(
        _DrawCommand(avgDepth, (c) {
          final path = Path()
            ..moveTo(w0.screen.dx, w0.screen.dy)
            ..lineTo(w1.screen.dx, w1.screen.dy)
            ..lineTo(w2.screen.dx, w2.screen.dy)
            ..lineTo(w3.screen.dx, w3.screen.dy)
            ..close();
          c.drawPath(path, Paint()..color = wallColor.withValues(alpha: 0.34));
          c.drawPath(
            path,
            Paint()
              ..color = wallColor.withValues(alpha: 0.85)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.6,
          );
          // Subtle diagonal bracing cross-hatch indicating Q4 shear wall shell
          final hatch = Paint()
            ..color = wallColor.withValues(alpha: 0.32)
            ..strokeWidth = 0.8;
          c.drawLine(w0.screen, w2.screen, hatch);
          c.drawLine(w1.screen, w3.screen, hatch);
        }),
      );
    }

    // 2f. Lateral Seismic / Wind 3D Horizontal Force Arrows
    if (options.showPointLoads && cfg.loadCombination.hasLateralLoad) {
      final isY = cfg.loadCombination.seismicYFactor != 0;
      final isWind = cfg.loadCombination.windXFactor != 0;
      final latColor =
          isWind ? const Color(0xFF38BDF8) : const Color(0xFFE879F9);
      for (final sd in result.storyDrifts) {
        if (sd.lateralForceKN < 1.0) continue;
        if (options.floorFilter != null && sd.floor != options.floorFilter) {
          continue;
        }
        final z = gz[sd.floor];
        final arrowLen = 2.6;
        final tipWorld = isY
            ? Vec3(cfg.totalWidthX * 0.5, 0.0, z)
            : Vec3(0.0, cfg.totalDepthY * 0.5, z);
        final tailWorld = isY
            ? Vec3(cfg.totalWidthX * 0.5, -arrowLen, z)
            : Vec3(-arrowLen, cfg.totalDepthY * 0.5, z);

        final tip = project(tipWorld);
        final tail = project(tailWorld);
        commands.add(
          _DrawCommand(tip.depth - 0.6, (c) {
            _drawArrow(c, tail.screen, tip.screen, latColor, 2.6);
            _drawPillBadge(
              c,
              tail.screen - const Offset(0, 9),
              '${isWind ? "W" : "E"}${sd.floor}F ${sd.lateralForceKN.toStringAsFixed(0)}kN',
              latColor,
            );
          }),
        );
      }
    }

    // 2g. ISO 19650 3D RFI Issue Pins
    for (final rfi in cfg.rfiPins) {
      if (options.floorFilter != null && rfi.floor != options.floorFilter) {
        continue;
      }
      final z = gz[rfi.floor.clamp(1, cfg.stories)];
      final base = project(Vec3(rfi.xM, rfi.yM, z));
      final top = project(Vec3(rfi.xM, rfi.yM, z + 1.4));
      final pinColor =
          rfi.resolved ? const Color(0xFF10B981) : const Color(0xFFFACC15);

      commands.add(
        _DrawCommand(base.depth - 0.8, (c) {
          c.drawLine(
            base.screen,
            top.screen,
            Paint()
              ..color = pinColor
              ..strokeWidth = 1.8,
          );
          c.drawCircle(base.screen, 3.5, Paint()..color = pinColor);
          _drawPillBadge(
            c,
            top.screen - const Offset(0, 7),
            '${rfi.id}${rfi.resolved ? " ✓" : ""}',
            pinColor.withValues(alpha: 0.92),
          );
        }),
      );
    }

    // 2h. Placed 3D Objects (real width × depth × height solid box + footprint + weight badge)
    for (final obj in cfg.placedObjects) {
      if (options.floorFilter != null && obj.floor != options.floorFilter) {
        continue;
      }
      final z0 = gz[obj.floor.clamp(1, cfg.stories)];
      final z1 = z0 + obj.heightM;
      final x0 = (obj.xM - obj.widthM * 0.5).clamp(0.0, cfg.totalWidthX);
      final x1 = (obj.xM + obj.widthM * 0.5).clamp(0.0, cfg.totalWidthX);
      final y0 = (obj.yM - obj.depthM * 0.5).clamp(0.0, cfg.totalDepthY);
      final y1 = (obj.yM + obj.depthM * 0.5).clamp(0.0, cfg.totalDepthY);

      final b0 = project(Vec3(x0, y0, z0));
      final b1 = project(Vec3(x1, y0, z0));
      final b2 = project(Vec3(x1, y1, z0));
      final b3 = project(Vec3(x0, y1, z0));
      final t0 = project(Vec3(x0, y0, z1));
      final t1 = project(Vec3(x1, y0, z1));
      final t2 = project(Vec3(x1, y1, z1));
      final t3 = project(Vec3(x0, y1, z1));
      final topCenter = project(Vec3(obj.xM, obj.yM, z1 + 0.55));
      final avgDepth =
          (b0.depth + b1.depth + b2.depth + b3.depth + t0.depth + t2.depth) /
              6.0;

      // Color box according to max slab punching/stress on that bay
      double localRatio = result.maxCodeRatio;
      for (final s in result.slabs) {
        if (s.floor == obj.floor &&
            obj.xM >= s.x0 - 0.05 &&
            obj.xM <= s.x1 + 0.05 &&
            obj.yM >= s.y0 - 0.05 &&
            obj.yM <= s.y1 + 0.05) {
          localRatio = math.max(s.punchingShearRatio, s.stressRatio);
          break;
        }
      }
      final boxColor = localRatio > 1.0
          ? const Color(0xFFEF4444)
          : localRatio >= 0.80
              ? const Color(0xFFF59E0B)
              : const Color(0xFF38BDF8);

      commands.add(
        _DrawCommand(avgDepth - 0.15, (c) {
          void fillQuad(Offset p0, Offset p1, Offset p2, Offset p3, Color col) {
            final path = Path()
              ..moveTo(p0.dx, p0.dy)
              ..lineTo(p1.dx, p1.dy)
              ..lineTo(p2.dx, p2.dy)
              ..lineTo(p3.dx, p3.dy)
              ..close();
            c.drawPath(path, Paint()..color = col);
          }

          // Footprint highlight on slab
          fillQuad(
            b0.screen,
            b1.screen,
            b2.screen,
            b3.screen,
            boxColor.withValues(alpha: 0.42),
          );
          // 4 translucent vertical faces
          fillQuad(
            b0.screen,
            b1.screen,
            t1.screen,
            t0.screen,
            boxColor.withValues(alpha: 0.24),
          );
          fillQuad(
            b1.screen,
            b2.screen,
            t2.screen,
            t1.screen,
            boxColor.withValues(alpha: 0.30),
          );
          fillQuad(
            b2.screen,
            b3.screen,
            t3.screen,
            t2.screen,
            boxColor.withValues(alpha: 0.22),
          );
          fillQuad(
            b3.screen,
            b0.screen,
            t0.screen,
            t3.screen,
            boxColor.withValues(alpha: 0.26),
          );
          // Top face
          fillQuad(
            t0.screen,
            t1.screen,
            t2.screen,
            t3.screen,
            boxColor.withValues(alpha: 0.50),
          );

          // Crisp wireframe edges
          final edgePaint = Paint()
            ..color = boxColor.withValues(alpha: 0.95)
            ..strokeWidth = 1.6;
          final edges = [
            (b0.screen, b1.screen),
            (b1.screen, b2.screen),
            (b2.screen, b3.screen),
            (b3.screen, b0.screen),
            (t0.screen, t1.screen),
            (t1.screen, t2.screen),
            (t2.screen, t3.screen),
            (t3.screen, t0.screen),
            (b0.screen, t0.screen),
            (b1.screen, t1.screen),
            (b2.screen, t2.screen),
            (b3.screen, t3.screen),
          ];
          for (final e in edges) {
            c.drawLine(e.$1, e.$2, edgePaint);
          }

          final weightLabel = obj.weightKg >= 1000
              ? '${obj.weightTon.toStringAsFixed(1)}t'
              : '${obj.weightKg.toStringAsFixed(0)}kg';
          _drawPillBadge(
            c,
            topCenter.screen,
            '${obj.name} • $weightLabel (${obj.widthM.toStringAsFixed(1)}×${obj.depthM.toStringAsFixed(1)}m)',
            boxColor,
          );
        }),
      );
    }

    // 3. Depth-sorted Painter's Algorithm
    commands.sort((a, b) => b.depth.compareTo(a.depth));
    for (final cmd in commands) {
      cmd.draw(canvas);
    }

    _drawAxisGizmo(canvas, Offset(36, size.height - 92), cosY, sinY, cosP, sinP);
  }

  void _drawArrow(Canvas c, Offset tail, Offset tip, Color color, double width) {
    c.drawLine(
      tail,
      tip,
      Paint()
        ..color = color
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round,
    );
    final dir = tip - tail;
    final len = dir.distance;
    if (len > 4) {
      final ux = dir.dx / len;
      final uy = dir.dy / len;
      final headLen = width > 2 ? 9.0 : 6.0;
      final headW = width > 2 ? 4.5 : 3.0;
      final base = Offset(tip.dx - ux * headLen, tip.dy - uy * headLen);
      final left = Offset(base.dx - uy * headW, base.dy + ux * headW);
      final right = Offset(base.dx + uy * headW, base.dy - ux * headW);
      final path = Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(left.dx, left.dy)
        ..lineTo(right.dx, right.dy)
        ..close();
      c.drawPath(path, Paint()..color = color);
    }
  }

  void _drawPillBadge(Canvas c, Offset center, String text, Color bg) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: center,
        width: tp.width + 9,
        height: tp.height + 4,
      ),
      const Radius.circular(4),
    );
    c.drawRRect(rect, Paint()..color = bg.withValues(alpha: 0.9));
    tp.paint(c, Offset(rect.center.dx - tp.width / 2, rect.center.dy - tp.height / 2));
  }

  void _drawPolylineOrLine(
    Canvas c,
    List<Offset> pts,
    Offset p1,
    Offset p2,
    Paint paint,
  ) {
    if (pts.length >= 2) {
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (int i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx, pts[i].dy);
      }
      c.drawPath(path, paint);
    } else {
      c.drawLine(p1, p2, paint);
    }
  }

  double _metricNormalized(MemberResult m) {
    switch (options.metric) {
      case VisualizationMetric.codeCheckRatio:
        return m.codeRatio;
      case VisualizationMetric.stressRatio:
        return m.stressRatio;
      case VisualizationMetric.combinedStress:
        return m.combinedStressMPa / math.max(result.maxCombinedStressMPa, 10.0);
      case VisualizationMetric.vonMises:
        return m.vonMisesStressMPa / math.max(result.maxVonMisesMPa, 10.0);
      case VisualizationMetric.deflection:
        return m.maxDeflectionMm / math.max(result.maxDeflectionMm, 5.0);
      case VisualizationMetric.bmd:
        return m.maxMomentKNm / math.max(result.maxMomentKNm, 10.0);
      case VisualizationMetric.sfd:
        return m.maxShearKN / math.max(result.maxShearKN, 10.0);
    }
  }

  void _drawGroundGrid(
    Canvas canvas,
    List<double> gx,
    List<double> gy,
    BuildingConfig cfg,
    _ProjectedPoint Function(Vec3) project,
  ) {
    final gridPaint = Paint()
      ..color = const Color(0xFF1E293B).withValues(alpha: 0.85)
      ..strokeWidth = 1.0;

    const pad = 2.0;
    final maxX = cfg.totalWidthX;
    final maxY = cfg.totalDepthY;

    for (int ix = 0; ix < gx.length; ix++) {
      final x = gx[ix];
      final a = project(Vec3(x, -pad, 0));
      final b = project(Vec3(x, maxY + pad, 0));
      canvas.drawLine(a.screen, b.screen, gridPaint);
      if (options.showGridLabels) {
        _drawGridBubble(canvas, a.screen, 'X${ix + 1}');
      }
    }

    for (int iy = 0; iy < gy.length; iy++) {
      final y = gy[iy];
      final a = project(Vec3(-pad, y, 0));
      final b = project(Vec3(maxX + pad, y, 0));
      canvas.drawLine(a.screen, b.screen, gridPaint);
      if (options.showGridLabels) {
        final label = String.fromCharCode(65 + (iy % 26));
        _drawGridBubble(canvas, a.screen, label);
      }
    }
  }

  void _drawGridBubble(Canvas canvas, Offset center, String text) {
    canvas.drawCircle(center, 9.5, Paint()..color = const Color(0xFF0F172A));
    canvas.drawCircle(
      center,
      9.5,
      Paint()
        ..color = const Color(0xFF334155)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          color: Color(0xFF94A3B8),
          fontSize: 9,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  void _drawAxisGizmo(
    Canvas canvas,
    Offset origin,
    double cosY,
    double sinY,
    double cosP,
    double sinP,
  ) {
    const len = 24.0;
    void drawAxis(Vec3 v, Color color, String label) {
      final x1 = v.x * cosY - v.y * sinY;
      final y1 = v.x * sinY + v.y * cosY;
      final z2 = y1 * sinP + v.z * cosP;
      final end = origin + Offset(x1 * len, -z2 * len);
      canvas.drawLine(
        origin,
        end,
        Paint()
          ..color = color
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w700),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        end - Offset(tp.width / 2, tp.height / 2) + Offset(x1 * 8, -z2 * 8),
      );
    }

    drawAxis(const Vec3(1, 0, 0), const Color(0xFFF87171), 'X');
    drawAxis(const Vec3(0, 1, 0), const Color(0xFF4ADE80), 'Y');
    drawAxis(const Vec3(0, 0, 1), const Color(0xFF38BDF8), 'Z');
  }

  @override
  bool shouldRepaint(covariant _Structural3DPainter oldDelegate) => true;
}
