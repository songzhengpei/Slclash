import 'dart:math' as math;

import 'package:fl_clash/views/dashboard/hero_identity.dart';
import 'package:flutter/material.dart';

import 'hero_link_path.dart';

enum HeroStatusStyle { path, dots, breath }

/// Keep the connection cue next to its label. The sky follows theme only.
class HeroSignal extends StatelessWidget {
  const HeroSignal({
    super.key,
    required this.state,
    required this.ink,
    required this.label,
    this.breath = false,
    this.skyInk,
    this.labelWidth = 0,
  });
  final HeroLinkState state;
  final Color ink;
  final Widget label;
  final double labelWidth;
  final bool breath;
  final Color? skyInk;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (breath) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox.square(
            dimension: 36,
            child: TickerMode(
              enabled: state != HeroLinkState.paused,
              child: HeroSignalMotion(
                state: state,
                builder: (phase) => _OrbitPainter(state, ink, dark, phase),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Flexible(child: label),
          const SizedBox(width: 5),
        ],
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        HeroSignalMotion(
          state: state,
          builder: (phase) =>
              _SignalPainter(state, ink, dark, labelWidth, phase, skyInk),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 34, right: 46),
          child: Align(alignment: Alignment.centerLeft, child: label),
        ),
      ],
    );
  }
}

class _SignalPainter extends CustomPainter {
  _SignalPainter(
    this.state,
    this.ink,
    this.dark,
    this.labelSpace,
    this.phase,
    this.skyInk,
  ) : super(repaint: phase);
  final HeroLinkState state;
  final Color ink;
  final bool dark;
  final double labelSpace;
  final Color? skyInk;
  final Animation<double> phase;

  // All engraving is local to the badge. The marks are transparent,
  // so their contrast follows the actual strip in either theme.
  static Path _disc(double radius) =>
      Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: radius));
  static final _open = _disc(8.35)
    ..fillType = PathFillType.evenOdd
    ..moveTo(-2.45, -3.95)
    ..lineTo(3.95, 2.45)
    ..arcToPoint(const Offset(2.45, 3.95), radius: const Radius.circular(1.061))
    ..lineTo(-3.95, -2.45)
    ..arcToPoint(
      const Offset(-2.45, -3.95),
      radius: const Radius.circular(1.061),
    )
    ..close();
  static final _connected = _disc(8.35)
    ..fillType = PathFillType.evenOdd
    ..moveTo(-4.6, .52)
    ..arcToPoint(
      const Offset(-3.04, -1.04),
      radius: const Radius.circular(1.104),
    )
    ..lineTo(-1.16, .84)
    ..lineTo(3.04, -3.36)
    ..arcToPoint(const Offset(4.6, -1.8), radius: const Radius.circular(1.104))
    ..lineTo(-.38, 3.18)
    ..quadraticBezierTo(-1.16, 3.96, -1.94, 3.18)
    ..close();
  static final _paused = _disc(8.35)
    ..fillType = PathFillType.evenOdd
    ..addRRect(_bar(-2.25))
    ..addRRect(_bar(2.25));

  static RRect _bar(double x) => RRect.fromRectAndRadius(
    Rect.fromCenter(center: Offset(x, 0), width: 2.3, height: 8.2),
    const Radius.circular(.8),
  );

  static final _rim = _disc(7.14)
    ..fillType = PathFillType.evenOdd
    ..addOval(Rect.fromCircle(center: Offset.zero, radius: 6.56));

  // A shallow diagonal facet and a fine inner ring, with no drop shadow.
  static final _facet = {
    for (final shape in [_open, _connected, _paused])
      shape: Path.combine(
        PathOperation.intersect,
        shape,
        Path()
          ..moveTo(-9, 5)
          ..lineTo(9, -5)
          ..lineTo(9, -9)
          ..lineTo(-9, -9)
          ..close(),
      ),
  };

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final t = phase.value;
    final breath = .5 - .5 * math.cos(t * 2 * math.pi);
    final active = state == HeroLinkState.active;
    final idle = state == HeroLinkState.idle;
    final changing = state == HeroLinkState.changing;
    final center = Offset(19, cy);
    final fill = Paint()..color = ink;
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2
      ..color = ink;
    final badge = switch (state) {
      HeroLinkState.idle => _open,
      HeroLinkState.active => _connected,
      HeroLinkState.paused => _paused,
      _ => null,
    };
    if (badge != null) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.drawPath(badge, fill);
      canvas.drawPath(
        _facet[badge]!,
        Paint()..color = Colors.white.withValues(alpha: dark ? .18 : .14),
      );
      canvas.drawPath(
        _rim,
        Paint()
          ..color = (dark ? Colors.black : Colors.white).withValues(
            alpha: dark ? .38 : .52,
          ),
      );
      canvas.restore();
    } else if (changing) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: 5),
        t * 2 * math.pi,
        4.4,
        false,
        pen,
      );
    } else {
      canvas.drawLine(
        center + const Offset(0, -5),
        center + const Offset(0, 1),
        pen,
      );
      canvas.drawCircle(center + const Offset(0, 5), 1.3, fill);
    }

    // A small field of fixed points catches a single passing highlight.
    // No data is sampled and no points change height.
    // Bias the optical centre only slightly towards the small sky glyph.
    // Preserve it across short labels, narrowing the field for longer ones.
    final left = 34 + labelSpace + 8;
    final right = size.width - 42;
    final middle = math.max(
      size.width * .54,
      left + math.min(36.0, (right - left) / 2),
    );
    final half = math.min(84.0, math.min(middle - left, right - middle));
    final steps = (half / 6).floor();
    final start = middle - steps * 6;
    final count = steps < 3 ? 0 : steps * 2;
    final pass =
        (t * heroSignalCycle.inMilliseconds / heroSweepDuration.inMilliseconds)
            .clamp(0.0, 1.0);
    // A gently tilted reflection crosses the fixed lattice. Widen its
    // shoulders for visibility without magnifying or displacing any dot.
    final sweep = 1.7 * (active ? pass : t) - .35;
    final pulse = .5 - .5 * math.cos(t * 4 * math.pi);
    for (int i = 1; i < count; i++) {
      final x = i / count;
      final edge = math.sin(x * math.pi);
      final envelope = math.min(1.0, edge * 1.75);
      for (int j = -2; j <= 2; j++) {
        if (idle && (i + j).isOdd) continue;
        final row = j.abs();
        final weight = switch (state) {
          HeroLinkState.idle => .08 + .43 * breath,
          HeroLinkState.paused =>
            math.max(0.0, 1 - ((x - .5).abs() - .13).abs() * 5) *
                (.24 + .56 * pulse),
          HeroLinkState.failed => .0,
          HeroLinkState.changing => math.max(0.0, 1 - (x - sweep).abs() * 3.6),
          HeroLinkState.active => _reflection(x + j * .021 - sweep),
        };
        final base = (dark ? .29 : .25) * edge * (1 - row * .27);
        final strength = weight * envelope * (1 - row * .17);
        fill.color = ink.withValues(alpha: base + (.98 - base) * strength);
        canvas.drawCircle(
          Offset(start + 6 * i, cy + 6 * j),
          1.32 - .12 * row,
          fill,
        );
      }
    }
    final sky = Offset(size.width - 23, cy);
    _drawSky(canvas, sky, dark, tint: skyInk);
  }

  static double _reflection(double distance) {
    final u = (1 - distance.abs() / .3).clamp(0.0, 1.0);
    final soft = u * u * (3 - 2 * u);
    return soft * (.6 + .4 * soft * soft);
  }

  @override
  bool shouldRepaint(_SignalPainter old) =>
      state != old.state ||
      ink != old.ink ||
      dark != old.dark ||
      skyInk != old.skyInk ||
      labelSpace != old.labelSpace ||
      phase != old.phase;
}

void _drawSky(Canvas canvas, Offset sky, bool dark, {Color? tint}) {
  final fill = Paint();
  final pen = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;
  final sun =
      tint ?? (dark ? const Color(0xFFDBE6FF) : const Color(0xFFD49A42));
  fill.color = sun;
  if (dark) {
    final moon = Path()..addOval(Rect.fromCircle(center: sky, radius: 7));
    final shade = Path()
      ..addOval(
        Rect.fromCircle(center: sky + const Offset(3.4, -2.7), radius: 6.4),
      );
    canvas.drawPath(Path.combine(PathOperation.difference, moon, shade), fill);
    canvas.drawCircle(sky + const Offset(5, -4), 1.15, fill);
  } else {
    canvas.drawCircle(sky, 4.2, fill);
    pen
      ..color = sun
      ..strokeWidth = 1.55;
    for (int i = 0; i < 8; i++) {
      final ray = Offset.fromDirection(i * math.pi / 4);
      canvas.drawLine(sky + ray * 6.4, sky + ray * 8.1, pen);
    }
  }
}

class _OrbitPainter extends CustomPainter {
  _OrbitPainter(this.state, this.ink, this.dark, this.phase)
    : super(repaint: phase);
  final HeroLinkState state;
  final Color ink;
  final bool dark;
  final Animation<double> phase;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final angle = phase.value * math.pi * 2;
    final breath = (1 - math.cos(angle)) * .5;
    final active = state == HeroLinkState.active;
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.5
      ..color = ink;
    final radius = 12.0 + (active ? 1.35 * breath : 0);
    final ring = Rect.fromCircle(center: center, radius: radius);
    if (active) {
      canvas.drawCircle(
        center,
        14 + 2 * breath,
        Paint()..color = ink.withValues(alpha: .08 + .08 * breath),
      );
      canvas.drawCircle(
        center,
        radius,
        pen..color = ink.withValues(alpha: .7 + .3 * breath),
      );
    } else if (state == HeroLinkState.idle) {
      pen.color = ink.withValues(alpha: .45 + .25 * breath);
      for (int i = 0; i < 12; i++) {
        canvas.drawArc(ring, i * math.pi / 6, .24, false, pen);
      }
    } else if (state == HeroLinkState.paused) {
      canvas.drawArc(ring, math.pi / 2 + .53, 2 * math.pi - 1.06, false, pen);
      for (final x in [-2.2, 2.2]) {
        canvas.drawLine(
          center + Offset(x, 8.5),
          center + Offset(x, 14),
          pen..strokeWidth = 2.3,
        );
      }
    } else if (state == HeroLinkState.changing) {
      canvas.drawArc(ring, angle, 4.2, false, pen);
    } else {
      canvas.drawCircle(center, radius, pen);
      canvas.drawLine(
        center + const Offset(0, -5),
        center + const Offset(0, 1),
        pen..strokeWidth = 2.2,
      );
      canvas.drawCircle(center + const Offset(0, 5), 1.3, Paint()..color = ink);
      return;
    }
    canvas.save();
    canvas.translate(
      center.dx,
      center.dy - (state == HeroLinkState.paused ? 1.3 : 0),
    );
    canvas.scale(state == HeroLinkState.paused ? .73 : .85);
    _drawSky(canvas, Offset.zero, dark);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OrbitPainter old) =>
      old.state != state ||
      old.ink != ink ||
      old.phase != phase ||
      old.dark != dark;
}
