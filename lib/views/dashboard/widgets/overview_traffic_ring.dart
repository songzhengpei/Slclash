import 'dart:math' as math;

import 'package:flutter/material.dart';

class OverviewTrafficRing extends StatelessWidget {
  const OverviewTrafficRing({
    super.key,
    required this.up,
    required this.down,
    required this.connected,
    required this.uploadColor,
    required this.downloadColor,
    this.animate = true,
  });

  static const strokeWidth = 8.8;

  final num up;
  final num down;
  final bool connected;
  final Color uploadColor;
  final Color downloadColor;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final sent = up.isFinite && up > 0 ? up.toDouble() : 0.0;
    final received = down.isFinite && down > 0 ? down.toDouble() : 0.0;
    final share = !connected || (sent == 0 && received == 0)
        ? null
        : sent / (sent + received);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final track = dark ? const Color(0x36FFFFFF) : const Color(0x26000000);

    Widget ring(double? ratio, double reveal) => CustomPaint(
      size: const Size.square(78),
      painter: _RingPainter(ratio, uploadColor, downloadColor, track, reveal),
    );

    if (!animate ||
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      return ring(share, 1);
    }
    // The outer tween changes only when data becomes available. The inner
    // one mounts at the actual first ratio and is discarded on stop.
    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: share == null ? 0 : 1),
        duration: share == null
            ? Duration.zero
            : const Duration(milliseconds: 460),
        curve: Curves.easeInOut,
        builder: (_, reveal, _) => share == null
            ? ring(null, 0)
            : TweenAnimationBuilder<double>(
                tween: Tween(end: share),
                duration: const Duration(milliseconds: 360),
                curve: Curves.easeInOut,
                builder: (_, value, _) => ring(value, reveal),
              ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(
    this.share,
    this.upload,
    this.download,
    this.track,
    this.reveal,
  );

  final double? share;
  final Color upload;
  final Color download;
  final Color track;
  final double reveal;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = size.center(Offset.zero);
    final outer = size.shortestSide / 2;
    final width = math.min(OverviewTrafficRing.strokeWidth, outer / 3);
    final inner = outer - width;
    final radius = outer - width / 2;
    final bounds = Rect.fromCircle(center: center, radius: outer);
    Color tint(Color color) => reveal == 1
        ? color
        : Color.alphaBlend(color.withValues(alpha: color.a * reveal), track);
    Paint ink(Color color) => Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          tint(Color.lerp(color, Colors.white, .10)!),
          tint(color),
          tint(Color.lerp(color, Colors.black, .065)!),
        ],
      ).createShader(bounds);

    final ratio = reveal == 0 ? null : share;
    if (ratio == null || ratio == 0 || ratio == 1) {
      final paint = ratio == null
          ? (Paint()..color = track)
          : ink(ratio == 1 ? upload : download);
      canvas.drawCircle(
        center,
        radius,
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = width,
      );
      return;
    }

    // Allocate visible arc lengths first. Round corners inside each sector
    // so a tiny measurement cannot acquire a full stroke-width cap.
    const turn = 2 * math.pi;
    final small = math.min(ratio, 1 - ratio) * turn;
    final gap = math.min(3.2 / radius, small * .45) * reveal;
    final available = turn - 2 * gap;
    final start = -math.pi / 2 + gap / 2;
    final sweep = available * ratio;
    void sector(double angle, double span, Color color) {
      final end = angle + span;
      final corner = math.min(width * .48, span * inner * .26) * reveal;
      final outside = corner / outer;
      final inside = corner / inner;
      Offset at(double r, double a) => center + Offset.fromDirection(a, r);
      final path = Path();
      void round(Offset control, Offset to) =>
          path.quadraticBezierTo(control.dx, control.dy, to.dx, to.dy);
      path.arcTo(bounds, angle + outside, span - 2 * outside, true);
      round(at(outer, end), at(outer - corner, end));
      final edge = at(inner + corner, end);
      path.lineTo(edge.dx, edge.dy);
      round(at(inner, end), at(inner, end - inside));
      path.arcTo(bounds.deflate(width), end - inside, 2 * inside - span, false);
      round(at(inner, angle), at(inner + corner, angle));
      final tip = at(outer - corner, angle);
      path.lineTo(tip.dx, tip.dy);
      round(at(outer, angle), at(outer, angle + outside));
      path.close();
      canvas.drawPath(path, ink(color));
    }

    sector(start, sweep, upload);
    sector(start + sweep + gap, available - sweep, download);
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      share != oldDelegate.share ||
      reveal != oldDelegate.reveal ||
      upload != oldDelegate.upload ||
      download != oldDelegate.download ||
      track != oldDelegate.track;
}
