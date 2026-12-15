import 'package:fl_clash/common/icons.dart';
import 'package:fl_clash/views/dashboard/hero_identity_lab.dart';
import 'package:fl_clash/widgets/surge/dashboard_control_finish.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('outside profile the card keeps its own gestures and scroll', (
    tester,
  ) async {
    expect(heroIdentityEnabled, isFalse);
    expect(dashboardFinishEnabled, isFalse);
    var taps = 0;
    var holds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              HeroIdentityLab(
                builder: (_, identity) => GestureDetector(
                  onTap: () => taps++,
                  onLongPress: () => holds++,
                  child: SizedBox(
                    height: 240,
                    child: Center(child: Text(identity.name)),
                  ),
                ),
              ),
              const SizedBox(height: 1000),
            ],
          ),
        ),
      ),
    );
    final card = find.text('original');
    await tester.tap(card);
    await tester.longPress(card);
    await tester.pumpAndSettle();
    expect(find.byType(HeroIdentityDialog), findsNothing);
    final before = tester.getCenter(card);
    await tester.drag(card, const Offset(0, -70));
    await tester.pump();
    expect(tester.getCenter(card).dy, lessThan(before.dy));
    expect(taps, 1);
    expect(holds, 1);
  });

  testWidgets(
    'the dialog marks one selection and returns only explicit picks',
    (tester) async {
      var selected = HeroIdentity.route;
      HeroIdentity? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await showDialog<HeroIdentity>(
                    context: context,
                    builder: (_) => HeroIdentityDialog(selected: selected),
                  );
                  selected = result ?? selected;
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      Future<void> open(String label) async {
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        final check = find.byIcon(SurgeIcons.confirm);
        expect(check, findsOneWidget);
        expect(
          tester.getCenter(check).dy,
          tester.getCenter(find.text(label)).dy,
        );
      }

      await open('折线路径');
      expect(find.text('首页控件材质'), findsNothing);
      await tester.tap(find.text('环形轨迹'));
      await tester.pumpAndSettle();
      expect(result, HeroIdentity.orbit);
      await open('环形轨迹');
      await tester.tap(find.text('分流'));
      await tester.pumpAndSettle();
      expect(result, HeroIdentity.fork);
      await open('分流');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(result, isNull);
      await open('分流');
      await tester.tap(find.text('原版'));
      await tester.pumpAndSettle();
      expect(result, HeroIdentity.original);
      await open('原版');
      await tester.tap(find.text('折线路径'));
      await tester.pumpAndSettle();
      expect(result, HeroIdentity.route);
      expect(find.byType(HeroIdentityDialog), findsNothing);
    },
  );

  testWidgets('finish choices scroll and close without changing identity', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final finish = ValueNotifier(dashboardControlFinish.value);
    addTearDown(finish.dispose);
    expect(finish.value, DashboardControlFinish.glass);
    var identity = HeroIdentity.route;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final result = await showDialog<HeroIdentity>(
                  context: context,
                  builder: (_) =>
                      HeroIdentityDialog(selected: identity, finish: finish),
                );
                identity = result ?? identity;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    const choices = {
      DashboardControlFinish.original: '01 原样',
      DashboardControlFinish.satin: '02 柔光',
      DashboardControlFinish.glass: '03 磨砂玻璃',
    };
    for (final choice in choices.entries) {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('首页控件材质'), findsOneWidget);
      final checks = find.byIcon(SurgeIcons.confirm);
      expect(checks, findsNWidgets(2));
      expect(
        tester.getCenter(checks.first).dy,
        tester.getCenter(find.text('折线路径')).dy,
      );
      expect(
        tester.getCenter(checks.last).dy,
        tester.getCenter(find.text(choices[finish.value]!)).dy,
      );
      final option = find.text(choice.value);
      await tester.ensureVisible(option);
      await tester.pumpAndSettle();
      await tester.tap(option);
      await tester.pumpAndSettle();
      expect(find.byType(HeroIdentityDialog), findsNothing);
      expect(finish.value, choice.key);
      expect(identity, HeroIdentity.route);
    }
  });
}
