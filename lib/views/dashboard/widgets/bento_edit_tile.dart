part of 'dashboard_bento_grid.dart';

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
