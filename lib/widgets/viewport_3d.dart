import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show VertexMode, Vertices;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/stress_colormap.dart';
import '../models/structural_models.dart';
import 'mobile_sheets.dart';

/// 3D rendering detail level & transparency mode.
enum ViewportRenderStyle {
  solid('정밀 3D'),
  xray('X-Ray 투시'),
  wire('해석선');

  final String label;
  const ViewportRenderStyle(this.label);
}

class Viewport3DOptions {
  final VisualizationMetric metric;
  final ViewportRenderStyle renderStyle;
  final bool showSlabs;
  final bool showDeformed;
  final double deformationScale;
  final bool showPointLoads;
  final bool showGridLabels;
  final int? floorFilter;
  final double sectionCutXRatio; // 0.25..1.0 (1.0 = full building)

  const Viewport3DOptions({
    this.metric = VisualizationMetric.codeCheckRatio,
    this.renderStyle = ViewportRenderStyle.solid,
    this.showSlabs = true,
    this.showDeformed = true,
    this.deformationScale = 80.0,
    this.showPointLoads = true,
    this.showGridLabels = true,
    this.floorFilter,
    this.sectionCutXRatio = 1.0,
  });

  Viewport3DOptions copyWith({
    VisualizationMetric? metric,
    ViewportRenderStyle? renderStyle,
    bool? showSlabs,
    bool? showDeformed,
    double? deformationScale,
    bool? showPointLoads,
    bool? showGridLabels,
    int? floorFilter,
    bool clearFloorFilter = false,
    double? sectionCutXRatio,
  }) {
    return Viewport3DOptions(
      metric: metric ?? this.metric,
      renderStyle: renderStyle ?? this.renderStyle,
      showSlabs: showSlabs ?? this.showSlabs,
      showDeformed: showDeformed ?? this.showDeformed,
      deformationScale: deformationScale ?? this.deformationScale,
      showPointLoads: showPointLoads ?? this.showPointLoads,
      showGridLabels: showGridLabels ?? this.showGridLabels,
      floorFilter: clearFloorFilter ? null : (floorFilter ?? this.floorFilter),
      sectionCutXRatio: sectionCutXRatio ?? this.sectionCutXRatio,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Viewport3DOptions &&
          other.metric == metric &&
          other.renderStyle == renderStyle &&
          other.showSlabs == showSlabs &&
          other.showDeformed == showDeformed &&
          other.deformationScale == deformationScale &&
          other.showPointLoads == showPointLoads &&
          other.showGridLabels == showGridLabels &&
          other.floorFilter == floorFilter &&
          other.sectionCutXRatio == sectionCutXRatio;

  @override
  int get hashCode => Object.hash(
        metric,
        renderStyle,
        showSlabs,
        showDeformed,
        deformationScale,
        showPointLoads,
        showGridLabels,
        floorFilter,
        sectionCutXRatio,
      );
}

/// Orbit camera state. Gestures mutate it directly and notify the painter,
/// so rotating / zooming repaints only the canvas — no widget rebuilds.
class _OrbitCamera extends ChangeNotifier {
  static const double defaultYaw = -0.68;
  static const double defaultPitch = 0.44;
  static const double minZoom = 0.45;
  static const double maxZoom = 3.2;

  double yaw = defaultYaw;
  double pitch = defaultPitch;
  double zoom = 1.0;
  Offset pan = Offset.zero;

  void orbit(double dYaw, double dPitch) {
    yaw += dYaw;
    pitch = (pitch + dPitch).clamp(-1.35, 1.48);
    notifyListeners();
  }

  void setZoom(double z) {
    zoom = z.clamp(minZoom, maxZoom);
    notifyListeners();
  }

  void panBy(Offset delta) {
    pan += delta;
    notifyListeners();
  }

  void preset(double y, double p) {
    yaw = y;
    pitch = p;
    pan = Offset.zero;
    notifyListeners();
  }

  void reset() {
    yaw = defaultYaw;
    pitch = defaultPitch;
    zoom = 1.0;
    pan = Offset.zero;
    notifyListeners();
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
  final List<SlabOpening> openings;
  final MovingPathAnalysisResult? movingPathResult;

  /// Shows a subtle "re-analysing" chip while a background solve runs.
  final bool isAnalyzing;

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
    this.openings = const [],
    this.movingPathResult,
    this.isAnalyzing = false,
  });

  @override
  State<StructuralViewport3D> createState() => _StructuralViewport3DState();
}

class _StructuralViewport3DState extends State<StructuralViewport3D>
    with SingleTickerProviderStateMixin {
  final _OrbitCamera _camera = _OrbitCamera();
  final FocusNode _focusNode = FocusNode(debugLabel: 'viewport3d');
  final ValueNotifier<_HoverInfo?> _hover = ValueNotifier<_HoverInfo?>(null);

  /// Hovered member id (changes only when the hovered member changes, so the
  /// canvas repaints once per member instead of on every mouse move).
  final ValueNotifier<int?> _hoverId = ValueNotifier<int?>(null);

  double _baseZoom = 1.0;
  Offset _lastFocal = Offset.zero;
  bool _animateDeform = false;
  bool _mousePanActive = false;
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
    _camera.dispose();
    _focusNode.dispose();
    _hover.dispose();
    _hoverId.dispose();
    super.dispose();
  }

  void _setCameraPreset(double yaw, double pitch) {
    HapticFeedback.selectionClick();
    _camera.preset(yaw, pitch);
  }

  void _resetCamera() {
    HapticFeedback.lightImpact();
    _camera.reset();
  }

  void _zoomBy(double factor) => _camera.setZoom(_camera.zoom * factor);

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

  int? _pickMember(Offset pos, {required double maxDist}) {
    // Nearest segment wins; among near-ties (within 4 px) prefer the member
    // closest to the camera so foreground members are picked over hidden ones.
    double bestDist = double.infinity;
    for (final seg in _hitSegments) {
      final d = _distPointToSegment(pos, seg.a, seg.b);
      if (d < bestDist) bestDist = d;
    }
    if (bestDist > maxDist) return null;
    int? bestId;
    double bestDepth = double.infinity;
    for (final seg in _hitSegments) {
      final d = _distPointToSegment(pos, seg.a, seg.b);
      if (d <= bestDist + 4.0 && seg.depth < bestDepth) {
        bestDepth = seg.depth;
        bestId = seg.memberId;
      }
    }
    return bestId;
  }

  void _handleTap(TapUpDetails details, bool isCompact) {
    final bestId =
        _pickMember(details.localPosition, maxDist: isCompact ? 26.0 : 18.0);
    if (bestId != null) {
      HapticFeedback.selectionClick();
    }
    widget.onSelectMember(bestId);
  }

  void _handleHover(PointerHoverEvent e) {
    final id = _pickMember(e.localPosition, maxDist: 12.0);
    _hoverId.value = id;
    if (id == null) {
      if (_hover.value != null) _hover.value = null;
      return;
    }
    final m = widget.result.members.cast<MemberResult?>().firstWhere(
          (x) => x?.id == id,
          orElse: () => null,
        );
    if (m == null) return;
    _hover.value = _HoverInfo(m, e.localPosition);
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final k = event.logicalKey;
    final opts = widget.options;
    if (k == LogicalKeyboardKey.keyR) {
      _resetCamera();
    } else if (k == LogicalKeyboardKey.digit1) {
      _setCameraPreset(_OrbitCamera.defaultYaw, _OrbitCamera.defaultPitch);
    } else if (k == LogicalKeyboardKey.digit2) {
      _setCameraPreset(0.0, 0.05);
    } else if (k == LogicalKeyboardKey.digit3) {
      _setCameraPreset(-math.pi / 2, 0.05);
    } else if (k == LogicalKeyboardKey.digit4) {
      _setCameraPreset(0.0, 1.46);
    } else if (k == LogicalKeyboardKey.equal ||
        k == LogicalKeyboardKey.add ||
        k == LogicalKeyboardKey.numpadAdd) {
      _zoomBy(1.15);
    } else if (k == LogicalKeyboardKey.minus ||
        k == LogicalKeyboardKey.numpadSubtract) {
      _zoomBy(0.87);
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      _camera.orbit(-0.08, 0);
    } else if (k == LogicalKeyboardKey.arrowRight) {
      _camera.orbit(0.08, 0);
    } else if (k == LogicalKeyboardKey.arrowUp) {
      _camera.orbit(0, -0.06);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      _camera.orbit(0, 0.06);
    } else if (k == LogicalKeyboardKey.keyD) {
      widget.onOptionsChanged(opts.copyWith(showDeformed: !opts.showDeformed));
    } else if (k == LogicalKeyboardKey.escape) {
      if (widget.selectedMemberId == null) return KeyEventResult.ignored;
      widget.onSelectMember(null);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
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
    final isCompact = MediaQuery.sizeOf(context).width < 700;
    final isImmersive = isCompact && widget.immersiveMode;

    final selectedMember = widget.selectedMemberId == null
        ? null
        : res.members.cast<MemberResult?>().firstWhere(
              (m) => m?.id == widget.selectedMemberId,
              orElse: () => null,
            );

    final painter = _Structural3DPainter(
      result: res,
      options: widget.options,
      camera: _camera,
      selectedMemberId: widget.selectedMemberId,
      deformAnim: _animCtrl,
      animateDeform: _animateDeform,
      hoverId: _hoverId,
      hitSegmentsOut: _hitSegments,
      openings: widget.openings,
      movingPathResult: widget.movingPathResult,
    );

    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF17243D),
            Color(0xFF0E1628),
            Color(0xFF080C17),
          ],
          stops: [0.0, 0.55, 1.0],
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final vpWidth = constraints.maxWidth;
          final narrow = vpWidth < 700;
          return Stack(
            children: [
              Positioned.fill(
                child: Focus(
                  focusNode: _focusNode,
                  onKeyEvent: _handleKey,
                  child: Listener(
                    onPointerDown: (e) {
                      if (!_focusNode.hasFocus) _focusNode.requestFocus();
                      final secondary = e.kind == PointerDeviceKind.mouse &&
                          (e.buttons & (kSecondaryMouseButton | kMiddleMouseButton)) != 0;
                      _mousePanActive = secondary;
                    },
                    onPointerMove: (e) {
                      if (_mousePanActive) _camera.panBy(e.delta);
                    },
                    onPointerUp: (_) => _mousePanActive = false,
                    onPointerCancel: (_) => _mousePanActive = false,
                    onPointerSignal: (event) {
                      if (event is PointerScrollEvent) {
                        _zoomBy(event.scrollDelta.dy > 0 ? 0.90 : 1.11);
                      }
                    },
                    child: MouseRegion(
                      cursor: SystemMouseCursors.grab,
                      onHover: isCompact ? null : _handleHover,
                      onExit: (_) {
                        _hover.value = null;
                        _hoverId.value = null;
                      },
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (d) => _handleTap(d, isCompact),
                        onDoubleTap: _resetCamera,
                        onScaleStart: (details) {
                          _baseZoom = _camera.zoom;
                          _lastFocal = details.localFocalPoint;
                          _hover.value = null;
                        },
                        onScaleUpdate: (details) {
                          final delta = details.localFocalPoint - _lastFocal;
                          _lastFocal = details.localFocalPoint;
                          final shiftPan = HardwareKeyboard.instance.isShiftPressed;
                          if (details.pointerCount >= 2) {
                            _camera.zoom =
                                (_baseZoom * details.scale).clamp(
                              _OrbitCamera.minZoom,
                              _OrbitCamera.maxZoom,
                            );
                            _camera.panBy(delta);
                          } else if (shiftPan) {
                            _camera.panBy(delta);
                          } else {
                            _camera.orbit(delta.dx * 0.0085, delta.dy * 0.0075);
                          }
                        },
                        child: RepaintBoundary(
                          child: CustomPaint(
                            painter: painter,
                            size: Size.infinite,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              if (!isCompact)
                ValueListenableBuilder<_HoverInfo?>(
                  valueListenable: _hover,
                  builder: (context, info, _) {
                    if (info == null || info.member.id == widget.selectedMemberId) {
                      return const SizedBox.shrink();
                    }
                    final left = (info.position.dx + 16)
                        .clamp(8.0, math.max(8.0, vpWidth - 230))
                        .toDouble();
                    final top = (info.position.dy + 14)
                        .clamp(8.0, math.max(8.0, constraints.maxHeight - 70))
                        .toDouble();
                    return Positioned(
                      left: left,
                      top: top,
                      child: IgnorePointer(child: _HoverCard(member: info.member)),
                    );
                  },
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
                if (isCompact) ...[
                  Positioned(
                    top: 10,
                    left: 12,
                    right: 12,
                    child: _buildKpiHud(context, res, isCompact),
                  ),
                  Positioned(
                    top: 66,
                    left: 12,
                    right: 12,
                    child: _buildMobileQuickViewBar(cfg),
                  ),
                  Positioned(
                    top: 106,
                    right: 12,
                    child: _buildCameraControls(cfg),
                  ),
                ] else
                  Positioned(
                    top: 10,
                    left: 12,
                    right: 12,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.start,
                      runSpacing: 8,
                      spacing: 12,
                      children: [
                        _buildKpiHud(context, res, isCompact),
                        _buildCameraControls(cfg),
                      ],
                    ),
                  ),

                if (widget.isAnalyzing)
                  Positioned(
                    top: isCompact ? 150 : null,
                    bottom: isCompact ? null : 12,
                    left: 0,
                    right: 0,
                    child: const IgnorePointer(
                      child: Center(child: _AnalyzingChip()),
                    ),
                  ),

                if (selectedMember == null || (!isCompact && vpWidth >= 680))
                  Positioned(
                    bottom: 12,
                    left: 12,
                    child: _buildColorLegend(res, widget.options, narrow),
                  ),

                if (isCompact && selectedMember != null)
                  Positioned(
                    bottom: 12,
                    left: 12,
                    right: 80,
                    child: _buildMobileMemberDock(selectedMember),
                  ),

                if (!isCompact && (selectedMember != null || vpWidth >= 900))
                  Positioned(
                    bottom: 12,
                    right: 12,
                    child: selectedMember != null
                        ? _buildMemberInspectorCard(selectedMember, narrow)
                        : _buildViewportHintCard(isCompact),
                  ),
              ],
            ],
          );
        },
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
        decoration: _hudDecoration(),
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
            const SizedBox(width: 8),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _kpiChip(
                      'σ_comb',
                      '${res.maxCombinedStressMPa.toStringAsFixed(1)} MPa',
                      const Color(0xFF38BDF8),
                    ),
                    const SizedBox(width: 14),
                    _kpiChip(
                      '처짐',
                      '${res.maxDeflectionMm.toStringAsFixed(2)} mm',
                      const Color(0xFFA78BFA),
                    ),
                  ],
                ),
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
      decoration: _hudDecoration(),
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
          if (widget.options.showDeformed && !widget.options.metric.isDiagramMode)
            _kpiChip(
              '변형 배율',
              '×${widget.options.deformationScale.toStringAsFixed(0)}',
              const Color(0xFF34D399),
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
          decoration: _hudDecoration(),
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
                () => _zoomBy(1.18),
              ),
              _iconBtn(
                Icons.zoom_out_rounded,
                '축소',
                () => _zoomBy(0.85),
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
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 6,
          runSpacing: 6,
          children: [
            Container(
              padding: const EdgeInsets.all(3),
              decoration: _hudDecoration(),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: ViewportRenderStyle.values.map((st) {
                  final active = widget.options.renderStyle == st;
                  return InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      widget.onOptionsChanged(
                        widget.options.copyWith(renderStyle: st),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3.5,
                      ),
                      decoration: BoxDecoration(
                        color: active
                            ? const Color(0xFF0EA5E9).withValues(alpha: 0.25)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                        border: active
                            ? Border.all(
                                color: const Color(0xFF38BDF8)
                                    .withValues(alpha: 0.7),
                              )
                            : null,
                      ),
                      child: Text(
                        st.label,
                        style: TextStyle(
                          color: active
                              ? const Color(0xFF38BDF8)
                              : const Color(0xFF94A3B8),
                          fontSize: 10.5,
                          fontWeight:
                              active ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: _hudDecoration(),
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
    Viewport3DOptions opts,
    bool narrow,
  ) {
    final metric = opts.metric;
    final barW = narrow ? 180.0 : 236.0;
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
    final actualMax = switch (metric) {
      VisualizationMetric.codeCheckRatio => res.maxCodeRatio,
      VisualizationMetric.stressRatio => res.maxStressRatio,
      VisualizationMetric.combinedStress => res.maxCombinedStressMPa,
      VisualizationMetric.vonMises => res.maxVonMisesMPa,
      VisualizationMetric.deflection => res.maxDeflectionMm,
      VisualizationMetric.bmd => res.maxMomentKNm,
      VisualizationMetric.sfd => res.maxShearKN,
    };

    String fmt(double frac) {
      final v = maxVal * frac;
      return isRatioMetric ? v.toStringAsFixed(2) : v.toStringAsFixed(v >= 100 ? 0 : 1);
    }

    final gradientColors = metric == VisualizationMetric.bmd
        ? const [Color(0xFF38BDF8), Color(0xFFE879F9), Color(0xFFF43F5E)]
        : metric == VisualizationMetric.sfd
            ? const [Color(0xFF10B981), Color(0xFFF59E0B), Color(0xFFEF4444)]
            : StressColormap.stops;
    final markerFrac =
        maxVal <= 0 ? 0.0 : (actualMax / maxVal).clamp(0.0, 1.0).toDouble();
    final markerColor = isRatioMetric
        ? StressColormap.statusColor(actualMax)
        : StressColormap.sample(markerFrac);

    return Container(
      padding: EdgeInsets.fromLTRB(narrow ? 9 : 11, 8, narrow ? 9 : 11, 8),
      decoration: _hudDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: barW,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    metric.unit.isEmpty
                        ? metric.label
                        : '${metric.label} [${metric.unit}]',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFE2E8F0),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: markerColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    'max ${isRatioMetric ? actualMax.toStringAsFixed(2) : actualMax.toStringAsFixed(1)}',
                    style: _legendStyle.copyWith(
                      color: markerColor,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 7),
          SizedBox(
            width: barW,
            height: 18,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: 4,
                  child: Container(
                    height: 10,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: const Color(0x33FFFFFF), width: 0.6),
                      gradient: LinearGradient(
                        colors: gradientColors,
                        stops: metric.isDiagramMode ? null : StressColormap.positions,
                      ),
                    ),
                  ),
                ),
                // Tick marks every 25 %
                for (final f in const [0.25, 0.5, 0.75])
                  Positioned(
                    left: barW * f - 0.5,
                    top: 4,
                    child: Container(width: 1, height: 10, color: const Color(0x66000000)),
                  ),
                // KDS caution (0.8) threshold for ratio metrics
                if (isRatioMetric)
                  Positioned(
                    left: barW * 0.8 - 1,
                    top: 1,
                    child: Container(
                      width: 2,
                      height: 16,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFDE68A),
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                  ),
                // Current maximum marker
                Positioned(
                  left: (barW * markerFrac - 5).clamp(-5.0, barW - 5),
                  top: -3,
                  child: Icon(
                    Icons.arrow_drop_down_rounded,
                    size: 12,
                    color: markerColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 3),
          SizedBox(
            width: barW,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(fmt(0.0), style: _legendStyle),
                if (!narrow) Text(fmt(0.25), style: _legendStyle),
                Text(fmt(0.50), style: _legendStyle),
                if (isRatioMetric)
                  Text(
                    '0.80',
                    style: _legendStyle.copyWith(color: const Color(0xFFFDE68A)),
                  )
                else if (!narrow)
                  Text(fmt(0.75), style: _legendStyle),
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
          if (opts.showDeformed && !metric.isDiagramMode) ...[
            const SizedBox(height: 6),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 16,
                  height: 0,
                  decoration: const BoxDecoration(
                    border: Border(
                      top: BorderSide(color: Color(0x8894A3B8), width: 1.2),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  '미변형 기준선 · 변형 ×${opts.deformationScale.toStringAsFixed(0)}',
                  style: _legendStyle,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static BoxDecoration _hudDecoration({Color? borderColor}) => BoxDecoration(
        color: const Color(0xE00E1729),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor ?? const Color(0xFF263856)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x55000000),
            blurRadius: 14,
            offset: Offset(0, 4),
          ),
        ],
      );

  static const _legendStyle = TextStyle(
    color: Color(0xFF94A3B8),
    fontSize: 9.5,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  Widget _buildViewportHintCard(bool isCompact) {
    if (isCompact) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: _hudDecoration(),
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

class _HoverInfo {
  final MemberResult member;
  final Offset position;
  const _HoverInfo(this.member, this.position);
}

/// Compact desktop hover tooltip for a structural member.
class _HoverCard extends StatelessWidget {
  final MemberResult member;
  const _HoverCard({required this.member});

  @override
  Widget build(BuildContext context) {
    final c = StressColormap.statusColor(member.codeRatio);
    return Container(
      constraints: const BoxConstraints(maxWidth: 220),
      padding: const EdgeInsets.fromLTRB(9, 6, 10, 7),
      decoration: BoxDecoration(
        color: const Color(0xF0101A2E),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: c.withValues(alpha: 0.7)),
        boxShadow: const [
          BoxShadow(color: Color(0x66000000), blurRadius: 12, offset: Offset(0, 4)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: c, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  '${member.tag} · ${member.section.code}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            'KDS ${member.codeRatio.toStringAsFixed(3)} · M ${member.maxMomentKNm.toStringAsFixed(0)} kN·m · δ ${member.maxDeflectionMm.toStringAsFixed(1)} mm',
            style: TextStyle(
              color: c,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          const Text(
            '클릭하여 상세검토 · 단면 교체',
            style: TextStyle(color: Color(0xFF94A3B8), fontSize: 9.5),
          ),
        ],
      ),
    );
  }
}

class _AnalyzingChip extends StatelessWidget {
  const _AnalyzingChip();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xE60E1729),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0x8038BDF8)),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 11,
            height: 11,
            child: CircularProgressIndicator(
              strokeWidth: 1.6,
              color: Color(0xFF38BDF8),
            ),
          ),
          SizedBox(width: 8),
          Text(
            '백그라운드 FEM 재해석 중…',
            style: TextStyle(
              color: Color(0xFFBAE6FD),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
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
  final _OrbitCamera camera;
  final int? selectedMemberId;
  final Animation<double> deformAnim;
  final bool animateDeform;
  final ValueListenable<int?> hoverId;
  final List<_HitSegment> hitSegmentsOut;
  final List<SlabOpening> openings;
  final MovingPathAnalysisResult? movingPathResult;

  // Reused across every quad of every frame (avoids thousands of per-frame
  // Paint / Path allocations while orbiting).
  final Paint _fillPaint = Paint();
  final Paint _strokePaint = Paint()..style = PaintingStyle.stroke;
  final Path _quadPath = Path();

  _Structural3DPainter({
    required this.result,
    required this.options,
    required this.camera,
    required this.selectedMemberId,
    required this.deformAnim,
    required this.animateDeform,
    required this.hoverId,
    required this.hitSegmentsOut,
    this.openings = const [],
    this.movingPathResult,
  }) : super(repaint: Listenable.merge([camera, deformAnim, hoverId]));

  double get zoom => camera.zoom;

  @override
  void paint(Canvas canvas, Size size) {
    hitSegmentsOut.clear();
    if (size.width <= 1 || size.height <= 1) return;
    final yaw = camera.yaw;
    final pitch = camera.pitch;
    final pan = camera.pan;
    final deformAnimFactor = animateDeform
        ? (0.15 + 0.85 * Curves.easeInOutSine.transform(deformAnim.value))
        : 1.0;
    final hoveredId = hoverId.value;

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

    final style = options.renderStyle;
    final isXray = style == ViewportRenderStyle.xray;
    final isSolid = style == ViewportRenderStyle.solid;
    final lightDir = const Vec3(0.42, -0.58, 0.70).normalized();

    Color shadeFace(Color base, Vec3 normal, {double alpha = 1.0, double spec = 0.0}) {
      final ndl = math.max(0.0, normal.normalized().dot(lightDir));
      final lum = 0.50 + 0.50 * ndl;
      final r = ((base.r * 255.0) * lum + spec * 55.0).clamp(0.0, 255.0).round();
      final g = ((base.g * 255.0) * lum + spec * 55.0).clamp(0.0, 255.0).round();
      final b = ((base.b * 255.0) * lum + spec * 65.0).clamp(0.0, 255.0).round();
      return Color.fromRGBO(r, g, b, alpha);
    }

    void drawQuad(
      Canvas c,
      Offset p0,
      Offset p1,
      Offset p2,
      Offset p3,
      Color fill, {
      Color? stroke,
      double strokeWidth = 0.7,
    }) {
      final path = _quadPath
        ..reset()
        ..moveTo(p0.dx, p0.dy)
        ..lineTo(p1.dx, p1.dy)
        ..lineTo(p2.dx, p2.dy)
        ..lineTo(p3.dx, p3.dy)
        ..close();
      c.drawPath(path, _fillPaint..color = fill);
      if (stroke != null) {
        c.drawPath(
          path,
          _strokePaint
            ..color = stroke
            ..strokeWidth = strokeWidth,
        );
      }
    }

    void drawShadedBox(
      Canvas c,
      double x0,
      double x1,
      double y0,
      double y1,
      double z0,
      double z1,
      Color baseColor, {
      double alpha = 0.94,
      Color? edgeColor,
      double edgeWidth = 0.85,
    }) {
      final v000 = project(Vec3(x0, y0, z0));
      final v100 = project(Vec3(x1, y0, z0));
      final v110 = project(Vec3(x1, y1, z0));
      final v010 = project(Vec3(x0, y1, z0));
      final v001 = project(Vec3(x0, y0, z1));
      final v101 = project(Vec3(x1, y0, z1));
      final v111 = project(Vec3(x1, y1, z1));
      final v011 = project(Vec3(x0, y1, z1));

      final faces = <(double depth, List<Offset> pts, Vec3 normal, double spec)>[
        (
          (v001.depth + v101.depth + v111.depth + v011.depth) * 0.25,
          [v001.screen, v101.screen, v111.screen, v011.screen],
          const Vec3(0, 0, 1),
          0.35,
        ),
        (
          (v000.depth + v100.depth + v101.depth + v001.depth) * 0.25,
          [v000.screen, v100.screen, v101.screen, v001.screen],
          const Vec3(0, -1, 0),
          0.12,
        ),
        (
          (v100.depth + v110.depth + v111.depth + v101.depth) * 0.25,
          [v100.screen, v110.screen, v111.screen, v101.screen],
          const Vec3(1, 0, 0),
          0.18,
        ),
        (
          (v110.depth + v010.depth + v011.depth + v111.depth) * 0.25,
          [v110.screen, v010.screen, v011.screen, v111.screen],
          const Vec3(0, 1, 0),
          0.0,
        ),
        (
          (v010.depth + v000.depth + v001.depth + v011.depth) * 0.25,
          [v010.screen, v000.screen, v001.screen, v011.screen],
          const Vec3(-1, 0, 0),
          0.0,
        ),
      ];
      faces.sort((a, b) => b.$1.compareTo(a.$1));

      final eCol = edgeColor ?? const Color(0xFF060B14).withValues(alpha: alpha * 0.65);
      for (final f in faces) {
        drawQuad(
          c,
          f.$2[0],
          f.$2[1],
          f.$2[2],
          f.$2[3],
          shadeFace(baseColor, f.$3, alpha: alpha, spec: f.$4),
          stroke: eCol,
          strokeWidth: edgeWidth,
        );
      }
    }

    // 1. High-detail architectural ground plane, ambient footprint shadow, 1m sub-grid & elevation markers
    _drawGroundGrid(canvas, gx, gy, gz, cfg, project);

    final commands = <_DrawCommand>[];

    // 2a. 3D Concrete Foundation Footings / Steel Base Plates at ground level
    for (final node in result.nodes.where((n) => n.isSupport)) {
      final pt = project(Vec3(node.x, node.y, node.z));
      commands.add(
        _DrawCommand(pt.depth + 0.28, (c) {
          if (style == ViewportRenderStyle.wire) {
            final p = Paint()
              ..color = const Color(0xFF38BDF8).withValues(alpha: 0.8);
            c.drawRect(Rect.fromCenter(center: pt.screen, width: 9, height: 5), p);
            return;
          }
          // Soft AO footing ground shadow
          c.drawOval(
            Rect.fromCenter(
              center: pt.screen + const Offset(0, 3),
              width: 24 * zoom.clamp(0.7, 1.5),
              height: 11 * zoom.clamp(0.7, 1.5),
            ),
            Paint()..color = Colors.black.withValues(alpha: 0.35),
          );
          final padHalf = cfg.material.isSteel ? 0.55 : 0.72;
          final padH = cfg.supportType == SupportType.fixed ? 0.32 : 0.18;
          final padColor = cfg.material.isSteel
              ? const Color(0xFF64748B)
              : const Color(0xFF475569);
          drawShadedBox(
            c,
            node.x - padHalf,
            node.x + padHalf,
            node.y - padHalf,
            node.y + padHalf,
            -padH,
            0.0,
            padColor,
            alpha: isXray ? 0.45 : 0.90,
            edgeColor: const Color(0xFF94A3B8).withValues(alpha: 0.45),
            edgeWidth: 0.7,
          );
        }),
      );
    }

    // 2b. High-Resolution 8x8 Bilinear Interpolated Floor Slabs + Iso-Stress Contour Lines + 3D Slab Deck Thickness
    if (options.showSlabs) {
      final slabThkM = (cfg.slabThicknessMm / 1000.0).clamp(0.14, 0.38);
      final sectionCutX = cfg.totalWidthX * options.sectionCutXRatio + 0.05;
      for (final slab in result.slabs) {
        if (options.floorFilter != null && slab.floor != options.floorFilter) {
          continue;
        }
        if (options.sectionCutXRatio < 0.99 &&
            ((slab.x0 + slab.x1) * 0.5) > sectionCutX) {
          continue;
        }
        final hasPatch = cfg.patchLoads.any(
          (pa) =>
              pa.floor == slab.floor &&
              pa.bayX == slab.bx &&
              pa.bayY == slab.by,
        );

        // Bilinearly sample 4x4 contourRatios smoothly at any (u, v) in [0, 1]
        double sampleSlabRatio(double u, double v) {
          final gxF = (u * 3.0).clamp(0.0, 3.0);
          final gyF = (v * 3.0).clamp(0.0, 3.0);
          final x0 = gxF.floor().clamp(0, 2);
          final y0 = gyF.floor().clamp(0, 2);
          final tx = gxF - x0;
          final ty = gyF - y0;
          final r00 = slab.contourRatios[y0][x0];
          final r10 = slab.contourRatios[y0][x0 + 1];
          final r01 = slab.contourRatios[y0 + 1][x0];
          final r11 = slab.contourRatios[y0 + 1][x0 + 1];
          final top = r00 * (1.0 - tx) + r10 * tx;
          final bot = r01 * (1.0 - tx) + r11 * tx;
          return top * (1.0 - ty) + bot * ty;
        }

        const int subN = 8;
        final dx = (slab.x1 - slab.x0) / subN;
        final dy = (slab.y1 - slab.y0) / subN;

        // Precompute (subN+1)x(subN+1) grid values & projected points
        final valGrid = List.generate(
          subN + 1,
          (iy) => List.generate(
            subN + 1,
            (ix) => sampleSlabRatio(ix / subN, iy / subN),
          ),
        );
        final ptGrid = List.generate(
          subN + 1,
          (iy) => List.generate(
            subN + 1,
            (ix) => project(
              Vec3(slab.x0 + ix * dx, slab.y0 + iy * dy, slab.z),
            ),
          ),
        );

        final slabCenterDepth = ptGrid[subN ~/ 2][subN ~/ 2].depth + 0.10;
        final slabAlpha = options.metric.isDiagramMode
            ? 0.14
            : (isXray
                ? (hasPatch ? 0.22 : 0.13)
                : (style == ViewportRenderStyle.wire
                    ? 0.18
                    : (hasPatch ? 0.44 : 0.34)));

        // Smooth Gouraud-shaded heatmap (one drawVertices call per slab with
        // per-vertex colors) + Marching-Squares iso-stress contour lines + 3D edge thickness
        const stride = subN + 1;
        final vPositions = Float32List(stride * stride * 2);
        final vColors = Int32List(stride * stride);
        final diagSlabColor =
            const Color(0xFF1E293B).withValues(alpha: slabAlpha).toARGB32();
        for (int iy = 0; iy <= subN; iy++) {
          for (int ix = 0; ix <= subN; ix++) {
            final k = iy * stride + ix;
            final sp = ptGrid[iy][ix].screen;
            vPositions[k * 2] = sp.dx;
            vPositions[k * 2 + 1] = sp.dy;
            vColors[k] = options.metric.isDiagramMode
                ? diagSlabColor
                : StressColormap.sample(valGrid[iy][ix])
                    .withValues(alpha: slabAlpha)
                    .toARGB32();
          }
        }
        final slabVertices = Vertices.raw(
          VertexMode.triangles,
          vPositions,
          colors: vColors,
          indices: _slabGridIndices,
        );

        commands.add(
          _DrawCommand(slabCenterDepth, (c) {
            c.drawVertices(slabVertices, BlendMode.dst, _vertexPaint);

            // Marching-Squares Iso-Stress Contour Lines (등응력선: 35%, 55%, 75%, 95%)
            if (!options.metric.isDiagramMode) {
              const isoLevels = [0.35, 0.55, 0.75, 0.95];
              for (final level in isoLevels) {
                final isoCol = StressColormap.sample(level)
                    .withValues(alpha: isXray ? 0.55 : 0.78);
                final isoPaint = Paint()
                  ..color = isoCol
                  ..strokeWidth = level >= 0.75 ? 1.2 : 0.8
                  ..strokeCap = StrokeCap.round;

                for (int iy = 0; iy < subN; iy++) {
                  for (int ix = 0; ix < subN; ix++) {
                    final v0 = valGrid[iy][ix];
                    final v1 = valGrid[iy][ix + 1];
                    final v2 = valGrid[iy + 1][ix + 1];
                    final v3 = valGrid[iy + 1][ix];
                    final p0 = ptGrid[iy][ix].screen;
                    final p1 = ptGrid[iy][ix + 1].screen;
                    final p2 = ptGrid[iy + 1][ix + 1].screen;
                    final p3 = ptGrid[iy + 1][ix].screen;

                    final hits = <Offset>[];
                    void checkEdge(double va, double vb, Offset pa, Offset pb) {
                      if ((va < level && vb >= level) ||
                          (vb < level && va >= level)) {
                        final denom = (vb - va).abs();
                        final t = denom < 1e-6 ? 0.5 : (level - va) / (vb - va);
                        hits.add(Offset.lerp(pa, pb, t.clamp(0.0, 1.0))!);
                      }
                    }

                    checkEdge(v0, v1, p0, p1);
                    checkEdge(v1, v2, p1, p2);
                    checkEdge(v2, v3, p2, p3);
                    checkEdge(v3, v0, p3, p0);
                    if (hits.length >= 2) {
                      c.drawLine(hits[0], hits[1], isoPaint);
                    }
                  }
                }
              }
            }

            // Crisp architectural perimeter outline + 3D slab edge thickness skirt on outer bays
            final b00 = ptGrid[0][0].screen;
            final b10 = ptGrid[0][subN].screen;
            final b11 = ptGrid[subN][subN].screen;
            final b01 = ptGrid[subN][0].screen;
            final borderPaint = Paint()
              ..color = hasPatch
                  ? const Color(0xFFC084FC).withValues(alpha: 0.75)
                  : const Color(0xFF94A3B8).withValues(alpha: 0.25)
              ..style = PaintingStyle.stroke
              ..strokeWidth = hasPatch ? 1.3 : 0.7;
            final perim = Path()
              ..moveTo(b00.dx, b00.dy)
              ..lineTo(b10.dx, b10.dy)
              ..lineTo(b11.dx, b11.dy)
              ..lineTo(b01.dx, b01.dy)
              ..close();
            c.drawPath(perim, borderPaint);

            if (isSolid) {
              // 3D slab soffit edge skirt along exterior slab edges
              final edgeColor = const Color(0xFF334155).withValues(alpha: 0.58);
              if (slab.by == 0) {
                final l0 = project(Vec3(slab.x0, slab.y0, slab.z - slabThkM)).screen;
                final l1 = project(Vec3(slab.x1, slab.y0, slab.z - slabThkM)).screen;
                drawQuad(c, b00, b10, l1, l0, edgeColor);
              }
              if (slab.bx == cfg.baysX - 1) {
                final l0 = project(Vec3(slab.x1, slab.y0, slab.z - slabThkM)).screen;
                final l1 = project(Vec3(slab.x1, slab.y1, slab.z - slabThkM)).screen;
                drawQuad(
                  c,
                  b10,
                  b11,
                  l1,
                  l0,
                  const Color(0xFF475569).withValues(alpha: 0.55),
                );
              }
            }
          }),
        );
      }
    }

    // 2c. True 3D Volumetric Shaded Columns & Multi-Segment Stress-Gradient Beams + BMD/SFD Diagrams
    final defScale = (options.showDeformed && !options.metric.isDiagramMode)
        ? options.deformationScale * deformAnimFactor
        : 0.0;
    final diagHeightWorld = math.min(cfg.storyHeightM * 0.42, 1.8);

    final sectionCutXMembers = cfg.totalWidthX * options.sectionCutXRatio + 0.05;
    for (final m in result.members) {
      if (options.floorFilter != null && m.floor != options.floorFilter) {
        continue;
      }
      final n1 = result.nodes[m.startNodeId];
      final n2 = result.nodes[m.endNodeId];
      if (options.sectionCutXRatio < 0.99 &&
          ((n1.x + n2.x) * 0.5) > sectionCutXMembers) {
        continue;
      }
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
          (isColumn ? 5.2 : 4.2) * (0.75 + 0.25 * zoom).clamp(0.7, 1.8);

      hitSegmentsOut.add(_HitSegment(m.id, p1.screen, p2.screen, avgDepth));

      // Compute 3D deformed centerline world points (9 smooth stations)
      const int nSeg = 8;
      final worldCurve = <Vec3>[];
      final deformedPts = <Offset>[];
      for (int i = 0; i <= nSeg; i++) {
        final frac = i / nSeg;
        var pos = Vec3(
          w1.x + (w2.x - w1.x) * frac,
          w1.y + (w2.y - w1.y) * frac,
          w1.z + (w2.z - w1.z) * frac,
        );
        if (defScale > 0 && m.deformedCurveOffsets.length >= 2) {
          final idxF = frac * (m.deformedCurveOffsets.length - 1);
          final idx0 = idxF.floor().clamp(0, m.deformedCurveOffsets.length - 2);
          final t = idxF - idx0;
          final d0 = m.deformedCurveOffsets[idx0];
          final d1 = m.deformedCurveOffsets[idx0 + 1];
          final disp = Vec3(
            d0.x + (d1.x - d0.x) * t,
            d0.y + (d1.y - d0.y) * t,
            d0.z + (d1.z - d0.z) * t,
          );
          pos = pos + disp * defScale;
        }
        worldCurve.add(pos);
        deformedPts.add(project(pos).screen);
      }

      // Compute smooth local stress color per sub-segment along beam moment/shear profile
      final segColors = <Color>[];
      final maxMomLocal = m.momentDiagramKNm.isEmpty
          ? 1.0
          : m.momentDiagramKNm.map((v) => v.abs()).reduce(math.max);
      final maxShrLocal = m.shearDiagramKN.isEmpty
          ? 1.0
          : m.shearDiagramKN.map((v) => v.abs()).reduce(math.max);

      for (int i = 0; i < nSeg; i++) {
        if (isSelected) {
          segColors.add(Colors.white);
        } else if (options.metric.isDiagramMode || isColumn) {
          segColors.add(baseColor);
        } else {
          final frac = (i + 0.5) / nSeg;
          double localShape = 1.0;
          if (m.momentDiagramKNm.length >= 2 && maxMomLocal > 1e-4) {
            final idx =
                (frac * (m.momentDiagramKNm.length - 1)).round().clamp(0, m.momentDiagramKNm.length - 1);
            final momFrac = m.momentDiagramKNm[idx].abs() / maxMomLocal;
            final shrFrac = m.shearDiagramKN.length > idx && maxShrLocal > 1e-4
                ? m.shearDiagramKN[idx].abs() / maxShrLocal
                : 0.0;
            // Blend governing envelope along member length (0.45..1.0 * tNorm)
            localShape = 0.42 + 0.58 * math.max(momFrac, shrFrac * 0.85);
          }
          segColors.add(StressColormap.sample(tNorm * localShape));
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
          final dirVec = isColumn
              ? const Vec3(1, 0, 0)
              : (options.metric == VisualizationMetric.bmd
                  ? const Vec3(0, 0, -1)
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
              .withValues(alpha: isSelected ? 0.95 : 0.75);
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

          // Subtle undeformed ghost reference line when deformed shape is active
          if (defScale > 0) {
            c.drawLine(
              p1.screen,
              p2.screen,
              Paint()
                ..color = const Color(0xFF64748B).withValues(alpha: 0.28)
                ..strokeWidth = 0.9,
            );
          }

          if (isSelected) {
            final haloPaint = Paint()
              ..color = const Color(0xFF38BDF8).withValues(alpha: 0.35)
              ..strokeWidth = strokeW + 13
              ..strokeCap = StrokeCap.round
              ..style = PaintingStyle.stroke
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
            _drawPolylineOrLine(c, deformedPts, p1.screen, p2.screen, haloPaint);
            final glowPaint = Paint()
              ..color = Colors.white.withValues(alpha: 0.55)
              ..strokeWidth = strokeW + 6
              ..strokeCap = StrokeCap.round
              ..style = PaintingStyle.stroke;
            _drawPolylineOrLine(c, deformedPts, p1.screen, p2.screen, glowPaint);
          } else if (m.id == hoveredId) {
            final hoverPaint = Paint()
              ..color = const Color(0xFF7DD3FC).withValues(alpha: 0.55)
              ..strokeWidth = strokeW + 5
              ..strokeCap = StrokeCap.round
              ..style = PaintingStyle.stroke;
            _drawPolylineOrLine(c, deformedPts, p1.screen, p2.screen, hoverPaint);
          }

          final memberAlpha = isXray ? (isSelected ? 0.92 : 0.36) : 0.96;

          if (style != ViewportRenderStyle.wire) {
            if (isColumn) {
              // True 3D directional-shaded column prism using real cross-section width/depth
              final halfW = math.max(m.section.widthM * 0.5, 0.20);
              final halfD = math.max(m.section.heightM * 0.5, 0.20);
              final cBot = worldCurve.first;
              final cTop = worldCurve.last;
              final colColor = isSelected ? Colors.white : baseColor;
              drawShadedBox(
                c,
                cBot.x - halfW,
                cBot.x + halfW,
                cBot.y - halfD,
                cBot.y + halfD,
                cBot.z,
                cTop.z,
                colColor,
                alpha: memberAlpha,
                edgeColor: isSelected
                    ? Colors.white
                    : const Color(0xFF060B14).withValues(alpha: memberAlpha * 0.72),
                edgeWidth: isSelected ? 1.4 : 0.75,
              );
              // Subtle H-beam vertical web highlight groove for Steel columns
              if (m.section.shape == SectionShape.hBeam && !isXray) {
                final webA = project(Vec3(cBot.x, cBot.y - halfD, cBot.z)).screen;
                final webB = project(Vec3(cTop.x, cTop.y - halfD, cTop.z)).screen;
                c.drawLine(
                  webA,
                  webB,
                  Paint()
                    ..color = Colors.white.withValues(alpha: 0.22)
                    ..strokeWidth = 1.1,
                );
              }
            } else {
              // True 3D volumetric multi-segment stress-gradient girder!
              final isBeamX = m.role == MemberRole.beamX;
              final halfB = math.max(m.section.widthM * 0.5, 0.16);
              final beamH = math.max(m.section.heightM, 0.42);
              final edgeCol = isSelected
                  ? Colors.white
                  : const Color(0xFF060B14).withValues(alpha: memberAlpha * 0.62);

              for (int i = 0; i < nSeg; i++) {
                final a = worldCurve[i];
                final b = worldCurve[i + 1];
                final segCol = segColors[i];

                final sideVec = isBeamX ? Vec3(0, halfB, 0) : Vec3(halfB, 0, 0);
                final downVec = Vec3(0, 0, -beamH);

                // Top flange face (4 corners)
                final tf0 = project(a - sideVec).screen;
                final tf1 = project(b - sideVec).screen;
                final tf2 = project(b + sideVec).screen;
                final tf3 = project(a + sideVec).screen;

                // Front/Visible vertical web face
                final frontSign = isBeamX ? -1.0 : 1.0;
                final fVec = sideVec * frontSign;
                final wf0 = project(a + fVec).screen;
                final wf1 = project(b + fVec).screen;
                final wf2 = project(b + fVec + downVec).screen;
                final wf3 = project(a + fVec + downVec).screen;
                final webNormal =
                    isBeamX ? const Vec3(0, -1, 0) : const Vec3(1, 0, 0);

                // Vertical shaded web face first
                drawQuad(
                  c,
                  wf0,
                  wf1,
                  wf2,
                  wf3,
                  shadeFace(segCol, webNormal, alpha: memberAlpha),
                  stroke: edgeCol,
                  strokeWidth: 0.55,
                );
                // Sunlit top flange face
                drawQuad(
                  c,
                  tf0,
                  tf1,
                  tf2,
                  tf3,
                  shadeFace(segCol, const Vec3(0, 0, 1), alpha: memberAlpha, spec: 0.30),
                  stroke: edgeCol,
                  strokeWidth: 0.55,
                );
              }
            }
          } else {
            // Wireframe precision engineering mode with multi-segment stress gradient
            final casingPaint = Paint()
              ..color = const Color(0xFF070B14).withValues(alpha: 0.85)
              ..strokeWidth = strokeW + 2.0
              ..strokeCap = StrokeCap.round
              ..style = PaintingStyle.stroke;
            _drawPolylineOrLine(c, deformedPts, p1.screen, p2.screen, casingPaint);

            for (int i = 0; i < nSeg; i++) {
              c.drawLine(
                deformedPts[i],
                deformedPts[i + 1],
                Paint()
                  ..color = segColors[i]
                  ..strokeWidth = strokeW
                  ..strokeCap = StrokeCap.round,
              );
            }
          }

          // Hollow pin-release circles near ends of pinned beams
          if (m.pinnedEnds) {
            final pin1 = Offset.lerp(deformedPts.first, deformedPts.last, 0.08)!;
            final pin2 = Offset.lerp(deformedPts.first, deformedPts.last, 0.92)!;
            for (final pin in [pin1, pin2]) {
              c.drawCircle(pin, 3.8, Paint()..color = const Color(0xFF0A0F1C));
              c.drawCircle(
                pin,
                3.8,
                Paint()
                  ..color = const Color(0xFF38BDF8)
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = 1.5,
              );
            }
          }
        }),
      );
    }

    // 2d. Internal Point Loads & Line Loads (refined translucent load cones & arrows)
    if (options.showPointLoads) {
      for (final pl in cfg.pointLoads) {
        if (options.floorFilter != null && pl.floor != options.floorFilter) {
          continue;
        }
        final zTip = gz[pl.floor.clamp(1, cfg.stories)];
        final arrowH = math.max(1.5, cfg.storyHeightM * 0.48);
        final tip = project(Vec3(pl.xM, pl.yM, zTip));
        final tail = project(Vec3(pl.xM, pl.yM, zTip + arrowH));

        commands.add(
          _DrawCommand(tip.depth - 0.5, (c) {
            final arrowColor = pl.isLiveLoad
                ? const Color(0xFFFF4D6D)
                : const Color(0xFFFB923C);
            // Concentric floor impact ripple
            c.drawCircle(
              tip.screen,
              11.0,
              Paint()..color = arrowColor.withValues(alpha: 0.14),
            );
            c.drawCircle(
              tip.screen,
              5.5,
              Paint()
                ..color = arrowColor.withValues(alpha: 0.85)
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.4,
            );
            _drawArrow(c, tail.screen, tip.screen, arrowColor, 2.4);
            _drawGlassCallout(
              c,
              tail.screen - const Offset(0, 10),
              '${pl.loadKN.toStringAsFixed(0)} kN',
              arrowColor,
            );
          }),
        );
      }

      for (final ll in cfg.lineLoads) {
        if (options.floorFilter != null && ll.floor != options.floorFilter) {
          continue;
        }
        final zTip = gz[ll.floor.clamp(1, cfg.stories)];
        const arrowH = 1.25;
        final aTip = project(Vec3(ll.x1M, ll.y1M, zTip));
        final bTip = project(Vec3(ll.x2M, ll.y2M, zTip));
        final aTop = project(Vec3(ll.x1M, ll.y1M, zTip + arrowH));
        final bTop = project(Vec3(ll.x2M, ll.y2M, zTip + arrowH));
        final avgDepth = (aTip.depth + bTip.depth) * 0.5 - 0.35;

        commands.add(
          _DrawCommand(avgDepth, (c) {
            const lineCol = Color(0xFFF59E0B);
            drawQuad(
              c,
              aTop.screen,
              bTop.screen,
              bTip.screen,
              aTip.screen,
              lineCol.withValues(alpha: 0.16),
            );
            c.drawLine(
              aTop.screen,
              bTop.screen,
              Paint()
                ..color = lineCol
                ..strokeWidth = 1.6,
            );
            for (int k = 0; k <= 5; k++) {
              final f = k / 5.0;
              final topPt = Offset.lerp(aTop.screen, bTop.screen, f)!;
              final tipPt = Offset.lerp(aTip.screen, bTip.screen, f)!;
              _drawArrow(c, topPt, tipPt, lineCol, 1.3);
            }
            final midTop = Offset.lerp(aTop.screen, bTop.screen, 0.5)!;
            _drawGlassCallout(
              c,
              midTop - const Offset(0, 9),
              '${ll.loadKNm.toStringAsFixed(0)} kN/m',
              lineCol,
            );
          }),
        );
      }
    }

    // 2e. Detailed 3D Q4 Shell Core Shear Walls (3D wall thickness + principal shear flow hatch)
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
          final alpha = isXray ? 0.22 : 0.34;
          drawQuad(
            c,
            w0.screen,
            w1.screen,
            w2.screen,
            w3.screen,
            wallColor.withValues(alpha: alpha),
            stroke: wallColor.withValues(alpha: 0.85),
            strokeWidth: 1.5,
          );
          // Delicate multi-line diagonal principal stress field hatching
          final hatchPaint = Paint()
            ..color = wallColor.withValues(alpha: 0.28)
            ..strokeWidth = 0.75;
          for (int k = 1; k <= 4; k++) {
            final t = k / 5.0;
            final pA = Offset.lerp(w0.screen, w1.screen, t)!;
            final pB = Offset.lerp(w3.screen, w2.screen, (t + 0.25).clamp(0.0, 1.0))!;
            c.drawLine(pA, pB, hatchPaint);
            final pC = Offset.lerp(w1.screen, w0.screen, t)!;
            final pD = Offset.lerp(w2.screen, w3.screen, (t + 0.25).clamp(0.0, 1.0))!;
            c.drawLine(pC, pD, hatchPaint);
          }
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
        const arrowLen = 2.6;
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
            _drawGlassCallout(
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
      final top = project(Vec3(rfi.xM, rfi.yM, z + 1.55));
      final pinColor =
          rfi.resolved ? const Color(0xFF10B981) : const Color(0xFFFACC15);

      commands.add(
        _DrawCommand(base.depth - 0.8, (c) {
          c.drawLine(
            base.screen,
            top.screen,
            Paint()
              ..color = pinColor
              ..strokeWidth = 1.6,
          );
          c.drawCircle(base.screen, 3.2, Paint()..color = pinColor);
          _drawGlassCallout(
            c,
            top.screen - const Offset(0, 8),
            '${rfi.id}${rfi.resolved ? " ✓" : ""}',
            pinColor,
          );
        }),
      );
    }

    // 2h. High-Detail 3D Placed Equipment Models + KDS 41 b0 Punching Shear Ring + Angled Leader Callout
    final dSlabM = math.max((cfg.slabThicknessMm / 1000.0) - 0.03, 0.14);
    for (int objIdx = 0; objIdx < cfg.placedObjects.length; objIdx++) {
      final obj = cfg.placedObjects[objIdx];
      if (options.floorFilter != null && obj.floor != options.floorFilter) {
        continue;
      }
      final z0 = gz[obj.floor.clamp(1, cfg.stories)];
      final z1 = z0 + obj.heightM;
      final x0 = (obj.xM - obj.widthM * 0.5).clamp(0.0, cfg.totalWidthX);
      final x1 = (obj.xM + obj.widthM * 0.5).clamp(0.0, cfg.totalWidthX);
      final y0 = (obj.yM - obj.depthM * 0.5).clamp(0.0, cfg.totalDepthY);
      final y1 = (obj.yM + obj.depthM * 0.5).clamp(0.0, cfg.totalDepthY);

      final centerPt = project(Vec3(obj.xM, obj.yM, (z0 + z1) * 0.5));
      final topCenter = project(Vec3(obj.xM, obj.yM, z1));

      // KDS 41 20 00 Punching shear critical perimeter (d/2 outside footprint)
      final px0 = (x0 - dSlabM * 0.5).clamp(0.0, cfg.totalWidthX);
      final px1 = (x1 + dSlabM * 0.5).clamp(0.0, cfg.totalWidthX);
      final py0 = (y0 - dSlabM * 0.5).clamp(0.0, cfg.totalDepthY);
      final py1 = (y1 + dSlabM * 0.5).clamp(0.0, cfg.totalDepthY);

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
        _DrawCommand(centerPt.depth - 0.22, (c) {
          // 1) Concentric KDS 41 b0 punching shear critical perimeter ring on floor slab
          final p0 = project(Vec3(px0, py0, z0 + 0.02)).screen;
          final p1 = project(Vec3(px1, py0, z0 + 0.02)).screen;
          final p2 = project(Vec3(px1, py1, z0 + 0.02)).screen;
          final p3 = project(Vec3(px0, py1, z0 + 0.02)).screen;
          drawQuad(c, p0, p1, p2, p3, boxColor.withValues(alpha: 0.14));
          _drawDashedPolyline(
            c,
            [p0, p1, p2, p3, p0],
            Paint()
              ..color = boxColor.withValues(alpha: 0.90)
              ..strokeWidth = 1.4,
            dashLen: 5.0,
            gapLen: 3.5,
          );

          // 2) Contact shadow + steel base skid rails
          final b0 = project(Vec3(x0, y0, z0 + 0.02)).screen;
          final b1 = project(Vec3(x1, y0, z0 + 0.02)).screen;
          final b2 = project(Vec3(x1, y1, z0 + 0.02)).screen;
          final b3 = project(Vec3(x0, y1, z0 + 0.02)).screen;
          drawQuad(c, b0, b1, b2, b3, Colors.black.withValues(alpha: 0.42));

          // 3) Directional-lit 3D equipment housing (base plinth + main chassis)
          final plinthH = math.min(0.18, obj.heightM * 0.12);
          drawShadedBox(
            c,
            x0,
            x1,
            y0,
            y1,
            z0,
            z0 + plinthH,
            const Color(0xFF334155),
            alpha: 0.94,
            edgeColor: const Color(0xFF94A3B8).withValues(alpha: 0.55),
            edgeWidth: 0.8,
          );
          drawShadedBox(
            c,
            x0 + 0.03,
            x1 - 0.03,
            y0 + 0.03,
            y1 - 0.03,
            z0 + plinthH,
            z1,
            boxColor,
            alpha: isXray ? 0.78 : 0.86,
            edgeColor: Colors.white.withValues(alpha: 0.72),
            edgeWidth: 1.0,
          );

          // 4) Subtle top equipment panel bevel detail lines
          final insetX = (x1 - x0) * 0.14;
          final insetY = (y1 - y0) * 0.14;
          final tp0 = project(Vec3(x0 + insetX, y0 + insetY, z1 + 0.01)).screen;
          final tp1 = project(Vec3(x1 - insetX, y0 + insetY, z1 + 0.01)).screen;
          final tp2 = project(Vec3(x1 - insetX, y1 - insetY, z1 + 0.01)).screen;
          final tp3 = project(Vec3(x0 + insetX, y1 - insetY, z1 + 0.01)).screen;
          drawQuad(
            c,
            tp0,
            tp1,
            tp2,
            tp3,
            Colors.white.withValues(alpha: 0.14),
            stroke: Colors.white.withValues(alpha: 0.45),
            strokeWidth: 0.8,
          );
        }),
      );

      // 5) Foreground angled leader callout (always crisp above foreground columns)
      commands.add(
        _DrawCommand(-1e9 - objIdx, (c) {
          final sideSign = objIdx.isEven ? 1.0 : -1.0;
          final elbow =
              topCenter.screen + Offset(56.0 * sideSign, -38.0 - objIdx * 18.0);
          final labelAnchor = elbow + Offset(20.0 * sideSign, 0);
          c.drawCircle(topCenter.screen, 3.2, Paint()..color = Colors.white);
          final leaderPaint = Paint()
            ..color = boxColor.withValues(alpha: 0.95)
            ..strokeWidth = 1.4;
          c.drawLine(topCenter.screen, elbow, leaderPaint);
          c.drawLine(elbow, labelAnchor, leaderPaint);

          final weightLabel = obj.weightKg >= 1000
              ? '${obj.weightTon.toStringAsFixed(1)}t'
              : '${obj.weightKg.toStringAsFixed(0)}kg';
          _drawGlassCallout(
            c,
            labelAnchor + Offset(66.0 * sideSign, 0),
            '${obj.name} • $weightLabel (${obj.widthM.toStringAsFixed(1)}×${obj.depthM.toStringAsFixed(1)}m)',
            boxColor,
          );
        }),
      );
    }

    // 2i. 3D Floor Slab Openings (Stairwell / ELV / Hoistway Cutouts)
    for (final op in openings) {
      final floorsToDraw = op.floor == 0
          ? List<int>.generate(cfg.stories, (i) => i + 1)
          : [op.floor.clamp(1, cfg.stories)];
      for (final fl in floorsToDraw) {
        if (options.floorFilter != null && fl != options.floorFilter) continue;
        final zFl = gz[fl] + 0.03;
        final ox0 = (op.xM - op.widthM * 0.5).clamp(0.0, cfg.totalWidthX);
        final ox1 = (op.xM + op.widthM * 0.5).clamp(0.0, cfg.totalWidthX);
        final oy0 = (op.yM - op.depthM * 0.5).clamp(0.0, cfg.totalDepthY);
        final oy1 = (op.yM + op.depthM * 0.5).clamp(0.0, cfg.totalDepthY);
        final cPt = project(Vec3(op.xM, op.yM, zFl));
        commands.add(
          _DrawCommand(cPt.depth - 0.15, (c) {
            final q0 = project(Vec3(ox0, oy0, zFl)).screen;
            final q1 = project(Vec3(ox1, oy0, zFl)).screen;
            final q2 = project(Vec3(ox1, oy1, zFl)).screen;
            final q3 = project(Vec3(ox0, oy1, zFl)).screen;
            drawQuad(c, q0, q1, q2, q3, const Color(0xFF020617).withValues(alpha: 0.85));
            final borderP = Paint()
              ..color = const Color(0xFFEF4444).withValues(alpha: 0.9)
              ..strokeWidth = 1.6;
            c.drawLine(q0, q1, borderP);
            c.drawLine(q1, q2, borderP);
            c.drawLine(q2, q3, borderP);
            c.drawLine(q3, q0, borderP);
            // Crosshatch void indicator
            final hatchP = Paint()
              ..color = const Color(0xFFEF4444).withValues(alpha: 0.45)
              ..strokeWidth = 1.0;
            c.drawLine(q0, q2, hatchP);
            c.drawLine(q1, q3, hatchP);
          }),
        );
      }
    }

    // 2j. 3D Equipment Moving Load Path Trail (Color-Coded Safety Route)
    final mPath = movingPathResult;
    if (mPath != null && mPath.steps.length >= 2) {
      final fl = mPath.floor.clamp(1, cfg.stories);
      if (options.floorFilter == null || options.floorFilter == fl) {
        final zFl = gz[fl] + 0.08;
        commands.add(
          _DrawCommand(-5e8, (c) {
            for (int i = 0; i < mPath.steps.length - 1; i++) {
              final s0 = mPath.steps[i];
              final s1 = mPath.steps[i + 1];
              final p0 = project(Vec3(s0.xM, s0.yM, zFl)).screen;
              final p1 = project(Vec3(s1.xM, s1.yM, zFl)).screen;
              final segColor = s1.isDanger
                  ? const Color(0xFFEF4444)
                  : s1.isCaution
                      ? const Color(0xFFF59E0B)
                      : const Color(0xFF10B981);
              c.drawLine(
                p0,
                p1,
                Paint()
                  ..color = segColor
                  ..strokeWidth = 3.2
                  ..strokeCap = StrokeCap.round,
              );
            }
            for (final st in mPath.steps) {
              final pt = project(Vec3(st.xM, st.yM, zFl)).screen;
              final dotCol = st.isDanger
                  ? const Color(0xFFEF4444)
                  : st.isCaution
                      ? const Color(0xFFF59E0B)
                      : const Color(0xFF10B981);
              c.drawCircle(pt, 4.0, Paint()..color = dotCol);
              c.drawCircle(
                pt,
                4.0,
                Paint()
                  ..color = Colors.white
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = 1.0,
              );
            }
          }),
        );
      }
    }

    // 2k. Translucent 3D Section Cut Plane Indicator (when sectionCutXRatio < 1.0)
    if (options.sectionCutXRatio < 0.99) {
      final cutX = cfg.totalWidthX * options.sectionCutXRatio;
      final zTop = cfg.totalHeightZ + 0.6;
      commands.add(
        _DrawCommand(-4e8, (c) {
          final p0 = project(Vec3(cutX, -0.4, 0.0)).screen;
          final p1 = project(Vec3(cutX, cfg.totalDepthY + 0.4, 0.0)).screen;
          final p2 = project(Vec3(cutX, cfg.totalDepthY + 0.4, zTop)).screen;
          final p3 = project(Vec3(cutX, -0.4, zTop)).screen;
          drawQuad(c, p0, p1, p2, p3, const Color(0xFF38BDF8).withValues(alpha: 0.09));
          _drawDashedPolyline(
            c,
            [p0, p1, p2, p3, p0],
            Paint()
              ..color = const Color(0xFF38BDF8).withValues(alpha: 0.85)
              ..strokeWidth = 1.4,
            dashLen: 6.0,
            gapLen: 4.0,
          );
        }),
      );
    }

    // 3. Depth-sorted Painter's Algorithm
    commands.sort((a, b) => b.depth.compareTo(a.depth));
    for (final cmd in commands) {
      cmd.draw(canvas);
    }

    // Sits just above the colour legend card (bottom-left HUD).
    _drawAxisGizmo(canvas, Offset(40, size.height - 164), cosY, sinY, cosP, sinP);
  }

  /// Triangle indices for the (subN+1)² slab heatmap grid (subN = 8).
  static final Uint16List _slabGridIndices = () {
    const n = 8;
    const stride = n + 1;
    final out = <int>[];
    for (int iy = 0; iy < n; iy++) {
      for (int ix = 0; ix < n; ix++) {
        final a = iy * stride + ix;
        final b = a + 1;
        final d = a + stride;
        final e = d + 1;
        out.addAll([a, b, e, a, e, d]);
      }
    }
    return Uint16List.fromList(out);
  }();

  static final Paint _vertexPaint = Paint();

  void _drawDashedPolyline(
    Canvas c,
    List<Offset> pts,
    Paint paint, {
    double dashLen = 5.0,
    double gapLen = 3.0,
  }) {
    for (int i = 0; i < pts.length - 1; i++) {
      final a = pts[i];
      final b = pts[i + 1];
      final dist = (b - a).distance;
      if (dist < 1e-3) continue;
      final dir = (b - a) / dist;
      double d = 0.0;
      while (d < dist) {
        final segEnd = math.min(d + dashLen, dist);
        c.drawLine(a + dir * d, a + dir * segEnd, paint);
        d += dashLen + gapLen;
      }
    }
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
      final headLen = width > 2 ? 8.5 : 5.5;
      final headW = width > 2 ? 4.2 : 2.8;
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

  /// LRU cache of laid-out labels: grid bubbles, dimensions and callouts are
  /// re-drawn every frame while orbiting, but their text rarely changes.
  static final Map<String, TextPainter> _textCache = <String, TextPainter>{};

  static TextPainter _layoutText(String text, TextStyle style) {
    final key =
        '$text|${style.color?.toARGB32()}|${style.fontSize}|${style.fontWeight?.value}';
    final hit = _textCache.remove(key);
    if (hit != null) {
      _textCache[key] = hit; // move to most-recently-used
      return hit;
    }
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    _textCache[key] = tp;
    if (_textCache.length > 400) {
      final oldestKey = _textCache.keys.first;
      _textCache.remove(oldestKey)?.dispose();
    }
    return tp;
  }

  static const _calloutStyle = TextStyle(
    color: Colors.white,
    fontSize: 9.5,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.1,
  );

  /// Dark-glass architectural callout pill with glowing colored left accent bar.
  void _drawGlassCallout(Canvas c, Offset center, String text, Color accent) {
    final tp = _layoutText(text, _calloutStyle);
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: center,
        width: tp.width + 14,
        height: tp.height + 6,
      ),
      const Radius.circular(5),
    );
    c.drawRRect(
      rect.shift(const Offset(0, 1.5)),
      _fillPaint..color = const Color(0x55000000),
    );
    c.drawRRect(rect, _fillPaint..color = const Color(0xEC0A1120));
    c.drawRRect(
      rect,
      _strokePaint
        ..color = accent.withValues(alpha: 0.78)
        ..strokeWidth = 1.0,
    );
    // Left color accent bar
    final bar = RRect.fromRectAndRadius(
      Rect.fromLTWH(rect.left + 2.5, rect.top + 2.5, 3.0, rect.height - 5.0),
      const Radius.circular(2),
    );
    c.drawRRect(bar, _fillPaint..color = accent);
    tp.paint(
      c,
      Offset(rect.left + 9.0, rect.center.dy - tp.height / 2),
    );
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
    List<double> gz,
    BuildingConfig cfg,
    _ProjectedPoint Function(Vec3) project,
  ) {
    const pad = 2.4;
    final maxX = cfg.totalWidthX;
    final maxY = cfg.totalDepthY;

    // 1. Soft architectural ambient ground shadow under building footprint
    final s0 = project(const Vec3(-0.6, -0.6, -0.02)).screen;
    final s1 = project(Vec3(maxX + 0.6, -0.6, -0.02)).screen;
    final s2 = project(Vec3(maxX + 0.6, maxY + 0.6, -0.02)).screen;
    final s3 = project(Vec3(-0.6, maxY + 0.6, -0.02)).screen;
    final shadowPath = Path()
      ..moveTo(s0.dx, s0.dy)
      ..lineTo(s1.dx, s1.dy)
      ..lineTo(s2.dx, s2.dy)
      ..lineTo(s3.dx, s3.dy)
      ..close();
    canvas.drawPath(
      shadowPath,
      Paint()..color = const Color(0xFF04070E).withValues(alpha: 0.55),
    );

    // 2. Delicate 1.5m architectural sub-grid inside structural footprint
    final subGridPaint = Paint()
      ..color = const Color(0xFF334155).withValues(alpha: 0.16)
      ..strokeWidth = 0.6;
    for (double x = 0; x <= maxX + 0.01; x += 2.0) {
      canvas.drawLine(
        project(Vec3(x, 0, 0)).screen,
        project(Vec3(x, maxY, 0)).screen,
        subGridPaint,
      );
    }
    for (double y = 0; y <= maxY + 0.01; y += 2.0) {
      canvas.drawLine(
        project(Vec3(0, y, 0)).screen,
        project(Vec3(maxX, y, 0)).screen,
        subGridPaint,
      );
    }

    // 3. Primary structural grid lines + span dimension labels
    final gridPaint = Paint()
      ..color = const Color(0xFF334155).withValues(alpha: 0.65)
      ..strokeWidth = 1.0;

    for (int ix = 0; ix < gx.length; ix++) {
      final x = gx[ix];
      final a = project(Vec3(x, -pad, 0));
      final b = project(Vec3(x, maxY + pad, 0));
      canvas.drawLine(a.screen, b.screen, gridPaint);
      if (options.showGridLabels) {
        _drawGridBubble(canvas, a.screen, 'X${ix + 1}');
        if (ix < gx.length - 1) {
          final midDim = project(Vec3((gx[ix] + gx[ix + 1]) * 0.5, -pad * 0.65, 0)).screen;
          _drawMiniDimText(canvas, midDim, '${cfg.spansX[ix].toStringAsFixed(1)}m');
        }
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
        if (iy < gy.length - 1) {
          final midDim = project(Vec3(-pad * 0.72, (gy[iy] + gy[iy + 1]) * 0.5, 0)).screen;
          _drawMiniDimText(canvas, midDim, '${cfg.spansY[iy].toStringAsFixed(1)}m');
        }
      }
    }

    // 4. Story elevation level markers (1F +0.0m .. RF +20.7m) along outer left vertical datum
    if (options.showGridLabels) {
      final datumPaint = Paint()
        ..color = const Color(0xFF38BDF8).withValues(alpha: 0.40)
        ..strokeWidth = 0.85;
      final topAxis = project(Vec3(-2.4, maxY + 1.1, gz.last)).screen;
      final botAxis = project(Vec3(-2.4, maxY + 1.1, 0)).screen;
      canvas.drawLine(botAxis, topAxis, datumPaint);

      for (int iz = 1; iz < gz.length; iz++) {
        final z = gz[iz];
        final pTickA = project(Vec3(-2.65, maxY + 1.1, z)).screen;
        final pTickB = project(Vec3(-1.35, maxY + 0.8, z)).screen;
        canvas.drawLine(pTickA, pTickB, datumPaint);
        final tag = iz == gz.length - 1 ? 'RF' : '${iz}F';
        _drawMiniDimText(
          canvas,
          pTickA - const Offset(24, 0),
          '$tag +${z.toStringAsFixed(1)}m',
          color: const Color(0xFF7DD3FC),
        );
      }
    }
  }

  void _drawMiniDimText(
    Canvas canvas,
    Offset center,
    String text, {
    Color color = const Color(0xFF64748B),
  }) {
    final tp = _layoutText(
      text,
      TextStyle(
        color: color,
        fontSize: 8.5,
        fontWeight: FontWeight.w600,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  void _drawGridBubble(Canvas canvas, Offset center, String text) {
    canvas.drawCircle(center, 9.5, _fillPaint..color = const Color(0xFF0B1222));
    canvas.drawCircle(
      center,
      9.5,
      _strokePaint
        ..color = const Color(0xFF38BDF8).withValues(alpha: 0.55)
        ..strokeWidth = 1.0,
    );
    final tp = _layoutText(
      text,
      const TextStyle(
        color: Color(0xFFCBD5E1),
        fontSize: 9,
        fontWeight: FontWeight.w700,
      ),
    );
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
      final tp = _layoutText(
        label,
        TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w700),
      );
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
  bool shouldRepaint(covariant _Structural3DPainter oldDelegate) {
    // Camera / animation / hover changes repaint through the `repaint`
    // listenable; only data changes require a new paint here.
    return !identical(oldDelegate.result, result) ||
        oldDelegate.options != options ||
        oldDelegate.selectedMemberId != selectedMemberId ||
        oldDelegate.animateDeform != animateDeform ||
        !identical(oldDelegate.openings, openings) ||
        !identical(oldDelegate.movingPathResult, movingPathResult) ||
        !identical(oldDelegate.camera, camera);
  }
}
