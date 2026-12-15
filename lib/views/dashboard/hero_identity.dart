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
    final mark = CustomPaint(
      size: Size.square(size),
      painter: _MarkPainter(identity, state),
    );
    if (identity == HeroIdentity.fork) return mark;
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
      child: mark,
    );
  }
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.identity, this.state);
  final HeroIdentity identity;
  final HeroLinkState state;

  void _paintFork(Canvas canvas, Paint dot) {
    final stroke = Paint()
      ..color = const Color(0x9EFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    Path stem() => Path()
      ..moveTo(6.5, 19)
      ..lineTo(11, 19);
    final lower = stem()
      ..cubicTo(19, 19, 17, 27, 24, 27)
      ..lineTo(30, 27);
    canvas.drawPath(lower, stroke);

    final upper = stem();
    if (state == HeroLinkState.active) {
      upper.cubicTo(19, 19, 17, 11, 24, 11);
    } else {
      upper.cubicTo(14, 19, 15, 17.8, 16, 16.5);
      if (state == HeroLinkState.idle) upper.moveTo(23.8, 11);
    }
    if (state == HeroLinkState.active || state == HeroLinkState.idle) {
      upper
        ..lineTo(30, 11)
        ..moveTo(25, 6)
        ..lineTo(30, 11)
        ..lineTo(25, 16);
    }
    canvas.drawPath(upper, stroke..color = Colors.white);
    canvas.drawCircle(const Offset(7, 19), 3.3, dot);
  }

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
    if (identity == HeroIdentity.fork) {
      _paintFork(canvas, dot);
    } else if (identity == HeroIdentity.route) {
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
    final cue = identity == HeroIdentity.fork ? const Offset(27, 11) : center;
    canvas.translate(cue.dx, cue.dy);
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
