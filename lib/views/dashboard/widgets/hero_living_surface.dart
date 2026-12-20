import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_clash/theme/static_theme.dart';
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

  final Color bloom;
  final Color baseTop;
  final Color baseMid;
  final Color baseBottom;
  final Color borderTop;
  final Color borderMid;
  final Color borderBottom;
  final Color shadowColor;
  final Color ambientShadowColor;

  static bool isGrayBlack(SurgeTheme surge) {
    // Compare at 8-bit precision across AnimatedTheme interpolation.
    final primary = surge.primary.toARGB32();
    return primary ==
            StaticThemeSpec.grayBlackLight.colors.primary.toARGB32() ||
        primary == StaticThemeSpec.grayBlackDark.colors.primary.toARGB32();
  }

  static HeroLivingPalette resolve({
    required HeroLinkState state,
    required Brightness brightness,
    required SurgeTheme surge,
    required ColorScheme scheme,
  }) {
    final dark = brightness == Brightness.dark;
    final neutral = isGrayBlack(surge);
    final accent = switch (state) {
      HeroLinkState.active when neutral =>
        dark ? const Color(0xFF7274ED) : const Color(0xFF787EF3),
      HeroLinkState.idle when neutral =>
        dark ? const Color(0xFF777879) : const Color(0xFFAFB0B0),
      HeroLinkState.active => surge.semantic.state.heroLink,
      HeroLinkState.paused => const Color(0xFFE99C32),
      HeroLinkState.failed => const Color(0xFFD45151),
      _ => const Color(0xFF7997CB),
    };
    return HeroLivingPalette(
      bloom: accent,
      baseTop: dark ? const Color(0xFF232425) : Colors.white,
      baseMid: dark ? const Color(0xFF20201F) : const Color(0xFFFDFDFC),
      baseBottom: dark ? const Color(0xFF1C1C1C) : const Color(0xFFF8F8F6),
      borderTop: dark
          ? Colors.white.withValues(alpha: .115)
          : const Color(0xFFE4E4E1),
      borderMid: dark
          ? Colors.white.withValues(alpha: .07)
          : const Color(0xFFE7E7E4),
      borderBottom: dark
          ? Colors.white.withValues(alpha: .04)
          : const Color(0xFFDADAD7),
      shadowColor: Colors.black.withValues(alpha: dark ? .26 : .045),
      ambientShadowColor: Colors.black.withValues(alpha: dark ? .14 : .026),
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

  static const Duration transitionDuration = Duration(milliseconds: 420);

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
    if (next == _targetPalette) return;

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (!allowAnimation || reduceMotion) {
      _transitionController.stop();
      _fromPalette = next;
      _targetPalette = next;
      return;
    }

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

    // Diffuse the light across the header, fading out above the controls.
    final dark = palette.baseMid.computeLuminance() < .5;
    // A single smooth lift of the existing diffuse light, no extra layer.
    final gain = 1 + .16 * (1 - math.cos(2 * math.pi * arrival.value));
    final tint = Color.lerp(palette.bloom, Colors.white, dark ? .15 : .24)!;
    canvas.save();
    canvas.translate(rect.center.dx, 0);
    canvas.scale(size.width * .85, math.min(size.height * .55, 116));
    canvas.drawRect(
      const Rect.fromLTRB(-1, 0, 1, 1),
      Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          1,
          [
            tint.withValues(alpha: gain * (dark ? .28 : .245)),
            tint.withValues(alpha: gain * (dark ? .23 : .19)),
            tint.withValues(alpha: gain * (dark ? .065 : .045)),
            tint.withValues(alpha: 0),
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

    if (HeroLivingPalette.isGrayBlack(surge) &&
        state != HeroLinkState.paused &&
        state != HeroLinkState.failed) {
      // Start with the same warm paper / charcoal as the node selector.
      // Reserve indigo for a confirmed connection.
      final connected = state == HeroLinkState.active;
      final indigo = dark ? const Color(0xFF9BAAFF) : const Color(0xFF515AE7);
      final top = dark ? const Color(0xFF2B2C2E) : const Color(0xFFF3F2ED);
      final bottom = dark ? const Color(0xFF252628) : const Color(0xFFECEBE5);
      final neutral = dark ? const Color(0xFFADADA7) : const Color(0xFF656560);
      final border = dark
          ? Colors.white.withValues(alpha: .11)
          : const Color(0xFFD3D2CC);
      return HeroStatusCapsulePalette(
        bgTop: connected ? Color.lerp(top, indigo, .085)! : top,
        bgBottom: connected ? Color.lerp(bottom, indigo, .06)! : bottom,
        borderColor: connected ? indigo.withValues(alpha: .28) : border,
        borderWidth: .7,
        medallionInk: connected ? indigo : neutral,
        titleInk: dark
            ? (connected ? const Color(0xFFC3CDFF) : const Color(0xFFD0D0CB))
            : (connected ? const Color(0xFF32378B) : const Color(0xFF464641)),
        secondaryInk: dark ? const Color(0xFFCCCCCC) : const Color(0xFF555555),
      );
    }
    final accent = switch (state) {
      HeroLinkState.active => surge.semantic.state.heroLink,
      HeroLinkState.paused =>
        dark ? const Color(0xFFF6B856) : const Color(0xFFB06E12),
      HeroLinkState.failed =>
        dark ? const Color(0xFFFF7A70) : const Color(0xFFB82E24),
      HeroLinkState.idle || HeroLinkState.changing =>
        dark ? const Color(0xFFA3BFFE) : const Color(0xFF526DA5),
    };

    final titleInk = switch (state) {
      HeroLinkState.active =>
        dark
            ? const Color(0xFFEAFFF6)
            // Derived from the accent so the blue-white and grey-black presets
            // each get their own hue, and darkened enough to clear 7:1 against
            // the neutral strip.
            : Color.lerp(accent, Colors.black, 0.40)!,
      HeroLinkState.paused =>
        dark ? const Color(0xFFFFF5E6) : const Color(0xFF6B3A07),
      HeroLinkState.failed =>
        dark ? const Color(0xFFFFEAEA) : const Color(0xFF7A1C17),
      HeroLinkState.idle || HeroLinkState.changing =>
        dark ? const Color(0xFFEAEAE6) : const Color(0xFF2B2B28),
    };

    final secondaryInk = dark
        ? Color.lerp(accent, Colors.white, 0.25)!
        : Color.lerp(accent, Colors.black, 0.25)!;

    if (state == HeroLinkState.paused) {
      final amber = dark ? const Color(0xFF40321F) : const Color(0xFFFFEBC6);
      return HeroStatusCapsulePalette(
        bgTop: amber,
        bgBottom: amber,
        borderColor: accent.withValues(alpha: .28),
        borderWidth: .7,
        medallionInk: accent,
        titleInk: titleInk,
        secondaryInk: secondaryInk,
      );
    }
    final tintStrength = dark ? .064 : .058;
    final baseTop = dark ? const Color(0xFF1A1E23) : Colors.white;
    final baseBottom = dark ? const Color(0xFF121619) : const Color(0xFFF7FAFC);
    final baseBorder = accent.withValues(alpha: dark ? .16 : .13);

    return HeroStatusCapsulePalette(
      bgTop: Color.lerp(baseTop, accent, tintStrength)!,
      bgBottom: Color.lerp(baseBottom, accent, tintStrength * 0.8)!,
      borderColor: baseBorder,
      borderWidth: 0.7,

      medallionInk: accent,
      titleInk: titleInk,
      secondaryInk: secondaryInk,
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
/// Smoothly animates color, mineral rim, and ink over 420ms without any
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
    if (next == _targetPalette) return;

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (!allowAnimation || reduceMotion) {
      _controller.stop();
      _fromPalette = next;
      _targetPalette = next;
      return;
    }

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
