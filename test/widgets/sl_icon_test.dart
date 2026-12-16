import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:fl_clash/common/icons.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('profile opt-in respects icon size, scaling and semantic label', (
    tester,
  ) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: IconTheme(
            data: IconThemeData(
              color: Colors.black,
              size: 20,
              applyTextScaling: true,
            ),
            child: Center(
              child: SlIcon(
                SurgeIcons.search,
                renewal: true,
                semanticLabel: 'Find',
              ),
            ),
          ),
        ),
      ),
    );
    expect(
      tester.getSize(find.byIcon(SurgeIcons.search)),
      const Size.square(30),
    );
    expect(find.bySemanticsLabel('Find'), findsOneWidget);
    expect(find.byType(CustomPaint), findsOneWidget);
  });
  testWidgets(
    'legacy and unknown icons retain the original font implementation',
    (tester) async {
      for (final icon in const [
        SlIcon(SurgeIcons.search),
        SlIcon(Icons.ac_unit, renewal: true),
        SlIcon(SurgeIcons.link, renewal: true),
        SlIcon(SurgeIcons.profileFile, renewal: true),
        SlIcon(SurgeIcons.scanProfile, renewal: true),
      ]) {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Center(child: icon),
          ),
        );
        expect(find.byType(RichText), findsOneWidget);
        expect(find.byType(CustomPaint), findsNothing);
      }
    },
  );
  testWidgets('all three vector families render and preserve signal colors', (
    tester,
  ) async {
    Future<Uint8List> pixels(
      IconData icon, {
      Color color = Colors.black,
      double opacity = 1,
      bool? duotone,
      TextDirection direction = TextDirection.ltr,
    }) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: direction,
          child: Center(
            child: IconTheme(
              data: IconThemeData(opacity: opacity, color: color),
              child: RepaintBoundary(
                key: const Key('glyph'),
                child: SlIcon(icon, size: 24, renewal: true, duotone: duotone),
              ),
            ),
          ),
        ),
      );
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const Key('glyph')),
      );
      return (await tester.runAsync(() async {
        final image = await boundary.toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        image.dispose();
        return data!.buffer.asUint8List();
      }))!;
    }

    for (final icon in [SurgeIcons.add, SurgeIcons.network, SurgeIcons.code]) {
      expect(SlIcon.supports(icon), isTrue);
      expect((await pixels(icon)).any((value) => value != 0), isTrue);
    }
    final colored = await pixels(SurgeIcons.requests);
    final mono = await pixels(SurgeIcons.requests, duotone: false);
    expect(colored, isNot(equals(mono)));
    final disabled = await pixels(
      SurgeIcons.requests,
      color: const Color(0x80ff0000),
      opacity: .5,
    );
    var maxAlpha = 0;
    for (var i = 0; i < disabled.length; i += 4) {
      expect(disabled[i + 1], 0);
      expect(disabled[i + 2], 0);
      if (disabled[i + 3] > maxAlpha) maxAlpha = disabled[i + 3];
    }
    expect(maxAlpha, inInclusiveRange(62, 65));
    final left = await pixels(SurgeIcons.back);
    final right = await pixels(SurgeIcons.back, direction: TextDirection.rtl);
    expect(left, isNot(equals(right)));
  });
}
