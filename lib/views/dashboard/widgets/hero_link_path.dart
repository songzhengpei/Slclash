import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_clash/views/dashboard/hero_identity.dart';
import 'package:flutter/material.dart';

/// An illustration of the confirmed link, independent of traffic samples.
/// Both strands leave the tips of the adjacent fork.
class HeroLinkPath extends StatelessWidget {
  const HeroLinkPath({
    super.key,
    required this.state,
    required this.color,
    this.height = 40,
  });

  final HeroLinkState state;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: HeroSignalMotion(
      state: state,
      builder: (phase) => _LinkPathPainter(state, color, phase),
    ),
  );
}

/// Both studies share the same off-page and reduced motion behaviour.
class HeroSignalMotion extends StatefulWidget {
  const HeroSignalMotion({
    super.key,
    required this.state,
    required this.builder,
  });
  final HeroLinkState state;
  final CustomPainter Function(Animation<double>) builder;
  @override
  State<HeroSignalMotion> createState() => _HeroSignalMotionState();
}

class _HeroSignalMotionState extends State<HeroSignalMotion>
    with SingleTickerProviderStateMixin {
  late final _phase = AnimationController(vsync: this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(covariant HeroSignalMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) _syncMotion();
  }

  void _syncMotion() {
    final period = switch (widget.state) {
      HeroLinkState.idle => 6000,
      HeroLinkState.active => heroSignalCycle.inMilliseconds,
      HeroLinkState.paused => 5200,
      HeroLinkState.changing => 1600,
      HeroLinkState.failed => 0,
    };
    if (period == 0 ||
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _phase.value = 0;
    } else {
      final duration = Duration(milliseconds: period);
      if (!_phase.isAnimating || _phase.duration != duration) {
        _phase.value = 0;
        _phase.duration = duration;
        _phase.repeat();
      }
    }
  }

  @override
  void dispose() {
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        painter: widget.builder(_phase),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _LinkPathPainter extends CustomPainter {
  _LinkPathPainter(this.state, this.ink, this.phase) : super(repaint: phase);

  final HeroLinkState state;
  final Color ink;
  final Animation<double> phase;
  static const _turn = 2 * math.pi;

  Paint _pen(double width, double opacity) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = width
    ..color = ink.withValues(alpha: opacity);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    // Normalise to the mark's 40 dp coordinate space. Its lower exit is
    // muted. The upper exit leads the eye towards the state cue.
    final scale = size.height / 40;
    final end = size.width / scale - 3;
    if (end < 12) return;
    canvas.save();
    canvas.scale(scale);
    final t = phase.value;
    final breath = 0.5 - 0.5 * math.cos(_turn * t);
    switch (state) {
      case HeroLinkState.active:
        _flow(canvas, end, t);
      case HeroLinkState.idle:
        final gap = end * .46;
        final tip = Offset(gap - 6, 20);
        canvas.drawPath(
          Path()
            ..moveTo(-7, 13)
            ..cubicTo(gap * .48, 13, gap * .5, 20, tip.dx - 3, 20),
          _pen(1.65, .85),
        );
        canvas.drawPath(
          Path()
            ..moveTo(-8, 31)
            ..cubicTo(gap * .35, 31, gap * .36, 20, tip.dx - 3, 20),
          _pen(1.25, .33),
        );
        _halo(canvas, tip, 9 + 7 * breath, .12 + .2 * breath);
        canvas.drawCircle(tip, 2.8, _pen(1.5, 1));
        canvas.drawCircle(
          tip,
          4.5 + 3.5 * breath,
          _pen(.85, .08 + .21 * breath),
        );
        // Open terminals never meet, even at the peak of the breath.
        for (double x = gap + 8; x < end; x += 7) {
          canvas.drawCircle(
            Offset(x, 20),
            1.05,
            Paint()
              ..color = ink.withValues(
                alpha: .48 - .30 * (x - gap) / (end - gap),
              ),
          );
        }
      case HeroLinkState.paused:
        final mid = end * .5;
        final lift = 4 + 3 * breath;
        for (final sign in [-1, 1]) {
          final near = mid + sign * math.min(10.0, mid * .48);
          final far = sign < 0 ? 0.0 : end;
          final span = far - near;
          for (final side in [-1, 1]) {
            final origin = sign < 0 ? (side < 0 ? 13.0 : 31.0) : 20.0;
            final crest = 20 + side * lift * 1.4;
            final path = Path()
              ..moveTo(near, 20)
              ..cubicTo(
                near + span * .22,
                20,
                near + span * .32,
                crest,
                near + span * .55,
                crest,
              )
              ..cubicTo(
                near + span * .76,
                crest,
                near + span * .8,
                origin,
                sign < 0 ? -7 : far,
                origin,
              );
            canvas.drawPath(
              path,
              _pen(side < 0 ? 1.65 : 1.25, side < 0 ? .9 : .38),
            );
          }
        }
        _halo(canvas, Offset(mid, 20), 17, .12 + .18 * breath);
        for (final x in [mid - 2.6, mid + 2.6]) {
          canvas.drawLine(Offset(x, 14), Offset(x, 26), _pen(2.8, 1));
        }
      case HeroLinkState.changing:
        for (double x = 0; x < end; x += 6) {
          final wave = (1 + math.cos(_turn * (x / end - t))) * .5;
          canvas.drawCircle(
            Offset(x, 20),
            1 + wave * 1.3,
            Paint()..color = ink.withValues(alpha: .22 + .76 * wave),
          );
        }
      case HeroLinkState.failed:
        final mid = end * .5;
        canvas.drawPath(
          Path()
            ..moveTo(0, 20)
            ..lineTo(mid - 6, 20)
            ..lineTo(mid - 2, 14)
            ..moveTo(mid + 2, 26)
            ..lineTo(mid + 6, 20)
            ..lineTo(end, 20),
          _pen(1.7, .72),
        );
    }
    canvas.restore();
  }

  void _halo(Canvas canvas, Offset center, double radius, double alpha) {
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = ui.Gradient.radial(center, radius, [
          ink.withValues(alpha: alpha),
          ink.withValues(alpha: 0),
        ]),
    );
  }

  void _flow(Canvas canvas, double end, double t) {
    // The two exits settle into a single quiet span. A soft highlight
    // passes through it without moving the geometry or adding a live dot.
    final join = end * .33;
    final finish = Offset(end, 20);
    final upper = Path()
      ..moveTo(-7, 13)
      ..cubicTo(join * .38, 13, join * .52, 20, join, 20)
      ..lineTo(end, 20);
    final lower = Path()
      ..moveTo(-8, 31)
      ..cubicTo(join * .35, 31, join * .52, 20, join, 20);
    canvas.drawPath(lower, _pen(1.45, .38));
    final center = end * (1.6 * t - .3);
    final half = end * .28;
    final glint = Color.lerp(ink, Colors.white, .68)!;
    canvas.drawPath(
      upper,
      _pen(2, 1)
        ..shader = ui.Gradient.linear(
          Offset(center - half, 20),
          Offset(center + half, 20),
          [ink, glint, ink],
          const [0, .5, 1],
        ),
    );
    canvas.drawCircle(finish, 2.8, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_LinkPathPainter old) =>
      state != old.state || ink != old.ink || phase != old.phase;
}
