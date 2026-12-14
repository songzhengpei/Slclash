import 'dart:ui' as ui;

import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/views/dashboard/hero_identity.dart';
import 'package:fl_clash/views/dashboard/hero_identity_lab.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only a confirmed running session gets the connected mark', () {
    for (final (active, paused, failed, transitioning, expected) in [
      (false, false, false, false, HeroLinkState.idle),
      (false, false, false, true, HeroLinkState.changing),
      (true, false, false, true, HeroLinkState.changing),
      (true, false, false, false, HeroLinkState.active),
      (false, false, true, true, HeroLinkState.failed),
      (false, true, false, true, HeroLinkState.paused),
    ]) {
      expect(
        heroIdentityState(
          active: active,
          paused: paused,
          failed: failed,
          transitioning: transitioning,
        ),
        expected,
      );
    }
  });

  test('white labels retain contrast across outbound fill transitions', () {
    for (final spec in StaticThemeSpec.values) {
      final colors = SurgeTheme.fromColors(
        spec.colors,
        stateColors: spec.stateColors,
      ).semantic;
      for (final target in [colors.dashboardDynamicActive, colors.paused]) {
        for (var step = 0; step <= 20; step++) {
          final base = Color.lerp(colors.dashboardInactive, target, step / 20)!;
          final surface = Color(heroIdentityFill(base).toARGB32());
          final label = Color(
            Color.alphaBlend(heroIdentitySecondary, surface).toARGB32(),
          );
          expect(
            (label.computeLuminance() + 0.05) /
                (surface.computeLuminance() + 0.05),
            greaterThanOrEqualTo(4.5),
          );
        }
      }
    }
    expect(heroIdentityFill(Colors.black), Colors.black);
  });

  for (final identity in [HeroIdentity.route, HeroIdentity.orbit]) {
    testWidgets('$identity keeps the icon slot and paints state cues', (
      tester,
    ) async {
      for (final state in HeroLinkState.values) {
        await tester.pumpWidget(
          Center(
            child: HeroIdentityMark(identity: identity, state: state, size: 38),
          ),
        );
        final mark = find.byType(HeroIdentityMark);
        expect(tester.getSize(mark), const Size.square(38));
        final ink = find.descendant(
          of: mark,
          matching: find.byType(CustomPaint),
        );
        final style = state == HeroLinkState.active
            ? PaintingStyle.fill
            : PaintingStyle.stroke;
        final pattern = paints;
        if (identity == HeroIdentity.route) {
          pattern
            ..path()
            ..circle(style: style)
            ..path()
            ..circle(style: style);
        } else {
          pattern
            ..arc()
            ..circle(style: style);
        }
        switch (state) {
          case HeroLinkState.changing:
            pattern
              ..circle(radius: 1.2)
              ..circle(radius: 1.2)
              ..circle(radius: 1.2);
          case HeroLinkState.paused:
            pattern
              ..line(p1: const Offset(-2.1, -3.2))
              ..line();
          case HeroLinkState.failed:
            pattern
              ..line(p1: const Offset(-2.6, -2.6))
              ..line();
          case HeroLinkState.idle:
          case HeroLinkState.active:
            break;
        }
        expect(ink, pattern);
        expect(tester.hasRunningAnimations, isFalse);
      }
    });

    test('$identity paints only outside the text and status area', () async {
      const padding = EdgeInsets.symmetric(horizontal: 18, vertical: 10);
      const size = Size(320, 80);
      final recorder = ui.PictureRecorder();
      HeroIdentityPattern(identity, padding).paint(Canvas(recorder), size);
      final picture = recorder.endRecording();
      final image = await picture.toImage(320, 80);
      final data = await image.toByteData();
      image.dispose();
      picture.dispose();
      var visible = 0;
      final content = padding.deflateRect(Offset.zero & size);
      for (var y = 0; y < 80; y++) {
        for (var x = 0; x < 320; x++) {
          if (data!.getUint8(4 * (320 * y + x) + 3) == 0) continue;
          expect(content.contains(Offset(x + 0.5, y + 0.5)), isFalse);
          visible++;
        }
      }
      expect(visible, greaterThan(0));
    });
  }
}
