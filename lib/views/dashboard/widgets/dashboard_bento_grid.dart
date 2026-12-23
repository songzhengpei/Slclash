import 'dart:async';
import 'dart:ui' as ui;

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../dashboard_layout.dart';
import '../dashboard_modules.dart';
import '../dashboard_surface.dart';

export '../dashboard_layout.dart' show DashboardBentoTileScope;

typedef DashboardBentoTileBuilder =
    Widget Function(DashboardResponsiveLayout layout, DashboardModule module);

@immutable
class BentoRow {
  const BentoRow({required this.modules});

  final List<DashboardModule> modules;
  BentoSpan get span => modules.first.span;

  @override
  bool operator ==(Object other) =>
      other is BentoRow && listEquals(other.modules, modules);

  @override
  int get hashCode => Object.hashAll(modules);

  @override
  String toString() => 'BentoRow(modules: $modules)';
}

/// Preserve the saved order. Only adjacent 1×1 modules can share a row.
List<BentoRow> planBentoRows(List<DashboardModule> modules) {
  final rows = <BentoRow>[];
  for (var i = 0; i < modules.length; i++) {
    final first = modules[i];
    final pair =
        first.span == BentoSpan.half &&
        i + 1 < modules.length &&
        modules[i + 1].span == BentoSpan.half;
    rows.add(BentoRow(modules: [first, if (pair) modules[i + 1]]));
    if (pair) i++;
  }
  return List<BentoRow>.unmodifiable(rows);
}

/// Standardized modular Bento grid dimensions for the dashboard.
///
/// Half-width cards share a height derived from the viewport and font scale.
/// Full rows use the same height, including with larger text.
@immutable
class DashboardBentoMetrics {
  const DashboardBentoMetrics(this.layout);

  static const double fixedHeightMaxTextScale = 1.15;

  final DashboardResponsiveLayout layout;

  bool get lockFixedHeight => layout.textScale <= fixedHeightMaxTextScale;

  double get gap => layout.geometry(12);
  double get radius => layout.geometry(18);
  // Give enlarged text more height without changing the number of columns.
  double get unit1x1Height =>
      layout.geometry(130).clamp(122.0, double.infinity) +
      (layout.textScale - 1).clamp(0.0, double.infinity) * 94;
  double get unit2x1Height => unit1x1Height;
  double get rowGap => layout.geometry(10);
  double get unit2x2Height => layout.geometry(260) + gap;
  double heightFor(BentoRow row) => switch (row.span) {
    BentoSpan.half => unit1x1Height,
    BentoSpan.full => unit2x1Height,
    BentoSpan.tall => unit2x2Height,
  };

  Widget buildRow(
    BentoRow row,
    Widget Function(DashboardModule) tile, {
    Widget? emptySlot,
  }) {
    final height = heightFor(row);
    if (row.span == BentoSpan.half) {
      return SizedBox(
        height: height,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: tile(row.modules.first)),
            SizedBox(width: gap),
            if (row.modules.length == 2)
              Expanded(child: tile(row.modules.last))
            else if (emptySlot != null)
              Expanded(child: emptySlot)
            else
              const Spacer(),
          ],
        ),
      );
    }
    return SizedBox(height: height, child: tile(row.modules.single));
  }
}

/// Unified modular Bento grid handling both live browse mode and native
/// in-place editing (corner remove badges, single-tap replace, direct live
/// drag-and-drop reordering, and custom accessibility reorder actions) without
/// ever collapsing the 2-column Bento structure.
class DashboardBentoGrid extends StatefulWidget {
  const DashboardBentoGrid({
    super.key,
    required this.layout,
    required this.modules,
    required this.tileBuilder,
    this.feedbackBuilder,
    this.editing = false,
    this.onLongPressModule,
    this.longPressHint,
    this.onTapEditModule,
    this.onFillSlot,
    this.draggedModule,
    this.onDropBeside,
    this.onRemoveModule,
    this.onDragStarted,
    this.onDragEnded,
    this.onReorderLive,
    this.onMoveModule,
  });

  static const double tileRadius = 18;
  static const double gridSpacing = 12;
  static const Duration editDragDelay = Duration(milliseconds: 120);
  static const Duration _reorderCooldown = Duration(milliseconds: 220);

  final DashboardResponsiveLayout layout;
  final List<DashboardModule> modules;
  final DashboardBentoTileBuilder tileBuilder;

  /// Optional builder used for the floating drag feedback card so the host can
  /// keep a single [GlobalKey] mounted inside [tileBuilder] without colliding
  /// with the overlay avatar. Falls back to [tileBuilder] when omitted.
  final DashboardBentoTileBuilder? feedbackBuilder;

  final bool editing;
  final ValueChanged<DashboardModule>? onLongPressModule;
  final String? longPressHint;
  final ValueChanged<DashboardModule>? onFillSlot;
  final DashboardModule? draggedModule;
  final void Function(DashboardModule, DashboardModule)? onDropBeside;
  final ValueChanged<DashboardModule>? onTapEditModule;
  final ValueChanged<DashboardModule>? onRemoveModule;
  final ValueChanged<DashboardModule>? onDragStarted;
  final VoidCallback? onDragEnded;
  final void Function(DashboardModule dragged, DashboardModule target)?
  onReorderLive;
  final void Function(DashboardModule module, int delta)? onMoveModule;

  @override
  State<DashboardBentoGrid> createState() => _DashboardBentoGridState();
}

class _DashboardBentoGridState extends State<DashboardBentoGrid>
    with SingleTickerProviderStateMixin {
  late final AnimationController _slide;

  @override
  void initState() {
    super.initState();
    _slide = AnimationController(
      vsync: this,
      value: 1,
      duration: const Duration(milliseconds: 240),
    );
  }

  Map<DashboardModule, Offset> _shifts = {};
  static const _slideCurve = Cubic(.2, .85, .25, 1.055);
  double get _remaining => 1 - _slideCurve.transform(_slide.value);
  Set<DashboardModule> _added = {};
  Map<DashboardModule, Offset> _leaving = {};

  // Move only the paint. Drop targets immediately occupy the new slots.
  // Enlarged text can change a row's intrinsic height, so skip interpolation there.
  @override
  void didUpdateWidget(DashboardBentoGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (listEquals(oldWidget.modules, widget.modules)) return;
    final metrics = DashboardBentoMetrics(widget.layout);
    final grid = context.findRenderObject() as RenderBox?;
    _added = {};
    _leaving = {};
    if (!widget.editing ||
        !metrics.lockFixedHeight ||
        grid == null ||
        !grid.hasSize ||
        MediaQuery.disableAnimationsOf(context)) {
      _shifts = {};
      return;
    }
    Map<DashboardModule, Offset> slots(List<DashboardModule> modules) {
      var top = 0.0;
      final positions = <DashboardModule, Offset>{};
      for (final row in planBentoRows(modules)) {
        positions[row.modules.first] = Offset(0, top);
        if (row.modules.length == 2) {
          positions[row.modules.last] = Offset(
            (grid.size.width + metrics.gap) / 2,
            top,
          );
        }
        top += metrics.heightFor(row) + metrics.rowGap;
      }
      return positions;
    }

    final before = slots(oldWidget.modules);
    final after = slots(widget.modules);
    _added = after.keys.toSet().difference(before.keys.toSet());
    _leaving = {
      for (final m in before.keys)
        if (!after.containsKey(m)) m: before[m]!,
    };
    final remaining = _remaining;
    _shifts = {
      for (final m in widget.modules)
        if (m != widget.draggedModule && before.containsKey(m))
          m: before[m]! - after[m]! + (_shifts[m] ?? Offset.zero) * remaining,
    }..removeWhere((_, offset) => offset.distanceSquared < .01);
    if (_shifts.isNotEmpty || _added.isNotEmpty || _leaving.isNotEmpty) {
      _slide.forward(from: 0);
    }
  }

  // Stable per-module GlobalKeys keep each LongPressDraggable mounted when a
  // live reorder moves a tile across rows or changes its neighbour.
  final Map<DashboardModule, GlobalKey> _tileKeys = {
    for (final module in DashboardModule.values) module: GlobalKey(),
  };

  DashboardModule? _blockedTarget;
  Timer? _cooldownTimer;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _slide.dispose();
    super.dispose();
  }

  bool get _interactiveDrag =>
      widget.onDragStarted != null || widget.onReorderLive != null;

  void _clearCooldown() {
    _cooldownTimer?.cancel();
    _cooldownTimer = null;
    _blockedTarget = null;
  }

  void _handleReorderCandidate(
    DashboardModule dragged,
    DashboardModule target,
  ) {
    if (dragged == target || _blockedTarget == target) return;
    _blockedTarget = target;
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer(DashboardBentoGrid._reorderCooldown, () {
      _blockedTarget = null;
    });
    widget.onReorderLive?.call(dragged, target);
  }

  void _handleDragEnd() {
    _clearCooldown();
    widget.onDragEnded?.call();
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final brightness = Theme.of(context).brightness;
    final dark = brightness == Brightness.dark;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final metrics = DashboardBentoMetrics(widget.layout);
    final radius = BorderRadius.circular(metrics.radius);
    final baseDecoration = DashboardSurface.cardDecoration(
      surge: surge,
      brightness: brightness,
      borderRadius: radius,
    );
    final editDecoration = baseDecoration.copyWith(
      border: Border.all(
        color: surge.separator.withValues(alpha: 0.95),
        width: 0.8,
      ),
      boxShadow: [
        BoxShadow(
          color: surge.textPrimary.withValues(alpha: .055),
          blurRadius: 9,
          offset: const Offset(0, 3),
        ),
      ],
    );
    final hoverDecoration = editDecoration.copyWith(
      border: Border.all(
        color: surge.semantic.palette.check.withValues(alpha: 0.65),
        width: 1.2,
      ),
    );
    final floatingDecoration = baseDecoration.copyWith(
      border: Border.all(
        color: surge.separator.withValues(alpha: 0.95),
        width: 0.9,
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: dark ? 0.48 : 0.16),
          offset: const Offset(0, 10),
          blurRadius: 24,
          spreadRadius: -2,
        ),
      ],
    );

    Widget buildTile(DashboardModule module, {required double fallbackHeight}) {
      final index = widget.modules.indexOf(module);
      final tileSlot = _BentoEditableTile(
        key: _tileKeys[module],
        layout: widget.layout,
        module: module,
        index: index,
        totalCount: widget.modules.length,
        fallbackHeight: fallbackHeight,
        radius: radius,
        radiusValue: metrics.radius,
        editing: widget.editing,
        interactiveDrag: _interactiveDrag,
        zh: zh,
        dark: dark,
        reduceMotion: reduceMotion,
        surge: surge,
        baseDecoration: baseDecoration,
        editDecoration: editDecoration,
        hoverDecoration: hoverDecoration,
        floatingDecoration: floatingDecoration,
        longPressHint: widget.longPressHint,
        tileBuilder: widget.tileBuilder,
        feedbackBuilder: widget.feedbackBuilder ?? widget.tileBuilder,
        onLongPressModule: widget.onLongPressModule,
        onTapEditModule: widget.onTapEditModule,
        onRemoveModule: widget.onRemoveModule,
        onDragStarted: widget.onDragStarted,
        onDragEnded: _handleDragEnd,
        onReorderCandidate: _handleReorderCandidate,
        onLeaveTarget: (target) {
          if (_blockedTarget == target) _blockedTarget = null;
        },
        onMoveModule: widget.onMoveModule,
      );
      final shift = reduceMotion ? null : _shifts[module];
      final entering = _added.contains(module);
      return KeyedSubtree(
        key: ValueKey(module),
        child: AnimatedScale(
          scale: widget.editing && !reduceMotion ? .975 : 1,
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: (shift == null && !entering) || _slide.isCompleted
              ? tileSlot
              : AnimatedBuilder(
                  animation: _slide,
                  child: tileSlot,
                  builder: (context, child) {
                    if (entering) {
                      return Opacity(
                        opacity: _slide.value,
                        child: Transform.scale(
                          scale: 1 - .065 * _remaining,
                          child: child,
                        ),
                      );
                    }
                    return Transform.translate(
                      offset: shift! * _remaining,
                      transformHitTests: false,
                      child: child,
                    );
                  },
                ),
        ),
      );
    }

    Widget? vacantSlot(BentoRow row) {
      if (!widget.editing ||
          row.span != BentoSpan.half ||
          row.modules.length != 1) {
        return null;
      }
      final neighbour = row.modules.first;
      final place = widget.onDropBeside;
      final dragged = widget.draggedModule;
      if (place != null && dragged != null) {
        // Removing a tile from the same run of small cards can fill this
        // gap automatically. Only advertise a slot that will stay vacant.
        if (dragged.span != BentoSpan.half || dragged == neighbour) return null;
        final remaining = widget.modules.toList()..remove(dragged);
        if (!planBentoRows(
          remaining,
        ).any((r) => r.modules.length == 1 && r.modules.first == neighbour)) {
          return null;
        }
        return DragTarget<DashboardModule>(
          key: ValueKey('drop-${neighbour.name}'),
          onWillAcceptWithDetails: (d) =>
              d.data.span == BentoSpan.half && d.data != neighbour,
          onAcceptWithDetails: (d) => place(d.data, neighbour),
          builder: (context, candidates, _) => CustomPaint(
            painter: _DashedRRectPainter(
              radius: metrics.radius,
              color: candidates.isEmpty
                  ? surge.separator
                  : surge.semantic.palette.check,
              strokeWidth: 1.2,
            ),
            child: Center(
              child: SlIcon(
                SurgeIcons.add,
                size: 20,
                color: candidates.isEmpty
                    ? surge.textSecondary
                    : surge.semantic.palette.check,
              ),
            ),
          ),
        );
      }
      final fill = widget.onFillSlot;
      if (fill == null) return null;
      return Center(
        child: IconButton(
          key: ValueKey('fill-${neighbour.name}'),
          tooltip: zh ? '添加 1×1 组件' : 'Add 1×1 widget',
          onPressed: () => fill(neighbour),
          style: IconButton.styleFrom(
            minimumSize: const Size.square(48),
            backgroundColor: surge.fill,
          ),
          icon: SlIcon(SurgeIcons.add, size: 20, color: surge.textSecondary),
        ),
      );
    }

    final rows = planBentoRows(widget.modules);
    final grid = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: metrics.rowGap,
      children: [
        for (final row in rows)
          metrics.buildRow(
            row,
            (module) =>
                buildTile(module, fallbackHeight: metrics.heightFor(row)),
            emptySlot: vacantSlot(row),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        clipBehavior: Clip.none,
        children: [
          grid,
          if (widget.feedbackBuilder != null &&
              _leaving.isNotEmpty &&
              !_slide.isCompleted)
            for (final entry in _leaving.entries)
              Positioned(
                left: entry.value.dx,
                top: entry.value.dy,
                width: entry.key.span == BentoSpan.half
                    ? (constraints.maxWidth - metrics.gap) / 2
                    : constraints.maxWidth,
                height: metrics.heightFor(BentoRow(modules: [entry.key])),
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    child: AnimatedBuilder(
                      animation: _slide,
                      builder: (context, child) {
                        final fade =
                            1 -
                            const Interval(
                              0,
                              .66,
                              curve: Curves.easeOut,
                            ).transform(_slide.value);
                        if (fade <= 0) return const SizedBox.shrink();
                        return Opacity(
                          opacity: fade,
                          child: Transform.scale(
                            scale: .9 + .075 * fade,
                            child: child,
                          ),
                        );
                      },
                      child: DecoratedBox(
                        decoration: editDecoration,
                        child: ClipRRect(
                          borderRadius: radius,
                          child: widget.feedbackBuilder!(
                            widget.layout,
                            entry.key,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _BentoEditableTile extends StatelessWidget {
  const _BentoEditableTile({
    super.key,
    required this.layout,
    required this.module,
    required this.index,
    required this.totalCount,
    required this.fallbackHeight,
    required this.radius,
    required this.radiusValue,
    required this.editing,
    required this.interactiveDrag,
    required this.zh,
    required this.dark,
    required this.reduceMotion,
    required this.surge,
    required this.baseDecoration,
    required this.editDecoration,
    required this.hoverDecoration,
    required this.floatingDecoration,
    required this.longPressHint,
    required this.tileBuilder,
    required this.feedbackBuilder,
    required this.onLongPressModule,
    required this.onTapEditModule,
    required this.onRemoveModule,
    required this.onDragStarted,
    required this.onDragEnded,
    required this.onReorderCandidate,
    required this.onLeaveTarget,
    required this.onMoveModule,
  });

  final DashboardResponsiveLayout layout;
  final DashboardModule module;
  final int index;
  final int totalCount;
  final double fallbackHeight;
  final BorderRadius radius;
  final double radiusValue;
  final bool editing;
  final bool interactiveDrag;
  final bool zh;
  final bool dark;
  final bool reduceMotion;
  final SurgeTheme surge;
  final BoxDecoration baseDecoration;
  final BoxDecoration editDecoration;
  final BoxDecoration hoverDecoration;
  final BoxDecoration floatingDecoration;
  final String? longPressHint;
  final DashboardBentoTileBuilder tileBuilder;
  final DashboardBentoTileBuilder feedbackBuilder;
  final ValueChanged<DashboardModule>? onLongPressModule;
  final ValueChanged<DashboardModule>? onTapEditModule;
  final ValueChanged<DashboardModule>? onRemoveModule;
  final ValueChanged<DashboardModule>? onDragStarted;
  final VoidCallback onDragEnded;
  final void Function(DashboardModule dragged, DashboardModule target)
  onReorderCandidate;
  final ValueChanged<DashboardModule> onLeaveTarget;
  final void Function(DashboardModule module, int delta)? onMoveModule;

  @override
  Widget build(BuildContext context) {
    final content = DashboardBentoTileScope(
      browsing: !editing,
      child: tileBuilder(layout, module),
    );

    Widget buildCardSurface({required bool hovered}) {
      final decoration = editing
          ? (hovered ? hoverDecoration : editDecoration)
          : baseDecoration;
      final clipped = ClipRRect(
        borderRadius: radius,
        child: editing
            ? ExcludeSemantics(child: IgnorePointer(child: content))
            : content,
      );

      if (!editing) {
        return Semantics(
          container: true,
          label: module.label(zh),
          child: DecoratedBox(decoration: decoration, child: clipped),
        );
      }

      final customActions = <CustomSemanticsAction, VoidCallback>{
        if (index > 0 && onMoveModule != null)
          CustomSemanticsAction(label: zh ? '前移' : 'Move earlier'): () =>
              onMoveModule!(module, -1),
        if (index >= 0 && index < totalCount - 1 && onMoveModule != null)
          CustomSemanticsAction(label: zh ? '后移' : 'Move later'): () =>
              onMoveModule!(module, 1),
        if (onTapEditModule != null)
          CustomSemanticsAction(label: zh ? '替换' : 'Replace'): () =>
              onTapEditModule!(module),
        if (onRemoveModule != null)
          CustomSemanticsAction(label: zh ? '移除' : 'Remove'): () =>
              onRemoveModule!(module),
      };

      return Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          Semantics(
            container: true,
            button: true,
            label: module.label(zh),
            onTapHint: zh ? '替换组件' : 'Replace widget',
            customSemanticsActions: customActions,
            child: GestureDetector(
              key: ValueKey('edit-card-${module.name}'),
              behavior: HitTestBehavior.opaque,
              onTap: onTapEditModule != null
                  ? () => onTapEditModule!(module)
                  : null,
              child: DecoratedBox(decoration: decoration, child: clipped),
            ),
          ),
          if (onRemoveModule != null)
            Positioned(
              top: 0,
              right: 0,
              width: 44,
              height: 44,
              child: _CornerRemoveBadge(
                module: module,
                zh: zh,
                onRemove: () => onRemoveModule!(module),
              ),
            ),
        ],
      );
    }

    if (!editing || !interactiveDrag) {
      final surface = buildCardSurface(hovered: false);
      if (!editing && onLongPressModule != null) {
        return Semantics(
          onLongPress: () => onLongPressModule!(module),
          onLongPressHint: longPressHint,
          child: SurgePressable(
            key: ValueKey('dashboard-press-${module.name}'),
            compact: true,
            borderRadius: radius,
            onLongPress: () => onLongPressModule!(module),
            child: surface,
          ),
        );
      }
      return surface;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final feedbackWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : layout.contentMaxWidth;
        final feedbackHeight =
            constraints.hasBoundedHeight && constraints.maxHeight > 0
            ? constraints.maxHeight
            : fallbackHeight;

        final ghostPlaceholder = IgnorePointer(
          child: ExcludeSemantics(
            child: CustomPaint(
              foregroundPainter: _DashedRRectPainter(
                radius: radiusValue,
                color: surge.semantic.palette.check.withValues(alpha: 0.72),
                strokeWidth: 1.2,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: surge.fill.withValues(alpha: dark ? 0.42 : 0.55),
                  borderRadius: radius,
                ),
                child: ClipRRect(
                  borderRadius: radius,
                  child: Opacity(opacity: 0.18, child: content),
                ),
              ),
            ),
          ),
        );

        final floatingFeedback = Material(
          type: MaterialType.transparency,
          child: SizedBox(
            width: feedbackWidth,
            height: feedbackHeight,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 1.0, end: reduceMotion ? 1.0 : 1.025),
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 150),
              curve: Curves.easeOutCubic,
              builder: (context, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: DecoratedBox(
                decoration: floatingDecoration,
                child: ClipRRect(
                  borderRadius: radius,
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: DashboardBentoTileScope(
                        child: feedbackBuilder(layout, module),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        return DragTarget<DashboardModule>(
          onWillAcceptWithDetails: (details) {
            if (details.data == module) return false;
            onReorderCandidate(details.data, module);
            return true;
          },
          onLeave: (_) => onLeaveTarget(module),
          builder: (context, candidateData, rejectedData) {
            final hovered = candidateData.isNotEmpty;
            final cardSurface = buildCardSurface(hovered: hovered);

            return LongPressDraggable<DashboardModule>(
              data: module,
              // A full-width tile lifted at its centre tracks directly over
              // the gutter between half-width tiles. Hit-test just inside the
              // first half; either side addresses the same destination row.
              feedbackOffset: module.span == BentoSpan.full
                  ? Offset(-layout.geometry(12), 0)
                  : Offset.zero,
              maxSimultaneousDrags: onDragStarted == null ? 0 : 1,
              delay: DashboardBentoGrid.editDragDelay,
              hapticFeedbackOnStart: false,
              onDragStarted: () => onDragStarted?.call(module),
              onDragEnd: (_) => onDragEnded(),
              feedback: floatingFeedback,
              childWhenDragging: ghostPlaceholder,
              child: cardSurface,
            );
          },
        );
      },
    );
  }
}

class _CornerRemoveBadge extends StatelessWidget {
  const _CornerRemoveBadge({
    required this.module,
    required this.zh,
    required this.onRemove,
  });

  final DashboardModule module;
  final bool zh;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final removeLabel = zh ? '移除' : 'Remove';
    final semanticLabel = zh
        ? '移除${module.label(zh)}'
        : 'Remove ${module.label(zh)}';
    return Semantics(
      button: true,
      label: semanticLabel,
      onTap: onRemove,
      excludeSemantics: true,
      child: Tooltip(
        message: removeLabel,
        excludeFromSemantics: true,
        child: GestureDetector(
          key: ValueKey('remove-${module.name}'),
          behavior: HitTestBehavior.opaque,
          onTap: onRemove,
          child: const Align(
            alignment: Alignment.topRight,
            child: DashboardEditBadge(SurgeIcons.remove),
          ),
        ),
      ),
    );
  }
}

class DashboardEditBadge extends StatelessWidget {
  const DashboardEditBadge(this.icon, {super.key});
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final ink = icon == SurgeIcons.remove
        ? surge.semantic.palette.latencyFailed
        : surge.semantic.palette.check;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final duration = reduce ? Duration.zero : const Duration(milliseconds: 170);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: reduce ? 1 : 0, end: 1),
      duration: duration,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.scale(scale: .86 + .14 * t, child: child),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: surge.elevatedCard,
          border: Border.all(color: surge.separator, width: .75),
          boxShadow: [
            BoxShadow(
              color: surge.textPrimary.withValues(alpha: .14),
              offset: const Offset(0, 1.5),
              blurRadius: 5,
            ),
          ],
        ),
        child: SizedBox.square(
          dimension: 22,
          child: Center(
            child: AnimatedSwitcher(
              duration: duration,
              child: SlIcon(
                icon,
                key: ValueKey(icon),
                size: 13,
                color: surge.readableInk(ink, surge.elevatedCard),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  const _DashedRRectPainter({
    required this.radius,
    required this.color,
    required this.strokeWidth,
  });

  final double radius;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final inset = strokeWidth / 2;
    final rrect = RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(inset),
      Radius.circular((radius - inset).clamp(0, radius)),
    );
    final path = Path()..addRRect(rrect);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    const dashLength = 6.0;
    const gapLength = 4.5;
    for (final ui.PathMetric metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = (distance + dashLength).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += dashLength + gapLength;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRectPainter oldDelegate) =>
      radius != oldDelegate.radius ||
      color != oldDelegate.color ||
      strokeWidth != oldDelegate.strokeWidth;
}
