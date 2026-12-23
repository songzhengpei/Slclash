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
    required this.disabled,
    required this.bounds,
    required this.slotWidth,
    required this.builder,
  });

  final int target;
  final double? position;
  final bool disabled;
  final Rect bounds;
  final double slotWidth;
  final Widget Function(Set<int> filled, Rect bounds) builder;

  @override
  State<_LensFrame> createState() => _LensFrameState();
}

class _LensFrameState extends State<_LensFrame> with TickerProviderStateMixin {
  final _filled = <int>{};
  late final _motion = AnimationController(
    vsync: this,
    duration: SurgeDurations.glass,
    value: 1,
  );
  late final _press = AnimationController(
    vsync: this,
    duration: SurgeDurations.press,
    reverseDuration: SurgeDurations.release,
  );
  late final _changes = Listenable.merge([_motion, _press]);
  static const _normal = Offset(1, 1);
  Offset _from = _normal;
  Offset _peak = _normal;
  int? _pointer;

  // The page controller owns translation. Only the glass changes shape;
  // the return stroke continues after the page has come to rest.
  Offset get _shape {
    final t = _motion.value;
    if (t == 1) return _normal;
    Offset between(Offset a, Offset b, double p) =>
        Offset.lerp(a, b, Curves.easeInOutSine.transform(p.clamp(0, 1)))!;
    const rebound = Offset(.985, 1.02);
    if (t < .36) return between(_from, _peak, t / .36);
    if (t < .72) return between(_peak, rebound, (t - .36) / .36);
    return between(rebound, _normal, (t - .72) / .28);
  }

  void _release(int pointer) {
    if (_pointer != pointer) return;
    _pointer = null;
    _press.reverse();
  }

  @override
  void dispose() {
    _motion.dispose();
    _press.dispose();
    super.dispose();
  }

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
    if (widget.disabled) {
      _pointer = null;
      _motion.value = 1;
      _press.value = 0;
    } else if (position != null &&
        (oldWidget.target != widget.target || oldWidget.position == null)) {
      final distance = (position - widget.target).abs();
      if (distance == 0) return;
      _from = _shape;
      _peak = Offset.lerp(
        const Offset(1.04, .95),
        const Offset(1.07, .92),
        ((distance - 1) / 2).clamp(0, 1),
      )!;
      _motion.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _changes,
    builder: (context, _) {
      final scale = _shape * (1 - .04 * Curves.easeOut.transform(_press.value));
      final base = widget.bounds;
      final rect = Rect.fromCenter(
        center: base.center,
        width: math.min(widget.slotWidth, base.width * scale.dx),
        height: base.height * scale.dy,
      );
      final touch = _baseMarkRadius.toRRect(base).scaleRadii();
      return Listener(
        onPointerDown: (event) {
          if (widget.disabled ||
              _pointer != null ||
              !touch.contains(event.localPosition)) {
            return;
          }
          _pointer = event.pointer;
          _press.forward();
        },
        onPointerMove: (event) {
          if (!touch.inflate(6).contains(event.localPosition)) {
            _release(event.pointer);
          }
        },
        onPointerUp: (event) => _release(event.pointer),
        onPointerCancel: (event) => _release(event.pointer),
        child: widget.builder(_filled, rect),
      );
    },
  );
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
      color: palette.fallback,
      borderRadius: _baseMarkRadius,
      border: Border.all(
        width: .6,
        color: lens
            ? Colors.black.withValues(alpha: dark ? .16 : .075)
            : Color(dark ? 0x22C5DCF1 : 0x22738BA4),
      ),
    ),
  );
  final mark = lens
      ? SurgeSelectionLens(
          radius: _baseMarkRadius.topLeft.x,
          film: palette.fill,
          navigationLimit: palette.limit,
          dark: dark,
          child: film,
        )
      : film;
  // The overlay is a sibling of the InkWells. Give it the same text
  // defaults as their Material, including when the bar sits above a route.
  Widget glyph(int i, bool selected) => KeyedSubtree(
    key: ValueKey(selected),
    child: _baseContent(context, items[i], selected, palette, inverted: true),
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
        Widget stack(Set<int> filled, Rect rect) => Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fromRect(rect: rect, child: mark),
            _BaseTargets(
              cutout: settled ? null : _baseMarkRadius.toRRect(rect),
              child: settled ? resting : moving,
            ),
            if (!settled)
              ExcludeSemantics(
                child: IgnorePointer(
                  child: ClipRRect(
                    clipper: _BaseClip(rect),
                    child: standard ?? foreground(filled, position),
                  ),
                ),
              ),
          ],
        );
        if (!lens) return stack(const {}, bounds);
        return _LensFrame(
          target: index,
          position: settled ? null : position,
          disabled: disabled,
          bounds: bounds,
          slotWidth: step,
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
