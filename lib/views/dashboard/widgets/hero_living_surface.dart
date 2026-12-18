import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_clash/views/dashboard/hero_identity.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';

/// Immutable architectural ceramic palette for one state of [HeroLivingSurface].
@immutable
class HeroLivingPalette {
  const HeroLivingPalette({
    required this.baseTop,
    required this.baseMid,
    required this.baseBottom,
    required this.borderTop,
    required this.borderMid,
    required this.borderBottom,
    required this.topInnerSheen,
    required this.shadowColor,
    required this.ambientShadowColor,
  });

  final Color baseTop;
  final Color baseMid;
  final Color baseBottom;
  final Color borderTop;
  final Color borderMid;
  final Color borderBottom;
  final Color topInnerSheen;
  final Color shadowColor;
  final Color ambientShadowColor;

  static HeroLivingPalette resolve({
    required HeroLinkState state,
    required Brightness brightness,
    required SurgeTheme surge,
    required ColorScheme scheme,
  }) {
    final dark = brightness == Brightness.dark;
    if (dark) {
      final shadowColor = Colors.black.withValues(alpha: 0.36);
      final ambientShadowColor = Colors.black.withValues(alpha: 0.18);
      return switch (state) {
        HeroLinkState.active => HeroLivingPalette(
          baseTop: const Color(0xFF1D2E28),
          baseMid: const Color(0xFF20201F),
          baseBottom: const Color(0xFF1B1C1B),
          borderTop: const Color(0xFF9DEFD0).withValues(alpha: 0.20),
          borderMid: Colors.white.withValues(alpha: 0.075),
          borderBottom: Colors.white.withValues(alpha: 0.035),
          topInnerSheen: const Color(0xFF7BE6C3).withValues(alpha: 0.08),
          shadowColor: shadowColor,
          ambientShadowColor: ambientShadowColor,
        ),
        HeroLinkState.paused => HeroLivingPalette(
          baseTop: const Color(0xFF2F261B),
          baseMid: const Color(0xFF20201F),
          baseBottom: const Color(0xFF1C1B1A),
          borderTop: const Color(0xFFF7D59C).withValues(alpha: 0.20),
          borderMid: Colors.white.withValues(alpha: 0.075),
          borderBottom: Colors.white.withValues(alpha: 0.035),
          topInnerSheen: const Color(0xFFF6C97D).withValues(alpha: 0.08),
          shadowColor: shadowColor,
          ambientShadowColor: ambientShadowColor,
        ),
        HeroLinkState.failed => HeroLivingPalette(
          baseTop: const Color(0xFF301D1D),
          baseMid: const Color(0xFF20201F),
          baseBottom: const Color(0xFF1C1B1B),
          borderTop: const Color(0xFFFFA59E).withValues(alpha: 0.20),
          borderMid: Colors.white.withValues(alpha: 0.075),
          borderBottom: Colors.white.withValues(alpha: 0.035),
          topInnerSheen: const Color(0xFFFF8A80).withValues(alpha: 0.07),
          shadowColor: shadowColor,
          ambientShadowColor: ambientShadowColor,
        ),
        HeroLinkState.idle || HeroLinkState.changing => HeroLivingPalette(
          baseTop: const Color(0xFF272726),
          baseMid: const Color(0xFF20201F),
          baseBottom: const Color(0xFF1B1B1A),
          borderTop: const Color(0xFFE6E8EC).withValues(alpha: 0.16),
          borderMid: Colors.white.withValues(alpha: 0.075),
          borderBottom: Colors.white.withValues(alpha: 0.035),
          topInnerSheen: Colors.white.withValues(alpha: 0.07),
          shadowColor: shadowColor,
          ambientShadowColor: ambientShadowColor,
        ),
      };
    }

    final shadowColor = Colors.black.withValues(alpha: 0.055);
    final ambientShadowColor = Colors.black.withValues(alpha: 0.032);
    const neutralBorder = Color(0xFFD9D8D2);
    return switch (state) {
      HeroLinkState.active => HeroLivingPalette(
        baseTop: Color.lerp(
          const Color(0xFFFFFFFF),
          const Color(0xFFD7F2E7),
          0.35,
        )!,
        baseMid: const Color(0xFFFCFCFA),
        baseBottom: const Color(0xFFF4F5F2),
        borderTop: Color.lerp(
          neutralBorder,
          const Color(0xFF258A65),
          0.22,
        )!.withValues(alpha: 0.78),
        borderMid: Color.lerp(
          neutralBorder,
          const Color(0xFF258A65),
          0.22,
        )!.withValues(alpha: 0.78),
        borderBottom: const Color(0xFFC8CCC9).withValues(alpha: 0.80),
        topInnerSheen: Colors.white.withValues(alpha: 0.92),
        shadowColor: shadowColor,
        ambientShadowColor: ambientShadowColor,
      ),
      HeroLinkState.paused => HeroLivingPalette(
        baseTop: Color.lerp(
          const Color(0xFFFFFFFF),
          const Color(0xFFFCECD0),
          0.36,
        )!,
        baseMid: const Color(0xFFFCFCFA),
        baseBottom: const Color(0xFFF5F4F0),
        borderTop: Color.lerp(
          neutralBorder,
          const Color(0xFFC97D1A),
          0.22,
        )!.withValues(alpha: 0.78),
        borderMid: Color.lerp(
          neutralBorder,
          const Color(0xFFC97D1A),
          0.22,
        )!.withValues(alpha: 0.78),
        borderBottom: const Color(0xFFCEC9BF).withValues(alpha: 0.80),
        topInnerSheen: Colors.white.withValues(alpha: 0.92),
        shadowColor: shadowColor,
        ambientShadowColor: ambientShadowColor,
      ),
      HeroLinkState.failed => HeroLivingPalette(
        baseTop: Color.lerp(
          const Color(0xFFFFFFFF),
          const Color(0xFFFBE0E0),
          0.35,
        )!,
        baseMid: const Color(0xFFFCFCFA),
        baseBottom: const Color(0xFFF5F2F2),
        borderTop: Color.lerp(
          neutralBorder,
          const Color(0xFFC9362B),
          0.20,
        )!.withValues(alpha: 0.78),
        borderMid: Color.lerp(
          neutralBorder,
          const Color(0xFFC9362B),
          0.20,
        )!.withValues(alpha: 0.78),
        borderBottom: const Color(0xFFCEC6C6).withValues(alpha: 0.80),
        topInnerSheen: Colors.white.withValues(alpha: 0.90),
        shadowColor: shadowColor,
        ambientShadowColor: ambientShadowColor,
      ),
      HeroLinkState.idle || HeroLinkState.changing => HeroLivingPalette(
        baseTop: const Color(0xFFFFFFFF),
        baseMid: const Color(0xFFFCFCFA),
        baseBottom: const Color(0xFFF4F3EE),
        borderTop: neutralBorder.withValues(alpha: 0.78),
        borderMid: neutralBorder.withValues(alpha: 0.78),
        borderBottom: const Color(0xFFC8C7C0).withValues(alpha: 0.82),
        topInnerSheen: Colors.white.withValues(alpha: 0.90),
        shadowColor: shadowColor,
        ambientShadowColor: ambientShadowColor,
      ),
    };
  }

  static HeroLivingPalette lerp(
    HeroLivingPalette a,
    HeroLivingPalette b,
    double t,
  ) {
    return HeroLivingPalette(
      baseTop: Color.lerp(a.baseTop, b.baseTop, t)!,
      baseMid: Color.lerp(a.baseMid, b.baseMid, t)!,
      baseBottom: Color.lerp(a.baseBottom, b.baseBottom, t)!,
      borderTop: Color.lerp(a.borderTop, b.borderTop, t)!,
      borderMid: Color.lerp(a.borderMid, b.borderMid, t)!,
      borderBottom: Color.lerp(a.borderBottom, b.borderBottom, t)!,
      topInnerSheen: Color.lerp(a.topInnerSheen, b.topInnerSheen, t)!,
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
            baseTop == other.baseTop &&
            baseMid == other.baseMid &&
            baseBottom == other.baseBottom &&
            borderTop == other.borderTop &&
            borderMid == other.borderMid &&
            borderBottom == other.borderBottom &&
            topInnerSheen == other.topInnerSheen &&
            shadowColor == other.shadowColor &&
            ambientShadowColor == other.ambientShadowColor;
  }

  @override
  int get hashCode => Object.hash(
    baseTop,
    baseMid,
    baseBottom,
    borderTop,
    borderMid,
    borderBottom,
    topInnerSheen,
    shadowColor,
    ambientShadowColor,
  );
}

/// Calm sculpted architectural ceramic outer canvas for the dashboard Hero
/// card.
///
/// Renders a vertical ceramic surface gradient with a subtle state-aware top
/// atmospheric whisper, a 0.75 dp top-to-bottom specular bevel rim, and a soft
/// contact shadow — never a muddy full-card gradient or [BackdropFilter].
class HeroLivingSurface extends StatefulWidget {
  const HeroLivingSurface({
    super.key,
    required this.state,
    required this.child,
    this.borderRadius = 22,
    this.padding = EdgeInsets.zero,
    this.constraints,
  });

  final HeroLinkState state;
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final BoxConstraints? constraints;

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
    with SingleTickerProviderStateMixin {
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
    _syncPalette(allowAnimation: _targetPalette != null);
  }

  @override
  void didUpdateWidget(covariant HeroLivingSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncPalette(allowAnimation: true);
  }

  @override
  void dispose() {
    _transitionController.removeStatusListener(_onTransitionStatus);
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
  const _CeramicSurfacePainter({
    required this.palette,
    required this.borderRadius,
  });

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

    // 2. Crisp inner top specular glint just inside the outer bevel rim.
    const sheenWidth = 0.75;
    final innerShape = RRect.fromRectAndRadius(
      rect.deflate(sheenWidth * 1.5),
      Radius.circular(math.max(0, borderRadius - sheenWidth * 1.5)),
    ).scaleRadii();
    canvas.drawRRect(
      innerShape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = sheenWidth
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          Offset(rect.center.dx, size.height * 0.24),
          [palette.topInnerSheen, palette.topInnerSheen.withValues(alpha: 0)],
        ),
    );

    // 3. Crisp 0.75 dp top-to-bottom specular bevel rim.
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
    required this.topSheen,
    required this.sheenWidth,
    required this.medallionInk,
    required this.titleInk,
    required this.secondaryInk,
    required this.liveDotColor,
    required this.liveDotGlow,
  });

  final Color bgTop;
  final Color bgBottom;
  final Color borderColor;
  final double borderWidth;
  final Color topSheen;
  final double sheenWidth;
  final Color medallionInk;
  final Color titleInk;
  final Color secondaryInk;
  final Color liveDotColor;
  final Color liveDotGlow;

  /// Resolves the strip palette for [state].
  ///
  /// The surface stays neutral in every state — only a whisper of the accent is
  /// mixed into the mineral base so the state reads at a glance without ever
  /// becoming a colour block that floods the card. Colour lives in exactly
  /// three places: the glyph, the light path and the status word.
  static HeroStatusCapsulePalette resolve({
    required HeroLinkState state,
    required Brightness brightness,
    required SurgeTheme surge,
  }) {
    final dark = brightness == Brightness.dark;

    final accent = switch (state) {
      HeroLinkState.active => surge.semantic.state.heroLink,
      HeroLinkState.paused => dark
          ? const Color(0xFFF6B856)
          : const Color(0xFFB06E12),
      HeroLinkState.failed => dark
          ? const Color(0xFFFF7A70)
          : const Color(0xFFB82E24),
      HeroLinkState.idle || HeroLinkState.changing => dark
          ? const Color(0xFFAEAEA8)
          : const Color(0xFF5C5C56),
    };

    final titleInk = switch (state) {
      HeroLinkState.active => dark
          ? const Color(0xFFEAFFF6)
          // Derived from the accent so the blue-white and grey-black presets
          // each get their own hue, and darkened enough to clear 7:1 against
          // the neutral strip.
          : Color.lerp(accent, Colors.black, 0.40)!,
      HeroLinkState.paused => dark
          ? const Color(0xFFFFF5E6)
          : const Color(0xFF6B3A07),
      HeroLinkState.failed => dark
          ? const Color(0xFFFFEAEA)
          : const Color(0xFF7A1C17),
      HeroLinkState.idle || HeroLinkState.changing => dark
          ? const Color(0xFFEAEAE6)
          : const Color(0xFF2B2B28),
    };

    final secondaryInk = dark
        ? Color.lerp(accent, Colors.white, 0.25)!
        : Color.lerp(accent, Colors.black, 0.25)!;

    final neutral =
        state == HeroLinkState.idle || state == HeroLinkState.changing;
    final tintStrength = neutral ? 0.0 : 0.05;
    final baseTop = dark ? const Color(0xFF2D2E30) : const Color(0xFFF2F1EC);
    final baseBottom = dark
        ? const Color(0xFF262729)
        : const Color(0xFFEBEAE3);
    final baseBorder = dark
        ? Colors.white.withValues(alpha: 0.10)
        : const Color(0xFFD5D4CE);
    final live = state == HeroLinkState.active;

    return HeroStatusCapsulePalette(
      bgTop: Color.lerp(baseTop, accent, tintStrength)!,
      bgBottom: Color.lerp(baseBottom, accent, tintStrength * 0.8)!,
      borderColor: Color.lerp(baseBorder, accent, tintStrength * 2)!,
      borderWidth: 0.7,
      topSheen: dark
          ? Colors.white.withValues(alpha: 0.12)
          : Colors.white.withValues(alpha: 0.85),
      sheenWidth: 0.7,
      medallionInk: accent,
      titleInk: titleInk,
      secondaryInk: secondaryInk,
      liveDotColor: live ? accent : const Color(0x00000000),
      liveDotGlow: live
          ? accent.withValues(alpha: 0.35)
          : const Color(0x00000000),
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
      topSheen: Color.lerp(a.topSheen, b.topSheen, t)!,
      sheenWidth: ui.lerpDouble(a.sheenWidth, b.sheenWidth, t)!,
      medallionInk: Color.lerp(a.medallionInk, b.medallionInk, t)!,
      titleInk: Color.lerp(a.titleInk, b.titleInk, t)!,
      secondaryInk: Color.lerp(a.secondaryInk, b.secondaryInk, t)!,
      liveDotColor: Color.lerp(a.liveDotColor, b.liveDotColor, t)!,
      liveDotGlow: Color.lerp(a.liveDotGlow, b.liveDotGlow, t)!,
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
            topSheen == other.topSheen &&
            sheenWidth == other.sheenWidth &&
            medallionInk == other.medallionInk &&
            titleInk == other.titleInk &&
            secondaryInk == other.secondaryInk &&
            liveDotColor == other.liveDotColor &&
            liveDotGlow == other.liveDotGlow;
  }

  @override
  int get hashCode => Object.hash(
    bgTop,
    bgBottom,
    borderColor,
    borderWidth,
    topSheen,
    sheenWidth,
    medallionInk,
    titleInk,
    secondaryInk,
    liveDotColor,
    liveDotGlow,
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
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          [palette.bgTop, palette.bgBottom],
        ),
    );

    // 2. Crisp top specular sheen just inside the mineral border.
    final sheenInset = palette.borderWidth + palette.sheenWidth * 0.5;
    final sheenRRect = RRect.fromRectAndRadius(
      rect.deflate(sheenInset),
      Radius.circular(math.max(0, borderRadius - sheenInset)),
    ).scaleRadii();
    canvas.drawRRect(
      sheenRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = palette.sheenWidth
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          Offset(rect.center.dx, size.height * 0.42),
          [palette.topSheen, palette.topSheen.withValues(alpha: 0)],
        ),
    );

    // 3. Crisp mineral border rim.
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
