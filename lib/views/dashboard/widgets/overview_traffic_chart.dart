import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

// At one sample per second, 36 intervals bring a peak to center in 18s.
const _slots = 37;

List<Traffic> _visibleSamples(List<Traffic> samples) => samples.length <= _slots
    ? samples
    : samples.sublist(samples.length - _slots);

/// Unit heights in chronological order. Both directions share one ceiling,
/// including when only one direction has traffic.
List<Offset> overviewTrafficHeights(List<Traffic> samples) {
  final window = _visibleSamples(samples);
  double rate(num value) => value.isFinite && value > 0 ? value.toDouble() : 0;
  var ceiling = 16384.0;
  final rates = <Offset>[];
  for (final sample in window) {
    final pair = Offset(rate(sample.up), rate(sample.down));
    while (ceiling < math.max(pair.dx, pair.dy)) {
      ceiling *= 2;
    }
    rates.add(pair);
  }
  return [
    for (final pair in rates)
      Offset(math.sqrt(pair.dx / ceiling), math.sqrt(pair.dy / ceiling)),
  ];
}

class OverviewTrafficChart extends StatefulWidget {
  const OverviewTrafficChart({
    super.key,
    required this.samples,
    required this.connected,
    required this.uploadColor,
    required this.downloadColor,
    required this.filled,
  });

  final List<Traffic> samples;
  final bool connected;
  final Color uploadColor;
  final Color downloadColor;
  final bool filled;

  @override
  State<OverviewTrafficChart> createState() => _OverviewTrafficChartState();
}

class _OverviewTrafficChartState extends State<OverviewTrafficChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _slide;

  @override
  void initState() {
    super.initState();
    _slide = AnimationController(
      vsync: this,
      value: 1,
      duration: const Duration(milliseconds: 650),
    );
  }

  List<Offset> get _heights =>
      widget.connected ? overviewTrafficHeights(widget.samples) : const [];

  late List<Offset> _current = _heights;
  List<Offset> _previous = const [];
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion && _slide.isAnimating) _slide.value = 1;
  }

  @override
  void didUpdateWidget(OverviewTrafficChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = _visibleSamples(oldWidget.samples);
    final after = _visibleSamples(widget.samples);
    if (widget.connected == oldWidget.connected &&
        (!widget.connected || listEquals(before, after))) {
      return;
    }
    _previous = _current;
    _current = _heights;
    final count = _current.length;
    final oldCount = _previous.length;
    if (!_reduceMotion &&
        oldCount > 0 &&
        count == math.min(oldCount + 1, _slots) &&
        !listEquals(_current, _previous) &&
        (_current.any((pair) => pair != Offset.zero) ||
            _previous.any((pair) => pair != Offset.zero)) &&
        listEquals(
          before.sublist(oldCount - count + 1),
          after.sublist(0, count - 1),
        )) {
      _slide.forward(from: 0);
    } else if (_slide.isAnimating) {
      _slide.value = 1;
    }
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        painter: _TrafficPainter(
          current: _current,
          previous: _previous,
          slide: _slide,
          upload: widget.uploadColor,
          download: widget.downloadColor,
          filled: widget.filled,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }
}

class _TrafficPainter extends CustomPainter {
  _TrafficPainter({
    required this.current,
    required this.previous,
    required this.slide,
    required this.upload,
    required this.download,
    required this.filled,
  }) : super(repaint: slide);

  final List<Offset> current;
  final List<Offset> previous;
  final Animation<double> slide;
  final Color upload;
  final Color download;
  final bool filled;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 2 || size.height <= 8) return;
    final t = const Cubic(.24, .12, .76, .88).transform(slide.value);
    final step = (size.width - 2) / (_slots - 1);
    final extent = size.height / 2 - 4;
    // Slide the existing samples horizontally, interpolating only the shared
    // scale. A narrow peak should move, not dissolve into two smaller peaks.
    final start = t < 1 ? current.length - previous.length - 1 : 0;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final tail = current.length - 1;
    void draw(Color color, double direction) {
      final zero = size.height / 2 + direction * 3;
      final left = Offset(0, zero);
      final right = Offset(size.width, zero);
      final faint = color.withValues(alpha: 0);
      final line = color.withValues(alpha: .54);
      canvas.drawLine(
        left,
        right,
        Paint()
          ..strokeWidth = .85
          ..shader = ui.Gradient.linear(
            left,
            right,
            [faint, line, line, faint],
            [0, .12, .88, 1],
          ),
      );

      double value(Offset pair) => direction < 0 ? pair.dx : pair.dy;
      final path = Path();
      var peak = 0.0;
      var last = Offset.zero;
      final area = filled ? Path() : null;
      for (var i = start; i < current.length; i++) {
        // The new segment enters from outside the viewport at full width.
        // It never starts as a vertical stroke squeezed against the edge.
        final x = size.width - 1 - (tail - 1 + t - i) * step;
        var height = value(i < 0 ? previous.first : current[i]);
        if (t < 1 && i >= 0 && i < tail) {
          height = ui.lerpDouble(value(previous[i - start]), height, t)!;
        }
        peak = math.max(peak, height);
        final y = zero + direction * extent * height;
        if (i == start) {
          area?.moveTo(x, zero);
          area?.lineTo(x, y);
          path.moveTo(x, y);
        } else if (last.dy == zero && y == zero) {
          area?.lineTo(x, zero);
          path.moveTo(x, y);
        } else {
          // Horizontal tangents keep each segment inside its sample bounds.
          final mid = (last.dx + x) / 2;
          path.cubicTo(mid, last.dy, mid, y, x, y);
          area?.cubicTo(mid, last.dy, mid, y, x, y);
        }
        last = Offset(x, y);
      }
      if (peak == 0) return;
      if (current.length == 1) {
        canvas.drawCircle(last, 1, Paint()..color = color);
        return;
      }
      if (area != null) {
        area
          ..lineTo(last.dx, zero)
          ..close();
        canvas.drawPath(
          area,
          Paint()
            ..shader = ui.Gradient.linear(
              left,
              Offset(0, zero + direction * extent * peak),
              [faint, color.withValues(alpha: .25)],
            ),
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.6
          ..color = color,
      );
    }

    draw(upload, -1);
    draw(download, 1);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TrafficPainter oldDelegate) =>
      !listEquals(current, oldDelegate.current) ||
      upload != oldDelegate.upload ||
      download != oldDelegate.download ||
      filled != oldDelegate.filled;
}
