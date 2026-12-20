import 'package:fl_clash/views/dashboard/hero_identity.dart';
import 'package:fl_clash/views/dashboard/widgets/hero_link_path.dart';
import 'package:fl_clash/views/dashboard/widgets/hero_signal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Paint is reused by the painter. Capture its alpha at draw time.
class _DotCanvas extends TestRecordingCanvas {
  final dots = <Offset, ({double radius, double opacity})>{};

  @override
  void drawCircle(Offset c, double radius, Paint paint) {
    if (c.dx > 90 && c.dx < 268) {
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
          child: HeroLinkPath(state: state, color: Colors.teal),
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
          state != HeroLinkState.failed,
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
        if (state == HeroLinkState.idle || state == HeroLinkState.active) {
          const throughSlash = Offset(2, 2);
          const throughTick = Offset(-1.1, 1.5);
          final open = state == HeroLinkState.idle;
          mark.path(
            color: Colors.teal,
            includes: [open ? throughTick : throughSlash],
            excludes: [open ? throughSlash : throughTick],
          );
        } else if (state == HeroLinkState.paused) {
          mark.path(
            color: Colors.teal,
            includes: [Offset.zero],
            excludes: [const Offset(-2.25, 0), const Offset(2.25, 0)],
          );
        }
        if (state != HeroLinkState.changing && state != HeroLinkState.failed) {
          mark
            ..path(style: PaintingStyle.fill)
            ..path(includes: [const Offset(0, 6.9)], excludes: [Offset.zero]);
          expect(signal, mark);
        }
        if (dark) {
          expect(signal, mark..path(color: const Color(0xFFDBE6FF)));
        } else if (state == HeroLinkState.active ||
            state == HeroLinkState.idle) {
          expect(signal, paints..line(color: const Color(0xFFD49A42)));
        }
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
      await tester.pump(const Duration(milliseconds: 2300));
      expect(highlights(), left);
    },
  );

  testWidgets('static cues distinguish the open, flowing and held paths', (
    tester,
  ) async {
    final rail = find.descendant(
      of: find.byType(HeroLinkPath),
      matching: find.byType(CustomPaint),
    );
    await tester.pumpWidget(scene(HeroLinkState.idle, reduced: true));
    expect(
      rail,
      paints
        ..circle(style: PaintingStyle.fill)
        ..circle(radius: 2.8, style: PaintingStyle.stroke),
    );
    await tester.pumpWidget(scene(HeroLinkState.active, reduced: true));
    expect(
      rail,
      paints
        ..path(style: PaintingStyle.stroke)
        ..path(style: PaintingStyle.stroke)
        ..circle(radius: 2.8),
    );
    await tester.pumpWidget(scene(HeroLinkState.paused, reduced: true));
    expect(
      rail,
      paints
        ..line(p1: const Offset(80.9, 14), p2: const Offset(80.9, 26))
        ..line(p1: const Offset(86.1, 14), p2: const Offset(86.1, 26)),
    );
    for (final state in HeroLinkState.values) {
      await tester.pumpWidget(scene(state, width: 8));
      expect(tester.takeException(), isNull);
    }
  });
}
