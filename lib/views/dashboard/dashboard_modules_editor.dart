import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/scaffold.dart';
import 'package:fl_clash/widgets/sheet.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dashboard_layout.dart';
import 'dashboard_modules.dart';
import 'dashboard_surface.dart';
import 'widgets/dashboard_bento_grid.dart';

part 'dashboard_module_library.dart';

typedef DashboardBlockBuilder =
    Widget Function(
      DashboardResponsiveLayout layout,
      DashboardModule module, {
      required bool preview,
      required bool sample,
    });

/// Native in-place Bento dashboard editor.
///
/// Keeps the exact 2-column Bento grid mounted across browse mode, edit mode,
/// and live drag-and-drop reordering so cards never collapse to a single column
/// and passive readouts never flicker.
class DashboardModuleEditor extends ConsumerStatefulWidget {
  const DashboardModuleEditor({
    super.key,
    required this.title,
    required this.heroBuilder,
    required this.moduleBuilder,
  });

  final String title;
  final Widget Function(DashboardResponsiveLayout layout) heroBuilder;
  final DashboardBlockBuilder moduleBuilder;

  @override
  ConsumerState<DashboardModuleEditor> createState() =>
      _DashboardModuleEditorState();
}

class _DashboardModuleEditorState extends ConsumerState<DashboardModuleEditor> {
  static const double _topAutoScrollZone = 110;
  static const double _bottomAutoScrollZone = 130;
  static const double _autoScrollMaxStep = 11.0;

  final _scroll = ScrollController();
  final _keys = {for (final m in DashboardModule.values) m: GlobalKey()};
  final _undo = <List<DashboardModule>>[];

  List<DashboardModule>? _draft;
  List<DashboardModule>? _dragUndoSnapshot;
  LocalHistoryEntry? _entry;
  ModalRoute<dynamic>? _owner;
  Timer? _autoScrollTimer;
  double? _dragPointerY;
  double _viewportHeight = 800;
  double _previousOffset = 0;
  bool _saving = false;
  bool _dragging = false;
  bool _initialBrowseDrag = false;

  bool get _editing => _draft != null;
  bool get _zh => Localizations.localeOf(context).languageCode == 'zh';

  @override
  void dispose() {
    _stopAutoScroll();
    final entry = _entry;
    _entry = null;
    if (entry != null) {
      final route = _owner;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route?.isActive == true) entry.remove();
      });
    }
    _scroll.dispose();
    super.dispose();
  }

  void _begin({bool dragging = false}) {
    if (!_editing) {
      if (!ref.read(dashboardModulesReadyProvider)) return;
      _previousOffset = _scroll.hasClients ? _scroll.offset : 0;
      // Home's back handler pops the current route's local history first.
      final route = _owner = ModalRoute.of(context);
      if (route != null) {
        _entry = LocalHistoryEntry(
          impliesAppBarDismissal: false,
          onRemove: () {
            if (_entry == null || !mounted) return;
            _entry = null;
            if (!_saving) _finish(restore: true);
          },
        );
        route.addLocalHistoryEntry(_entry!);
      }
    }
    final current =
        _draft ??
        List<DashboardModule>.unmodifiable(ref.read(dashboardModulesProvider));
    if (dragging) {
      _dragUndoSnapshot = current;
    }
    setState(() {
      _draft = current;
      _dragging = dragging;
    });
  }

  void _finish({bool restore = false}) {
    _stopAutoScroll();
    _dragUndoSnapshot = null;
    final entry = _entry;
    _entry = null;
    entry?.remove();
    _undo.clear();
    setState(() {
      _draft = null;
      _dragging = _saving = _initialBrowseDrag = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || _editing) return;
      _scroll.jumpTo(
        restore
            ? math.min(_previousOffset, _scroll.position.maxScrollExtent)
            : 0,
      );
    });
  }

  Future<void> _save() async {
    if (_saving || _dragging || !_editing) return;
    setState(() => _saving = true);
    final saved = await ref
        .read(dashboardModulesProvider.notifier)
        .save(_draft!);
    if (!mounted) return;
    if (saved) {
      _finish();
    } else {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_zh ? '保存失败，请重试' : 'Could not save. Try again.'),
        ),
      );
    }
  }

  void _change(List<DashboardModule> next) {
    if (!_editing || _saving || _draft == null || listEquals(_draft, next)) {
      return;
    }
    _undo.add(_draft!);
    setState(() => _draft = List<DashboardModule>.unmodifiable(next));
  }

  void _onDragStarted(DashboardModule module) {
    if (_saving) return;
    if (!_editing) {
      HapticFeedback.mediumImpact();
      _initialBrowseDrag = true;
      _begin(dragging: true);
      return;
    }
    HapticFeedback.selectionClick();
    _dragUndoSnapshot = _draft;
    setState(() => _dragging = true);
  }

  void _onReorderLive(DashboardModule dragged, DashboardModule target) {
    if (!_editing || _saving || _draft == null) return;
    final from = _draft!.indexOf(dragged);
    final to = _draft!.indexOf(target);
    if (from < 0 || to < 0 || from == to) return;
    HapticFeedback.selectionClick();
    final next = _draft!.toList();
    final item = next.removeAt(from);
    next.insert(to, item);
    setState(() => _draft = List<DashboardModule>.unmodifiable(next));
  }

  void _endDrag() {
    _stopAutoScroll();
    final snapshot = _dragUndoSnapshot;
    _dragUndoSnapshot = null;
    if (snapshot != null && _draft != null && !listEquals(snapshot, _draft)) {
      _undo.add(snapshot);
    }
    if ((_dragging || _initialBrowseDrag) && mounted) {
      setState(() {
        _dragging = false;
        _initialBrowseDrag = false;
      });
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_dragging) return;
    _dragPointerY = event.position.dy;
    _updateAutoScroll();
  }

  void _updateAutoScroll() {
    final dy = _dragPointerY;
    final inEdgeZone =
        dy != null &&
        (dy < _topAutoScrollZone ||
            dy > _viewportHeight - _bottomAutoScrollZone);
    if (inEdgeZone) {
      _autoScrollTimer ??= Timer.periodic(
        const Duration(milliseconds: 16),
        (_) => _stepAutoScroll(),
      );
    } else {
      _autoScrollTimer?.cancel();
      _autoScrollTimer = null;
    }
  }

  void _stepAutoScroll() {
    final dy = _dragPointerY;
    if (!mounted || !_dragging || !_scroll.hasClients || dy == null) {
      _stopAutoScroll();
      return;
    }
    double delta = 0;
    if (dy < _topAutoScrollZone) {
      final t = ((_topAutoScrollZone - dy) / _topAutoScrollZone).clamp(
        0.18,
        1.0,
      );
      delta = -_autoScrollMaxStep * t;
    } else if (dy > _viewportHeight - _bottomAutoScrollZone) {
      final t =
          ((dy - (_viewportHeight - _bottomAutoScrollZone)) /
                  _bottomAutoScrollZone)
              .clamp(0.18, 1.0);
      delta = _autoScrollMaxStep * t;
    }
    if (delta == 0) return;
    final next = (_scroll.offset + delta).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
    if ((next - _scroll.offset).abs() > 0.1) {
      _scroll.jumpTo(next);
    }
  }

  void _stopAutoScroll() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
    _dragPointerY = null;
  }

  void _removeModule(DashboardModule module) {
    if (!_editing || _saving || _draft == null) return;
    HapticFeedback.selectionClick();
    _change(_draft!.where((m) => m != module).toList());
  }

  void _moveModuleByDelta(DashboardModule module, int delta) {
    if (!_editing || _saving || _draft == null) return;
    final from = _draft!.indexOf(module);
    final to = (from + delta).clamp(0, _draft!.length - 1);
    if (from < 0 || from == to) return;
    HapticFeedback.selectionClick();
    final next = _draft!.toList();
    final item = next.removeAt(from);
    next.insert(to, item);
    _change(next);
  }

  Future<void> _pick(
    DashboardResponsiveLayout layout, {
    DashboardModule? replaced,
  }) async {
    if (_saving || _dragging) return;
    if (!_editing) _begin();
    final draft = _draft;
    if (draft == null) return;
    final chosen = await showSheet<DashboardModule>(
      context: context,
      props: const SheetProps(isScrollControlled: true, materialPreview: true),
      builder: (_) => _ModuleLibrary(
        current: draft,
        replaced: replaced,
        builder: widget.moduleBuilder,
        layout: layout,
      ),
    );
    if (!mounted || chosen == null || _draft != draft) return;
    final next = draft.toList();
    if (replaced != null) {
      final index = next.indexOf(replaced);
      if (index < 0) return;
      final other = next.indexOf(chosen);
      if (other >= 0) next[other] = replaced;
      next[index] = chosen;
    } else {
      if (next.contains(chosen)) return;
      next.add(chosen);
    }
    _change(next);
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final zh = _zh;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final ready = ref.watch(dashboardModulesReadyProvider);
    final saved = ref.watch(dashboardModulesProvider);
    final modules = _draft ?? (ready ? saved : const <DashboardModule>[]);
    final title = _editing ? (zh ? '编辑仪表盘' : 'Edit dashboard') : widget.title;
    final busy = _saving || _dragging;
    final compactActionStyle = TextButton.styleFrom(
      minimumSize: const Size(44, 40),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );

    if (_editing) {
      ref.listen(currentPageLabelProvider, (_, page) {
        if (page != PageLabel.dashboard && !_saving) _finish(restore: true);
      });
    }

    return CommonScaffold(
      title: title,
      backgroundColor: surge.background,
      titleVariant: SlAppBarTitleVariant.root,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        centerTitle: false,
        title: Text(
          title,
          style: context.typography.rootAppBarTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (_editing) ...[
            IconButton(
              tooltip: zh ? '撤销' : 'Undo',
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              onPressed: busy || _undo.isEmpty
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      setState(() => _draft = _undo.removeLast());
                    },
              icon: const SlIcon(SurgeIcons.undo, size: 20),
            ),
            const SizedBox(width: 2),
            TextButton(
              onPressed: busy ? null : () => _finish(restore: true),
              style: compactActionStyle.copyWith(
                foregroundColor: WidgetStatePropertyAll(surge.textPrimary),
              ),
              child: Text(zh ? '取消' : 'Cancel'),
            ),
            TextButton(
              onPressed: busy ? null : _save,
              style: compactActionStyle.copyWith(
                foregroundColor: WidgetStatePropertyAll(surge.green),
              ),
              child: Text(
                zh ? '完成' : 'Done',
                style: context.typography.controlLabel,
              ),
            ),
            const SizedBox(width: 4),
          ],
        ],
      ),
      body: DashboardBodySurface(
        surge: surge,
        child: LayoutBuilder(
          builder: (context, constraints) {
            _viewportHeight = MediaQuery.sizeOf(context).height;
            final layout = DashboardResponsiveLayout.fromViewport(
              viewportWidth: constraints.maxWidth,
              viewportHeight: _viewportHeight,
              textScaler: MediaQuery.textScalerOf(context),
            );
            final x = math.max(
              layout.pageHorizontalPadding,
              (constraints.maxWidth - layout.contentMaxWidth) / 2,
            );
            final empty = ready && modules.isEmpty;
            final allAdded = modules.length >= DashboardModule.values.length;

            return AbsorbPointer(
              absorbing: _saving,
              child: Listener(
                onPointerMove: _onPointerMove,
                onPointerUp: (_) => _endDrag(),
                onPointerCancel: (_) => _endDrag(),
                child: CustomScrollView(
                  controller: _scroll,
                  // The deck is bounded by the catalogue. Keep off-screen
                  // tiles and their passive snapshots alive while dragging.
                  scrollCacheExtent: ScrollCacheExtent.pixels(
                    math.max(
                      3200,
                      modules.length * layout.geometry(320) * layout.textScale,
                    ),
                  ),
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        x,
                        layout.pageTopPadding,
                        x,
                        SurgeBottomNavLayout.mainPageBottomPadding(context) +
                            DashboardResponsiveLayout.scrollEndBottomGap,
                      ),
                      sliver: SliverMainAxisGroup(
                        slivers: [
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.only(bottom: layout.cardGap),
                              child: ExcludeSemantics(
                                excluding: _editing,
                                child: IgnorePointer(
                                  ignoring: _editing,
                                  child: AnimatedOpacity(
                                    opacity: _editing ? 0.45 : 1.0,
                                    duration: reduceMotion
                                        ? Duration.zero
                                        : const Duration(milliseconds: 200),
                                    curve: Curves.easeOutCubic,
                                    child: widget.heroBuilder(layout),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (modules.isNotEmpty)
                            SliverToBoxAdapter(
                              child: DashboardBentoGrid(
                                layout: layout,
                                modules: modules,
                                editing: _editing,
                                useEditDragDelay:
                                    _editing && !_initialBrowseDrag,
                                longPressHint: zh ? '编辑仪表盘' : 'Edit dashboard',
                                onLongPressModule: (_) {
                                  HapticFeedback.mediumImpact();
                                  _begin();
                                },
                                onTapEditModule: (module) =>
                                    _pick(layout, replaced: module),
                                onRemoveModule: _removeModule,
                                onDragStarted: _onDragStarted,
                                onDragEnded: _endDrag,
                                onReorderLive: _onReorderLive,
                                onMoveModule: _moveModuleByDelta,
                                tileBuilder:
                                    (layout, module, {required compactWide}) =>
                                        KeyedSubtree(
                                          key: _keys[module],
                                          child: widget.moduleBuilder(
                                            layout,
                                            module,
                                            preview: _editing,
                                            sample: false,
                                          ),
                                        ),
                                feedbackBuilder:
                                    (layout, module, {required compactWide}) =>
                                        widget.moduleBuilder(
                                          layout,
                                          module,
                                          preview: true,
                                          sample: false,
                                        ),
                              ),
                            ),
                          if (_editing)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: EdgeInsets.only(
                                  top: modules.isEmpty
                                      ? layout.geometry(8)
                                      : layout.geometry(16),
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    _AddModuleButton(
                                      key: const ValueKey('add-module'),
                                      layout: layout,
                                      zh: zh,
                                      enabled: !allAdded && !busy,
                                      allAdded: allAdded,
                                      onTap: () => _pick(layout),
                                    ),
                                    SizedBox(height: layout.geometry(12)),
                                    _PresetSegmentedBar(
                                      layout: layout,
                                      current: modules,
                                      zh: zh,
                                      enabled: !busy,
                                      onSelect: (preset) {
                                        HapticFeedback.selectionClick();
                                        _change(preset.modules);
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            )
                          else if (empty)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: EdgeInsets.only(
                                  top: layout.geometry(8),
                                ),
                                child: _AddModuleButton(
                                  key: const ValueKey('add-module'),
                                  layout: layout,
                                  zh: zh,
                                  enabled: true,
                                  allAdded: false,
                                  onTap: () => _pick(layout),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Sculpted frosted-ceramic full-width capsule for appending a dashboard module.
class _AddModuleButton extends StatelessWidget {
  const _AddModuleButton({
    super.key,
    required this.layout,
    required this.zh,
    required this.enabled,
    required this.allAdded,
    required this.onTap,
  });

  final DashboardResponsiveLayout layout;
  final bool zh;
  final bool enabled;
  final bool allAdded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final radiusValue = layout.geometry(14);
    final radius = BorderRadius.circular(radiusValue);
    final height = math.max(
      44.0,
      20 * layout.textScale + layout.geometry(18),
    );
    final label = allAdded
        ? (zh ? '已添加全部组件' : 'All widgets added')
        : (zh ? '添加组件' : 'Add widget');

    final decoration = BoxDecoration(
      borderRadius: radius,
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: allAdded
            ? (dark
                  ? [
                      surge.fill.withValues(alpha: 0.6),
                      surge.fill.withValues(alpha: 0.45),
                    ]
                  : [
                      surge.fill.withValues(alpha: 0.85),
                      surge.fill.withValues(alpha: 0.65),
                    ])
            : (dark
                  ? const [Color(0xFF2B2D31), Color(0xFF222428)]
                  : const [Color(0xFFFFFFFF), Color(0xFFF6F6F2)]),
      ),
      border: Border.all(
        color: dark
            ? Colors.white.withValues(alpha: allAdded ? 0.08 : 0.13)
            : surge.separator.withValues(alpha: allAdded ? 0.65 : 0.92),
        width: 0.75,
      ),
      boxShadow: allAdded
          ? null
          : [
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? 0.28 : 0.06),
                offset: const Offset(0, 1.5),
                blurRadius: 5,
                spreadRadius: -0.5,
              ),
            ],
    );

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: SurgePressable(
        enabled: enabled,
        onTap: enabled ? onTap : null,
        borderRadius: radius,
        overlayOpacity: dark ? 0.08 : 0.05,
        child: DecoratedBox(
          decoration: decoration,
          child: CustomPaint(
            painter: allAdded
                ? null
                : _EditTopSheenRimPainter(
                    radius: radiusValue,
                    color: Colors.white.withValues(alpha: dark ? 0.10 : 0.85),
                    strokeWidth: 0.75,
                    inset: 0.75,
                  ),
            child: SizedBox(
              height: height,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!allAdded) ...[
                        SlIcon(SurgeIcons.add, size: 17, color: surge.green),
                        const SizedBox(width: 6),
                      ],
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.typography.controlLabel.copyWith(
                            color: allAdded ? surge.textSecondary : surge.green,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Recessed-groove + elevated-keycap preset selector matching the Hero card's
/// tactile Mode Segmented Control.
class _PresetSegmentedBar extends StatelessWidget {
  const _PresetSegmentedBar({
    required this.layout,
    required this.current,
    required this.zh,
    required this.enabled,
    required this.onSelect,
  });

  final DashboardResponsiveLayout layout;
  final List<DashboardModule> current;
  final bool zh;
  final bool enabled;
  final ValueChanged<DashboardPreset> onSelect;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    const presets = DashboardPreset.values;
    final activeIndex = presets.indexWhere(
      (preset) => listEquals(preset.modules, current),
    );
    final hasMatch = activeIndex >= 0;
    final resolvedIndex = hasMatch ? activeIndex : 0;

    final trackHeight = math.max(
      layout.geometry(38),
      20 * layout.textScale + layout.geometry(14),
    );
    final hitHeight = math.max(44.0, trackHeight);
    final outerRadius = layout.geometry(13);
    final thumbRadius = layout.geometry(10);
    final outerCorners = BorderRadius.circular(outerRadius);
    final thumbCorners = BorderRadius.circular(thumbRadius);
    final padding = EdgeInsets.all(layout.legacy(3));

    final selectedInk = dark ? Colors.white : const Color(0xFF181816);
    final unselectedInk = dark
        ? const Color(0xFFA6A6A0)
        : const Color(0xFF5C5C57);

    final trackDecoration = BoxDecoration(
      borderRadius: outerCorners,
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: dark
            ? const [Color(0xFF161718), Color(0xFF1C1D1E)]
            : const [Color(0xFFE9E8E2), Color(0xFFEFEEE9)],
      ),
      border: Border.all(
        color: dark
            ? Colors.white.withValues(alpha: 0.10)
            : const Color(0xFFD2D1CB),
        width: 0.65,
      ),
    );

    final thumbDecoration = BoxDecoration(
      borderRadius: thumbCorners,
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: dark
            ? const [Color(0xFF383A3D), Color(0xFF2E3032)]
            : const [Color(0xFFFFFFFF), Color(0xFFF7F7F3)],
      ),
      border: Border.all(
        color: dark
            ? Colors.white.withValues(alpha: 0.16)
            : Colors.black.withValues(alpha: 0.08),
        width: 0.75,
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: dark ? 0.35 : 0.11),
          offset: const Offset(0, 1.5),
          blurRadius: 5,
          spreadRadius: -0.5,
        ),
      ],
    );

    return SizedBox(
      height: hitHeight,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            height: trackHeight,
            width: double.infinity,
            child: DecoratedBox(
              decoration: trackDecoration,
              child: Padding(
                padding: padding,
                child: AnimatedOpacity(
                  opacity: hasMatch ? 1.0 : 0.0,
                  duration: reduceMotion ? Duration.zero : SurgeMotion.state,
                  curve: SurgeMotion.stateCurve,
                  child: AnimatedAlign(
                    alignment: AlignmentDirectional(
                      presets.length > 1
                          ? 2 * resolvedIndex / (presets.length - 1) - 1
                          : 0,
                      0,
                    ),
                    duration: reduceMotion
                        ? Duration.zero
                        : SurgeMotion.container,
                    curve: SurgeMotion.stateCurve,
                    child: FractionallySizedBox(
                      widthFactor: 1 / presets.length,
                      heightFactor: 1,
                      child: DecoratedBox(
                        decoration: thumbDecoration,
                        child: CustomPaint(
                          painter: _EditTopSheenRimPainter(
                            radius: thumbRadius,
                            color: Colors.white.withValues(
                              alpha: dark ? 0.14 : 0.92,
                            ),
                            strokeWidth: 0.75,
                            inset: 0.75,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final preset in presets)
                Expanded(
                  child: Semantics(
                    selected: listEquals(preset.modules, current),
                    button: true,
                    child: SurgePressable(
                      key: ValueKey(preset),
                      enabled: enabled,
                      compact: true,
                      scaleFeedback: false,
                      overlayOpacity: dark ? 0.08 : 0.05,
                      borderRadius: thumbCorners,
                      onTap: enabled ? () => onSelect(preset) : null,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: AnimatedDefaultTextStyle(
                            duration: reduceMotion
                                ? Duration.zero
                                : SurgeMotion.state,
                            curve: SurgeMotion.stateCurve,
                            style: listEquals(preset.modules, current)
                                ? context.typography.selectedModeTabLabel
                                      .copyWith(color: selectedInk)
                                : context.typography.modeTabLabel.copyWith(
                                    color: unselectedInk,
                                  ),
                            child: Text(
                              preset.label(zh),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EditTopSheenRimPainter extends CustomPainter {
  const _EditTopSheenRimPainter({
    required this.radius,
    required this.color,
    required this.strokeWidth,
    required this.inset,
  });

  final double radius;
  final Color color;
  final double strokeWidth;
  final double inset;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.shortestSide <= inset * 2 + 1) return;
    final rect = Offset.zero & size;
    final offset = inset + strokeWidth / 2;
    final shape = RRect.fromRectAndRadius(
      rect.deflate(offset),
      Radius.circular(math.max(0, radius - offset)),
    ).scaleRadii();
    canvas.drawRRect(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          Offset(rect.center.dx, size.height * 0.45),
          [color, color.withValues(alpha: 0)],
        ),
    );
  }

  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_EditTopSheenRimPainter oldDelegate) =>
      radius != oldDelegate.radius ||
      color != oldDelegate.color ||
      strokeWidth != oldDelegate.strokeWidth ||
      inset != oldDelegate.inset;
}
