import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'surge_glass.dart';
import 'surge_theme_extension.dart';

/// A quiet, translucent surface for controls over the dashboard card.
class DashboardFrostedSurface extends StatelessWidget {
  const DashboardFrostedSurface({
    super.key,
    required this.radius,
    required this.base,
    required this.track,
    required this.child,
    this.glass04 = SurgeGlass.enabled,
  });

  final BorderRadius radius;
  final Color base;
  final bool track;
  final Widget child;
  final bool glass04;

  LinearGradient _legacyGradient(ColorScheme scheme, bool dark) {
    // A cool ambient reflection picks up just a little of the theme hue.
    // Keep the slider bed slightly quieter than the information row.
    final ambient = Color.lerp(scheme.primary, const Color(0xFF9FC7F2), .68)!;
    final mist = Color.lerp(base, ambient, dark ? .035 : .075)!;
    final opacity = track ? (dark ? .52 : .68) : (dark ? .64 : .63);
    Color tint(Color light, double amount) =>
        Color.lerp(mist, light, amount)!.withValues(alpha: opacity);

    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      stops: const [0, .23, .61, .91, 1],
      colors: [
        tint(ambient, .025),
        tint(Colors.white, dark ? .025 : .32),
        tint(scheme.primary, .018),
        tint(ambient, .035),
        tint(Colors.white, dark ? .013 : .18),
      ],
    );
  }

  LinearGradient _neutralGradient(BuildContext context, bool dark) {
    // Cancel the card's chroma after source-over blending, while retaining
    // actual translucency and the card's gentle variation in luminance.
    final card = SurgeTheme.of(context).card;
    final neutral = SurgeGlass.neutral(card).r;
    final alpha = SurgeGlass.controlTint(dark);
    final ratio = (1 - alpha) / alpha;
    final fill = Color.lerp(
      SurgeGlass.neutral(base),
      dark ? Colors.white : Colors.black,
      .022,
    )!;
    Color stop(double light) {
      final gray = Color.lerp(fill, Colors.white, light)!.r;
      double adjust(double channel) =>
          (gray + (neutral - channel) * ratio).clamp(0.0, 1.0);
      return Color.from(
        alpha: alpha,
        red: adjust(card.r),
        green: adjust(card.g),
        blue: adjust(card.b),
      );
    }

    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      stops: const [0, .23, .61, .91, 1],
      colors: [
        stop(0),
        stop(dark ? .025 : .24),
        stop(0),
        stop(0),
        stop(dark ? .013 : .14),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(
          width: .5,
          color: (dark ? Colors.white : Colors.black).withValues(
            alpha: dark ? .072 : .062,
          ),
        ),
        gradient: glass04
            ? _neutralGradient(context, dark)
            : _legacyGradient(scheme, dark),
      ),
      child: CustomPaint(
        painter: _FrostedFinish(radius, dark, track && !glass04),
        child: child,
      ),
    );
  }
}

class _FrostedFinish extends CustomPainter {
  const _FrostedFinish(this.radius, this.dark, this.track);

  final BorderRadius radius;
  final bool dark;
  final bool track;

  // Scale in local coordinates so a very wide row still reflects light
  // across its height. Keep the two soft reflections inside the existing rim.
  void _diffuse(Canvas canvas, Size size, RRect plate) {
    void reflection(double x, double y, double opacity) {
      final paint = Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          1,
          [
            Colors.white.withValues(alpha: opacity),
            Colors.white.withValues(alpha: opacity * .54),
            Colors.white.withValues(alpha: 0),
          ],
          const [0, .48, 1],
        );
      canvas.save();
      canvas.translate(size.width * x, size.height * y);
      canvas.rotate(-.04);
      canvas.scale(size.width * .54, size.height * 1.2);
      canvas.drawCircle(Offset.zero, 1, paint);
      canvas.restore();
    }

    canvas.save();
    canvas.clipRRect(plate);
    reflection(.265, -.1, dark ? .049 : .54);
    reflection(.89, 1.15, dark ? .013 : .14);
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.shortestSide <= 2) return;
    final plate = radius.toRRect(Offset.zero & size).scaleRadii().deflate(.8);
    if (!track) _diffuse(canvas, size, plate);
    // Project the reflection across both axes independently of aspect ratio.
    // The two highlights wrap around opposite ends and fade between them.
    final slope = Offset(.56 / size.width, .44 / size.height);
    final light = (dark ? .18 : .82) * (track ? .78 : 1);
    Color gleam(double amount) =>
        Colors.white.withValues(alpha: light * amount);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8
      ..shader = ui.Gradient.linear(
        Offset.zero,
        slope / slope.distanceSquared,
        [
          gleam(.35),
          gleam(1),
          gleam(.2),
          gleam(0),
          gleam(0),
          gleam(.56),
          gleam(.12),
        ],
        const [0, .09, .24, .34, .68, .89, 1],
      );
    canvas.drawRRect(plate, paint);
  }

  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_FrostedFinish oldDelegate) =>
      radius != oldDelegate.radius ||
      dark != oldDelegate.dark ||
      track != oldDelegate.track;
}
