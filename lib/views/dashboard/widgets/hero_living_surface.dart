import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_clash/views/dashboard/hero_identity.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';

/// Immutable architectural ceramic palette for one state of [HeroLivingSurface].
@immutable
class HeroLivingPalette {
  const HeroLivingPalette({
    required this.bloom,
    required this.baseTop,
    required this.baseMid,
    required this.baseBottom,
    required this.borderTop,
    required this.borderMid,
    required this.borderBottom,
    required this.shadowColor,
    required this.ambientShadowColor,
  });

  // Use one multiplier for both themes and the full arrival animation.
  static double bloomGain(double arrival) =>
      1.25 * (1 + .16 * (1 - math.cos(2 * math.pi * arrival)));

  final Color bloom;
  final Color baseTop;
  final Color baseMid;
  final Color baseBottom;
  final Color borderTop;
  final Color borderMid;
  final Color borderBottom;
  final Color shadowColor;
  final Color ambientShadowColor;

  static Color ambient(HeroLinkState state, SurgeTheme surge) {
    final palette = surge.semantic.palette;
    return switch (state) {
      HeroLinkState.active => palette.connectedGlow,
      HeroLinkState.paused => palette.pausedGlow,
      HeroLinkState.failed => palette.latencyFailed,
      _ => palette.idleGlow,
    };
  }

  static HeroLivingPalette resolve({
    required HeroLinkState state,
    required Brightness brightness,
    required SurgeTheme surge,
    required ColorScheme scheme,
  }) {
    final dark = brightness == Brightness.dark;
    final rim = surge.separator;
    return HeroLivingPalette(
      bloom: ambient(state, surge),
      baseTop: Color.lerp(surge.card, surge.elevatedCard, dark ? .32 : .05)!,
      baseMid: surge.card,
      baseBottom: Color.lerp(surge.card, surge.background, dark ? .32 : .54)!,
      borderTop: rim.withValues(alpha: dark ? .85 : .68),
      borderMid: rim.withValues(alpha: dark ? .55 : .56),
      borderBottom: rim.withValues(alpha: dark ? .32 : .8),
      shadowColor: scheme.shadow.withValues(alpha: dark ? .26 : .045),
      ambientShadowColor: scheme.shadow.withValues(alpha: dark ? .14 : .026),
    );
  }

  static HeroLivingPalette lerp(
    HeroLivingPalette a,
    HeroLivingPalette b,
    double t,
  ) {
    return HeroLivingPalette(
      bloom: Color.lerp(a.bloom, b.bloom, t)!,
      baseTop: Color.lerp(a.baseTop, b.baseTop, t)!,
      baseMid: Color.lerp(a.baseMid, b.baseMid, t)!,
      baseBottom: Color.lerp(a.baseBottom, b.baseBottom, t)!,
      borderTop: Color.lerp(a.borderTop, b.borderTop, t)!,
      borderMid: Color.lerp(a.borderMid, b.borderMid, t)!,
      borderBottom: Color.lerp(a.borderBottom, b.borderBottom, t)!,
      shadowColor: Color.lerp(a.shadowColor, b.shadowColor, t)!,
      ambientShadowColor: Color.lerp(
        a.ambientShadowColor,
        b.ambientShadowColor,
        t,
      )!,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is HeroLivingPalette &&
            bloom == other.bloom &&
            baseTop == other.baseTop &&
            baseMid == other.baseMid &&
            baseBottom == other.baseBottom &&
            borderTop == other.borderTop &&
            borderMid == other.borderMid &&
            borderBottom == other.borderBottom &&
            shadowColor == other.shadowColor &&
            ambientShadowColor == other.ambientShadowColor;
  }

  @override
  int get hashCode => Object.hash(
    bloom,
    baseTop,
    baseMid,
    baseBottom,
    borderTop,
    borderMid,
    borderBottom,
    shadowColor,
    ambientShadowColor,
  );
}

class HeroLivingSurface extends StatefulWidget {
  const HeroLivingSurface({
    super.key,
    required this.state,
    required this.child,
    this.borderRadius = 22,
    this.padding = EdgeInsets.zero,
    this.constraints,
    this.disconnecting = false,
  });

  final HeroLinkState state;
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final BoxConstraints? constraints;
  final bool disconnecting;

  static const transitionDuration = SurgeDurations.selection;

  /// True when foreground text/icons over the outer ceramic card use light ink.
  static bool usesLightInk(HeroLinkState state, Brightness brightness) =>
      brightness == Brightness.dark;

  /// Consistent high-contrast primary foreground ink on the ceramic outer card.
  static Color primaryInk(
    HeroLinkState state,
    Brightness brightness,
    SurgeTheme surge,
  ) => surge.textPrimary;

  /// Consistent high-contrast secondary foreground ink on the ceramic outer
  /// card.
  static Color secondaryInk(
    HeroLinkState state,
    Brightness brightness,
    SurgeTheme surge,
  ) => surge.textSecondary;

  @override
  State<HeroLivingSurface> createState() => HeroLivingSurfaceState();
}

class HeroLivingSurfaceState extends State<HeroLivingSurface>
    with TickerProviderStateMixin {
  late final _arrival = AnimationController(
    vsync: this,
    duration: heroSweepDuration,
  );
  bool get _motionEnabled =>
      !MediaQuery.disableAnimationsOf(context) &&
      TickerMode.valuesOf(context).enabled;

  @visibleForTesting
  double get debugArrivalProgress => _arrival.value;

  late final AnimationController _transitionController;
  late final Animation<double> _transitionCurve;

  HeroLivingPalette? _fromPalette;
  HeroLivingPalette? _targetPalette;

  @visibleForTesting
  bool get debugIsTransitionAnimating => _transitionController.isAnimating;

  @override
  void initState() {
    super.initState();
    _transitionController = AnimationController(
      vsync: this,
      duration: HeroLivingSurface.transitionDuration,
    );
    _transitionCurve = CurvedAnimation(
      parent: _transitionController,
      curve: Curves.easeOutCubic,
    );
    _transitionController.addStatusListener(_onTransitionStatus);
  }

  void _onTransitionStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _targetPalette != null) {
      _fromPalette = _targetPalette;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_motionEnabled) _arrival.reset();
    _syncPalette(allowAnimation: _targetPalette != null && _motionEnabled);
  }

  @override
  void didUpdateWidget(covariant HeroLivingSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      if (widget.state == HeroLinkState.active &&
          !oldWidget.disconnecting &&
          _motionEnabled) {
        _arrival.forward(from: 0);
      } else {
        _arrival.reset();
      }
    }
    _syncPalette(allowAnimation: _motionEnabled);
  }

  @override
  void dispose() {
    _transitionController.removeStatusListener(_onTransitionStatus);
    _arrival.dispose();
    _transitionController.dispose();
    super.dispose();
  }

  HeroLivingPalette _resolveCurrentTarget() {
    final theme = Theme.of(context);
    return HeroLivingPalette.resolve(
      state: widget.state,
      brightness: theme.brightness,
      surge: SurgeTheme.of(context),
      scheme: theme.colorScheme,
    );
  }

  HeroLivingPalette _evaluatePalette() {
    final target = _targetPalette ?? _resolveCurrentTarget();
    final from = _fromPalette;
    if (from == null || !_transitionController.isAnimating) {
      return target;
    }
    return HeroLivingPalette.lerp(from, target, _transitionCurve.value);
  }

  void _syncPalette({required bool allowAnimation}) {
    final next = _resolveCurrentTarget();
    if (_targetPalette == null) {
      _fromPalette = next;
      _targetPalette = next;
      return;
    }
    if (!allowAnimation || !_motionEnabled) {
      _transitionController.stop();
      _fromPalette = next;
      _targetPalette = next;
      return;
    }

    if (next == _targetPalette) return;
    _fromPalette = _evaluatePalette();
    _targetPalette = next;
    _transitionController.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(widget.borderRadius);
    return AnimatedBuilder(
      animation: _transitionController,
      builder: (context, child) {
        final palette = _evaluatePalette();
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: [
              BoxShadow(
                color: palette.shadowColor,
                blurRadius: 14,
                spreadRadius: -3,
                offset: const Offset(0, 5),
              ),
              BoxShadow(
                color: palette.ambientShadowColor,
                blurRadius: 3,
                spreadRadius: -1,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Stack(
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _CeramicSurfacePainter(
                        arrival: _arrival,
                        palette: palette,
                        borderRadius: widget.borderRadius,
                      ),
                    ),
                  ),
                ),
                child!,
              ],
            ),
          ),
        );
      },
      child: ConstrainedBox(
        constraints: widget.constraints ?? const BoxConstraints(),
        child: Padding(padding: widget.padding, child: widget.child),
      ),
    );
  }
}

class _CeramicSurfacePainter extends CustomPainter {
  _CeramicSurfacePainter({
    required this.arrival,
    required this.palette,
    required this.borderRadius,
  }) : super(repaint: arrival);

  final Animation<double> arrival;

  final HeroLivingPalette palette;
  final double borderRadius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final rect = Offset.zero & size;

    // 1. Clean vertical architectural ceramic gradient with subtle top 28%
    //    atmospheric whisper.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          [palette.baseTop, palette.baseMid, palette.baseBottom],
          const [0.0, 0.28, 1.0],
        ),
    );

    // Extend the same radial falloff behind the control plates.
    final dark = palette.baseMid.computeLuminance() < .5;
    final gain = HeroLivingPalette.bloomGain(arrival.value);
    final tint = Color.lerp(palette.bloom, Colors.white, dark ? .15 : .24)!;
    Color light(double value) => tint.withValues(alpha: value * gain);
    canvas.save();
    canvas.translate(rect.center.dx, 0);
    canvas.scale(size.width * .85, size.height * 1.55);
    canvas.drawRect(
      const Rect.fromLTRB(-1, 0, 1, 1),
      Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          1,
          [
            light(dark ? .28 : .245),
            light(dark ? .23 : .19),
            light(.14),
            light(0),
          ],
          const [0, .32, .7, 1],
        ),
    );
    canvas.restore();
    const strokeWidth = 0.75;
    final rimShape = RRect.fromRectAndRadius(
      rect.deflate(strokeWidth / 2),
      Radius.circular(math.max(0, borderRadius - strokeWidth / 2)),
    ).scaleRadii();
    canvas.drawRRect(
      rimShape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          [palette.borderTop, palette.borderMid, palette.borderBottom],
          const [0.0, 0.34, 1.0],
        ),
    );
  }

  @override
  bool shouldRepaint(_CeramicSurfacePainter oldDelegate) =>
      arrival != oldDelegate.arrival ||
      palette != oldDelegate.palette ||
      borderRadius != oldDelegate.borderRadius;
}

/// Immutable optical palette for [HeroStatusGlassCapsule].
@immutable
class HeroStatusCapsulePalette {
  const HeroStatusCapsulePalette({
    required this.bgTop,
    required this.bgBottom,
    required this.borderColor,
    required this.borderWidth,
    required this.medallionInk,
    required this.titleInk,
    required this.secondaryInk,
  });

  final Color bgTop;
  final Color bgBottom;
  final Color borderColor;
  final double borderWidth;
  final Color medallionInk;
  final Color titleInk;
  final Color secondaryInk;

  /// Resolves the strip palette for [state].
  ///
  /// A low tint across the strip keeps the status readable.
  static HeroStatusCapsulePalette resolve({
    required HeroLinkState state,
    required Brightness brightness,
    required SurgeTheme surge,
  }) {
    final dark = brightness == Brightness.dark;

    final p = surge.semantic.palette;
    if (state == HeroLinkState.paused) {
      return HeroStatusCapsulePalette(
        bgTop: p.pausedFill,
        bgBottom: p.pausedFill,
        borderColor: p.pausedMark.withValues(alpha: .28),
        borderWidth: .7,
        medallionInk: p.pausedMark,
        titleInk: p.pausedTitle,
        secondaryInk: p.pausedMark,
      );
    }
    final accent = switch (state) {
      HeroLinkState.active => p.connected,
      HeroLinkState.failed => p.latencyFailed,
      _ => p.idle,
    };
    final idle = state == HeroLinkState.idle || state == HeroLinkState.changing;
    final neutral = Color.lerp(surge.card, surge.fill, dark ? .56 : .78)!;
    final wash = idle ? p.idleGlow : accent;
    final pine =
        surge.family == SurgeColorFamily.grayBlack &&
        state == HeroLinkState.active;
    final top = Color.lerp(
      neutral,
      wash,
      idle
          ? .025
          : pine
          ? .12
          : .085,
    )!;
    final bottom = Color.lerp(
      neutral,
      wash,
      idle
          ? .055
          : pine
          ? .10
          : .065,
    )!;
    final weakest = (top.computeLuminance() > bottom.computeLuminance()) == dark
        ? top
        : bottom;
    return HeroStatusCapsulePalette(
      bgTop: top,
      bgBottom: bottom,
      borderColor: idle
          ? surge.separator.withValues(alpha: .73)
          : accent.withValues(alpha: .28),
      borderWidth: .7,
      medallionInk: surge.readableInk(accent, weakest),
      titleInk: surge.readableInk(accent, weakest, minimum: 7),
      secondaryInk: surge.readableInk(
        Color.lerp(accent, surge.textPrimary, .35)!,
        weakest,
      ),
    );
  }

  static HeroStatusCapsulePalette lerp(
    HeroStatusCapsulePalette a,
    HeroStatusCapsulePalette b,
    double t,
  ) {
    return HeroStatusCapsulePalette(
      bgTop: Color.lerp(a.bgTop, b.bgTop, t)!,
      bgBottom: Color.lerp(a.bgBottom, b.bgBottom, t)!,
      borderColor: Color.lerp(a.borderColor, b.borderColor, t)!,
      borderWidth: ui.lerpDouble(a.borderWidth, b.borderWidth, t)!,
      medallionInk: Color.lerp(a.medallionInk, b.medallionInk, t)!,
      titleInk: Color.lerp(a.titleInk, b.titleInk, t)!,
      secondaryInk: Color.lerp(a.secondaryInk, b.secondaryInk, t)!,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is HeroStatusCapsulePalette &&
            bgTop == other.bgTop &&
            bgBottom == other.bgBottom &&
            borderColor == other.borderColor &&
            borderWidth == other.borderWidth &&
            medallionInk == other.medallionInk &&
            titleInk == other.titleInk &&
            secondaryInk == other.secondaryInk;
  }

  @override
  int get hashCode => Object.hash(
    bgTop,
    bgBottom,
    borderColor,
    borderWidth,
    medallionInk,
    titleInk,
    secondaryInk,
  );
}

/// Sculpted tinted mineral glass status capsule anchoring Row 2 of the Hero
/// card.
///
/// Smoothly animates color, mineral rim, and ink in sync with the card, without any
/// [BackdropFilter] so scrolling and overscroll remain jitter-free.
class HeroStatusGlassCapsule extends StatefulWidget {
  const HeroStatusGlassCapsule({
    super.key,
    required this.state,
    required this.builder,
    this.borderRadius = 14,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    this.minHeight = 48,
  });

  final HeroLinkState state;
  final Widget Function(BuildContext context, HeroStatusCapsulePalette palette)
  builder;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final double minHeight;

  @override
  State<HeroStatusGlassCapsule> createState() => HeroStatusGlassCapsuleState();
}

class HeroStatusGlassCapsuleState extends State<HeroStatusGlassCapsule>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _curve;

  HeroStatusCapsulePalette? _fromPalette;
  HeroStatusCapsulePalette? _targetPalette;

  @visibleForTesting
  bool get debugIsAnimating => _controller.isAnimating;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: HeroLivingSurface.transitionDuration,
    );
    _curve = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
    _controller.addStatusListener(_onStatus);
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _targetPalette != null) {
      _fromPalette = _targetPalette;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPalette(allowAnimation: _targetPalette != null);
  }

  @override
  void didUpdateWidget(covariant HeroStatusGlassCapsule oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncPalette(allowAnimation: true);
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_onStatus);
    _controller.dispose();
    super.dispose();
  }

  HeroStatusCapsulePalette _resolveTarget() {
    return HeroStatusCapsulePalette.resolve(
      state: widget.state,
      brightness: Theme.of(context).brightness,
      surge: SurgeTheme.of(context),
    );
  }

  HeroStatusCapsulePalette _evaluate() {
    final target = _targetPalette ?? _resolveTarget();
    final from = _fromPalette;
    if (from == null || !_controller.isAnimating) {
      return target;
    }
    return HeroStatusCapsulePalette.lerp(from, target, _curve.value);
  }

  void _syncPalette({required bool allowAnimation}) {
    final next = _resolveTarget();
    if (_targetPalette == null) {
      _fromPalette = next;
      _targetPalette = next;
      return;
    }
    final reduceMotion =
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled;
    if (!allowAnimation || reduceMotion) {
      _controller.stop();
      _fromPalette = next;
      _targetPalette = next;
      return;
    }

    if (next == _targetPalette) return;
    _fromPalette = _evaluate();
    _targetPalette = next;
    _controller.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final corners = BorderRadius.circular(widget.borderRadius);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final palette = _evaluate();
        return ClipRRect(
          borderRadius: corners,
          child: CustomPaint(
            painter: _StatusCapsulePainter(
              palette: palette,
              borderRadius: widget.borderRadius,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: widget.minHeight),
              child: Padding(
                padding: widget.padding,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: widget.builder(context, palette),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StatusCapsulePainter extends CustomPainter {
  const _StatusCapsulePainter({
    required this.palette,
    required this.borderRadius,
  });

  final HeroStatusCapsulePalette palette;
  final double borderRadius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final rect = Offset.zero & size;
    final outerRRect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(borderRadius),
    ).scaleRadii();

    // 1. Tinted mineral glass vertical body fill.
    canvas.drawRRect(
      outerRRect,
      Paint()
        ..shader = ui.Gradient.linear(rect.topCenter, rect.bottomCenter, [
          palette.bgTop,
          palette.bgBottom,
        ]),
    );

    final borderInset = palette.borderWidth / 2;
    final borderRRect = RRect.fromRectAndRadius(
      rect.deflate(borderInset),
      Radius.circular(math.max(0, borderRadius - borderInset)),
    ).scaleRadii();
    canvas.drawRRect(
      borderRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = palette.borderWidth
        ..color = palette.borderColor,
    );
  }

  @override
  bool shouldRepaint(_StatusCapsulePainter oldDelegate) =>
      palette != oldDelegate.palette ||
      borderRadius != oldDelegate.borderRadius;
}
