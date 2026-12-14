import 'dart:async';
import 'dart:developer' show Timeline;
import 'dart:ui' show FrameTiming;

import 'package:fl_clash/common/icons.dart';
import 'package:fl_clash/widgets/surge/surge_nav_lab.dart';
import 'package:fl_clash/widgets/surge/surge_nav_shape.dart';
import 'package:fl_clash/widgets/surge/surge_sheet_lab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host({VoidCallback? onTap, VoidCallback? onPageTap, Key? key}) {
  return MaterialApp(
    home: Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onPageTap,
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: SurgeNavLab(
              key: key,
              childBuilder: (context, finish) => Padding(
                padding: const EdgeInsets.all(20),
                child: InkWell(onTap: onTap, child: Text(finish.name)),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

void main() {
  test('shape experiments stay disabled outside profile', () {
    expect(navShapeEnabled, isFalse);
    expect(navShape.value, NavShape.original);
  });

  testWidgets('shape and finish segments return independent choices', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 340);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Enum? result;
    var shape = NavShape.base;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showDialog<Enum>(
                  context: context,
                  builder: (_) => SurgeFinishDialog(
                    selected: NavFinish.glass,
                    sheet: SheetFinish.layered,
                    shape: shape,
                  ),
                );
                if (result case final NavShape choice) shape = choice;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    Future<void> tap(String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    void check(String selected) {
      expect(find.text('原版'), findsOneWidget);
      final mark = find.byIcon(SurgeIcons.confirm);
      expect(mark, findsOneWidget);
      expect(
        tester.getCenter(mark).dy,
        tester.getCenter(find.text(selected)).dy,
      );
    }

    await tap('open');
    check('一体底座');
    const shapes = {
      NavShape.original: '原版',
      NavShape.floating: '悬浮胶囊',
      NavShape.dock: '贴底横栏',
      NavShape.integrated: '无框融入',
      NavShape.base: '一体底座',
      NavShape.beacon: '一体底座 · 顶标',
    };
    final labels = find.descendant(
      of: find.byType(SurgeFinishDialog),
      matching: find.byType(Text),
    );
    expect(tester.widgetList<Text>(labels).map((text) => text.data), [
      '底栏形状',
      '底栏材质',
      '弹层材质',
      ...shapes.values,
    ]);
    await tap('底栏材质');
    check('透光毛玻璃');
    await tap('弹层材质');
    check('整面＋玻璃控件');
    await tap('底栏形状');
    check('一体底座');
    expect(result, isNull);
    for (final entry in shapes.entries) {
      await tap(entry.value);
      expect(result, entry.key);
      expect(find.byType(Dialog), findsNothing);
      await tap('open');
      check(entry.value);
    }

    for (final (label, choice) in [
      ('底栏材质', NavFinish.original),
      ('弹层材质', SheetFinish.original),
    ]) {
      await tap(label);
      await tap('原版');
      expect(result, choice);
      await tap('open');
      check('一体底座 · 顶标');
    }
    await tap('弹层材质');
    await tap('整面＋玻璃控件');
    expect(result, SheetFinish.layered);
  });

  testWidgets('long press selects a process-local finish without a tap', (
    tester,
  ) async {
    expect(navLabEnabled, isFalse);
    var taps = 0;
    var pageTaps = 0;
    await tester.pumpWidget(
      _host(onTap: () => taps++, onPageTap: () => pageTaps++),
    );
    final bar = find.text('glass');
    await tester.tap(bar);
    expect(taps, 1);
    await tester.tapAt(tester.getCenter(bar) - const Offset(0, 16));
    expect(pageTaps, 1);
    await tester.longPress(bar);
    await tester.pumpAndSettle();
    expect(taps, 1);
    final labels = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(Text),
    );
    expect(tester.widgetList<Text>(labels).map((text) => text.data), [
      '原版',
      '底缘渐隐',
      '无采样磨砂',
      '局部高斯',
      '透光毛玻璃',
      '边缘折射',
    ]);
    expect(
      tester.getCenter(find.byIcon(SurgeIcons.confirm)).dy,
      tester.getCenter(find.text('透光毛玻璃')).dy,
    );
    await tester.tap(find.text('边缘折射'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    await tester.pumpWidget(_host(key: UniqueKey()));
    await tester.pumpAndSettle();
    expect(find.text('lens'), findsOneWidget);
    await tester.longPress(find.text('lens'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('透光毛玻璃'));
    await tester.pumpAndSettle();
    expect(bar, findsOneWidget);
  });

  testWidgets('only dumps the last 600 timings in bounded batches on open', (
    tester,
  ) async {
    final lines = <String>[];
    await runZoned(
      () async {
        await tester.pumpWidget(_host());
        final start = Timeline.now;
        tester.platformDispatcher.onReportTimings!(
          List.generate(602, (index) {
            final t = start + index * 10;
            return FrameTiming(
              vsyncStart: t - 1,
              buildStart: t,
              buildFinish: t + 2,
              rasterStart: t + 3,
              rasterFinish: t + 7,
              rasterFinishWallTime: t + 7,
            );
          }),
        );
        expect(lines, isEmpty);
        await tester.longPress(find.text('glass'));
        await tester.pumpAndSettle();
        const prefix = 'R03_FRAMES glass ';
        expect(lines.length, greaterThan(1));
        expect(lines.every((line) => line.length <= 3000), isTrue);
        expect(
          lines.map((line) => line.substring(prefix.length)).join(),
          List.generate(600, (i) => '${start + (i + 2) * 10},2,4,8;').join(),
        );
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        lines.clear();
        await tester.longPress(find.text('glass'));
        await tester.pumpAndSettle();
        expect(lines, [prefix]);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
      },
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) {
          if (line.startsWith('R03_FRAMES ')) {
            lines.add(line);
          } else {
            parent.print(zone, line);
          }
        },
      ),
    );
  });
}
