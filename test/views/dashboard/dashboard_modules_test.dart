import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:fl_clash/common/preferences.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/overview_traffic_history.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules_editor.dart';
import 'package:fl_clash/views/dashboard/widgets/dashboard_bento_grid.dart';
import 'package:fl_clash/views/dashboard/widgets/hero_link_path.dart';
import 'package:fl_clash/views/dashboard/widgets/network_overview_card.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _v4Key = 'dashboard.modules.v4';
const _v3Key = 'dashboard.modules.v3';
const _v2Key = 'dashboard.modules.v2';
const _v1Key = 'dashboard.modules.v1';
const _defaults = [
  DashboardModule.traffic,
  DashboardModule.runtime,
  DashboardModule.exit,
  DashboardModule.health,
  DashboardModule.latency,
  DashboardModule.ruleHits,
  DashboardModule.today,
];
const _savedFive = [
  DashboardModule.traffic,
  DashboardModule.runtime,
  DashboardModule.exit,
  DashboardModule.latency,
  DashboardModule.ruleHits,
];
const _custom = [DashboardModule.subscription, DashboardModule.runtime];

Widget _app(
  ProviderContainer container,
  Widget child, {
  double scale = 1,
  bool zh = true,
}) {
  const spec = StaticThemeSpec.grayBlackLight;
  final text = buildSlclashTextTheme();
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      locale: zh ? const Locale('zh', 'CN') : const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.delegate.supportedLocales,
      theme: ThemeData(
        colorScheme: spec.colorScheme,
        textTheme: text,
        extensions: [
          SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
          SurgeTypography.fromTextTheme(text),
        ],
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await preferences.isInit;
  });
  setUp(() async {
    final prefs = await preferences.sharedPreferencesCompleter.future;
    await prefs!.clear();
  });
  tearDown(() => overviewTrafficHistory.syncSession(null, null));

  group('planBentoRows', () {
    test('pairs adjacent halves without stretching a lone half', () {
      expect(planBentoRows(_defaults), const [
        BentoRow(modules: [DashboardModule.traffic]),
        BentoRow(modules: [DashboardModule.runtime, DashboardModule.exit]),
        BentoRow(modules: [DashboardModule.health, DashboardModule.latency]),
        BentoRow(modules: [DashboardModule.ruleHits, DashboardModule.today]),
      ]);

      expect(
        planBentoRows(const [
          DashboardModule.traffic,
          DashboardModule.runtime,
          DashboardModule.latency,
        ]),
        const [
          BentoRow(modules: [DashboardModule.traffic]),
          BentoRow(modules: [DashboardModule.runtime, DashboardModule.latency]),
        ],
      );

      expect(
        planBentoRows(const [
          DashboardModule.runtime,
          DashboardModule.exit,
          DashboardModule.health,
        ]),
        const [
          BentoRow(modules: [DashboardModule.runtime, DashboardModule.exit]),
          BentoRow(modules: [DashboardModule.health]),
        ],
      );
    });

    test('each module has a single footprint, even without a neighbour', () {
      for (final module in DashboardModule.values) {
        final expected = switch (module) {
          DashboardModule.exit ||
          DashboardModule.runtime ||
          DashboardModule.subscription ||
          DashboardModule.health => BentoSpan.half,
          DashboardModule.today ||
          DashboardModule.ruleHits ||
          DashboardModule.latency => BentoSpan.half,
          _ => BentoSpan.full,
        };
        expect(planBentoRows([module]).single.span, expected);
      }
    });

    test('initial layout has adjacent 1×1 cards', () {
      expect(defaultDashboardModules, _defaults);
      expect(
        planBentoRows(
          defaultDashboardModules,
        ).where((row) => row.span == BentoSpan.half && row.modules.length == 1),
        isEmpty,
      );
    });

    test('DashboardBentoMetrics standardizes 1x1, 2x1, 2x2 dimensions', () {
      final regular = DashboardResponsiveLayout.fromViewport(
        viewportWidth: 384,
        viewportHeight: 854,
        textScaler: TextScaler.noScaling,
      );
      final metrics = DashboardBentoMetrics(regular);
      expect(metrics.gap, closeTo(12, 0.01));
      expect(metrics.radius, closeTo(18, 0.01));
      expect(metrics.unit1x1Height, closeTo(130, 0.01));
      expect(metrics.unit2x1Height, closeTo(130, 0.01));
      expect(metrics.unit2x2Height, closeTo(130 * 2 + 12, 0.01));
      expect(
        metrics.heightFor(const BentoRow(modules: [DashboardModule.usage])),
        metrics.unit2x1Height,
      );
      expect(metrics.lockFixedHeight, isTrue);

      final maxLocked = DashboardResponsiveLayout.fromViewport(
        viewportWidth: 384,
        viewportHeight: 854,
        textScaler: const TextScaler.linear(1.15),
      );
      expect(DashboardBentoMetrics(maxLocked).lockFixedHeight, isTrue);

      final enlarged = DashboardResponsiveLayout.fromViewport(
        viewportWidth: 384,
        viewportHeight: 854,
        textScaler: const TextScaler.linear(1.2),
      );
      expect(DashboardBentoMetrics(enlarged).lockFixedHeight, isFalse);
    });
  });

  test(
    'unknown, duplicate and malformed choices safely restore curated defaults',
    () async {
      for (final key in [_v4Key, _v3Key, _v2Key, _v1Key]) {
        for (final raw in [
          'bad',
          '[1,2]',
          '["runtime","runtime"]',
          '["gone","runtime"]',
        ]) {
          final prefs = await preferences.sharedPreferencesCompleter.future;
          await prefs!.clear();
          await preferences.setString(key, raw);
          final container = ProviderContainer();
          addTearDown(container.dispose);
          expect(container.read(dashboardModulesReadyProvider), isFalse);
          await container.pump();
          expect(container.read(dashboardModulesReadyProvider), isTrue);
          expect(container.read(dashboardModulesProvider), _defaults);
        }
      }
    },
  );

  test(
    'failed save leaves previous selection intact and can be retried',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(dashboardModulesProvider.notifier);
      await container.pump();
      expect(
        await notifier.save([DashboardModule.runtime, DashboardModule.runtime]),
        isFalse,
      );
      final previous = preferences.sharedPreferencesCompleter;
      try {
        preferences.sharedPreferencesCompleter = Completer<SharedPreferences?>()
          ..complete(null);
        expect(await notifier.save(_custom), isFalse);
        expect(container.read(dashboardModulesProvider), _defaults);
      } finally {
        preferences.sharedPreferencesCompleter = previous;
      }
      expect(await notifier.save(_custom), isTrue);
      final restarted = ProviderContainer();
      addTearDown(restarted.dispose);
      restarted.read(dashboardModulesProvider);
      await restarted.pump();
      expect(restarted.read(dashboardModulesProvider), _custom);
    },
  );

  test(
    'v4 migrates v3, v2 and v1 smoothly while filtering retired modules and never re-enabling latency',
    () async {
      // v1 migration
      for (final (raw, expected) in [
        (
          '["peak","runtime"]',
          [
            DashboardModule.traffic,
            DashboardModule.runtime,
            DashboardModule.exit,
          ],
        ),
        (
          '["subscription","latency"]',
          [
            DashboardModule.traffic,
            DashboardModule.subscription,
            DashboardModule.latency,
            DashboardModule.exit,
          ],
        ),
      ]) {
        final prefs = await preferences.sharedPreferencesCompleter.future;
        await prefs!.clear();
        await preferences.setString(_v1Key, raw);
        final container = ProviderContainer();
        addTearDown(container.dispose);
        container.read(dashboardModulesProvider);
        await container.pump();
        expect(container.read(dashboardModulesProvider), expected);
        expect(await preferences.getString(_v4Key), isNull);
      }

      // v2 migration
      for (final (raw, expected) in [
        (
          '["peak","runtime"]',
          [DashboardModule.traffic, DashboardModule.runtime],
        ),
        (
          '["runtime","exit","health"]',
          [
            DashboardModule.traffic,
            DashboardModule.runtime,
            DashboardModule.exit,
            DashboardModule.health,
          ],
        ),
        ('[]', [DashboardModule.traffic]),
      ]) {
        final prefs = await preferences.sharedPreferencesCompleter.future;
        await prefs!.clear();
        await preferences.setString(_v2Key, raw);
        final container = ProviderContainer();
        addTearDown(container.dispose);
        container.read(dashboardModulesProvider);
        await container.pump();
        expect(container.read(dashboardModulesProvider), expected);
        expect(await preferences.getString(_v4Key), isNull);
      }

      // v3 migration: filters retired names, preserves empty list, falls back
      // only when a non-empty list had exclusively retired modules, and NEVER
      // re-adds latency if the user removed it.
      for (final (raw, expected) in [
        (
          '["traffic","peak","runtime","ranking","usage","rules","providers"]',
          [
            DashboardModule.traffic,
            DashboardModule.runtime,
            DashboardModule.usage,
          ],
        ),
        ('["peak","rules","ranking","providers"]', _defaults),
        ('[]', const <DashboardModule>[]),
      ]) {
        final prefs = await preferences.sharedPreferencesCompleter.future;
        await prefs!.clear();
        await preferences.setString(_v3Key, raw);
        final container = ProviderContainer();
        addTearDown(container.dispose);
        container.read(dashboardModulesProvider);
        await container.pump();
        expect(container.read(dashboardModulesProvider), expected);
        expect(await preferences.getString(_v4Key), isNull);
      }

      for (final (raw, expected) in [
        (
          '["last","health","policies","exit"]',
          [DashboardModule.health, DashboardModule.exit],
        ),
        ('["policies","last"]', <DashboardModule>[]),
        (
          '["traffic","runtime","exit","latency","policies","usage","health","subscription","last"]',
          [
            DashboardModule.traffic,
            DashboardModule.runtime,
            DashboardModule.exit,
            DashboardModule.latency,
            DashboardModule.usage,
            DashboardModule.health,
            DashboardModule.subscription,
          ],
        ),
      ]) {
        await preferences.setString(_v4Key, raw);
        final container = ProviderContainer();
        addTearDown(container.dispose);
        container.read(dashboardModulesProvider);
        await container.pump();
        expect(container.read(dashboardModulesProvider), expected);
      }

      // v4 persistence round-trip
      for (final selection in [
        DashboardModule.values,
        _custom,
        [DashboardModule.exit, DashboardModule.traffic],
        <DashboardModule>[],
      ]) {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        expect(
          await container
              .read(dashboardModulesProvider.notifier)
              .save(selection),
          isTrue,
        );
        final rebooted = ProviderContainer();
        addTearDown(rebooted.dispose);
        rebooted.read(dashboardModulesProvider);
        await rebooted.pump();
        expect(rebooted.read(dashboardModulesProvider), selection);
      }
    },
  );

  int taps = 0;
  Future<ProviderContainer> open(
    WidgetTester tester, {
    bool narrow = false,
  }) async {
    taps = 0;
    // Exercise editing a previously saved five-tile layout.
    await tester.runAsync(
      () => preferences.setString(
        _v4Key,
        '["traffic","runtime","exit","latency","ruleHits"]',
      ),
    );
    final previous = preferences.sharedPreferencesCompleter;
    final store = await tester.runAsync(() => previous.future);
    preferences.sharedPreferencesCompleter = Completer<SharedPreferences?>()
      ..complete(store);
    addTearDown(() => preferences.sharedPreferencesCompleter = previous);
    tester.view
      ..physicalSize = Size(narrow ? 320 : 384, 854)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [isMobileViewProvider.overrideWithValue(true)],
    );
    globalState.container = container;
    addTearDown(container.dispose);
    await tester.pumpWidget(
      _app(
        container,
        DashboardModuleEditor(
          title: '仪表盘',
          heroBuilder: (_) => const SizedBox(height: 240, child: Text('hero')),
          moduleBuilder:
              (layout, module, {required preview, required sample}) => sample
              ? OverviewModuleBlock(
                  layout: layout,
                  module: module,
                  preview: true,
                  sample: true,
                )
              : Builder(
                  builder: (context) {
                    return SizedBox(
                      height: switch (module) {
                        DashboardModule.traffic => 150,
                        DashboardModule.latency => 144,
                        _ => 124,
                      },
                      child: Center(
                        child: GestureDetector(
                          onTap: () => taps++,
                          child: Text(
                            '${preview ? "edit" : "live"}-${module.name}',
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
        zh: !narrow,
        scale: narrow ? 1.2 : 1,
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'default 384dp dashboard scrolls the fourth row clear of the bottom bar',
    (tester) async {
      final store = await tester.runAsync(
        () => preferences.sharedPreferencesCompleter.future,
      );
      final previous = preferences.sharedPreferencesCompleter;
      preferences.sharedPreferencesCompleter = Completer<SharedPreferences?>()
        ..complete(store);
      addTearDown(() => preferences.sharedPreferencesCompleter = previous);
      tester.view
        ..devicePixelRatio = 2.8125
        ..physicalSize = const Size(1080, 2400)
        ..padding = const FakeViewPadding(top: 124, bottom: 68)
        ..viewPadding = const FakeViewPadding(top: 124, bottom: 68);
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [
          isMobileViewProvider.overrideWithValue(true),
          uiAutoRefreshEnabledProvider.overrideWithValue(false),
        ],
      );
      addTearDown(container.dispose);
      globalState.container = container;
      await tester.pumpWidget(
        _app(
          container,
          // HomePage paints its navigation bar over the full-height page.
          Builder(
            builder: (context) => MediaQuery.removePadding(
              context: context,
              removeBottom: true,
              child: DashboardModuleEditor(
                title: '仪表盘',
                heroBuilder: (layout) => SizedBox(
                  height:
                      layout.heroCardPadding +
                      44 +
                      layout.heroRowGap +
                      layout.heroStatusHeight +
                      layout.heroRowGap -
                      layout.controlInset +
                      2 * layout.controlHitHeight +
                      layout.dockRowGap +
                      layout.heroCardPaddingBottom,
                ),
                moduleBuilder:
                    (layout, module, {required preview, required sample}) =>
                        OverviewModuleBlock(
                          layout: layout,
                          module: module,
                          preview: true,
                          sample: true,
                        ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final scroll = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      final last = tester.getRect(
        find.byKey(const ValueKey(DashboardModule.today)),
      );
      final hits = tester.getRect(
        find.byKey(const ValueKey(DashboardModule.ruleHits)),
      );
      expect(last.top, hits.top);
      expect(last.left, greaterThan(hits.right));
      expect(
        last.bottom,
        lessThanOrEqualTo(
          2400 / 2.8125 -
              SurgeBottomNavLayout.mainPageBottomPaddingFor(68 / 2.8125) +
              .01,
        ),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'browse mode renders independent Bento cards with 2-col pairing at 384dp and 320dp',
    (tester) async {
      await open(tester);
      expect(find.byType(DashboardBentoGrid), findsOneWidget);
      final runtimeRect = tester.getRect(
        find.byKey(const ValueKey(DashboardModule.runtime)),
      );
      final exitRect = tester.getRect(
        find.byKey(const ValueKey(DashboardModule.exit)),
      );
      final trafficRect = tester.getRect(
        find.byKey(const ValueKey(DashboardModule.traffic)),
      );
      final latencyRect = tester.getRect(
        find.byKey(const ValueKey(DashboardModule.latency)),
      );
      expect(trafficRect.height, closeTo(130, 0.01));
      expect(latencyRect.height, closeTo(130, 0.01));
      expect(runtimeRect.top, closeTo(exitRect.top, 0.01));
      expect(runtimeRect.height, closeTo(130, 0.01));
      expect(exitRect.height, closeTo(130, 0.01));
      expect(runtimeRect.right, lessThan(exitRect.left));
      expect(exitRect.left - runtimeRect.right, closeTo(12, 0.01));
      expect(find.text('live-runtime'), findsOneWidget);
      expect(find.text('live-exit'), findsOneWidget);

      await open(tester, narrow: true);
      expect(find.text('live-runtime'), findsOneWidget);
      expect(find.text('live-exit'), findsOneWidget);
      final narrowRuntime = tester.getRect(
        find.byKey(const ValueKey(DashboardModule.runtime)),
      );
      final narrowExit = tester.getRect(
        find.byKey(const ValueKey(DashboardModule.exit)),
      );
      expect(narrowExit.top, narrowRuntime.top);
      expect(narrowExit.left, greaterThan(narrowRuntime.right));
    },
  );

  testWidgets(
    'real Bento tiles obey fixed 1x1/2x1 heights without overflow across 384dp and 320dp scales',
    (tester) async {
      final container = ProviderContainer(
        overrides: [uiAutoRefreshEnabledProvider.overrideWithValue(false)],
      );
      addTearDown(container.dispose);

      for (final (width, scale, zh) in const [
        (384.0, 1.0, true),
        (384.0, 1.15, true),
        (384.0, 1.2, true),
        (320.0, 1.0, true),
        (320.0, 1.2, false),
      ]) {
        final layout = DashboardResponsiveLayout.fromViewport(
          viewportWidth: width,
          viewportHeight: 854,
          textScaler: TextScaler.linear(scale),
        );
        final metrics = DashboardBentoMetrics(layout);
        await tester.pumpWidget(
          _app(
            container,
            SingleChildScrollView(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: layout.pageHorizontalPadding,
                ),
                child: SizedBox(
                  width: width - layout.pageHorizontalPadding * 2,
                  child: DashboardBentoGrid(
                    layout: layout,
                    modules: _defaults,
                    tileBuilder: (layout, module) => OverviewModuleBlock(
                      layout: layout,
                      module: module,
                      preview: module == DashboardModule.latency,
                      sample: module == DashboardModule.latency,
                    ),
                  ),
                ),
              ),
            ),
            scale: scale,
            zh: zh,
          ),
        );
        await tester.pump();
        expect(
          tester.takeException(),
          isNull,
          reason: 'width=$width scale=$scale zh=$zh',
        );

        final trafficHeight = tester
            .getSize(find.byKey(const ValueKey(DashboardModule.traffic)))
            .height;
        final latencyHeight = tester
            .getSize(find.byKey(const ValueKey(DashboardModule.latency)))
            .height;
        final runtimeHeight = tester
            .getSize(find.byKey(const ValueKey(DashboardModule.runtime)))
            .height;
        final exitHeight = tester
            .getSize(find.byKey(const ValueKey(DashboardModule.exit)))
            .height;

        if (metrics.lockFixedHeight) {
          expect(trafficHeight, closeTo(metrics.unit2x1Height, 0.01));
          expect(latencyHeight, closeTo(metrics.unit1x1Height, 0.01));
          expect(runtimeHeight, closeTo(metrics.unit1x1Height, 0.01));
          expect(exitHeight, closeTo(metrics.unit1x1Height, 0.01));
        } else {
          expect(
            trafficHeight,
            greaterThanOrEqualTo(metrics.unit2x1Height - 0.01),
          );
          expect(
            latencyHeight,
            greaterThanOrEqualTo(metrics.unit1x1Height - 0.01),
          );
        }

        expect(find.text('GitHub'), findsNothing);
        expect(find.text('YouTube'), findsNothing);
        expect(find.text('ChatGPT'), findsNothing);
      }

      // Check the entire catalogue as well as the initial layout.
      final regular = DashboardResponsiveLayout.fromViewport(
        viewportWidth: 384,
        viewportHeight: 854,
        textScaler: TextScaler.noScaling,
      );
      for (final modules in [defaultDashboardModules, DashboardModule.values]) {
        await tester.pumpWidget(
          _app(
            container,
            SingleChildScrollView(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: regular.pageHorizontalPadding,
                ),
                child: SizedBox(
                  width: 384 - regular.pageHorizontalPadding * 2,
                  child: DashboardBentoGrid(
                    layout: regular,
                    modules: modules,
                    tileBuilder: (layout, module) => OverviewModuleBlock(
                      layout: layout,
                      module: module,
                      preview: module != DashboardModule.traffic,
                      sample: module != DashboardModule.traffic,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: modules.toString());
      }
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'short press retests, stationary long press enters Bento edit mode without collapsing grid, and back discards',
    (tester) async {
      final container = await open(tester);
      await tester.tap(find.text('live-latency'));
      expect(taps, 1);

      final browseRuntime = tester.getRect(
        find.byKey(const ValueKey(DashboardModule.runtime)),
      );
      final browseExit = tester.getRect(
        find.byKey(const ValueKey(DashboardModule.exit)),
      );
      final browseTraffic = tester.getRect(
        find.byKey(const ValueKey(DashboardModule.traffic)),
      );

      await tester.longPress(find.text('live-latency'));
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(find.text('编辑仪表盘'), findsOneWidget);
      expect(find.byType(DashboardBentoGrid), findsOneWidget);

      // Edit mode MUST preserve exact 2-col Bento footprint without collapsing!
      final editRuntime = tester.getRect(
        find.byKey(const ValueKey(DashboardModule.runtime)),
      );
      final editExit = tester.getRect(
        find.byKey(const ValueKey(DashboardModule.exit)),
      );
      final editTraffic = tester.getRect(
        find.byKey(const ValueKey(DashboardModule.traffic)),
      );
      expect(editTraffic.height, closeTo(browseTraffic.height, 0.01));
      expect(editRuntime.top, closeTo(editExit.top, 0.01));
      expect(editRuntime.height, closeTo(browseRuntime.height, 0.01));
      expect(editExit.height, closeTo(browseExit.height, 0.01));
      expect(editRuntime.right, lessThan(editExit.left));
      expect(find.byKey(const ValueKey('add-module')), findsOneWidget);

      final remove = tester.getRect(
        find.byKey(const ValueKey('remove-latency')),
      );
      expect(remove.size.width, closeTo(44 * .975, .01));
      expect(
        tester
            .getRect(find.byKey(const ValueKey('edit-card-latency')))
            .intersect(remove),
        remove,
      );
      // Corner remove badge immediately removes the tile.
      await tap(tester, find.byKey(const ValueKey('remove-latency')));
      expect(find.text('edit-latency'), findsNothing);

      // System back discards draft cleanly.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('live-latency'), findsOneWidget);
      expect(container.read(dashboardModulesProvider), _savedFive);
      expect(taps, 1);
    },
  );

  Future<ProviderContainer> openAll(WidgetTester tester) async {
    final container = await open(tester);
    await container
        .read(dashboardModulesProvider.notifier)
        .save(DashboardModule.values);
    await tester.pumpAndSettle();
    await tester.longPress(find.byKey(const ValueKey(DashboardModule.traffic)));
    await tester.pumpAndSettle();
    return container;
  }

  Finder card(DashboardModule module) =>
      find.byKey(ValueKey('edit-card-${module.name}'), skipOffstage: false);

  testWidgets('editing pauses only the hero signal across library visits', (
    tester,
  ) async {
    await open(tester);
    final hero = find.text('hero');
    final original = tester.element(hero);
    void checkHero({required bool editing}) {
      expect(tester.element(hero), same(original));
      expect(HeroSignalPause.of(original), editing);
      expect(TickerMode.valuesOf(original).enabled, isTrue);
      expect(
        original.findAncestorWidgetOfExactType<AnimatedOpacity>()!.opacity,
        editing ? 0.70 : 1.0,
      );
      final filter = original.findAncestorWidgetOfExactType<ImageFiltered>()!;
      expect(filter.enabled, editing);
      if (editing) {
        expect(filter.imageFilter, ImageFilter.blur(sigmaX: 1.6, sigmaY: 1.6));
      }
    }

    checkHero(editing: false);
    for (final action in ['取消', '完成']) {
      await tester.longPress(find.text('live-traffic'));
      await tester.pumpAndSettle();
      checkHero(editing: true);
      await tap(tester, find.byKey(const ValueKey('add-module')));
      checkHero(editing: true);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      checkHero(editing: true);
      await tap(tester, find.byTooltip(action));
      checkHero(editing: false);
    }
  });

  testWidgets('multiple additions and undo remain local until Done', (
    tester,
  ) async {
    final container = await open(tester);
    await tester.longPress(find.text('live-traffic'));
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const ValueKey('add-module')));
    final usage = find.byKey(const ValueKey('pick-usage'));
    final today = find.byKey(const ValueKey('pick-today'));

    await tap(tester, today);
    expect(today, findsNothing);
    expect(find.text('edit-today'), findsOneWidget);
    await tap(tester, usage);
    expect(find.text('edit-usage'), findsOneWidget);
    expect(find.text('edit-today'), findsOneWidget);
    expect(usage, findsNothing);
    expect(container.read(dashboardModulesProvider), _savedFive);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const ValueKey('remove-usage')));
    await tap(tester, find.byTooltip('撤销'));
    expect(find.text('edit-usage'), findsOneWidget);
    await tap(tester, find.byTooltip('恢复默认布局'));
    expect(find.text('edit-usage'), findsNothing);
    await tap(tester, find.byTooltip('取消'));
    expect(container.read(dashboardModulesProvider), _savedFive);
  });
  testWidgets('adding the final option closes the library without saving', (
    tester,
  ) async {
    final container = await openAll(tester);
    await tap(tester, find.byKey(const ValueKey('remove-traffic')));
    await tap(tester, find.byKey(const ValueKey('add-module')));
    await tap(tester, find.byKey(const ValueKey('pick-traffic')));
    expect(find.text('以下为示例数据'), findsNothing);
    expect(find.text('edit-traffic'), findsOneWidget);
    expect(find.text('编辑仪表盘'), findsOneWidget);
    expect(container.read(dashboardModulesProvider), DashboardModule.values);
    await tap(tester, find.byTooltip('取消'));
  });
  testWidgets('editing hint stays centered above the grid', (tester) async {
    await open(tester);
    final hint = find.text('轻点替换，按住拖动排序');
    expect(hint, findsNothing);
    await tester.longPress(find.text('live-traffic'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(hint).textAlign, TextAlign.center);
    expect(
      tester.getCenter(hint).dx,
      closeTo(tester.getCenter(card(DashboardModule.traffic)).dx, 0.5),
    );
  });

  testWidgets('empty half slot inserts only a 1×1 beside its neighbour', (
    tester,
  ) async {
    final container = await open(tester);
    await tester.longPress(find.text('live-traffic'));
    await tester.pumpAndSettle();
    final runtime = card(DashboardModule.runtime);
    final original = tester.getSize(runtime);
    await tap(tester, find.byKey(const ValueKey('remove-ruleHits')));
    await tap(tester, find.byKey(const ValueKey('remove-latency')));
    await tap(tester, find.byKey(const ValueKey('remove-exit')));
    expect(tester.getSize(runtime), original);
    await tap(tester, find.byKey(const ValueKey('fill-runtime')));
    expect(find.byKey(const ValueKey('pick-traffic')), findsNothing);
    expect(find.byKey(const ValueKey('pick-usage')), findsNothing);
    await tap(tester, find.byKey(const ValueKey('pick-health')));
    await tap(tester, find.byKey(const ValueKey('pick-latency')));
    expect(find.text('edit-latency'), findsOneWidget);
    expect(find.byKey(const ValueKey('pick-latency')), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.getSize(card(DashboardModule.health)), original);
    expect(
      tester.getRect(card(DashboardModule.health)).top,
      tester.getRect(runtime).top,
    );
    await tap(tester, find.byTooltip('完成'));
    expect(container.read(dashboardModulesProvider), [
      DashboardModule.traffic,
      DashboardModule.runtime,
      DashboardModule.health,
      DashboardModule.latency,
    ]);
  });

  testWidgets(
    'single tap on every edit card opens real-scale 06 Bento library immediately',
    (tester) async {
      final container = await openAll(tester);
      expect(find.text('已添加全部组件', skipOffstage: false), findsOneWidget);

      for (final module in DashboardModule.values) {
        final target = card(module);
        await Scrollable.ensureVisible(tester.element(target), alignment: 0.4);
        await tester.pumpAndSettle();
        // Tap safely in lower-left of card body (away from top-right remove badge).
        final rect = tester.getRect(target);
        await tester.tapAt(rect.centerLeft + const Offset(28, 12));
        await tester.pumpAndSettle();
        expect(find.text('以下为示例数据'), findsOneWidget);
        expect(find.text('替换${module.label(true)}'), findsOneWidget);
        final firstSize = switch (module.span) {
          BentoSpan.half => '1×1',
          BentoSpan.full => '2×1',
          BentoSpan.tall => '1×1',
        };
        expect(
          tester.getTopLeft(find.text(firstSize)).dy,
          closeTo(tester.getTopLeft(find.text('以下为示例数据')).dy, 5),
        );
        if (module == DashboardModule.traffic) {
          // Real-scale 2-col Bento pairing inside the 06 library sheet.
          final libRuntime = tester.getRect(
            find.byKey(const ValueKey('pick-runtime')),
          );
          final libExit = tester.getRect(
            find.byKey(const ValueKey('pick-exit')),
          );
          expect(libRuntime.top, closeTo(libExit.top, 0.01));
          expect(libRuntime.height, closeTo(130, 0.01));
          expect(libExit.height, closeTo(130, 0.01));
          expect(libRuntime.right, lessThan(libExit.left));
        }
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      expect(taps, 0);
      await tap(tester, find.byTooltip('取消'));
      expect(container.read(dashboardModulesProvider), DashboardModule.values);
    },
  );

  testWidgets(
    'a second gesture in edit mode live-reorders across grid, auto-scrolls, and records single undo',
    (tester) async {
      final container = await open(tester);
      await container
          .read(dashboardModulesProvider.notifier)
          .save(DashboardModule.values);
      await tester.pumpAndSettle();
      final scroller = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      final initialOffset = scroller.offset;
      final start = tester.getCenter(
        find.byKey(const ValueKey(DashboardModule.traffic)),
      );
      expect(find.byType(LongPressDraggable<DashboardModule>), findsNothing);
      final finger = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 650));
      await finger.moveBy(const Offset(0, 170));
      await tester.pump(const Duration(milliseconds: 300));
      await finger.up();
      await tester.pumpAndSettle();
      expect(find.byTooltip('完成'), findsOneWidget);
      expect(
        tester.getTopLeft(card(DashboardModule.traffic)).dy,
        lessThan(tester.getTopLeft(card(DashboardModule.runtime)).dy),
      );
      final drag = await tester.startGesture(
        tester.getCenter(card(DashboardModule.traffic)),
      );
      // Pass the snappy 120ms edit-mode drag delay.
      await tester.pump(const Duration(milliseconds: 160));
      for (int i = 0; i < 18; i++) {
        await drag.moveBy(
          Offset(0, (tester.view.physicalSize.height - 20 - start.dy) / 18),
        );
        await tester.pump(const Duration(milliseconds: 25));
      }
      for (int i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(scroller.offset, greaterThan(initialOffset + 150));
      await drag.up();
      await tester.pumpAndSettle();
      expect(find.text('以下为示例数据'), findsNothing);
      expect(container.read(dashboardModulesProvider), DashboardModule.values);

      // Save confirms live drag changed order.
      await tap(tester, find.byTooltip('完成'));
      expect(
        container
            .read(dashboardModulesProvider)
            .indexOf(DashboardModule.traffic),
        greaterThan(0),
      );
      expect(taps, 0);
    },
  );

  testWidgets('a vacancy hidden by repacking is never a drop target', (
    tester,
  ) async {
    final container = await open(tester);
    await container.read(dashboardModulesProvider.notifier).save(const [
      DashboardModule.runtime,
      DashboardModule.exit,
      DashboardModule.health,
    ]);
    await tester.pumpAndSettle();
    await tester.longPress(find.text('live-runtime'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('fill-health')), findsOneWidget);
    final finger = await tester.startGesture(
      tester.getCenter(card(DashboardModule.exit)),
    );
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pump();
    expect(find.byKey(const ValueKey('fill-health')), findsNothing);
    expect(find.byKey(const ValueKey('drop-health')), findsNothing);
    await finger.up();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('fill-health')), findsOneWidget);
  });

  testWidgets(
    'dragging a small tile into a vacancy pairs it and undo restores order',
    (tester) async {
      final container = await open(tester);
      const initial = [
        DashboardModule.runtime,
        DashboardModule.traffic,
        DashboardModule.exit,
      ];
      await container.read(dashboardModulesProvider.notifier).save(initial);
      await tester.pumpAndSettle();
      await tester.longPress(find.text('live-runtime'));
      await tester.pumpAndSettle();
      final finger = await tester.startGesture(
        tester.getCenter(card(DashboardModule.exit)),
      );
      await tester.pump(const Duration(milliseconds: 160));
      await tester.pump();
      await finger.moveTo(
        tester.getCenter(find.byKey(const ValueKey('drop-runtime'))),
      );
      await tester.pump();
      await finger.up();
      await tester.pumpAndSettle();
      expect(
        tester.getRect(card(DashboardModule.exit)).top,
        tester.getRect(card(DashboardModule.runtime)).top,
      );
      await tap(tester, find.byTooltip('撤销'));
      expect(
        tester.getRect(card(DashboardModule.exit)).top,
        greaterThan(tester.getRect(card(DashboardModule.traffic)).bottom),
      );
    },
  );

  testWidgets(
    'cancelling a pointer rolls back the live drag without adding undo',
    (tester) async {
      await open(tester);
      await tester.longPress(find.text('live-traffic'));
      await tester.pumpAndSettle();
      final left = card(DashboardModule.runtime);
      final right = card(DashboardModule.exit);
      final drag = await tester.startGesture(tester.getCenter(left));
      await tester.pump(const Duration(milliseconds: 160));
      final start = tester.getCenter(right).dx;
      await drag.moveTo(tester.getCenter(right));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final during = tester.getCenter(right).dx;
      await tester.pumpAndSettle();
      expect(during, lessThan(start));
      expect(during, greaterThan(tester.getCenter(right).dx));
      expect(
        tester
            .getCenter(find.byKey(const ValueKey(DashboardModule.runtime)))
            .dx,
        greaterThan(tester.getCenter(right).dx),
      );
      await drag.cancel();
      await tester.pumpAndSettle();
      expect(tester.getCenter(left).dx, lessThan(tester.getCenter(right).dx));
      expect(find.byTooltip('撤销'), findsNothing);
    },
  );

  testWidgets('save near the end keeps the user at the edited cards', (
    tester,
  ) async {
    await openAll(tester);
    final scroll = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    final footer = tester.getRect(find.byKey(const ValueKey('add-module')));
    expect(footer.bottom, lessThanOrEqualTo(854 - 12));
    expect(find.text('9 / 9'), findsOneWidget);
    await tester.tap(find.byTooltip('完成'));
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(100));
    expect(scroll.offset, closeTo(scroll.position.maxScrollExtent, 1));
  });

  testWidgets('press overlay covers the whole tile before editing', (
    tester,
  ) async {
    await open(tester);
    for (final id in ['runtime', 'traffic']) {
      final tile = find.byKey(ValueKey('dashboard-press-$id'));
      final finger = await tester.startGesture(tester.getCenter(tile));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 100));
      final overlay = find.descendant(
        of: tile,
        matching: find.byWidgetPredicate(
          (w) => w is AnimatedOpacity && w.opacity == 1,
        ),
      );
      expect(tester.getSize(overlay), tester.getSize(tile));
      await finger.up();
      await tester.pumpAndSettle();
    }
  });

  testWidgets(
    'dragging a 1x1 Bento tile onto its sibling swaps live and preserves state with single undo',
    (tester) async {
      final container = await open(tester);
      await tester.longPress(find.text('live-runtime'));
      await tester.pumpAndSettle();

      final runtimeCenter = tester.getCenter(card(DashboardModule.runtime));
      final exitCenter = tester.getCenter(card(DashboardModule.exit));
      expect(runtimeCenter.dx, lessThan(exitCenter.dx));

      final finger = await tester.startGesture(runtimeCenter);
      await tester.pump(const Duration(milliseconds: 160));
      await finger.moveTo(exitCenter);
      await tester.pump(const Duration(milliseconds: 50));
      await finger.up();
      await tester.pumpAndSettle();

      // After live swap, exit is now on the left and runtime is on the right.
      expect(
        tester.getCenter(card(DashboardModule.exit)).dx,
        lessThan(tester.getCenter(card(DashboardModule.runtime)).dx),
      );

      // One undo restores original order cleanly.
      await tap(tester, find.byTooltip('撤销'));
      expect(
        tester.getCenter(card(DashboardModule.runtime)).dx,
        lessThan(tester.getCenter(card(DashboardModule.exit)).dx),
      );
      await tap(tester, find.byTooltip('取消'));
      expect(container.read(dashboardModulesProvider), _savedFive);
    },
  );

  testWidgets(
    'swap, undo, bottom add and replace preserve custom selection without presets',
    (tester) async {
      final container = await open(tester);
      await tester.longPress(find.text('live-traffic'));
      await tester.pumpAndSettle();

      // Single tap directly opens 06 library for replacing traffic.
      await tap(tester, card(DashboardModule.traffic));
      expect(find.text('三站延迟'), findsOneWidget);
      expect(find.text('出口网络'), findsOneWidget);
      expect(find.text('连接与内核'), findsOneWidget);
      expect(find.text('互换'), findsNWidgets(4));
      expect(find.bySemanticsLabel('互换连接与内核'), findsOneWidget);
      expect(find.bySemanticsLabel('替换为节点健康'), findsOneWidget);

      await tap(tester, find.byKey(const ValueKey('pick-runtime')));
      expect(find.text('以下为示例数据'), findsNothing);
      expect(find.text('edit-runtime'), findsOneWidget);
      expect(
        tester.getSize(card(DashboardModule.runtime)).width,
        closeTo(tester.getSize(card(DashboardModule.exit)).width, 0.01),
      );
      expect(
        tester.getSize(card(DashboardModule.runtime)).width,
        lessThan(tester.getSize(card(DashboardModule.traffic)).width / 2),
      );
      expect(
        tester.getCenter(card(DashboardModule.traffic)).dy,
        greaterThan(tester.getCenter(card(DashboardModule.runtime)).dy),
      );

      // Undo restores original order.
      await tap(tester, find.byTooltip('撤销'));
      expect(
        tester.getCenter(card(DashboardModule.traffic)).dy,
        lessThan(tester.getCenter(card(DashboardModule.runtime)).dy),
      );

      // Add from unified bottom "+ 添加组件" button.
      await tap(tester, find.byKey(const ValueKey('add-module')));
      await tap(tester, find.byKey(const ValueKey('pick-usage')));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('edit-usage'), findsOneWidget);

      // Remove via corner badge.
      await tap(tester, find.byKey(const ValueKey('remove-usage')));
      expect(find.text('edit-usage'), findsNothing);

      // Single-tap replace traffic with subscription.
      await tap(tester, card(DashboardModule.traffic));
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('pick-subscription')),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tap(tester, find.byKey(const ValueKey('pick-subscription')));
      expect(find.text('edit-subscription'), findsOneWidget);

      for (final name in ['精选', '节点洞察', '用量与回看']) {
        expect(find.text(name, skipOffstage: false), findsNothing);
      }
      await tap(tester, find.byTooltip('完成'));
      expect(container.read(dashboardModulesProvider), [
        DashboardModule.subscription,
        DashboardModule.runtime,
        DashboardModule.exit,
        DashboardModule.latency,
        DashboardModule.ruleHits,
      ]);
    },
  );

  testWidgets(
    '320dp: remove all via corner badges, save empty, add from empty and cancel',
    (tester) async {
      final container = await open(tester, narrow: true);
      await tester.longPress(find.text('live-traffic'));
      await tester.pumpAndSettle();
      expect(find.text('Edit dashboard'), findsOneWidget);
      final hint = find.text('Tap to replace, hold and drag to reorder');
      expect(tester.widget<Text>(hint).textAlign, TextAlign.center);
      for (final module in _savedFive) {
        await tap(tester, find.byKey(ValueKey('remove-${module.name}')));
        expect(
          find.text('edit-${module.name}'),
          findsNothing,
          reason: module.name,
        );
      }
      expect(hint, findsNothing);
      await tap(tester, find.byTooltip('Done'));
      expect(
        find.text('Edit dashboard'),
        findsNothing,
        reason: 'Done should exit edit mode',
      );
      expect(container.read(dashboardModulesProvider), isEmpty);
      await tap(tester, find.byKey(const ValueKey('add-module')));
      await tap(tester, find.byKey(const ValueKey('pick-latency')));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('edit-latency'), findsOneWidget);
      await tap(tester, find.byTooltip('Cancel'));
      expect(container.read(dashboardModulesProvider), isEmpty);
    },
  );

  testWidgets(
    'edit tiles expose custom semantics actions for accessibility reordering',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester);
      await tester.longPress(find.text('live-runtime'));
      await tester.pumpAndSettle();

      final node = tester.getSemantics(card(DashboardModule.runtime));
      final data = node.getSemanticsData();
      final labels = [
        for (final id in data.customSemanticsActionIds!)
          ?CustomSemanticsAction.getAction(id)?.label,
      ];
      expect(labels, containsAll(['前移', '后移', '替换', '移除']));
      semantics.dispose();
    },
  );
}
