import 'dart:ui' as ui;

import 'package:fl_clash/widgets/surge/surge_selection_lens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'registered lens exposes all geometry, film and lighting uniforms',
    (tester) async {
      await tester.runAsync(() async {
        final program = await ui.FragmentProgram.fromAsset(
          'shaders/surge_selection_lens.frag',
        );
        final shader = program.fragmentShader();
        try {
          for (int i = 2; i <= 13; i++) {
            shader.setFloat(i, 1);
          }
          if (ui.ImageFilter.isShaderFilterSupported) {
            expect(ui.ImageFilter.shader(shader), isA<ui.ImageFilter>());
          }
        } finally {
          shader.dispose();
        }
      });
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unsupported renderer paints the original plate at the same bounds',
    (tester) async {
      const key = ValueKey('sample');
      const plate = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.all(Radius.circular(22)),
          color: Color(0x0a849bb3),
          border: Border.fromBorderSide(
            BorderSide(width: .6, color: Color(0x22738ba4)),
          ),
        ),
      );
      Future<List<int>> render(bool enabled) async {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: RepaintBoundary(
                key: key,
                child: SizedBox(
                  width: 80,
                  height: 50,
                  child: enabled
                      ? const SurgeSelectionLens(
                          radius: 22,
                          film: Color(0x0a849bb3),
                          dark: false,
                          child: plate,
                        )
                      : plate,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(key),
        );
        expect(boundary.size, const Size(80, 50));
        return (await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          try {
            return (await image.toByteData())!.buffer.asUint8List();
          } finally {
            image.dispose();
          }
        }))!;
      }

      final original = await render(false);
      final actual = await render(true);
      if (!ui.ImageFilter.isShaderFilterSupported) {
        expect(actual, orderedEquals(original));
      }
      expect(tester.binding.hasScheduledFrame, isFalse);
    },
  );
}
