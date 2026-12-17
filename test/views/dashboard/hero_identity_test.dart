import 'package:fl_clash/views/dashboard/hero_identity.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('fork keeps its footprint and paints distinct state cues', (
    tester,
  ) async {
    for (final state in HeroLinkState.values) {
      await tester.pumpWidget(
        Center(
          child: SizedBox(
            width: 175,
            child: HeroIdentityMark(
              state: state,
              height: 90,
              ink: Colors.green,
            ),
          ),
        ),
      );
      final mark = find.byType(HeroIdentityMark);
      expect(tester.getSize(mark), const Size(175, 90));
      final ink = find.descendant(of: mark, matching: find.byType(CustomPaint));
      final pattern = paints;
      expect(
        find.descendant(of: mark, matching: find.byType(DecoratedBox)),
        findsNothing,
      );
      // The first contour reaches the arrow only when connected.
      // Idle has a separate shaft, other states replace the arrow.
      final contours = switch (state) {
        HeroLinkState.active => 2,
        HeroLinkState.idle => 3,
        _ => 1,
      };
      pattern
        ..path(style: PaintingStyle.stroke)
        ..something((method, args) {
          if (method != #drawPath) return false;
          final paths = (args.first as Path).computeMetrics().toList();
          final connected = paths.first.length > 110;
          return paths.length == contours &&
              connected == (state == HeroLinkState.active);
        })
        ..circle(radius: 12)
        ..circle(x: 12, y: 45, radius: 6, color: Colors.green)
        ..translate(x: 137, y: 19);
      switch (state) {
        case HeroLinkState.changing:
          pattern
            ..circle(radius: 2.6)
            ..circle(radius: 2.6)
            ..circle(radius: 2.6);
        case HeroLinkState.paused:
          pattern
            ..line(p1: const Offset(-5, -9))
            ..line();
        case HeroLinkState.failed:
          pattern
            ..line(p1: const Offset(-7, -7))
            ..line();
        case HeroLinkState.idle:
        case HeroLinkState.active:
          break;
      }
      expect(ink, pattern);
      expect(tester.hasRunningAnimations, isFalse);
    }
  });
}
