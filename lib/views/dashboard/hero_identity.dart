import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'hero_identity_lab.dart';

enum HeroLinkState { idle, changing, active, paused, failed }

HeroLinkState heroIdentityState({
  required bool active,
  required bool paused,
  required bool failed,
  required bool transitioning,
}) {
  if (paused) return HeroLinkState.paused;
  if (failed) return HeroLinkState.failed;
  if (transitioning) return HeroLinkState.changing;
  return active ? HeroLinkState.active : HeroLinkState.idle;
}

const heroIdentitySecondary = Color(0xF0FFFFFF);

// Keep the hue and find the lightest shade that leaves rounding headroom
// above 4.5:1 for the translucent secondary label, including during a fill.
Color heroIdentityFill(Color surface) {
  bool readable(Color color) {
    final label = Color.alphaBlend(heroIdentitySecondary, color);
    return label.computeLuminance() + 0.05 >=
        4.6 * (color.computeLuminance() + 0.05);
  }

  if (readable(surface)) return surface;
  var low = 0.0;
  var high = 1.0;
  for (var i = 0; i < 8; i++) {
    final mid = (low + high) / 2;
    if (readable(Color.lerp(Colors.black, surface, mid)!)) {
      low = mid;
    } else {
      high = mid;
    }
  }
  return Color.lerp(Colors.black, surface, low)!;
}

class HeroIdentityMark extends StatelessWidget {
  const HeroIdentityMark({
    super.key,
    required this.identity,
    required this.state,
    required this.size,
  }) : assert(identity != HeroIdentity.original);

  final HeroIdentity identity;
  final HeroLinkState state;
  final double size;

  @override
  Widget build(BuildContext context) {
    final orbit = identity == HeroIdentity.orbit;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: orbit ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: orbit ? null : BorderRadius.circular(size * 0.35),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0x36FFFFFF), Color(0x12FFFFFF)],
        ),
        border: Border.all(color: const Color(0x35FFFFFF), width: 0.8),
      ),
      child: CustomPaint(
        size: Size.square(size),
        painter: _MarkPainter(identity, state),
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.identity, this.state);
  final HeroIdentity identity;
  final HeroLinkState state;

  @override
  void paint(Canvas canvas, Size size) {
    const center = Offset(19, 19);
    final active = state == HeroLinkState.active;
    final idle = state == HeroLinkState.idle;
    final pen = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.7
      ..strokeCap = StrokeCap.round;
    final dot = Paint()..color = Colors.white;
    final endpoint = active
        ? dot
        : (Paint()
            ..color = Colors.white
            ..strokeWidth = 1.9
            ..style = PaintingStyle.stroke);
    canvas.save();
    canvas.scale(size.width / 38, size.height / 38);
    if (identity == HeroIdentity.route) {
      final gap = active
          ? 0.0
          : idle
          ? 3.3
          : 6.5;
      // Rotate the same half-turn to keep both bends and terminals identical.
      canvas.save();
      for (var i = 0; i < 2; i++) {
        final path = Path()
          ..moveTo(25, 9.5)
          ..lineTo(13, 9.5)
          ..arcToPoint(
            const Offset(13, 19),
            radius: const Radius.circular(4.75),
            clockwise: false,
          )
          ..lineTo(19 - gap, 19);
        canvas.drawPath(path, pen);
        canvas.drawCircle(const Offset(28, 9.5), active ? 3.3 : 2.5, endpoint);
        canvas.translate(38, 38);
        canvas.rotate(math.pi);
      }
      canvas.restore();
    } else {
      const angle = -math.pi / 4;
      const radius = 11.3;
      final gap = active ? 0.24 : 0.56;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        angle + gap,
        2 * math.pi - 2 * gap,
        false,
        pen,
      );
      canvas.drawCircle(
        center + Offset.fromDirection(angle, radius),
        active ? 3 : 2.2,
        endpoint,
      );
      if (idle || active) {
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: 5.8),
          angle + 0.63,
          2 * math.pi - 1.26,
          false,
          pen..strokeWidth = 2.3,
        );
      }
    }
    pen.strokeWidth = 2.2;
    canvas.translate(center.dx, center.dy);
    switch (state) {
      case HeroLinkState.changing:
        for (final x in [-3.6, 0.0, 3.6]) {
          canvas.drawCircle(Offset(x, 0), 1.2, dot);
        }
      case HeroLinkState.paused:
        for (final x in [-2.1, 2.1]) {
          canvas.drawLine(Offset(x, -3.2), Offset(x, 3.2), pen);
        }
      case HeroLinkState.failed:
        for (final x in [-2.6, 2.6]) {
          canvas.drawLine(Offset(x, -2.6), Offset(-x, 2.6), pen);
        }
      case HeroLinkState.active:
      case HeroLinkState.idle:
        break;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MarkPainter oldDelegate) =>
      identity != oldDelegate.identity || state != oldDelegate.state;
}

class HeroIdentityPattern extends CustomPainter {
  const HeroIdentityPattern(this.identity, this.padding);

  final HeroIdentity identity;
  final EdgeInsets padding;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15;
    // Fade to zero before the labels and pill, even on a reflowed card.
    if (size.isEmpty) return;
    final y = math.min(padding.top / h, 0.45);
    final path = Path();
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (identity == HeroIdentity.route) {
      for (final shift in [0.0, 9.0, 18.0]) {
        path
          ..moveTo(w * 0.42 + shift, h + 3)
          ..cubicTo(
            w * 0.65,
            h - 26 + shift,
            w * 0.75,
            h + shift,
            w * 0.84 + shift,
            h * 0.44,
          )
          ..cubicTo(
            w * 0.91 + shift,
            h * 0.03,
            w * 0.95 + shift,
            12,
            w + 6,
            -6 + shift,
          );
      }
    } else {
      final center = Offset(w * 0.89, h * 1.16);
      for (final scale in [0.64, 0.86, 1.08, 1.3]) {
        path.addOval(
          Rect.fromCircle(
            center: center,
            radius: math.min(h, w * 0.32) * scale,
          ),
        );
      }
    }
    const edge = Color(0x36FFFFFF);
    const clear = Color(0x00FFFFFF);
    pen.shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: const [edge, clear, clear, edge],
      stops: [0, y, 1 - y, 1],
    ).createShader(Offset.zero & size);
    canvas.drawPath(path, pen);
    pen.shader = const LinearGradient(
      colors: [clear, edge],
    ).createShader(Rect.fromLTWH(w - padding.right, 0, padding.right, h));
    canvas.drawPath(path, pen);
    canvas.restore();
  }

  @override
  bool shouldRepaint(HeroIdentityPattern oldDelegate) =>
      identity != oldDelegate.identity || padding != oldDelegate.padding;
}
