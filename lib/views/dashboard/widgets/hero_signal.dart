import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_clash/views/dashboard/hero_identity.dart';
import 'package:fl_clash/widgets/surge/surge_tokens.dart';
import 'package:flutter/material.dart';

import 'hero_link_path.dart';

const _iconInset = 19.0;
const _iconRadius = 8.5;
const _labelStart = 34.0;
const _minTrackWidth = 52.0;
const _stroke = 1.75;

/// The star trail fits between the measured label and the sky glyph.
class HeroSignal extends StatefulWidget {
  const HeroSignal({
    super.key,
    required this.state,
    required this.ink,
    required this.label,
    this.skyInk,
    this.labelWidth = 0,
  });

  final HeroLinkState state;
  final Color ink;
  final Widget label;
  final double labelWidth;
  final Color? skyInk;

  @override
  State<HeroSignal> createState() => _HeroSignalState();
}

class _HeroSignalState extends State<HeroSignal>
    with SingleTickerProviderStateMixin {
  // Mounting an already active session must not replay its confirmation.
  late final _confirmation = AnimationController(
    vsync: this,
    duration: SurgeDurations.slide,
    value: 1,
  );

  bool get _motion =>
      !MediaQuery.disableAnimationsOf(context) &&
      TickerMode.valuesOf(context).enabled;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_motion) _confirmation.value = 1;
  }

  @override
  void didUpdateWidget(HeroSignal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state == widget.state) return;
    if (widget.state == HeroLinkState.active && _motion) {
      _confirmation.forward(from: 0);
    } else {
      _confirmation.value = 1;
    }
  }

  @override
  void dispose() {
    _confirmation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final rightStart = width - _iconInset - _iconRadius;
        final labelEnd = math.max(_labelStart, rightStart - 8);
        final leftEnd = math.min(_labelStart + widget.labelWidth, labelEnd);
        final gap = Rect.fromLTRB(
          leftEnd,
          0,
          rightStart,
          constraints.maxHeight,
        );
        final hasTrack = gap.width >= _minTrackWidth;
        return Stack(
          fit: StackFit.expand,
          children: [
            HeroSignalMotion(
              state: widget.state,
              enabled: hasTrack || widget.state == HeroLinkState.changing,
              builder: (phase) => _SignalPainter(
                state: widget.state,
                ink: widget.ink,
                skyInk: widget.skyInk ?? widget.ink,
                dark: dark,
                phase: phase,
                confirmation: _confirmation,
                gap: gap,
              ),
            ),
            Positioned(
              left: _labelStart,
              width: labelEnd - _labelStart,
              top: 0,
              bottom: 0,
              child: Align(
                alignment: Alignment.centerLeft,
                child: widget.label,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SignalPainter extends CustomPainter {
  _SignalPainter({
    required this.state,
    required this.ink,
    required this.skyInk,
    required this.dark,
    required this.phase,
    required this.confirmation,
    required this.gap,
  }) : super(repaint: Listenable.merge([phase, confirmation]));

  final HeroLinkState state;
  final Color ink;
  final Color skyInk;
  final bool dark;
  final Animation<double> phase;
  final Animation<double> confirmation;
  final Rect gap;

  static const _turn = 2 * math.pi;
  static const _radius = _iconRadius - _stroke / 2;
  static final _check = Path()
    ..moveTo(-3.6, .2)
    ..lineTo(-.95, 2.75)
    ..lineTo(3.9, -2.6);
  static final _moon = Path()
    ..addArc(
      Rect.fromCircle(center: Offset.zero, radius: _radius),
      .1,
      _turn * .70,
    )
    ..cubicTo(
      -3.3,
      -1.7,
      1.8,
      2.8,
      _radius * math.cos(.1),
      _radius * math.sin(.1),
    )
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = _stroke
      ..color = ink;
    final cy = size.height / 2;
    canvas.save();
    canvas.translate(_iconInset, cy);
    _badge(canvas, pen);
    canvas.restore();
    canvas.save();
    canvas.translate(size.width - _iconInset, cy);
    _sky(canvas, pen..color = skyInk);
    canvas.restore();

    if (gap.width < _minTrackWidth || state == HeroLinkState.failed) return;
    final paused = state == HeroLinkState.paused;
    final breath = paused ? (1 - math.cos(phase.value * _turn)) / 2 : 0.0;
    final half = math.min(92.0, gap.width / 2 - 12) * (1 - .065 * breath);
    final active = state == HeroLinkState.active;
    final sweep = 3 * phase.value - 1.5;
    canvas.save();
    canvas.translate(gap.center.dx, cy);
    _stars(canvas, half, active, sweep, breath);
    canvas.restore();
  }

  void _badge(Canvas canvas, Paint pen) {
    final ring = Rect.fromCircle(center: Offset.zero, radius: _radius);
    final complete = confirmation.value;
    switch (state) {
      case HeroLinkState.changing:
        canvas.drawArc(ring, phase.value * _turn, 4.55, false, pen);
      case HeroLinkState.idle:
      case HeroLinkState.active:
        final active = state == HeroLinkState.active;
        final opening = active
            ? 1 -
                  const Interval(
                    0,
                    .68,
                    curve: Curves.easeOut,
                  ).transform(complete)
            : 1.0;
        if (opening == 0) {
          canvas.drawCircle(Offset.zero, _radius, pen);
        } else {
          canvas.drawArc(
            ring,
            -.78 + opening * .67,
            _turn - opening * 1.34,
            false,
            pen,
          );
        }
        if (active) {
          final amount = const Interval(
            .32,
            1,
            curve: Curves.easeOut,
          ).transform(complete);
          canvas.drawPath(_check, pen..color = ink.withValues(alpha: amount));
        } else {
          canvas.drawLine(
            const Offset(-2.6, 2.6),
            const Offset(2.6, -2.6),
            pen,
          );
        }
      case HeroLinkState.paused:
        canvas.drawCircle(Offset.zero, _radius, pen);
        for (final dx in [-2.1, 2.1]) {
          canvas.drawLine(Offset(dx, -2.65), Offset(dx, 2.65), pen);
        }
      case HeroLinkState.failed:
        canvas.drawCircle(Offset.zero, _radius, pen);
        canvas.drawLine(const Offset(0, -3.6), const Offset(0, .5), pen);
        canvas.drawCircle(const Offset(0, 3.35), 1, Paint()..color = ink);
    }
  }

  void _sky(Canvas canvas, Paint pen) {
    if (dark) {
      canvas.drawPath(_moon, pen);
      canvas.drawCircle(const Offset(4, -4), 1, Paint()..color = skyInk);
    } else {
      canvas.drawCircle(Offset.zero, 3.45, pen);
      for (var i = 0; i < 8; i++) {
        final ray = Offset.fromDirection(i * _turn / 8);
        canvas.drawLine(ray * 6.35, ray * _radius, pen);
      }
    }
  }

  // Normalised offsets on three staggered paths. Resting positions are
  // fixed and sparse; the light moves without spawning or scaling dots.
  static const _points = [
    Offset(-.81, 0),
    Offset(-.5, 0),
    Offset(0, 0),
    Offset(.5, 0),
    Offset(.81, 0),
    Offset(-.27, -5),
    Offset(.27, 5),
  ];
  static const _satellites = [
    Offset(-.56, 5),
    Offset(.56, -5),
    Offset(-.1, 5),
    Offset(.1, -5),
  ];

  void _stars(
    Canvas canvas,
    double half,
    bool active,
    double sweep,
    double breath,
  ) {
    final fill = Paint();
    if (active && sweep.abs() < 1.15) {
      // Let the light travel between the sparse points. The shorter outer
      // trails lag slightly and fade away before the ends of the centre row.
      final fade = (1.15 - sweep.abs()).clamp(0.0, .4) * 2.5;
      final tail = ink.withValues(alpha: 0);
      final light = Paint()..strokeWidth = .8;
      for (final y in [-5.0, 0.0, 5.0]) {
        final head = half * (sweep - y.abs() * .012);
        final length = half * (y == 0 ? .42 : .27);
        light.shader = ui.Gradient.linear(
          Offset(head - length, y),
          Offset(head + length * .2, y),
          [tail, ink.withValues(alpha: (y == 0 ? .25 : .14) * fade), tail],
          const [0, .83, 1],
        );
        canvas.drawLine(Offset(-half, y), Offset(half, y), light);
      }
    }
    void point(Offset point) {
      final x = point.dx;
      final y = point.dy;
      final edge = 1 - x * x;
      final strength = active
          ? math.max(0.0, 1 - (x - sweep).abs() * 3.1)
          : 0.0;
      final body = (active ? .28 : .17 + .04 * breath) * edge;
      fill.color = ink.withValues(
        alpha: body + (.88 - body) * strength * strength,
      );
      canvas.drawCircle(Offset(x * half, y), y == 0 ? 1.02 : .85, fill);
    }

    _points.forEach(point);
    if (active && half >= 45) _satellites.forEach(point);
  }

  @override
  bool shouldRepaint(_SignalPainter old) =>
      state != old.state ||
      ink != old.ink ||
      skyInk != old.skyInk ||
      dark != old.dark ||
      gap != old.gap ||
      phase != old.phase ||
      confirmation != old.confirmation;
}
