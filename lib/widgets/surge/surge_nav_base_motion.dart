part of 'surge_bottom_nav.dart';

class _BaseClip extends CustomClipper<RRect> {
  const _BaseClip(this.bounds);
  final Rect bounds;

  @override
  RRect getClip(Size size) => _baseMarkRadius.toRRect(bounds);

  @override
  bool shouldReclip(_BaseClip oldClipper) => bounds != oldClipper.bounds;
}

// Clip only the paint of the original glyphs. A regular ClipPath would
// also cut a hole in the tap targets as the glass passes over them.
class _BaseTargets extends SingleChildRenderObjectWidget {
  const _BaseTargets({required this.cutout, required super.child});

  final RRect? cutout;

  @override
  _RenderBaseTargets createRenderObject(BuildContext context) =>
      _RenderBaseTargets(cutout);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderBaseTargets renderObject,
  ) {
    renderObject.cutout = cutout;
  }
}

class _RenderBaseTargets extends RenderProxyBox {
  _RenderBaseTargets(this._cutout);

  RRect? _cutout;

  set cutout(RRect? value) {
    if (_cutout == value) return;
    _cutout = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final hole = _cutout;
    if (hole == null) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    final bounds = Offset.zero & size;
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(bounds)
      ..addRRect(hole);
    layer = context.pushClipPath(
      needsCompositing,
      offset,
      bounds,
      outside,
      super.paint,
      oldLayer: layer as ClipPathLayer?,
    );
  }
}

Widget _movingBase(
  BuildContext context, {
  required int index,
  required ValueListenable<double?>? pageProgress,
  required List<SurgeBottomNavItem> items,
  required _BasePalette palette,
  required bool dark,
  required bool lens,
  required Widget resting,
  required Widget moving,
}) {
  final rtl = Directionality.of(context) == TextDirection.rtl;
  final disabled = MediaQuery.disableAnimationsOf(context);
  final film = DecoratedBox(
    decoration: BoxDecoration(
      color: palette.fill,
      borderRadius: _baseMarkRadius,
      border: Border.all(
        width: .6,
        color: Color(dark ? 0x22C5DCF1 : 0x22738BA4),
      ),
    ),
  );
  final mark = lens
      ? SurgeSelectionLens(
          radius: _baseMarkRadius.topLeft.x,
          film: palette.fill,
          dark: dark,
          child: film,
        )
      : film;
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
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fromRect(rect: bounds, child: mark),
            _BaseTargets(
              cutout: settled ? null : _baseMarkRadius.toRRect(bounds),
              child: settled ? resting : moving,
            ),
            if (!settled)
              ExcludeSemantics(
                child: IgnorePointer(
                  child: ClipRRect(
                    clipper: _BaseClip(bounds),
                    child: foreground,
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
