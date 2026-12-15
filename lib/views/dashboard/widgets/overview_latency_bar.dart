import 'dart:ui' as ui;

import 'package:fl_clash/common/navigation_trace.dart';
import 'package:fl_clash/widgets/surge/surge_motion.dart';
import 'package:flutter/material.dart';

class OverviewLatencyBar extends StatefulWidget {
  const OverviewLatencyBar({
    super.key,
    required this.fraction,
    required this.color,
    required this.pending,
    required this.animate,
    required this.height,
  });

  final double? fraction;
  final Color color;
  final bool pending;
  final bool animate;
  final double height;

  double get _length {
    final value = fraction;
    return value == null || !value.isFinite
        ? 0
        : value.clamp(0.0, 1.0).toDouble();
  }

  @override
  State<OverviewLatencyBar> createState() => _OverviewLatencyBarState();
}

class _OverviewLatencyBarState extends State<OverviewLatencyBar>
    with TickerProviderStateMixin {
  static int _activeSweeps = 0;
  late final AnimationController _length;
  late final AnimationController _sweep;
  bool _motionAllowed = false;

  @override
  void initState() {
    super.initState();
    _length = AnimationController(vsync: this, value: widget._length);
    _sweep = AnimationController(
      vsync: this,
      duration: SurgeMotion.latencyFlow,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motionAllowed =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didUpdateWidget(OverviewLatencyBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync(changed: widget._length != oldWidget._length);
  }

  void _sync({bool changed = false}) {
    final animate = widget.animate && _motionAllowed;
    _setSweep(animate && widget.pending);
    if (!animate || widget.fraction == null) {
      if (_length.isAnimating || _length.value != widget._length) {
        _length.value = widget._length;
      }
    } else if (changed) {
      _length.animateTo(
        widget._length,
        duration: SurgeMotion.container,
        curve: Curves.easeInOut,
      );
    }
  }

  void _setSweep(bool enabled) {
    if (enabled == _sweep.isAnimating) return;
    if (enabled) {
      _sweep.repeat();
    } else {
      _sweep.value = 0;
    }
    if (NavigationTrace.enabled) {
      _activeSweeps += enabled ? 1 : -1;
      NavigationTrace.networkLatencyBarRepeating = _activeSweeps > 0;
    }
  }

  @override
  void dispose() {
    _setSweep(false);
    _sweep.dispose();
    _length.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: widget.height,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _LatencyPainter(
            length: _length,
            sweep: _sweep.isAnimating ? _sweep : null,
            color: widget.color,
            dark: Theme.of(context).brightness == Brightness.dark,
          ),
        ),
      ),
    );
  }
}

class _LatencyPainter extends CustomPainter {
  _LatencyPainter({
    required this.length,
    required this.sweep,
    required this.color,
    required this.dark,
  }) : super(repaint: Listenable.merge([length, sweep]));

  final Animation<double> length;
  final Animation<double>? sweep;
  final Color color;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final height = size.height * .625;
    final bounds = Rect.fromLTWH(
      0,
      (size.height - height) / 2,
      size.width,
      height,
    );
    final radius = Radius.circular(height / 2);
    final track = RRect.fromRectAndRadius(bounds, radius);
    final paint = Paint()
      ..color = dark ? const Color(0x21FFFFFF) : const Color(0x17000000);
    canvas.drawRRect(track, paint);
    if (length.value > 0) {
      final area = Rect.fromLTWH(
        0,
        bounds.top,
        size.width * length.value,
        height,
      );
      paint
        ..color = Colors.white
        ..shader = ui.Gradient.linear(
          area.centerLeft,
          area.centerRight,
          [
            Color.lerp(color, Colors.white, .09)!,
            color,
            Color.lerp(color, Colors.black, .035)!,
          ],
          const [0, .5, 1],
        );
      canvas.drawRRect(RRect.fromRectAndRadius(area, radius), paint);
    }

    // Travel across the track independently of the last measured length.
    final phase = sweep?.value;
    if (phase == null) return;
    final half = size.width * .14;
    final x = (size.width + 2 * half) * phase - half;
    const clear = Color(0x00FFFFFF);
    paint
      ..color = Colors.white
      ..shader = ui.Gradient.linear(
        Offset(x - half, 0),
        Offset(x + half, 0),
        [clear, Colors.white.withValues(alpha: dark ? .18 : .40), clear],
        const [0, .5, 1],
      );
    canvas.drawRRect(track, paint);
  }

  @override
  bool shouldRepaint(_LatencyPainter oldDelegate) =>
      color != oldDelegate.color ||
      dark != oldDelegate.dark ||
      length != oldDelegate.length ||
      sweep != oldDelegate.sweep;
}
