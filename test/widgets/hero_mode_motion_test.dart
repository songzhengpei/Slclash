import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/widgets/hero_control_dock.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(
  Mode mode,
  FutureOr<void> Function(Mode) onChange, {
  bool reduce = false,
}) {
  const spec = StaticThemeSpec.grayBlackLight;
  final typography = buildSlclashTextTheme();
  return MaterialApp(
    theme: ThemeData(
      colorScheme: spec.colorScheme,
      textTheme: typography,
      extensions: [
        SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
        SurgeTypography.fromTextTheme(typography),
      ],
    ),
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduce),
      child: Center(
        child: SizedBox(
          width: 306,
          child: HeroModeSegmentedControl(
            value: mode,
            items: const [
              SurgeSegmentedItem(value: Mode.rule, label: '规则'),
              SurgeSegmentedItem(value: Mode.direct, label: '直连'),
              SurgeSegmentedItem(value: Mode.global, label: '全局'),
            ],
            onChanged: onChange,
            hitHeight: 44,
            trackHeight: 38,
            outerRadius: 13,
            thumbRadius: 10,
            padding: const EdgeInsets.all(3),
          ),
        ),
      ),
    ),
  );
}

final _control = find.byType(HeroModeSegmentedControl);
final _clip = find.descendant(of: _control, matching: find.byType(ClipRRect));
final _thumb = find.descendant(of: _clip, matching: find.byType(DecoratedBox));

void main() {
  testWidgets('the opaque thumb and selected ink cross each glyph together', (
    tester,
  ) async {
    final taps = <Mode>[];
    final pending = Completer<void>();
    await tester.pumpWidget(
      _host(Mode.rule, (mode) {
        taps.add(mode);
        return pending.future;
      }),
    );
    final initial = tester.getRect(_thumb);
    final direct = tester.getRect(find.text('直连'));
    final style = tester.widget<Text>(find.text('直连')).style!;
    expect(style.fontSize, 15);
    expect(style.fontWeight, FontWeight.w500);
    expect(find.byType(SurgePressable), findsNothing);
    final down = await tester.startGesture(tester.getCenter(find.text('全局')));
    await tester.pump(const Duration(milliseconds: 80));
    expect(taps, isEmpty);
    expect(tester.getRect(_thumb), initial);
    await down.up();
    await tester.pump();
    expect(tester.getRect(_thumb), initial);
    final selected = find.descendant(
      of: _clip,
      matching: find.byType(RichText),
    );
    expect(selected, findsNWidgets(3));
    final ink = tester.widget<RichText>(selected.at(1)).text.style!;
    expect(ink.color, isNot(style.color));
    expect(tester.getRect(selected.at(1)), direct);
    var crossing = false;
    var previous = initial.left;
    for (var i = 0; i < 28; i++) {
      await tester.pump(const Duration(milliseconds: 8));
      final thumb = tester.getRect(_thumb);
      final clipper = tester.widget<ClipRRect>(_clip).clipper!;
      final mask = clipper.getClip(tester.getSize(_clip)).outerRect;
      expect(mask.shift(tester.getTopLeft(_clip)), thumb);
      expect(thumb.left, greaterThanOrEqualTo(previous));
      previous = thumb.left;
      if (thumb.right > direct.left && thumb.right < direct.right) {
        crossing = true;
      }
      expect(tester.widget<Text>(find.text('直连')).style!.color, style.color);
    }
    expect(crossing, isTrue);
    expect(taps, [Mode.global]);
    expect(tester.getCenter(_thumb), tester.getCenter(find.text('全局')));
    for (final label in ['规则', '直连', '全局']) {
      final flags = tester
          .getSemantics(find.text(label))
          .getSemanticsData()
          .flagsCollection;
      expect(
        flags.isSelected,
        label == '全局' ? Tristate.isTrue : Tristate.isFalse,
      );
      expect(flags.isButton, isTrue);
    }
    pending.complete();
    await tester.pumpWidget(_host(Mode.global, taps.add));
    await tester.pumpAndSettle();
    expect(tester.getCenter(_thumb), tester.getCenter(find.text('全局')));
  });

  testWidgets(
    'retarget from the current position and ignore an old override read',
    (tester) async {
      final old = Completer<void>();
      final latest = Completer<void>();
      Future<void> change(Mode mode) =>
          mode == Mode.global ? old.future : latest.future;
      await tester.pumpWidget(_host(Mode.rule, change));
      await tester.tap(find.text('全局'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 72));
      final turn = tester.getCenter(_thumb).dx;
      await tester.tap(find.text('规则'));
      await tester.pump();
      expect(tester.getCenter(_thumb).dx, closeTo(turn, .01));
      old.complete();
      await tester.pumpWidget(_host(Mode.global, change));
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.getCenter(_thumb).dx, lessThan(turn));
      await tester.pumpAndSettle();
      final rule = tester.getCenter(find.text('规则'));
      expect(tester.getCenter(_thumb), rule);
      latest.complete();
      await tester.pumpWidget(_host(Mode.rule, change));
      await tester.pumpAndSettle();
      expect(tester.getCenter(_thumb), rule);
      await tester.pumpWidget(_host(Mode.direct, change));
      await tester.pumpAndSettle();
      expect(tester.getCenter(_thumb), tester.getCenter(find.text('直连')));
    },
  );

  testWidgets('rejected change restores confirmed value with reduced motion', (
    tester,
  ) async {
    final pending = Completer<void>();
    await tester.pumpWidget(
      _host(Mode.direct, (_) => pending.future, reduce: true),
    );
    await tester.tap(find.text('全局'));
    await tester.pump();
    expect(tester.getCenter(_thumb), tester.getCenter(find.text('全局')));
    pending.complete();
    await tester.pumpAndSettle();
    expect(tester.getCenter(_thumb), tester.getCenter(find.text('直连')));
  });
}
