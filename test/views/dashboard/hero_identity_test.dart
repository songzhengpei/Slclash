import 'package:fl_clash/views/dashboard/hero_identity.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'micro-engraved 06 medallion keeps square footprint and paints distinct state cues',
    (tester) async {
      for (final luminous in [false, true]) {
        for (final state in HeroLinkState.values) {
          await tester.pumpWidget(
            Center(
              child: HeroIdentityMark(
                state: state,
                ink: luminous ? Colors.white : Colors.green,
                luminous: luminous,
              ),
            ),
          );
          final mark = find.byType(HeroIdentityMark);
          expect(tester.getSize(mark), const Size(28, 28));
          final canvas = find.descendant(
            of: mark,
            matching: find.byType(CustomPaint),
          );
          expect(
            find.descendant(of: mark, matching: find.byType(DecoratedBox)),
            findsNothing,
          );

          // Upper branch contours:
          // - active: 2 contours (continuous shaft + arrowhead chevron)
          // - idle: 3 contours (broken stub + tail shaft + arrowhead chevron)
          // - paused / changing / failed: 1 contour (stub before terminal cue)
          final contours = switch (state) {
            HeroLinkState.active => 2,
            HeroLinkState.idle => 3,
            _ => 1,
          };
          final pattern = paints
            // Circular translucent glass medallion base, radial gleam, rim.
            ..circle(radius: 14)
            ..circle(radius: 14)
            ..circle(style: PaintingStyle.stroke)
            // Lower muted branch.
            ..path(style: PaintingStyle.stroke)
            // Upper state-specific primary branch.
            ..something((method, args) {
              if (method != #drawPath) return false;
              final metrics = (args.first as Path).computeMetrics().toList();
              final connected = metrics.first.length > 14;
              return metrics.length == contours &&
                  connected == (state == HeroLinkState.active);
            });

          if (state == HeroLinkState.active) {
            pattern
              ..circle(radius: 3.4)
              ..circle(radius: 1.85);
          } else {
            pattern.circle(radius: 1.65);
          }

          switch (state) {
            case HeroLinkState.changing:
              pattern
                ..circle(radius: 1.05)
                ..circle(radius: 1.05)
                ..circle(radius: 1.05);
            case HeroLinkState.paused:
              pattern
                ..line(p1: const Offset(16.5, 7.2))
                ..line(p1: const Offset(19.7, 7.2));
            case HeroLinkState.failed:
              pattern
                ..line(p1: const Offset(16.9, 7.4))
                ..line(p1: const Offset(21.1, 7.4));
            case HeroLinkState.idle:
            case HeroLinkState.active:
              break;
          }

          expect(canvas, pattern);
          expect(tester.hasRunningAnimations, isFalse);
        }
      }
    },
  );

  testWidgets('medallion scales cleanly with custom height parameter', (
    tester,
  ) async {
    await tester.pumpWidget(
      const Center(
        child: HeroIdentityMark(
          state: HeroLinkState.active,
          height: 36,
          ink: Colors.white,
          luminous: true,
        ),
      ),
    );
    expect(tester.getSize(find.byType(HeroIdentityMark)), const Size(36, 36));
  });
}
