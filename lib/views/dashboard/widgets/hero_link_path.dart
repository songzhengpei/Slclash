import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_clash/views/dashboard/hero_identity.dart';
import 'package:flutter/material.dart';

/// Horizontal light path that continues the 06 fork glyph across the hero
/// status strip.
///
/// The path repeats the glyph's own state semantics rather than inventing a
/// second vocabulary: broken while disconnected, continuous while connected,
/// amber-broken while smart-paused, red-broken on failure. A marching dash
/// carries the transient starting/stopping state.
///
/// Only [HeroLinkState.active] runs a travelling pulse, and only while the
/// subtree is allowed to tick — foreground, the current page, and animations
/// enabled — so the dashboard never animates in the background.
class HeroLinkPath extends StatefulWidget {
  const HeroLinkPath({
    super.key,
    required this.state,
    required this.color,
    this.height = 40,
  });

  final HeroLinkState state;
  final Color color;
  final double height;

  /// Round trip of the travelling pulse while connected.
  static const Duration pulsePeriod = Duration(milliseconds: 2400);

  /// Fraction of the box height at which the fork glyph's upper branch ends.
  /// Kept in step with `_MedallionPainter`'s 28-unit geometry so the path
  /// leaves the icon on the same axis instead of floating at the centre.
  static const double glyphTipFraction = 0.327;

  /// Distance from the glyph box's right edge back to the fork tip, as a
  /// fraction of the box. The path is laid out immediately after the icon, so
  /// it starts this far into negative x to emerge from the tip rather than
  /// leaving a visible seam. Requires the path and icon to share a height.
  static const double glyphTipInset = 0.175;

  @override
  State<HeroLinkPath> createState() => _HeroLinkPathState();
}

class _HeroLinkPathState extends State<HeroLinkPath>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: HeroLinkPath.pulsePeriod,
    );
    // Deliberately no _syncPulse() here: it reads MediaQuery and TickerMode,
    // which may not be looked up until didChangeDependencies — called right
    // after initState on the first mount.
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulse();
  }

  @override
  void didUpdateWidget(covariant HeroLinkPath old) {
    super.didUpdateWidget(old);
    _syncPulse();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  void _syncPulse() {
    final shouldRun =
        widget.state == HeroLinkState.active &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (shouldRun) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (context, _) => CustomPaint(
            painter: _LinkPathPainter(
              state: widget.state,
              color: widget.color,
              progress: _pulse.value,
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

class _LinkPathPainter extends CustomPainter {
  const _LinkPathPainter({
    required this.state,
    required this.color,
    required this.progress,
  });

  final HeroLinkState state;
  final Color color;
  final double progress;

  static const double _stroke = 1.7;
  static const double _pulseRadius = 3.2;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final y = size.height * HeroLinkPath.glyphTipFraction;
    final w = size.width;
    if (w <= 0) return;
    // The path is laid out immediately after the icon, so it starts back in
    // negative x to emerge from the fork tip instead of leaving a seam.
    final x0 = -size.height * HeroLinkPath.glyphTipInset;

    switch (state) {
      case HeroLinkState.active:
        _paintConnected(canvas, x0, y, w);
      case HeroLinkState.idle:
        _paintBroken(
          canvas,
          x0,
          y,
          w,
          solid: 0.30,
          resume: 0.36,
          alpha: 0.45,
        );
      case HeroLinkState.paused:
        _paintBroken(
          canvas,
          x0,
          y,
          w,
          solid: 0.26,
          resume: 0.39,
          alpha: 0.50,
        );
      case HeroLinkState.failed:
        _paintBroken(
          canvas,
          x0,
          y,
          w,
          solid: 0.24,
          resume: 0.43,
          alpha: 0.40,
        );
      case HeroLinkState.changing:
        _paintMarching(canvas, x0, y, w);
    }
  }

  /// Continuous rail fading out towards the status word, with a pulse that
  /// travels the full length once per [HeroLinkPath.pulsePeriod].
  void _paintConnected(Canvas canvas, double x0, double y, double w) {
    canvas.drawLine(
      Offset(x0, y),
      Offset(w, y),
      Paint()
        ..strokeWidth = _stroke
        ..strokeCap = StrokeCap.round
        ..shader = ui.Gradient.linear(
          Offset(x0, y),
          Offset(w, y),
          [
            color.withValues(alpha: 0.85),
            color.withValues(alpha: 0.22),
          ],
        ),
    );

    if (progress > 0) {
      canvas.drawCircle(
        Offset(x0 + progress * (w - x0), y),
        _pulseRadius,
        Paint()..color = color,
      );
    }
  }

  /// Solid lead-in, a gap where the glyph itself breaks, then a dashed tail —
  /// the gap position mirrors the fork's own interruption.
  void _paintBroken(
    Canvas canvas,
    double x0,
    double y,
    double w, {
    required double solid,
    required double resume,
    required double alpha,
  }) {
    final span = w - x0;
    canvas.drawLine(
      Offset(x0, y),
      Offset(x0 + span * solid, y),
      Paint()
        ..strokeWidth = _stroke
        ..strokeCap = StrokeCap.round
        ..color = color.withValues(alpha: 0.80),
    );
    _dashed(
      canvas,
      Offset(x0 + span * resume, y),
      Offset(w, y),
      Paint()
        ..strokeWidth = _stroke
        ..strokeCap = StrokeCap.round
        ..color = color.withValues(alpha: alpha),
      on: 3,
      off: 6,
    );
  }

  /// Starting / stopping: a dash pattern that creeps forward with the pulse.
  void _paintMarching(Canvas canvas, double x0, double y, double w) {
    _dashed(
      canvas,
      Offset(x0, y),
      Offset(w, y),
      Paint()
        ..strokeWidth = _stroke
        ..strokeCap = StrokeCap.round
        ..color = color.withValues(alpha: 0.70),
      on: 3,
      off: 6,
      offset: progress * 9,
    );
  }

  void _dashed(
    Canvas canvas,
    Offset from,
    Offset to,
    Paint paint, {
    required double on,
    required double off,
    double offset = 0,
  }) {
    final delta = to - from;
    final total = delta.distance;
    if (total <= 0) return;
    final dir = delta / total;
    final period = on + off;
    var pos = -(offset % period);
    while (pos < total) {
      final start = math.max(0.0, pos);
      final end = math.min(pos + on, total);
      if (end > start) {
        canvas.drawLine(from + dir * start, from + dir * end, paint);
      }
      pos += period;
    }
  }

  @override
  bool shouldRepaint(_LinkPathPainter oldDelegate) =>
      state != oldDelegate.state ||
      color != oldDelegate.color ||
      progress != oldDelegate.progress;
}
