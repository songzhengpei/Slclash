import 'package:fl_clash/common/measure.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/proxies/common.dart';
import 'package:fl_clash/views/proxies/header_lab.dart';
import 'package:fl_clash/views/proxies/header_material.dart';
import 'package:fl_clash/widgets/app_bar/sl_app_bar_buttons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('lab is opt-in and stays disabled in debug', () {
    expect(headerLabEnabled, isFalse);
    expect(headerMaterialChoice.value, HeaderMaterial.clear);
  });

  test('rejects partial reveal, approaching next header and list end', () {
    bool fits(double offset, {double max = 3000}) => headerLabHasRoom(
      counts: const [0, 20, 0],
      offset: offset,
      maxOffset: max,
      headerHeight: 74,
      rowHeight: 61,
    );
    expect(fits(50), isFalse);
    expect(fits(179), isFalse);
    expect(fits(180), isTrue);
    expect(fits(850), isFalse);
    expect(fits(180, max: 667), isFalse);
  });

  testWidgets('short tap keeps popup and long press changes only the surface', (
    tester,
  ) async {
    final lab = HeaderLab();
    addTearDown(lab.dispose);
    addTearDown(() => headerMaterialChoice.value = HeaderMaterial.clear);
    final scroll = ScrollController(initialScrollOffset: 250);
    addTearDown(scroll.dispose);
    lab.controller.value = scroll;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            actions: [
              lab.target(
                counts: () => [100],
                child: const SlAppBarOverflowButton(
                  popup: Text('normal'),
                  tooltip: 'more',
                ),
              ),
            ],
          ),
          body: ListView(
            controller: scroll,
            children: const [SizedBox(height: 5000)],
          ),
        ),
      ),
    );
    final button = find.byType(SlAppBarOverflowButton);
    globalState.measure = Measure.of(tester.element(button), 1);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('normal'), findsOneWidget);
    Navigator.pop(tester.element(button));
    await tester.pumpAndSettle();
    await tester.longPress(button);
    await tester.pumpAndSettle();
    expect(find.text('normal'), findsNothing);
    expect(find.text('原实色'), findsOneWidget);
    expect(find.text('00 局部高斯'), findsOneWidget);
    expect(find.text('03 保色磨砂'), findsOneWidget);
    final selected = find.widgetWithText(CheckedPopupMenuItem<int>, '04 轻透磨砂');
    expect(tester.widget<CheckedPopupMenuItem<int>>(selected).checked, isTrue);
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<int>, '03 保色磨砂'));
    await tester.pumpAndSettle();
    expect(headerMaterialChoice.value, HeaderMaterial.glass);
    expect(scroll.offset, 250);
    await tester.longPress(button);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<int>, '04 轻透磨砂'));
    await tester.pumpAndSettle();
    expect(headerMaterialChoice.value, HeaderMaterial.clear);
    expect(scroll.offset, 250);
    expect(find.text('原实色'), findsNothing);

    await tester.longPress(button);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('同轨滚动'));
    await tester.pump();
    await tester.pump();
    final row = getProxyTileHeight();
    await tester.pump(const Duration(seconds: 3));
    expect(scroll.offset, closeTo(250 + 3 * row, .1));
    await tester.pump(const Duration(milliseconds: 650));
    expect(scroll.offset, closeTo(250 + 8 * row, .1));
    await tester.pump(const Duration(milliseconds: 850));
    expect(scroll.offset, closeTo(250 + 6 * row, .1));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 1));
    expect(scroll.offset, 250);

    await tester.longPress(button);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('同轨滚动'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    final interrupted = scroll.offset;
    expect(interrupted, greaterThan(250));
    lab.cancel();
    await tester.pump(const Duration(seconds: 6));
    expect(scroll.offset, interrupted);
  });
}
