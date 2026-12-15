import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fl_clash/views/dashboard/widgets/overview_latency_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _size = Size(160, 8);

Future<CustomPainter> _pump(
  WidgetTester tester,
  double? fraction, {
  bool dark = false,
  bool pending = false,
  bool animate = true,
  bool reduced = false,
  bool enabled = true,
}) async {
  await tester.pumpWidget(
    Theme(
      data: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
      child: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: TickerMode(
          enabled: enabled,
          child: Center(
            child: SizedBox(
              width: _size.width,
              child: OverviewLatencyBar(
                fraction: fraction,
                color: const Color(0xFF408050),
                pending: pending,
                animate: animate,
                height: _size.height,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  final paint = find.byType(CustomPaint);
  expect(tester.getSize(paint), _size);
  return tester.widget<CustomPaint>(paint).painter!;
}

Future<Uint8List> _pixels(WidgetTester tester) async {
  final recorder = ui.PictureRecorder();
  final painter = tester.widget<CustomPaint>(find.byType(CustomPaint)).painter!;
  painter.paint(Canvas(recorder)..scale(2), _size);
  final picture = recorder.endRecording();
  final bytes = await tester.runAsync(() async {
    final image = await picture.toImage(320, 16);
    final data = await image.toByteData();
    image.dispose();
    return data!.buffer.asUint8List();
  });
  picture.dispose();
  return bytes!;
}

int _alpha(Uint8List data, int x, [int y = 8]) => data[4 * (320 * y + x) + 3];

void main() {
  for (final dark in [true, false]) {
    testWidgets('5dp centered neutral track and rounded segment, dark=$dark', (
      tester,
    ) async {
      await _pump(tester, null, dark: dark);
      final empty = await _pixels(tester);
      final alpha = dark ? 33 : 23;
      for (var y = 0; y < 16; y++) {
        expect(_alpha(empty, 150, y), y >= 3 && y < 13 ? alpha : 0);
      }
      expect(_alpha(empty, 0, 3), 0);
      expect(_alpha(empty, 319, 3), 0);
      final first = await _pump(tester, .25, dark: dark, animate: false);
      final quarter = await _pixels(tester);
      expect(_alpha(quarter, 1), 255);
      expect(_alpha(quarter, 78), 255);
      expect(_alpha(quarter, 79, 3), alpha);
      expect(_alpha(quarter, 80), alpha);
      final same = await _pump(tester, .25, dark: dark);
      expect(same.shouldRepaint(first), isFalse);
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pump(const Duration(seconds: 2));
      expect(await _pixels(tester), quarter);
    });
  }

  testWidgets(
    'width eases to a measurement, null cancels and clears immediately',
    (tester) async {
      await _pump(tester, .25);
      await _pump(tester, .75);
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pump(const Duration(milliseconds: 110));
      final middle = await _pixels(tester);
      expect(_alpha(middle, 140), 255);
      expect(_alpha(middle, 180), 23);
      await _pump(tester, null);
      expect(tester.hasRunningAnimations, isFalse);
      final empty = await _pixels(tester);
      expect(_alpha(empty, 20), 23);
      await _pump(tester, .75);
      await tester.pumpAndSettle();
      final measured = await _pixels(tester);
      expect(_alpha(measured, 230), 255);
      expect(_alpha(measured, 241), 23);
      expect(tester.hasRunningAnimations, isFalse);
    },
  );

  testWidgets(
    'a sweep never replaces the last measurement or freezes in place',
    (tester) async {
      for (final fraction in [null, .25]) {
        await _pump(tester, fraction, animate: false);
        final steady = await _pixels(tester);
        await _pump(tester, fraction, pending: true);
        expect(tester.hasRunningAnimations, isTrue);
        await tester.pump(const Duration(milliseconds: 650));
        final sweep = await _pixels(tester);
        expect(_alpha(sweep, 160), inExclusiveRange(23, 180));
        expect(_alpha(sweep, 20), _alpha(steady, 20));
        expect(_alpha(sweep, 260), 23);
        await _pump(tester, fraction);
        expect(tester.hasRunningAnimations, isFalse);
        expect(await _pixels(tester), steady);
      }
    },
  );

  testWidgets('visibility, reduced motion and disposal stop pending work', (
    tester,
  ) async {
    for (var i = 0; i < 3; i++) {
      await _pump(tester, .25, pending: true);
      expect(tester.hasRunningAnimations, isTrue);
      await _pump(
        tester,
        .75,
        pending: true,
        reduced: i == 0,
        animate: i != 1,
        enabled: i != 2,
      );
      expect(tester.hasRunningAnimations, isFalse);
      final pixels = await _pixels(tester);
      expect(_alpha(pixels, 230), 255);
      expect(_alpha(pixels, 241), 23);
    }
    await _pump(tester, null, pending: true);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.takeException(), isNull);
  });
}
