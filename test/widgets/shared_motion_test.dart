import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/widgets/list.dart';
import 'package:fl_clash/widgets/sheet.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget host(Widget child, {bool reduce = false}) {
  final text = buildSlclashTextTheme();
  const spec = StaticThemeSpec.grayBlackLight;
  return MaterialApp(
    theme: ThemeData(
      colorScheme: spec.colorScheme,
      textTheme: text,
      extensions: [
        SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
        SurgeTypography.fromTextTheme(text),
      ],
    ),
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduce),
      child: Scaffold(body: Center(child: child)),
    ),
  );
}

void main() {
  testWidgets(
    'two reveals can reverse and change motion preference mid-flight',
    (tester) async {
      Widget pair(bool visible, {bool reduce = false}) => host(
        Column(
          children: [
            for (final label in ['one', 'two'])
              SurgeAnimatedReveal(
                visible: visible,
                child: SizedBox(height: 48, child: Text(label)),
              ),
          ],
        ),
        reduce: reduce,
      );
      await tester.pumpWidget(pair(false));
      await tester.pumpWidget(pair(true));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpWidget(pair(false));
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pumpWidget(pair(true));
      await tester.pumpWidget(pair(true, reduce: true));
      expect(find.text('one'), findsOneWidget);
      expect(find.text('two'), findsOneWidget);
      await tester.pumpWidget(pair(false, reduce: true));
      expect(find.text('one'), findsNothing);
      await tester.pumpWidget(pair(false));
      expect(find.text('two'), findsNothing);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('quick taps dispatch now and extend only the visual hold', (
    tester,
  ) async {
    var taps = 0;
    Widget button({bool enabled = true}) => SurgePressable(
      enabled: enabled,
      onTap: () => taps++,
      child: const SizedBox(width: 120, height: 48),
    );
    final target = find.byType(SurgePressable);
    double scale() =>
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;
    await tester.pumpWidget(host(button()));
    await tester.tap(target);
    expect(taps, 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 36));
    expect(
      tester
          .widget<ScaleTransition>(find.byType(ScaleTransition).last)
          .scale
          .value,
      lessThan(1),
    );
    await tester.tap(target);
    expect(taps, 2);
    await tester.pump(const Duration(milliseconds: 30));
    expect(scale(), lessThan(1));
    await tester.pump(const Duration(milliseconds: 30));
    expect(scale(), 1);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpWidget(host(button(enabled: false)));
    expect(scale(), 1);
    await tester.pumpWidget(host(button()));
    final drag = await tester.startGesture(tester.getCenter(target));
    await tester.pump();
    await drag.moveBy(const Offset(0, 80));
    await tester.pump();
    expect(scale(), 1);
    await drag.up();
    expect(taps, 3);
    await tester.tap(target);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'motion changes retain state and reduced reveal shows only the target',
    (tester) async {
      Widget tree(bool visible, bool reduce) => host(
        SurgePressable(
          onTap: () {},
          child: SurgeAnimatedReveal(
            visible: visible,
            child: const TextField(),
          ),
        ),
        reduce: reduce,
      );
      await tester.pumpWidget(tree(true, false));
      await tester.enterText(find.byType(TextField), 'retained');
      final state = tester.state(find.byType(TextField));
      await tester.pumpWidget(tree(true, true));
      expect(tester.state(find.byType(TextField)), same(state));
      expect(find.text('retained'), findsOneWidget);
      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale).first).duration,
        Duration.zero,
      );
      await tester.pumpWidget(tree(false, true));
      expect(find.byType(TextField), findsNothing);
      await tester.pumpWidget(tree(true, true));
      expect(find.byType(TextField), findsOneWidget);
      expect(find.byType(AnimatedSize), findsNothing);
    },
  );

  testWidgets(
    'glass switch interpolates knob shadow, track and position together',
    (tester) async {
      Widget toggle(bool value, {bool reduce = false}) => host(
        SurgeSwitch(value: value, glass: true, onChanged: (_) {}),
        reduce: reduce,
      );
      BoxDecoration knob() => tester
          .widgetList<Container>(find.byType(Container))
          .map((w) => w.decoration)
          .whereType<BoxDecoration>()
          .singleWhere((d) => d.shape == BoxShape.circle);
      double x() => tester.getCenter(find.byType(AnimatedContainer).last).dx;
      await tester.pumpWidget(toggle(false));
      final start = knob();
      final left = x();
      await tester.pumpWidget(toggle(true));
      expect(knob().boxShadow, start.boxShadow);
      await tester.pump(const Duration(milliseconds: 60));
      expect(knob().boxShadow!.single.blurRadius, inExclusiveRange(3, 5));
      final middle = x();
      await tester.pumpWidget(toggle(true, reduce: true));
      expect(knob().boxShadow!.single.blurRadius, 5);
      expect(middle, inExclusiveRange(left, x()));
      await tester.pumpWidget(toggle(false, reduce: true));
      expect(knob(), start);
      expect(x(), left);
    },
  );

  testWidgets('bottom sheet keeps default curves with matched entry and exit', (
    tester,
  ) async {
    for (final reduce in [false, true]) {
      late AnimationStyle style;
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) {
              style = bottomSheetAnimationStyle(context);
              return const SizedBox();
            },
          ),
          reduce: reduce,
        ),
      );
      expect(style.duration, reduce ? Duration.zero : SurgeMotion.sheetEnter);
      expect(
        style.reverseDuration,
        reduce ? Duration.zero : SurgeMotion.sheetExit,
      );
      expect(style.curve, isNull);
      expect(style.reverseCurve, isNull);
    }
  });
}
