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

// A retarget can leave two partially covered tabs in view. Keep their
// current glyphs until the mask clears them, independent of tap semantics.
class _LensFrame extends StatefulWidget {
  const _LensFrame({
    required this.target,
    required this.position,
    required this.builder,
  });

  final int target;
  final double? position;
  final Widget Function(Set<int> filled) builder;

  @override
  State<_LensFrame> createState() => _LensFrameState();
}

class _LensFrameState extends State<_LensFrame> {
  final _filled = <int>{};

  @override
  void initState() {
    super.initState();
    _filled.add(widget.target);
  }

  @override
  void didUpdateWidget(_LensFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    final position = widget.position;
    // The mark is at most one tab wide. At one step there is no overlap.
    _filled.removeWhere((i) => position == null || (position - i).abs() >= 1);
    _filled.add(widget.target);
  }

  @override
  Widget build(BuildContext context) => widget.builder(_filled);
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
  Widget glyph(int i, bool selected) => KeyedSubtree(
    key: ValueKey(selected),
    child: _baseContent(
      context,
      items[i],
      selected,
      NavShape.base,
      palette,
      inverted: true,
    ),
  );
  final normal = [
    for (var i = 0; i < items.length; i++)
      if (lens || i != index) glyph(i, false) else const SizedBox(),
  ];
  final active = [
    for (var i = 0; i < items.length; i++)
      if (lens || i == index) glyph(i, true) else const SizedBox(),
  ];
  Widget foreground(Set<int> filled, double position) => Material(
    type: MaterialType.transparency,
    child: Row(
      children: [
        for (var i = 0; i < items.length; i++)
          Expanded(
            // Only a passing outline that becomes the new destination
            // while already visible needs a transition inside the mask.
            child: lens && (position - i).abs() < 1
                ? AnimatedSwitcher(
                    duration: SurgeMotion.press,
                    child: filled.contains(i) ? active[i] : normal[i],
                  )
                : filled.contains(i)
                ? active[i]
                : normal[i],
          ),
      ],
    ),
  );
  return LayoutBuilder(
    builder: (context, constraints) {
      final step = constraints.maxWidth / items.length;

      final standard = lens ? null : foreground({index}, index.toDouble());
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
        Widget stack(Set<int> filled) => Stack(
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
                    child: standard ?? foreground(filled, position),
                  ),
                ),
              ),
          ],
        );
        if (!lens) return stack(const {});
        return _LensFrame(
          target: index,
          position: settled ? null : position,
          builder: stack,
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
