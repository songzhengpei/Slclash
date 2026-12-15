import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fl_clash/views/dashboard/widgets/overview_traffic_ring.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _diameter = 234; // 78dp at 3x.

Future<CustomPainter> _pump(
  WidgetTester tester,
  num up,
  num down, {
  bool connected = true,
  bool reduced = true,
  bool enabled = true,
  bool animate = true,
  Brightness brightness = Brightness.light,
}) async {
  await tester.pumpWidget(
    Theme(
      data: ThemeData(brightness: brightness),
      child: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: TickerMode(
          enabled: enabled,
          child: Center(
            child: OverviewTrafficRing(
              animate: animate,
              up: up,
              down: down,
              connected: connected,
              uploadColor: const Color(0xFFFF0000),
              downloadColor: const Color(0xFF00FF00),
            ),
          ),
        ),
      ),
    ),
  );
  final ring = find.byType(CustomPaint);
  expect(tester.getSize(ring), const Size.square(78));
  return tester.widget<CustomPaint>(ring).painter!;
}

Future<Uint8List> _pixels(WidgetTester tester) async {
  final painter = tester.widget<CustomPaint>(find.byType(CustomPaint)).painter!;
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder)..scale(3), const Size.square(78));
  final picture = recorder.endRecording();
  final bytes = await tester.runAsync(() async {
    final image = await picture.toImage(_diameter, _diameter);
    final data = await image.toByteData();
    image.dispose();
    return data!.buffer.asUint8List();
  });
  picture.dispose();
  return bytes!;
}

int _alpha(Uint8List data, int x, int y) => data[(y * _diameter + x) * 4 + 3];

double _uploadArea(Uint8List data, {bool partial = false}) {
  var red = 0;
  var green = 0;
  for (var i = 0; i < data.length; i += 4) {
    if (data[i] > data[i + 1]) red += data[i + 3];
    if (data[i] < data[i + 1]) green += data[i + 3];
  }
  expect(red + green, greaterThan(partial ? 1500000 : 3800000));
  return red / (red + green);
}

void _expectCircle(Uint8List data, int opacity) {
  for (var degree = 0; degree < 360; degree++) {
    final angle = math.pi * degree / 180;
    final x = (117 + math.cos(angle) * 104).round();
    final y = (117 + math.sin(angle) * 104).round();
    expect(_alpha(data, x, y), opacity);
  }
  expect(_alpha(data, 117, 117), 0);
  expect(_alpha(data, 117, 29), 0);
  expect(_alpha(data, 117, 24), opacity);
  expect(_alpha(data, 117, 1), opacity);
  expect(_alpha(data, 1, 1), 0);
}

void main() {
  testWidgets('tight dashboard sizes keep a constant 8.8dp stroke', (
    tester,
  ) async {
    for (final diameter in [82.0, 84.0]) {
      await tester.pumpWidget(
        Center(
          child: SizedBox.square(
            dimension: diameter,
            child: const OverviewTrafficRing(
              up: 0,
              down: 0,
              connected: false,
              uploadColor: Colors.red,
              downloadColor: Colors.green,
            ),
          ),
        ),
      );
      final ring = find.byType(CustomPaint);
      expect(tester.getSize(ring), Size.square(diameter));
      final recorder = ui.PictureRecorder();
      final painter = tester.widget<CustomPaint>(ring).painter!;
      painter.paint(Canvas(recorder)..scale(3), Size.square(diameter));
      final picture = recorder.endRecording();
      final side = (diameter * 3).round();
      final pixels = await tester.runAsync(() async {
        final image = await picture.toImage(side, side);
        final data = await image.toByteData();
        image.dispose();
        return data!.buffer.asUint8List();
      });
      picture.dispose();
      int alpha(int y) => pixels![4 * (side * y + side ~/ 2) + 3];
      expect(alpha(0), greaterThan(0));
      expect(alpha(25), greaterThan(0));
      expect(alpha(27), 0);
      expect(alpha(side - 1), greaterThan(0));
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets('no traffic or stopped is one quiet track in $brightness', (
      tester,
    ) async {
      await _pump(tester, 0, 0, brightness: brightness);
      final idle = await _pixels(tester);
      final alpha = _alpha(idle, 117, 13);
      expect(alpha, inInclusiveRange(30, 60));
      _expectCircle(idle, alpha);
      await _pump(tester, 10, 30, connected: false, brightness: brightness);
      expect(await _pixels(tester), idle);
      expect(find.byType(Text), findsNothing);
    });
  }

  testWidgets('one direction fills the entire ring with no seam', (
    tester,
  ) async {
    for (final sent in [0, 1]) {
      await _pump(tester, sent, 1 - sent);
      final image = await _pixels(tester);
      _expectCircle(image, 255);
      expect(_uploadArea(image), sent);
    }
  });

  testWidgets('optical gaps and cap rounding preserve sector proportions', (
    tester,
  ) async {
    await _pump(tester, 1, 1);
    final equal = await _pixels(tester);
    expect(_alpha(equal, 117, 13), 0);
    expect(_alpha(equal, 117, 220), 0);
    expect(_alpha(equal, 13, 117), 255);
    expect(_alpha(equal, 220, 117), 255);
    expect(_uploadArea(equal), closeTo(.5, .001));
    for (final share in [.25, .75, .05, .95, .01, .99, .001, .999, .0000001]) {
      await _pump(tester, share, 1 - share);
      final area = _uploadArea(await _pixels(tester));
      expect(
        area,
        closeTo(
          share,
          math.min(.005, .0003 + math.min(share, 1 - share) * .10),
        ),
        reason: 'share=$share',
      );
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets('first traffic fades in at its measured ratio in $brightness', (
      tester,
    ) async {
      await _pump(tester, 0, 0, reduced: false, brightness: brightness);
      final gray = await _pixels(tester);
      await _pump(tester, 1, 3, reduced: false, brightness: brightness);
      expect(await _pixels(tester), gray);
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pump(const Duration(milliseconds: 115));
      final early = await _pixels(tester);
      await tester.pump(const Duration(milliseconds: 115));
      final mid = await _pixels(tester);
      expect(_uploadArea(mid, partial: true), closeTo(.25, .005));
      for (final (x, y) in [(190, 44), (44, 190)]) {
        final start = _alpha(gray, x, y);
        expect(_alpha(early, x, y), inExclusiveRange(start, 100));
        expect(_alpha(mid, x, y), closeTo((start + 255) / 2, 2));
      }
      // At the upper seam, the opening has reached only half its final width.
      expect(_alpha(mid, 117, 13), 0);
      expect(_alpha(mid, 120, 13), greaterThan(100));
      await tester.pump(const Duration(milliseconds: 231));
      final complete = await _pixels(tester);
      expect(_alpha(complete, 120, 13), 0);
      expect(_uploadArea(complete), closeTo(.25, .005));
      expect(tester.hasRunningAnimations, isFalse);
    });
  }

  testWidgets('refresh, theme and new ratios do not restart the reveal', (
    tester,
  ) async {
    await _pump(tester, 0, 0, reduced: false);
    await _pump(tester, 1, 3, reduced: false);
    await tester.pump(const Duration(milliseconds: 200));
    await _pump(tester, 2, 6, reduced: false);
    await tester.pump(const Duration(milliseconds: 60));
    await _pump(tester, 4, 6, reduced: false, brightness: Brightness.dark);
    final updated = await _pixels(tester);
    expect(_alpha(updated, 13, 117), greaterThan(150));
    await tester.pump(const Duration(milliseconds: 201));
    expect(_alpha(await _pixels(tester), 13, 117), 255);
    await tester.pumpAndSettle();
    expect(_uploadArea(await _pixels(tester)), closeTo(.4, .005));
    await _pump(tester, 8, 12, reduced: false);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('rapid restart discards the old direction and partial reveal', (
    tester,
  ) async {
    await _pump(tester, 0, 0, reduced: false);
    await _pump(tester, 10, 0, reduced: false);
    await tester.pump(const Duration(milliseconds: 230));
    expect(_uploadArea(await _pixels(tester), partial: true), 1);
    await _pump(tester, 10, 0, connected: false, reduced: false);
    _expectCircle(await _pixels(tester), 38);
    expect(tester.hasRunningAnimations, isFalse);
    await _pump(tester, 0, 1, reduced: false);
    _expectCircle(await _pixels(tester), 38);
    await tester.pump(const Duration(milliseconds: 230));
    final mid = await _pixels(tester);
    expect(_uploadArea(mid, partial: true), 0);
    expect(_alpha(mid, 13, 117), closeTo(147, 2));
    await _pump(tester, 0, 0, reduced: false);
    _expectCircle(await _pixels(tester), 38);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('motion gates settle immediately and never replay on return', (
    tester,
  ) async {
    for (var i = 0; i < 3; i++) {
      await _pump(tester, 0, 0, reduced: false);
      await _pump(tester, 3, 1, reduced: false);
      await tester.pump(const Duration(milliseconds: 80));
      await _pump(
        tester,
        3,
        1,
        reduced: i == 0,
        enabled: i != 1,
        animate: i != 2,
      );
      expect(tester.hasRunningAnimations, isFalse);
      final settled = await _pixels(tester);
      expect(_uploadArea(settled), closeTo(.75, .005));
      await _pump(tester, 3, 1, reduced: false);
      expect(tester.hasRunningAnimations, isFalse);
      expect(await _pixels(tester), settled);
    }
  });

  testWidgets('only ratio changes animate, stopping resets immediately', (
    tester,
  ) async {
    final start = await _pump(tester, 1, 3, reduced: false);
    expect(_uploadArea(await _pixels(tester)), closeTo(.25, .005));
    final same = await _pump(tester, 2, 6, reduced: false);
    expect(same.shouldRepaint(start), isFalse);
    expect(tester.hasRunningAnimations, isFalse);
    await _pump(tester, 3, 1, reduced: false);
    await tester.pump(const Duration(milliseconds: 180));
    expect(_uploadArea(await _pixels(tester)), closeTo(.5, .01));
    await _pump(tester, 3, 1, reduced: false, connected: false);
    expect(tester.hasRunningAnimations, isFalse);
    _expectCircle(await _pixels(tester), 38);
    await _pump(tester, 1, 0, reduced: false);
    _expectCircle(await _pixels(tester), 38);
    await tester.pumpAndSettle();
    expect(_uploadArea(await _pixels(tester)), 1);
    await _pump(tester, 1, 3, reduced: false);
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
    expect(_uploadArea(await _pixels(tester)), closeTo(.25, .005));
    await _pump(tester, 0, 1);
    expect(tester.hasRunningAnimations, isFalse);
    expect(_uploadArea(await _pixels(tester)), 0);
  });
}
