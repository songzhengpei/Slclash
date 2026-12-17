import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/material.dart';

const bool heroIdentityEnabled =
    uiRenewalEnabled && bool.fromEnvironment('SL_HERO_IDENTITY');

enum HeroLinkState { idle, changing, active, paused, failed }

/// The fork illustrates VPN ownership. It is neither a traffic graph nor a
/// claim about which branch a particular connection is using.
class HeroIdentityMark extends StatelessWidget {
  const HeroIdentityMark({
    super.key,
    required this.state,
    required this.ink,
    required this.height,
  });

  final HeroLinkState state;
  final Color ink;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: CustomPaint(painter: _MarkPainter(state, ink)),
    );
  }
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.state, this.ink);
  final Color ink;
  final HeroLinkState state;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final y = size.height / 2;
    final scale = (w / 175).clamp(.70, 1.05);
    final x = 12 * scale;
    final fork = .29 * w;
    final tip = w - 33 * scale;
    final top = y - 26 * scale;
    final bottom = y + 24 * scale;
    final shadow = Rect.fromLTRB(0, 0, w * 1.16, size.height);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawOval(
      shadow,
      Paint()
        ..shader = RadialGradient(
          colors: [ink.withValues(alpha: .12), ink.withValues(alpha: 0)],
        ).createShader(shadow),
    );
    final stroke = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4 * scale
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final lower = Path()
      ..moveTo(fork, y)
      ..cubicTo(.45 * w, y, .45 * w, bottom, .61 * w, bottom)
      ..lineTo(w + 2, bottom);
    final tail = Rect.fromLTRB(fork, 0, w, size.height);
    canvas.drawPath(
      lower,
      Paint()
        ..shader = LinearGradient(
          colors: [ink.withValues(alpha: .32), ink.withValues(alpha: .12)],
        ).createShader(tail)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 * scale,
    );
    final upper = Path()
      ..moveTo(x, y)
      ..lineTo(fork, y);
    if (state == HeroLinkState.active) {
      upper.cubicTo(.45 * w, y, .45 * w, top, .61 * w, top);
    } else {
      upper.cubicTo(
        .37 * w,
        y,
        .40 * w,
        y - 4 * scale,
        .46 * w,
        y - 14 * scale,
      );
      if (state == HeroLinkState.idle) upper.moveTo(.65 * w, top);
    }
    final arrow = 10 * scale;
    if (state == HeroLinkState.active || state == HeroLinkState.idle) {
      upper
        ..lineTo(tip, top)
        ..moveTo(tip - arrow, top - arrow)
        ..lineTo(tip, top)
        ..lineTo(tip - arrow, top + arrow);
    }
    canvas.drawPath(upper, stroke);
    final dot = Paint()..color = ink;
    canvas.drawCircle(
      Offset(x, y),
      x,
      Paint()..color = ink.withValues(alpha: .12),
    );
    canvas.drawCircle(Offset(x, y), 6.0 * scale, dot);
    canvas.translate(tip - 5 * scale, top);
    canvas.scale(scale);
    switch (state) {
      case HeroLinkState.changing:
        for (final x in [-10.0, 0.0, 10.0]) {
          canvas.drawCircle(Offset(x, 0), 2.6, dot);
        }
      case HeroLinkState.paused:
        for (final x in [-5.0, 5.0]) {
          canvas.drawLine(Offset(x, -9), Offset(x, 9), stroke..strokeWidth = 5);
        }
      case HeroLinkState.failed:
        for (final x in [-7.0, 7.0]) {
          canvas.drawLine(
            Offset(x, -7),
            Offset(-x, 7),
            stroke..strokeWidth = 4,
          );
        }
      case HeroLinkState.active:
      case HeroLinkState.idle:
        break;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MarkPainter oldDelegate) =>
      state != oldDelegate.state || ink != oldDelegate.ink;
}
