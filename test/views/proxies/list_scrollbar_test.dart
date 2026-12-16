import 'package:fl_clash/views/proxies/list.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('proxy thumb fades and stays draggable beyond its painted edge', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ProxyListScrollbar(
          polished: true,
          controller: controller,
          child: ListView.builder(
            controller: controller,
            itemCount: 300,
            itemExtent: 60,
            itemBuilder: (_, _) => const SizedBox(),
          ),
        ),
      ),
    );
    final bar = find.byType(RawScrollbar);
    final painter = tester
        .widgetList<CustomPaint>(
          find.descendant(of: bar, matching: find.byType(CustomPaint)),
        )
        .map((paint) => paint.foregroundPainter)
        .whereType<ScrollbarPainter>()
        .single;
    final opacity = painter.fadeoutOpacityAnimation;
    expect(opacity.value, 0);
    expect(painter.thickness, 3);
    expect(tester.widget<RawScrollbar>(bar).trackVisibility, isFalse);

    final halfway = controller.position.maxScrollExtent / 2;
    controller.jumpTo(halfway);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(opacity.value, 1);

    final gesture = await tester.startGesture(
      tester.getRect(bar).centerRight - const Offset(26, 0),
    );
    // Start within the list's touch slop so the thumb can claim the drag.
    await gesture.moveBy(const Offset(0, 4));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.moveBy(const Offset(0, 56));
    await tester.pump();
    expect(controller.offset, greaterThan(halfway + 600));
    await gesture.up();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(opacity.value, 0);
  });
}
