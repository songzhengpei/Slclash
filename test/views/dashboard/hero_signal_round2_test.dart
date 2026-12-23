import 'package:fl_clash/views/dashboard/hero_identity.dart';
import 'package:fl_clash/views/dashboard/widgets/hero_signal.dart';
import 'package:fl_clash/widgets/surge/surge_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _SignalCanvas extends TestRecordingCanvas {
  final origins = <Offset>[];
  final dots = <Offset>[];
  final rails = <double>[];
  double? opening;
  double? tick;

  @override
  void translate(double dx, double dy) => origins.add(Offset(dx, dy));

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) {
    if (origins.length == 3) rails.add((p2 - p1).distance);
  }

  @override
  void drawCircle(Offset c, double radius, Paint paint) {
    if (origins.length == 3) dots.add(c);
  }

  @override
  void drawArc(
    Rect rect,
    double start,
    double sweep,
    bool useCenter,
    Paint paint,
  ) {
    if (origins.length == 1) opening = sweep;
  }

  @override
  void drawPath(Path path, Paint paint) {
    if (origins.length == 1) tick = paint.color.a;
  }
}

void main() {
  Widget signal({
    HeroLinkState state = HeroLinkState.idle,
    double labelWidth = 48,
    bool reduced = false,
  }) => Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: MediaQueryData(disableAnimations: reduced),
      child: Center(
        child: SizedBox(
          width: 310,
          height: 38,
          child: HeroSignal(
            state: state,
            labelWidth: labelWidth,
            label: SizedBox(width: labelWidth, height: 16),
            ink: Colors.teal,
            skyInk: Colors.amber,
          ),
        ),
      ),
    ),
  );

  _SignalCanvas record(WidgetTester tester) {
    final paint = tester.widget<CustomPaint>(
      find.descendant(
        of: find.byType(HeroSignal),
        matching: find.byType(CustomPaint),
      ),
    );
    final canvas = _SignalCanvas();
    paint.painter!.paint(canvas, tester.getSize(find.byType(HeroSignal)));
    return canvas;
  }

  testWidgets('sweep rests between passes and respects reduced motion', (
    tester,
  ) async {
    await tester.pumpWidget(signal(state: HeroLinkState.active));
    await tester.pump(const Duration(milliseconds: 1200));
    expect(record(tester).rails, hasLength(3));
    await tester.pump(const Duration(milliseconds: 1300));
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpWidget(signal(state: HeroLinkState.active, reduced: true));
    await tester.pump(const Duration(seconds: 4));
    expect(tester.hasRunningAnimations, isFalse);
    expect(record(tester).rails, isEmpty);
  });

  testWidgets('idle keeps seven fixed stars centred between text and sky', (
    tester,
  ) async {
    for (final width in [45.0, 60.0, 110.5]) {
      await tester.pumpWidget(signal(labelWidth: width));
      final row = tester.getRect(find.byType(HeroSignal));
      final drawing = record(tester);
      final left = 34 + width;
      final right = drawing.origins[1].dx - 8.5;
      expect(tester.hasRunningAnimations, isFalse);
      expect(drawing.origins.last, Offset((left + right) / 2, row.height / 2));
      expect(drawing.dots, hasLength(7));
      expect(drawing.dots.map((d) => d.dy).toSet(), hasLength(3));
      expect(drawing.rails, isEmpty);
      await tester.pump(const Duration(seconds: 6));
      expect(record(tester).dots, drawing.dots);
    }
  });

  testWidgets('active check closes once on confirmation then stops', (
    tester,
  ) async {
    await tester.pumpWidget(signal());
    await tester.pumpWidget(
      signal(state: HeroLinkState.active, labelWidth: 240),
    );
    final start = record(tester);
    expect(start.tick, 0);
    await tester.pump(SurgeDurations.slide ~/ 2);
    final middle = record(tester);
    expect(middle.opening, greaterThan(start.opening!));
    expect(middle.tick, allOf(greaterThan(0), lessThan(1)));
    await tester.pump(SurgeDurations.slide);
    expect(record(tester).tick, 1);
    expect(record(tester).opening, isNull);
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpWidget(
      signal(state: HeroLinkState.active, labelWidth: 78),
    );
    expect(record(tester).tick, 1);
    await tester.pumpWidget(signal());
    await tester.pumpWidget(signal(state: HeroLinkState.active, reduced: true));
    expect(record(tester).tick, 1);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('pause contracts subtly, failure and narrow slots stay quiet', (
    tester,
  ) async {
    await tester.pumpWidget(signal(state: HeroLinkState.paused));
    final width = record(tester).dots.first.dx.abs();
    await tester.pump(const Duration(milliseconds: 2600));
    expect(
      record(tester).dots.first.dx.abs(),
      inExclusiveRange(width * .9, width),
    );
    await tester.pumpWidget(signal(state: HeroLinkState.failed));
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpWidget(
      signal(state: HeroLinkState.paused, labelWidth: 370),
    );
    expect(record(tester).dots, isEmpty);
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.takeException(), isNull);
  });
}
