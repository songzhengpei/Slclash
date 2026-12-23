import 'package:fl_clash/widgets/sheet_surface.dart';
import 'package:fl_clash/widgets/surge/surge_sheet_finish.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('layered sheet over a fixed backdrop, ${brightness.name}', (
      tester,
    ) async {
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 240);
      const key = ValueKey('sheet-and-backdrop');
      final dark = brightness == Brightness.dark;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: Center(
            child: RepaintBoundary(
              key: key,
              child: SizedBox(
                width: 320,
                height: 240,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Both edges and flat areas expose changes in blur and tint.
                    const Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: ColoredBox(color: Color(0xff1655aa))),
                        Expanded(child: ColoredBox(color: Color(0xffe88c43))),
                      ],
                    ),
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: SheetSurface(
                        finish: SheetFinish.layered,
                        glass04: true,
                        color: dark ? Colors.black : Colors.white,
                        header: const SizedBox(width: 320, height: 54),
                        body: const SizedBox(width: 320, height: 126),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byKey(key),
        matchesGoldenFile('goldens/sheet_layered_${brightness.name}.png'),
      );
    });
  }
}
