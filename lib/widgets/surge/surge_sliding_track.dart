part of 'surge_segmented_control.dart';

Color surgeSegmentPlateColor(SurgeTheme surge) =>
    surge.brightness == Brightness.dark
    ? Color.lerp(surge.card, surge.fill, .60)!
    : surge.fill;

BoxDecoration surgeSegmentPlate(SurgeTheme surge, Color color, double radius) =>
    BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: surge.separator.withValues(alpha: .78),
        width: .7,
      ),
    );

/// The solid thumb covers the secondary text beneath it and reveals a
/// matching foreground through a single moving mask. Only the lower row
/// participates in hit testing and semantics.
class SurgeSlidingTrack<T> extends StatelessWidget {
  const SurgeSlidingTrack({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    required this.hitHeight,
    required this.trackHeight,
    required this.outerRadius,
    required this.thumbRadius,
    required this.padding,
    this.plate,
    this.wrap = false,
    this.stackIcons = false,
  }) : assert(items.length > 0);

  final T value;
  final List<SurgeSegmentedItem<T>> items;
  final ValueChanged<T> onChanged;
  final double hitHeight;
  final double trackHeight;
  final double outerRadius;
  final double thumbRadius;
  final EdgeInsetsGeometry padding;
  final Color? plate;
  final bool wrap;
  final bool stackIcons;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final plate = this.plate ?? surgeSegmentPlateColor(surge);
    final thumb = surge.brightness == Brightness.dark
        ? const Color(0xFF3B3C3F)
        : Colors.white;
    final primary = surge.selectionInk(thumb);
    final secondary = surge.readableInk(
      surge.textSecondary,
      Color.alphaBlend(plate, surge.card),
    );
    final style = DefaultTextStyle.of(
      context,
    ).style.merge(context.typography.rowTitle);
    final slot = items.indexWhere((item) => item.value == value);
    final direction = Directionality.of(context);
    final inset = padding.resolve(direction);
    final start = direction == TextDirection.ltr ? inset.left : inset.right;

    // Each touch target owns a full-width slot. Its label is centered on
    // the corresponding, slightly shorter, thumb track.
    Widget label(int index, {required bool active}) {
      final shift = start - (index + .5) * inset.horizontal / items.length;
      final text = items[index].label;
      final icon = items[index].icon;
      final ink = active ? primary : secondary;
      final content = active
          ? RichText(
              text: TextSpan(
                text: text,
                style: style.copyWith(color: ink),
              ),
              textScaler: MediaQuery.textScalerOf(context),
              textAlign: wrap ? TextAlign.center : TextAlign.start,
              maxLines: wrap ? null : 1,
              overflow: wrap ? TextOverflow.clip : TextOverflow.ellipsis,
            )
          : Text(
              text,
              style: style.copyWith(color: ink),
              textAlign: wrap ? TextAlign.center : TextAlign.start,
              maxLines: wrap ? null : 1,
              overflow: wrap ? TextOverflow.clip : TextOverflow.ellipsis,
            );
      return Padding(
        padding: shift >= 0
            ? EdgeInsetsDirectional.only(start: 2 * shift)
            : EdgeInsetsDirectional.only(end: -2 * shift),
        child: Center(
          child: icon == null
              ? content
              : Flex(
                  direction: stackIcons ? Axis.vertical : Axis.horizontal,
                  mainAxisSize: MainAxisSize.min,
                  spacing: stackIcons ? 4 : 6,
                  children: [
                    SlIcon(icon, size: 17, color: ink),
                    content,
                  ],
                ),
        ),
      );
    }

    return SizedBox(
      height: hitHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: SizedBox(
              height: trackHeight,
              width: double.infinity,
              child: DecoratedBox(
                decoration: surgeSegmentPlate(surge, plate, outerRadius),
              ),
            ),
          ),
          Row(
            children: [
              for (final (index, item) in items.indexed)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: index == slot,
                    inMutuallyExclusiveGroup: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onChanged(item.value),
                      child: label(index, active: false),
                    ),
                  ),
                ),
            ],
          ),
          IgnorePointer(
            child: ExcludeSemantics(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width =
                      (constraints.maxWidth - inset.horizontal) / items.length;
                  return TweenAnimationBuilder<double>(
                    tween: Tween(end: slot < 0 ? 0.0 : slot.toDouble()),
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : SurgeDurations.slide,
                    curve: SurgeMotion.stateCurve,
                    child: Row(
                      children: [
                        for (var i = 0; i < items.length; i++)
                          Expanded(child: label(i, active: true)),
                      ],
                    ),
                    builder: (context, position, foreground) {
                      final visual = direction == TextDirection.ltr
                          ? position
                          : items.length - 1 - position;
                      final rect = Rect.fromLTWH(
                        inset.left + visual * width,
                        (hitHeight - trackHeight) / 2 + inset.top,
                        width,
                        trackHeight - inset.vertical,
                      );
                      return ClipRRect(
                        clipper: _ThumbClip(
                          RRect.fromRectAndRadius(
                            rect,
                            Radius.circular(thumbRadius),
                          ),
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Positioned.fromRect(
                              rect: rect,
                              child: DecoratedBox(
                                decoration: BoxDecoration(color: thumb),
                              ),
                            ),
                            foreground!,
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ThumbClip extends CustomClipper<RRect> {
  const _ThumbClip(this.rect);

  final RRect rect;

  @override
  RRect getClip(Size size) => rect;

  @override
  bool shouldReclip(_ThumbClip oldClipper) => oldClipper.rect != rect;
}
