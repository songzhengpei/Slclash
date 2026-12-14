part of 'surge_bottom_nav.dart';

class _BaseClip extends CustomClipper<RRect> {
  const _BaseClip(this.bounds);
  final Rect bounds;

  @override
  RRect getClip(Size size) =>
      RRect.fromRectAndRadius(bounds, const Radius.circular(16));

  @override
  bool shouldReclip(_BaseClip oldClipper) => bounds != oldClipper.bounds;
}

Widget _movingBase(
  BuildContext context, {
  required int index,
  required ValueListenable<double?>? pageProgress,
  required List<SurgeBottomNavItem> items,
  required _BasePalette palette,
  required bool dark,
  required Widget resting,
  required Widget moving,
}) {
  final rtl = Directionality.of(context) == TextDirection.rtl;
  final disabled = MediaQuery.disableAnimationsOf(context);
  final mark = DecoratedBox(
    decoration: BoxDecoration(
      color: palette.fill,
      borderRadius: BorderRadius.circular(16),
    ),
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0, 0.32, 0.93, 1],
          colors: [
            Color(dark ? 0x0AFFFFFF : 0x0FFFFFFF),
            const Color(0x00FFFFFF),
            const Color(0x00000000),
            Color(dark ? 0x0A000000 : 0x00000000),
          ],
        ),
      ),
    ),
  );
  // The overlay is a sibling of the InkWells. Give it the same text
  // defaults as their Material, including when the bar sits above a route.
  final foreground = Material(
    type: MaterialType.transparency,
    child: Row(
      children: [
        for (var i = 0; i < items.length; i++)
          Expanded(
            child: _baseContent(
              context,
              items[i],
              i == index,
              NavShape.base,
              palette,
              inverted: true,
            ),
          ),
      ],
    ),
  );
  return LayoutBuilder(
    builder: (context, constraints) {
      final step = constraints.maxWidth / items.length;

      // Only the clip and mark track the page. Keep both rows outside the
      // listener and reserve selected typography and semantics for the target.
      Widget frame(BuildContext context, double? progress, Widget? _) {
        final settled = disabled || progress == null;
        final position = settled ? index.toDouble() : progress;
        final x = (position + 0.5) * step;
        final bounds = Rect.fromCenter(
          center: Offset(
            rtl ? constraints.maxWidth - x : x,
            constraints.maxHeight / 2,
          ),
          width: math.min(step, _baseSelection.width),
          height: _baseSelection.height,
        );
        final indicator = Positioned.fromRect(rect: bounds, child: mark);
        // Keep the real tap row mounted even while the opaque selection
        // and its inverse glyphs are painted together above it.
        return Stack(
          fit: StackFit.expand,
          children: [
            if (settled) indicator,
            KeyedSubtree(
              key: const ValueKey('targets'),
              child: settled ? resting : moving,
            ),
            if (!settled)
              ExcludeSemantics(
                child: IgnorePointer(
                  child: ClipRRect(
                    clipper: _BaseClip(bounds),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [indicator, foreground],
                    ),
                  ),
                ),
              ),
          ],
        );
      }

      if (pageProgress == null) return frame(context, null, null);
      return ValueListenableBuilder<double?>(
        valueListenable: pageProgress,
        builder: frame,
      );
    },
  );
}
