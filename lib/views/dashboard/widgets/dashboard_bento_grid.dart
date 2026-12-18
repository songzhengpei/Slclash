import 'dart:async';
import 'dart:ui' as ui;

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../dashboard_layout.dart';
import '../dashboard_modules.dart';
import '../dashboard_surface.dart';

export '../dashboard_layout.dart' show DashboardBentoTileScope;

typedef DashboardBentoTileBuilder =
    Widget Function(
      DashboardResponsiveLayout layout,
      DashboardModule module, {
      required bool compactWide,
    });

@immutable
class BentoRow {
  const BentoRow({required this.modules, required this.compactWide});

  final List<DashboardModule> modules;
  final bool compactWide;

  bool get isPair => modules.length == 2;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is BentoRow &&
            other.compactWide == compactWide &&
            listEquals(other.modules, modules));
  }

  @override
  int get hashCode => Object.hash(Object.hashAll(modules), compactWide);

  @override
  String toString() => 'BentoRow(modules: $modules, compactWide: $compactWide)';
}

/// Plans ordered dashboard modules into full-width (`2×1`), paired half-width
/// (`1×1 | 1×1`), and gracefully stretched (`compactWide`) single-item rows so
/// the Bento canvas never leaves a half-screen orphan hole.
List<BentoRow> planBentoRows(
  List<DashboardModule> modules, {
  required bool allowTwoColumns,
}) {
  final rows = <BentoRow>[];
  var i = 0;
  while (i < modules.length) {
    final current = modules[i];
    if (current.span == BentoSpan.full) {
      rows.add(BentoRow(modules: [current], compactWide: false));
      i += 1;
      continue;
    }
    if (allowTwoColumns &&
        i + 1 < modules.length &&
        modules[i + 1].span == BentoSpan.half) {
      rows.add(BentoRow(modules: [current, modules[i + 1]], compactWide: false));
      i += 2;
      continue;
    }
    rows.add(BentoRow(modules: [current], compactWide: true));
    i += 1;
  }
  return List<BentoRow>.unmodifiable(rows);
}

/// Standardized modular Bento grid dimensions for the dashboard.
///
/// At regular text scales (`<= 1.15×`), `1×1` and `2×1` cards lock to exact
/// modular heights so sibling rows share balanced visual stature across Idle,
/// Active, and Paused states. Above `1.15×`, the same values act as minimum
/// heights so enlarged text expands smoothly without overflow.
@immutable
class DashboardBentoMetrics {
  const DashboardBentoMetrics(this.layout);

  static const double fixedHeightMaxTextScale = 1.15;

  final DashboardResponsiveLayout layout;

  bool get lockFixedHeight => layout.textScale <= fixedHeightMaxTextScale;

  double get gap => layout.geometry(12);
  double get radius => layout.geometry(18);
  double get unit1x1Height => layout.geometry(130);
  double get unit2x1Height => layout.geometry(148);
  double get unit2x2Height => unit1x1Height * 2 + gap;
  double get compactWideHeight => layout.geometry(92);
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
    this.useEditDragDelay,
    this.onLongPressModule,
    this.longPressHint,
    this.onTapEditModule,
    this.onRemoveModule,
    this.onDragStarted,
    this.onDragEnded,
    this.onReorderLive,
    this.onMoveModule,
  });

  static const double twoColumnMinWidth = 312;
  static const double twoColumnMaxTextScale = 1.25;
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
  final bool? useEditDragDelay;
  final ValueChanged<DashboardModule>? onLongPressModule;
  final String? longPressHint;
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

class _DashboardBentoGridState extends State<DashboardBentoGrid> {
  // Stable per-module GlobalKeys keep each LongPressDraggable mounted when a
  // live reorder moves a tile across BentoRow boundaries (e.g. pair <-> wide).
  final Map<DashboardModule, GlobalKey> _tileKeys = {
    for (final module in DashboardModule.values) module: GlobalKey(),
  };

  DashboardModule? _blockedTarget;
  Timer? _cooldownTimer;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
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
    if (widget.modules.isEmpty) return const SizedBox.shrink();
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
          color: Colors.black.withValues(alpha: dark ? 0.30 : 0.065),
          offset: const Offset(0, 3),
          blurRadius: 10,
          spreadRadius: -1,
        ),
      ],
    );
    final hoverDecoration = editDecoration.copyWith(
      border: Border.all(
        color: surge.green.withValues(alpha: 0.65),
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

    Widget buildTile(
      DashboardModule module, {
      required bool compactWide,
      required double fallbackHeight,
    }) {
      final index = widget.modules.indexOf(module);
      final tileSlot = _BentoEditableTile(
        key: _tileKeys[module],
        layout: widget.layout,
        module: module,
        index: index,
        totalCount: widget.modules.length,
        compactWide: compactWide,
        fallbackHeight: fallbackHeight,
        radius: radius,
        radiusValue: metrics.radius,
        editing: widget.editing,
        useEditDragRecognizer: widget.useEditDragDelay ?? widget.editing,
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
      return KeyedSubtree(key: ValueKey(module), child: tileSlot);
    }

    Widget buildPairRow(BentoRow row) {
      final pair = Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: buildTile(
              row.modules[0],
              compactWide: false,
              fallbackHeight: metrics.unit1x1Height,
            ),
          ),
          SizedBox(width: metrics.gap),
          Expanded(
            child: buildTile(
              row.modules[1],
              compactWide: false,
              fallbackHeight: metrics.unit1x1Height,
            ),
          ),
        ],
      );
      if (metrics.lockFixedHeight) {
        return SizedBox(height: metrics.unit1x1Height, child: pair);
      }
      return IntrinsicHeight(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: metrics.unit1x1Height),
          child: pair,
        ),
      );
    }

    Widget buildSingleRow(BentoRow row) {
      final fallbackHeight = row.compactWide
          ? metrics.compactWideHeight
          : metrics.unit2x1Height;
      final tile = buildTile(
        row.modules[0],
        compactWide: row.compactWide,
        fallbackHeight: fallbackHeight,
      );
      if (row.compactWide) {
        return ConstrainedBox(
          constraints: BoxConstraints(minHeight: metrics.compactWideHeight),
          child: tile,
        );
      }
      if (metrics.lockFixedHeight) {
        return SizedBox(height: metrics.unit2x1Height, child: tile);
      }
      return ConstrainedBox(
        constraints: BoxConstraints(minHeight: metrics.unit2x1Height),
        child: tile,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final allowTwoColumns =
            constraints.maxWidth >= DashboardBentoGrid.twoColumnMinWidth &&
            widget.layout.textScale <= DashboardBentoGrid.twoColumnMaxTextScale;
        final rows = planBentoRows(
          widget.modules,
          allowTwoColumns: allowTwoColumns,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, row) in rows.indexed) ...[
              if (index > 0) SizedBox(height: metrics.gap),
              if (row.isPair) buildPairRow(row) else buildSingleRow(row),
            ],
          ],
        );
      },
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
    required this.compactWide,
    required this.fallbackHeight,
    required this.radius,
    required this.radiusValue,
    required this.editing,
    required this.useEditDragRecognizer,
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
  final bool compactWide;
  final double fallbackHeight;
  final BorderRadius radius;
  final double radiusValue;
  final bool editing;
  final bool useEditDragRecognizer;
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
      compactWide: compactWide,
      child: tileBuilder(layout, module, compactWide: compactWide),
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
        return DecoratedBox(decoration: decoration, child: clipped);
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
              top: -7,
              right: -7,
              width: 38,
              height: 38,
              child: _CornerRemoveBadge(
                module: module,
                zh: zh,
                dark: dark,
                surge: surge,
                onRemove: () => onRemoveModule!(module),
              ),
            ),
        ],
      );
    }

    if (!interactiveDrag) {
      final surface = buildCardSurface(hovered: false);
      if (!editing && onLongPressModule != null) {
        return Semantics(
          onLongPress: () => onLongPressModule!(module),
          onLongPressHint: longPressHint,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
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
                color: surge.separator.withValues(alpha: 0.9),
                strokeWidth: 1.2,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: surge.fill.withValues(alpha: dark ? 0.42 : 0.55),
                  borderRadius: radius,
                ),
                child: ClipRRect(
                  borderRadius: radius,
                  child: Opacity(opacity: 0.28, child: content),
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
            child: Transform.scale(
              scale: reduceMotion ? 1.0 : 1.03,
              child: DecoratedBox(
                decoration: floatingDecoration,
                child: ClipRRect(
                  borderRadius: radius,
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: DashboardBentoTileScope(
                        compactWide: compactWide,
                        child: feedbackBuilder(
                          layout,
                          module,
                          compactWide: compactWide,
                        ),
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

            // Keep the browse recognizer mounted while an initial long-press
            // drag is active; once released in edit mode, switch to a fresh
            // recognizer with the snappy 120 ms edit-mode delay.
            final useSnappyDelay = useEditDragRecognizer;
            return Semantics(
              onLongPress: !editing && onLongPressModule != null
                  ? () => onLongPressModule!(module)
                  : null,
              onLongPressHint: !editing ? longPressHint : null,
              child: LongPressDraggable<DashboardModule>(
                key: ValueKey(useSnappyDelay ? 'edit-drag' : 'browse-drag'),
                data: module,
                delay: useSnappyDelay
                    ? DashboardBentoGrid.editDragDelay
                    : kLongPressTimeout,
                hapticFeedbackOnStart: false,
                onDragStarted: () => onDragStarted?.call(module),
                onDragEnd: (_) => onDragEnded(),
                feedback: floatingFeedback,
                childWhenDragging: ghostPlaceholder,
                child: cardSurface,
              ),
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
    required this.dark,
    required this.surge,
    required this.onRemove,
  });

  final DashboardModule module;
  final bool zh;
  final bool dark;
  final SurgeTheme surge;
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
          child: Align(
            alignment: Alignment.topRight,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: dark
                    ? const Color(0xFF3A3D41)
                    : const Color(0xFFFCFDFB),
                border: Border.all(
                  color: dark
                      ? Colors.white.withValues(alpha: 0.22)
                      : surge.separator.withValues(alpha: 0.95),
                  width: 0.75,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: dark ? 0.48 : 0.14),
                    offset: const Offset(0, 1.5),
                    blurRadius: dark ? 6 : 5,
                  ),
                ],
              ),
              child: SizedBox.square(
                dimension: 22,
                child: Center(
                  child: SlIcon(
                    SurgeIcons.remove,
                    size: 13,
                    color: dark
                        ? const Color(0xFFF08A84)
                        : const Color(0xFFC84B45),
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
