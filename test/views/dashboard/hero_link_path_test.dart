import 'package:fl_clash/views/dashboard/hero_identity.dart';
import 'package:fl_clash/views/dashboard/widgets/hero_link_path.dart';
import 'package:fl_clash/views/dashboard/widgets/hero_signal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Paint is reused by the painter. Capture its alpha at draw time.
class _DotCanvas extends TestRecordingCanvas {
  final dots = <Offset, ({double radius, double opacity})>{};
  int trails = 0;

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) {
    if (paint.shader != null) trails++;
  }

  @override
  void drawCircle(Offset c, double radius, Paint paint) {
    if (radius < 1.2 && c.dy.abs() <= 5) {
      dots[c] = (radius: radius, opacity: paint.color.a);
    }
  }
}

void main() {
  _DotCanvas sample(WidgetTester tester, {double? phase}) {
    final signal = find.byType(HeroSignalMotion, skipOffstage: false);
    final painter = phase == null
        ? tester
              .widget<CustomPaint>(
                find.descendant(
                  of: signal,
                  matching: find.byType(CustomPaint, skipOffstage: false),
                  skipOffstage: false,
                ),
              )
              .painter!
        : tester
              .widget<HeroSignalMotion>(signal)
              .builder(AlwaysStoppedAnimation(phase));
    final canvas = _DotCanvas();
    painter.paint(canvas, const Size(310, 38));
    return canvas;
  }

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
    'the full 2.4s pass and the 1.6s rest keep the original 4s timeline',
    (tester) async {
      await tester.pumpWidget(scene(HeroLinkState.active, width: 310));
      final dark = sample(tester).dots;
      expect(dark, hasLength(11));
      // Compare all seven base dots and all four satellites at both edges.
      for (final ms in [0, 139, 279, 280, 2120, 2121, 2250, 2400]) {
        final canvas = sample(tester, phase: ms / 2400);
        expect(canvas.dots, dark, reason: 'at ${ms}ms');
        expect(canvas.trails, 0);
      }
      var now = 0;
      for (final ms in [
        279,
        281,
        552,
        800,
        1200,
        1600,
        2119,
        2121,
        3999,
        4000,
        4279,
        4800,
      ]) {
        await tester.pump(Duration(milliseconds: ms - now));
        now = ms;
        final elapsed = ms % 4000;
        final visible = elapsed > 280 && elapsed < 2120;
        expect(
          tester.hasRunningAnimations,
          elapsed < 2400,
          reason: 'at ${ms}ms',
        );
        final canvas = sample(tester);
        expect(canvas.trails, visible ? 3 : 0);
        final expected = sample(tester, phase: elapsed.clamp(0, 2400) / 2400);
        expect(canvas.dots.keys, expected.dots.keys);
        for (final entry in canvas.dots.entries) {
          expect(
            entry.value.opacity,
            closeTo(expected.dots[entry.key]!.opacity, 1e-6),
          );
        }
      }
    },
  );

  testWidgets('editing suspends the phase and still allows busy dots', (
    tester,
  ) async {
    Widget editor(bool locked, [HeroLinkState state = HeroLinkState.active]) =>
        HeroSignalPause(paused: locked, child: scene(state, width: 310));
    await tester.pumpWidget(editor(false));
    await tester.pump(const Duration(milliseconds: 800));
    final left = sample(tester).dots;
    await tester.pumpWidget(editor(true));
    await tester.pump(const Duration(seconds: 6));
    expect(tester.hasRunningAnimations, isFalse);
    expect(sample(tester).dots, left);
    await tester.pumpWidget(editor(false));
    expect(sample(tester).dots, left);
    await tester.pump(const Duration(milliseconds: 400));
    expect(sample(tester).dots, sample(tester, phase: .5).dots);
    await tester.pumpWidget(editor(true, HeroLinkState.changing));
    expect(tester.hasRunningAnimations, isTrue);
  });

  testWidgets('nested routes pause the sweep until the last cover is gone', (
    tester,
  ) async {
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        home: scene(HeroLinkState.active, width: 310),
      ),
    );
    await tester.pump(const Duration(milliseconds: 800));
    final left = sample(tester).dots;
    final context = tester.element(find.byType(HeroSignal));
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => const SizedBox(height: 100),
    );
    await tester.pump();
    await tester.pumpAndSettle();
    showDialog<void>(context: context, builder: (_) => const Dialog());
    await tester.pumpAndSettle();
    key.currentState!.pop();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 9));
    expect(tester.hasRunningAnimations, isFalse);
    expect(sample(tester).dots, left);
    key.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(sample(tester).dots, sample(tester, phase: .5).dots);
  });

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
