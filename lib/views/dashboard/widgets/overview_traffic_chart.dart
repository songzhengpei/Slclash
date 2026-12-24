import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

// At one sample per second, 36 intervals bring a peak to center in 18s.
const _slots = 37;

double _sampleStep(double width) => (width - 2) / (_slots - 1);

double overviewSampleX(int index, double width, int count) =>
    width - 1 - (count - 1 - index) * _sampleStep(width);

int overviewSampleIndex(double x, double width, int count) {
  assert(count > 0);
  if (width <= 2) return count - 1;
  return (count - 1 - ((width - 1 - x) / _sampleStep(width)).round()).clamp(
    0,
    count - 1,
  );
}

List<Traffic> visibleOverviewSamples(List<Traffic> samples) =>
    samples.length <= _slots
    ? samples
    : samples.sublist(samples.length - _slots);

/// Unit heights in chronological order. Both directions share one ceiling,
/// including when only one direction has traffic.
List<Offset> overviewTrafficHeights(List<Traffic> samples) {
  final window = visibleOverviewSamples(samples);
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
    this.motionEnabled = true,
  });

  final List<Traffic> samples;
  final bool connected;
  final Color uploadColor;
  final Color downloadColor;
  final bool motionEnabled;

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
  bool _canSlide = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  void _syncMotion() {
    final reduced = MediaQuery.disableAnimationsOf(context);
    _canSlide =
        !reduced &&
        widget.motionEnabled &&
        TickerMode.valuesOf(context).enabled &&
        ModalRoute.isCurrentOf(context) != false;
    if (reduced && _slide.value != 1) {
      _slide.value = 1;
    } else if (!_canSlide) {
      _slide.stop();
    } else if (!_slide.isAnimating && _slide.value != 1) {
      // Only finish the same sample. A newer covered sample settles below.
      _slide.forward();
    }
  }

  @override
  void didUpdateWidget(OverviewTrafficChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.motionEnabled != widget.motionEnabled) _syncMotion();
    final before = visibleOverviewSamples(oldWidget.samples);
    final after = visibleOverviewSamples(widget.samples);
    if (widget.connected == oldWidget.connected &&
        (!widget.connected || listEquals(before, after))) {
      return;
    }
    _previous = _current;
    _current = _heights;
    final count = _current.length;
    final oldCount = _previous.length;
    if (_canSlide &&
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
    } else if (_slide.value != 1 || _slide.isAnimating) {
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
  }) : super(repaint: slide);

  final List<Offset> current;
  final List<Offset> previous;
  final Animation<double> slide;
  final Color upload;
  final Color download;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 2 || size.height <= 8) return;
    final t = const Cubic(.24, .12, .76, .88).transform(slide.value);
    final step = _sampleStep(size.width);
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
      final line = color.withValues(alpha: .34);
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
      double heightAt(int i) {
        final height = value(i < 0 ? previous.first : current[i]);
        if (t < 1 && i >= 0 && i < tail) {
          return ui.lerpDouble(value(previous[i - start]), height, t)!;
        }
        return height;
      }

      final path = Path();
      var peak = 0.0;
      var last = Offset.zero;
      final area = Path();
      var slope = 0.0;
      var height = start <= tail ? heightAt(start) : 0.0;
      for (var i = start; i <= tail; i++) {
        final x = size.width - 1 - (tail - 1 + t - i) * step;
        peak = math.max(peak, height);
        final y = zero + direction * extent * height;
        final next = i == tail ? height : heightAt(i + 1);
        // Monotone cubic interpolation. The harmonic mean preserves a
        // continuous incline, with a horizontal tangent only at a turn.
        final incoming = y - last.dy;
        final outgoing = direction * extent * (next - height);
        final tangent = i == start || incoming * outgoing <= 0
            ? 0.0
            : 2 * incoming * outgoing / (incoming + outgoing);
        if (i == start) {
          area.moveTo(x, zero);
          area.lineTo(x, y);
          path.moveTo(x, y);
        } else if (last.dy == zero && y == zero) {
          area.lineTo(x, zero);
          path.moveTo(x, y);
        } else {
          final x1 = last.dx + step / 3;
          final x2 = x - step / 3;
          final y1 = last.dy + slope / 3;
          final y2 = y - tangent / 3;
          path.cubicTo(x1, y1, x2, y2, x, y);
          area.cubicTo(x1, y1, x2, y2, x, y);
        }
        height = next;
        slope = tangent;
        last = Offset(x, y);
      }
      if (peak == 0) return;
      if (current.length == 1) {
        canvas.drawCircle(last, 1, Paint()..color = color);
        return;
      }
      area
        ..lineTo(last.dx, zero)
        ..close();
      canvas.drawPath(
        area,
        Paint()
          ..shader = ui.Gradient.linear(
            left,
            Offset(0, zero + direction * extent * peak),
            [faint, color.withValues(alpha: .36)],
          ),
      );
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
      download != oldDelegate.download;
}
