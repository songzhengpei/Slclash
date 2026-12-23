import 'package:fl_clash/views/dashboard/hero_identity.dart';
import 'package:fl_clash/views/dashboard/widgets/hero_signal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Paint is reused by the painter. Capture its alpha at draw time.
class _DotCanvas extends TestRecordingCanvas {
  final dots = <Offset, ({double radius, double opacity})>{};

  @override
  void drawCircle(Offset c, double radius, Paint paint) {
    if (radius < 1.2 && c.dy.abs() <= 5) {
      dots[c] = (radius: radius, opacity: paint.color.a);
    }
  }
}

void main() {
  Widget scene(
    HeroLinkState state, {
    bool reduced = false,
    bool enabled = true,
    double width = 170,
  }) => MediaQuery(
    data: MediaQueryData(disableAnimations: reduced),
    child: TickerMode(
      enabled: enabled,
      child: Center(
        child: SizedBox(
          width: width,
          height: 38,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: HeroSignal(
              state: state,
              ink: Colors.teal,
              label: const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets(
    'motion follows the session, page visibility and reduced motion',
    (tester) async {
      for (final state in HeroLinkState.values) {
        await tester.pumpWidget(scene(state));
        await tester.pump(const Duration(milliseconds: 530));
        expect(
          tester.hasRunningAnimations,
          state != HeroLinkState.failed && state != HeroLinkState.idle,
          reason: state.name,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(scene(state, enabled: false));
        expect(tester.hasRunningAnimations, isFalse);
        await tester.pumpWidget(scene(state, reduced: true));
        expect(tester.hasRunningAnimations, isFalse);
      }
    },
  );

  testWidgets('signal keeps its status cue when the theme changes', (
    tester,
  ) async {
    final signal = find.descendant(
      of: find.byType(HeroSignal),
      matching: find.byType(CustomPaint),
    );
    for (final dark in [false, true]) {
      for (final state in HeroLinkState.values) {
        await tester.pumpWidget(
          Theme(
            data: dark ? ThemeData.dark() : ThemeData.light(),
            child: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: Center(
                child: SizedBox(
                  width: 310,
                  height: 38,
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: HeroSignal(
                      state: state,
                      ink: Colors.teal,
                      label: const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.hasRunningAnimations, isFalse);
        final mark = paints;
        switch (state) {
          case HeroLinkState.idle:
            mark
              ..arc(strokeWidth: 1.75, strokeCap: StrokeCap.round)
              ..line(p1: const Offset(-2.6, 2.6), p2: const Offset(2.6, -2.6));
          case HeroLinkState.changing:
            mark.arc(strokeWidth: 1.75, strokeCap: StrokeCap.round);
          case HeroLinkState.active:
            mark
              ..circle(style: PaintingStyle.stroke, strokeWidth: 1.75)
              ..path(style: PaintingStyle.stroke, strokeWidth: 1.75);
          case HeroLinkState.paused:
            mark
              ..circle(style: PaintingStyle.stroke, strokeWidth: 1.75)
              ..line(
                p1: const Offset(-2.1, -2.65),
                p2: const Offset(-2.1, 2.65),
              )
              ..line(p1: const Offset(2.1, -2.65), p2: const Offset(2.1, 2.65));
          case HeroLinkState.failed:
            mark
              ..circle(style: PaintingStyle.stroke, strokeWidth: 1.75)
              ..line(p1: const Offset(0, -3.6), p2: const Offset(0, .5))
              ..circle(radius: 1);
        }
        if (dark) {
          mark.path(color: Colors.teal, strokeWidth: 1.75);
        } else {
          mark.circle(color: Colors.teal, radius: 3.45, strokeWidth: 1.75);
        }
        expect(signal, mark);
      }
    }
  });

  testWidgets(
    'a soft highlight crosses fixed dots then rests before repeating',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Center(
            child: SizedBox(
              width: 310,
              height: 38,
              child: HeroSignal(
                state: HeroLinkState.active,
                ink: Colors.teal,
                labelWidth: 48,
                label: SizedBox.shrink(),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final paint = tester
          .widget<CustomPaint>(
            find.descendant(
              of: find.byType(HeroSignal),
              matching: find.byType(CustomPaint),
            ),
          )
          .painter!;
      final geometry = <Offset, double>{};
      List<double> highlights() {
        final canvas = _DotCanvas();
        paint.paint(canvas, const Size(310, 38));
        final radii = canvas.dots.map(
          (center, dot) => MapEntry(center, dot.radius),
        );
        if (geometry.isEmpty) geometry.addAll(radii);
        expect(radii, geometry);
        expect(radii.values, everyElement(lessThanOrEqualTo(1.35)));
        return [
          for (final dot in canvas.dots.entries)
            if (dot.value.opacity > .8) dot.key.dx,
        ];
      }

      expect(highlights(), isEmpty);
      await tester.pump(const Duration(milliseconds: 800));
      final left = highlights();
      expect(left, isNotEmpty);
      await tester.pump(const Duration(milliseconds: 400));
      final middle = highlights();
      expect(middle.first, greaterThan(left.last));
      await tester.pump(const Duration(milliseconds: 400));
      expect(highlights().first, greaterThan(middle.last));
      await tester.pump(const Duration(milliseconds: 900));
      expect(highlights(), isEmpty);
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pump(const Duration(milliseconds: 800));
      expect(highlights(), left);
    },
  );
}
