import 'package:fl_clash/common/navigation_trace.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/home.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_nav_shape.dart';
import 'package:fl_clash/widgets/surge/surge_nav_shape_scope.dart';
import 'package:fl_clash/widgets/surge/surge_nav_timing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('base starts gently and arrives without overshooting', () {
    final ms = SurgeNavTiming.duration.inMilliseconds;
    expect(ms, 300);
    final progress = SurgeNavTiming.curve.transform;
    final oldFirstFrame = SurgeMotion.stateCurve.transform(
      16 / SurgeMotion.pageEnter.inMilliseconds,
    );
    expect(progress(16 / ms), inExclusiveRange(0, oldFirstFrame / 2));
    expect(progress(0.5), greaterThan(0.7));
    expect(progress(0), 0);
    for (var t = 1; t <= ms; t++) {
      expect(progress(t / ms), greaterThanOrEqualTo(progress((t - 1) / ms)));
    }
    expect(progress(1), 1);
  });

  test('long jumps use one transition and retargets preserve speed', () {
    expect(SurgeNavTiming.transition(2).duration.inMilliseconds, 320);
    expect(SurgeNavTiming.transition(-3).duration.inMilliseconds, 340);
    final forward = SurgeNavTiming.transition(1.5, velocity: 8);
    final curve = forward.curve as Cubic;
    final speed =
        1.5 * curve.b / curve.a / forward.duration.inMilliseconds * 1000;
    expect(speed, closeTo(8, 0.01));
    final reverse = SurgeNavTiming.transition(-0.25, velocity: 8);
    expect(reverse.duration.inMilliseconds, lessThan(200));
    expect(reverse.curve.transform(0.05), greaterThan(0.05));
    for (final velocity in [-100.0, 0.0, 0.5, 8.0, 100.0]) {
      final sample = SurgeNavTiming.transition(
        0.25,
        velocity: velocity,
      ).curve.transform;
      for (var i = 1; i <= 100; i++) {
        expect(sample(i / 100), greaterThanOrEqualTo(sample((i - 1) / 100)));
      }
    }
  });

  Future<ProviderContainer> pumpHome(
    WidgetTester tester, {
    ValueNotifier<NavShape>? shape,
    bool emptyProfiles = false,
  }) async {
    final pages = [
      for (final label in [
        PageLabel.dashboard,
        PageLabel.proxies,
        PageLabel.profiles,
        PageLabel.tools,
      ])
        NavigationItem(
          icon: const Icon(Icons.home),
          label: label,
          builder: (_) => emptyProfiles && label == PageLabel.profiles
              ? const Center(child: Text('No profiles'))
              : ListView(
                  key: GlobalObjectKey(label),
                  children: const [SizedBox(height: 2000)],
                ),
        ),
    ];
    final container = ProviderContainer(
      overrides: [
        viewSizeProvider.overrideWithBuild((_, _) => const Size(400, 800)),
        currentNavigationItemsStateProvider.overrideWith(
          (_) => NavigationItemsState(value: pages),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: ThemeData(
            extensions: [
              SurgeTypography.fromTextTheme(ThemeData.light().textTheme),
            ],
          ),
          home: shape == null
              ? const HomePage()
              : ValueListenableBuilder(
                  valueListenable: shape,
                  builder: (_, value, _) =>
                      NavShapeScope(shape: value, child: const HomePage()),
                ),
        ),
      ),
    );
    return container;
  }

  testWidgets(
    'base follows each frame across tabs and reverses from the current page',
    (tester) async {
      final shape = ValueNotifier(NavShape.base);
      addTearDown(shape.dispose);
      final container = await pumpHome(tester, shape: shape);
      final select = container.read(currentPageLabelProvider.notifier).toPage;
      final controller = tester
          .widget<PageView>(find.byType(PageView))
          .controller!;
      final progress = tester
          .widget<SurgeBottomNav>(find.byType(SurgeBottomNav))
          .pageProgress!;
      expect(progress.value, isNull);
      select(PageLabel.tools);
      expect(progress.value, 0);
      await tester.pump();
      for (var i = 0; i < 20; i++) {
        final previous = progress.value!;
        await tester.pump(const Duration(milliseconds: 16));
        expect(progress.value, controller.page);
        expect(progress.value, greaterThan(previous));
      }
      await tester.pumpAndSettle();
      expect(controller.page, 3);
      expect(progress.value, isNull);

      select(PageLabel.profiles);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final before = progress.value!;
      await tester.pump(const Duration(milliseconds: 16));
      final atTap = progress.value!;
      select(PageLabel.dashboard);
      expect(progress.value, atTap);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(atTap - progress.value!, greaterThan((before - atTap) * 0.7));
      final turn = controller.page!;
      select(PageLabel.tools);
      expect(progress.value, turn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(progress.value, greaterThan(turn));
      expect(progress.value, controller.page);
      await tester.pumpAndSettle();
      expect(controller.page, 3);
      expect(progress.value, isNull);
    },
  );

  testWidgets('switching shape and disabling motion clear base progress', (
    tester,
  ) async {
    final shape = ValueNotifier(NavShape.base);
    addTearDown(shape.dispose);
    final container = await pumpHome(tester, shape: shape);
    final select = container.read(currentPageLabelProvider.notifier).toPage;
    final controller = tester
        .widget<PageView>(find.byType(PageView))
        .controller!;
    final progress = tester
        .widget<SurgeBottomNav>(find.byType(SurgeBottomNav))
        .pageProgress!;
    select(PageLabel.profiles);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(progress.value, isNotNull);
    shape.value = NavShape.original;
    await tester.pumpAndSettle();
    expect(progress.value, isNull);
    expect(controller.page, 2);
    select(PageLabel.proxies);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(progress.value, isNull);
    expect(controller.page, inExclusiveRange(1, 2));
    await tester.pumpAndSettle();

    shape.value = NavShape.base;
    await tester.pumpAndSettle();
    select(PageLabel.tools);
    await tester.pump();
    expect(progress.value, isNotNull);
    final settings = container.read(appSettingProvider.notifier);
    settings.update((value) => value.copyWith(isAnimateToPage: false));
    await tester.pumpAndSettle();
    expect(controller.page, 3);
    expect(progress.value, isNull);
    select(PageLabel.dashboard);
    expect(controller.page, 0);
    expect(progress.value, isNull);
    settings.update((value) => value.copyWith(isAnimateToPage: true));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpAndSettle();
    select(PageLabel.profiles);
    expect(controller.page, 2);
    expect(progress.value, isNull);
    await tester.pumpAndSettle();
  });

  testWidgets('interrupted page scroll cannot complete the next trace', (
    tester,
  ) async {
    final container = await pumpHome(tester);
    final select = container.read(currentPageLabelProvider.notifier).toPage;
    select(PageLabel.proxies);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    select(PageLabel.profiles);
    final latest = NavigationTrace.activeSeq;
    expect(latest, isNotNull);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(NavigationTrace.activeSeq, latest);
    await tester.pumpAndSettle();
    await tester.pump();
    expect(NavigationTrace.lastCompleteExtras?['target'], 'profiles');
    final controller = tester
        .widget<PageView>(find.byType(PageView))
        .controller!;
    expect(controller.page, 2);
    final list = find.byKey(const GlobalObjectKey(PageLabel.profiles));
    await tester.drag(list, const Offset(0, -160));
    await tester.pumpAndSettle();
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: list, matching: find.byType(Scrollable)),
        )
        .position;
    expect(position.pixels, greaterThan(0));
    await tester.tap(find.text('profiles'));
    await tester.pumpAndSettle();
    expect(position.pixels, 0);
    await tester.pump();
    await tester.pump();
  });
  testWidgets(
    'rapid taps across an empty profile page and long lists settle on the tapped page',
    (tester) async {
      final shape = ValueNotifier(NavShape.base);
      addTearDown(shape.dispose);
      final container = await pumpHome(
        tester,
        shape: shape,
        emptyProfiles: true,
      );
      globalState.container = container;
      final controller = tester
          .widget<PageView>(find.byType(PageView))
          .controller!;
      for (final label in [
        PageLabel.tools,
        PageLabel.proxies,
        PageLabel.dashboard,
        PageLabel.profiles,
      ]) {
        final tabs = find.descendant(
          of: find.byType(SurgeBottomNav),
          matching: find.byType(InkWell),
        );
        await tester.tap(tabs.at(label.index));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(container.read(currentPageLabelProvider), label);
        expect(
          tester
              .widget<SurgeBottomNav>(find.byType(SurgeBottomNav))
              .currentIndex,
          label.index,
        );
      }
      await tester.pumpAndSettle();
      expect(controller.page, 2);
      expect(find.text('No profiles').hitTestable(), findsOneWidget);
      await tester.tap(find.text('proxies').first);
      await tester.pumpAndSettle();
      expect(controller.page, 1);
      final list = find.byKey(const GlobalObjectKey(PageLabel.proxies));
      await tester.drag(list, const Offset(0, -360));
      await tester.pumpAndSettle();
      final position = tester
          .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)),
          )
          .position;
      expect(position.pixels, greaterThan(0));
      await tester.tap(find.text('proxies').first);
      await tester.pumpAndSettle();
      expect(position.pixels, 0);
      expect(tester.takeException(), isNull);
    },
  );
}
