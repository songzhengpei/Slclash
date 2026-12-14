import 'package:fl_clash/common/icons.dart';
import 'package:fl_clash/widgets/surge/surge_nav_lab.dart';
import 'package:fl_clash/widgets/surge/surge_sheet_lab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sheet selection stays disabled outside the profile experiment', () {
    expect(sheetLabEnabled, isFalse);
    selectSheetFinish(SheetFinish.matte);
    expect(currentSheetFinish, SheetFinish.original);
  });

  testWidgets('all twelve finishes fit at 1080 × 2400 and 450 dpi', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 450 / 160;
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.padding = const FakeViewPadding(top: 127, bottom: 135);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: SafeArea(
          child: SurgeFinishDialog(
            selected: NavFinish.glass,
            sheet: SheetFinish.layered,
          ),
        ),
      ),
    );
    expect(find.byType(InkWell).hitTestable(), findsNWidgets(12));
    expect(
      tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position
          .maxScrollExtent,
      0,
    );
  });

  testWidgets('small screens keep both sets of finishes selectable', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 480);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var nav = NavFinish.glass;
    var sheet = SheetFinish.layered;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final result = await showDialog<Enum>(
                  context: context,
                  builder: (_) =>
                      SurgeFinishDialog(selected: nav, sheet: sheet),
                );
                if (result is NavFinish) nav = result;
                if (result is SheetFinish) sheet = result;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    Future<void> open() async {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byIcon(SurgeIcons.confirm), findsNWidgets(2));
    }

    Future<void> choose(Finder label) async {
      await tester.ensureVisible(label);
      await tester.pumpAndSettle();
      await tester.tap(label);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
    }

    await open();
    final labels = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(Text),
    );
    expect(tester.widgetList<Text>(labels).map((text) => text.data), [
      '底栏材质',
      '原版',
      '底缘渐隐',
      '无采样磨砂',
      '局部高斯',
      '透光毛玻璃',
      '边缘折射',
      '弹层材质',
      '原版',
      '细腻磨砂',
      '局部毛玻璃',
      '轻遮罩毛玻璃',
      '整面毛玻璃',
      '整面＋玻璃控件',
    ]);
    final originals = find.text('原版');
    await choose(originals.last);
    expect(sheet, SheetFinish.original);
    expect(nav, NavFinish.glass);
    await open();
    await choose(originals.first);
    expect(nav, NavFinish.original);
    expect(sheet, SheetFinish.original);
    await open();
    for (var i = 0; i < 2; i++) {
      expect(
        tester.getCenter(find.byIcon(SurgeIcons.confirm).at(i)).dy,
        tester.getCenter(originals.at(i)).dy,
      );
    }
    await choose(find.text('轻遮罩毛玻璃'));
    expect(sheet, SheetFinish.balanced);
    await open();
    await choose(find.text('整面毛玻璃'));
    expect(sheet, SheetFinish.full);
    await open();
    await choose(find.text('整面＋玻璃控件'));
    expect(sheet, SheetFinish.layered);
    expect(nav, NavFinish.original);
  });
}
