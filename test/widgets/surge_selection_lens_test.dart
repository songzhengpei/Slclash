import 'dart:ui' as ui;

import 'package:fl_clash/widgets/surge/surge_selection_lens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('lens follows retained ancestors without repainting its clip', () {
    const dpr = 2.8125;
    const bounds = Rect.fromLTWH(4.5, 6, 80, 50);
    final samples = <Rect>[];
    // Stand in for the Impeller filter so this runs on the Skia test host.
    final lens = SelectionLensLayer((pixels, origin) {
      expect(origin, Offset.zero);
      samples.add(pixels);
      return ui.ImageFilter.blur(sigmaX: 1, sigmaY: 1);
    })..bounds = bounds;
    final root = TransformLayer(
      transform: Matrix4.diagonal3Values(dpr, dpr, 1),
    );
    final page = OffsetLayer(offset: const Offset(10, 20));
    final selection = TransformLayer(transform: Matrix4.identity());
    final clip = ClipRRectLayer(
      clipRRect: RRect.fromRectAndRadius(bounds, const Radius.circular(22)),
    );
    root.append(page);
    page.append(selection);
    selection.append(clip);
    clip.append(lens);
    addTearDown(root.dispose);

    void compose() => root.buildScene(ui.SceneBuilder()).dispose();
    compose();
    page.offset += const Offset(0, 37.25);
    compose();
    selection.transform = Matrix4.translationValues(63.125, 0, 0);
    compose();
    page.offset -= const Offset(0, 37.25);
    compose();
    Rect expected(double x, double y) =>
        Rect.fromLTWH(x * dpr, y * dpr, 80 * dpr, 50 * dpr);
    expect(samples, [
      expected(14.5, 26),
      expected(14.5, 63.25),
      expected(77.625, 63.25),
      expected(77.625, 26),
    ]);
  });

  test('stretch pass moves the texture origin independently of the light', () {
    const dpr = 2.8125;
    final root = TransformLayer(
      transform: Matrix4.diagonal3Values(dpr, dpr, 1),
    );
    final shell = OffsetLayer(offset: const Offset(0, 40));
    final stretch = ImageFilterLayer(
      imageFilter: ui.ImageFilter.matrix(Matrix4.identity().storage),
      offset: const Offset(0, 20),
    );
    final scroll = OffsetLayer(offset: const Offset(0, -8));
    final samples = <(Offset, Offset)>[];
    final lens = SelectionLensLayer((pixels, origin) {
      samples.add((pixels.topLeft, pixels.topLeft - origin));
      return ui.ImageFilter.blur(sigmaX: 1, sigmaY: 1);
    })..bounds = const Rect.fromLTWH(32, 120, 80, 50);
    root.append(shell);
    shell.append(stretch);
    stretch.append(scroll);
    scroll.append(lens);
    addTearDown(root.dispose);
    void compose() => root.buildScene(ui.SceneBuilder()).dispose();
    compose();
    stretch.offset += const Offset(0, 10);
    compose();
    scroll.offset -= const Offset(0, 10);
    compose();
    Offset point(double y) => Offset(32, y) * dpr;
    expect(samples, [
      (point(172), point(112)),
      (point(182), point(112)),
      (point(172), point(102)),
    ]);
  });
  testWidgets(
    'registered lens exposes all geometry, film and lighting uniforms',
    (tester) async {
      await tester.runAsync(() async {
        final program = await ui.FragmentProgram.fromAsset(
          'shaders/surge_selection_lens.frag',
        );
        final shader = program.fragmentShader();
        try {
          for (int i = 2; i <= 17; i++) {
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
