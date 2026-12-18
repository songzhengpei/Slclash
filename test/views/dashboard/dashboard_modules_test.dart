import 'dart:async';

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
  DashboardModule.latency,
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
    test('pairs adjacent halves and stretches orphaned halves', () {
      expect(
        planBentoRows(_defaults, allowTwoColumns: true),
        const [
          BentoRow(modules: [DashboardModule.traffic], compactWide: false),
          BentoRow(
            modules: [DashboardModule.runtime, DashboardModule.exit],
            compactWide: false,
          ),
          BentoRow(modules: [DashboardModule.latency], compactWide: false),
        ],
      );

      expect(
        planBentoRows(const [
          DashboardModule.traffic,
          DashboardModule.runtime,
          DashboardModule.latency,
        ], allowTwoColumns: true),
        const [
          BentoRow(modules: [DashboardModule.traffic], compactWide: false),
          BentoRow(modules: [DashboardModule.runtime], compactWide: true),
          BentoRow(modules: [DashboardModule.latency], compactWide: false),
        ],
      );

      expect(
        planBentoRows(const [
          DashboardModule.runtime,
          DashboardModule.exit,
          DashboardModule.health,
        ], allowTwoColumns: true),
        const [
          BentoRow(
            modules: [DashboardModule.runtime, DashboardModule.exit],
            compactWide: false,
          ),
          BentoRow(modules: [DashboardModule.health], compactWide: true),
        ],
      );
    });

    test('degrades all halves to compactWide when two columns are disallowed', () {
      expect(
        planBentoRows(_defaults, allowTwoColumns: false),
        const [
          BentoRow(modules: [DashboardModule.traffic], compactWide: false),
          BentoRow(modules: [DashboardModule.runtime], compactWide: true),
          BentoRow(modules: [DashboardModule.exit], compactWide: true),
          BentoRow(modules: [DashboardModule.latency], compactWide: false),
        ],
      );
    });

    test('every curated preset pairs halves cleanly without orphans', () {
      expect(DashboardModule.values, hasLength(9));
      for (final preset in DashboardPreset.values) {
        expect(preset.modules.first, DashboardModule.traffic);
        expect(preset.modules.toSet(), hasLength(preset.modules.length));
        final rows = planBentoRows(preset.modules, allowTwoColumns: true);
        expect(
          rows.where((row) => row.compactWide),
          isEmpty,
          reason: '${preset.name} should not leave orphaned halves',
        );
      }
    });

    test('DashboardBentoMetrics standardizes 1x1, 2x1, 2x2 and compactWide dimensions', () {
      final regular = DashboardResponsiveLayout.fromViewport(
        viewportWidth: 384,
        viewportHeight: 854,
        textScaler: TextScaler.noScaling,
      );
      final metrics = DashboardBentoMetrics(regular);
      expect(metrics.gap, closeTo(12, 0.01));
      expect(metrics.radius, closeTo(18, 0.01));
      expect(metrics.unit1x1Height, closeTo(130, 0.01));
      expect(metrics.unit2x1Height, closeTo(148, 0.01));
      expect(metrics.unit2x2Height, closeTo(130 * 2 + 12, 0.01));
      expect(metrics.compactWideHeight, closeTo(92, 0.01));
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
        await notifier.save([
          DashboardModule.runtime,
          DashboardModule.runtime,
        ]),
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
        ('["peak","runtime"]', [
          DashboardModule.traffic,
          DashboardModule.runtime,
        ]),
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
                    final compactWide = DashboardBentoTileScope.compactWideOf(
                      context,
                    );
                    return SizedBox(
                      height: switch (module) {
                        DashboardModule.traffic => 150,
                        DashboardModule.latency => 144,
                        _ => compactWide ? 88 : 124,
                      },
                      child: Center(
                        child: GestureDetector(
                          onTap: () => taps++,
                          child: Text(
                            '${preview ? "edit" : "live"}-${module.name}${compactWide ? "-wide" : ""}',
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
    'browse mode renders independent Bento cards with 2-col pairing at 384dp and compactWide at 320dp',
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
      expect(trafficRect.height, closeTo(148, 0.01));
      expect(latencyRect.height, closeTo(148, 0.01));
      expect(runtimeRect.top, closeTo(exitRect.top, 0.01));
      expect(runtimeRect.height, closeTo(130, 0.01));
      expect(exitRect.height, closeTo(130, 0.01));
      expect(runtimeRect.right, lessThan(exitRect.left));
      expect(exitRect.left - runtimeRect.right, closeTo(12, 0.01));
      expect(find.text('live-runtime'), findsOneWidget);
      expect(find.text('live-exit'), findsOneWidget);

      await open(tester, narrow: true);
      expect(find.text('live-runtime-wide'), findsOneWidget);
      expect(find.text('live-exit-wide'), findsOneWidget);
      final narrowRuntime = tester.getRect(
        find.byKey(const ValueKey(DashboardModule.runtime)),
      );
      final narrowExit = tester.getRect(
        find.byKey(const ValueKey(DashboardModule.exit)),
      );
      expect(narrowExit.top, greaterThan(narrowRuntime.bottom));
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
                    tileBuilder: (layout, module, {required compactWide}) =>
                        OverviewModuleBlock(
                          layout: layout,
                          module: module,
                          preview: module == DashboardModule.latency,
                          sample: module == DashboardModule.latency,
                          compactWide: compactWide,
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
          expect(latencyHeight, closeTo(metrics.unit2x1Height, 0.01));
          if (width >= 384) {
            expect(runtimeHeight, closeTo(metrics.unit1x1Height, 0.01));
            expect(exitHeight, closeTo(metrics.unit1x1Height, 0.01));
          } else {
            expect(runtimeHeight, greaterThanOrEqualTo(metrics.compactWideHeight - 0.01));
            expect(exitHeight, greaterThanOrEqualTo(metrics.compactWideHeight - 0.01));
          }
        } else {
          expect(trafficHeight, greaterThanOrEqualTo(metrics.unit2x1Height - 0.01));
          expect(latencyHeight, greaterThanOrEqualTo(metrics.unit2x1Height - 0.01));
        }

        expect(find.text('GitHub'), findsOneWidget);
        expect(find.text('YouTube'), findsOneWidget);
        expect(find.text('ChatGPT'), findsOneWidget);
      }

      // Also verify all 3 presets fit fixed 1x1/2x1 heights cleanly at 384dp 1.0x.
      final regular = DashboardResponsiveLayout.fromViewport(
        viewportWidth: 384,
        viewportHeight: 854,
        textScaler: TextScaler.noScaling,
      );
      for (final preset in DashboardPreset.values) {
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
                    modules: preset.modules,
                    tileBuilder: (layout, module, {required compactWide}) =>
                        OverviewModuleBlock(
                          layout: layout,
                          module: module,
                          preview: module != DashboardModule.traffic,
                          sample: module != DashboardModule.traffic,
                          compactWide: compactWide,
                        ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: preset.name);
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

      // Corner remove badge immediately removes the tile.
      await tap(tester, find.byKey(const ValueKey('remove-latency')));
      expect(find.text('edit-latency'), findsNothing);

      // System back discards draft cleanly.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('live-latency'), findsOneWidget);
      expect(container.read(dashboardModulesProvider), _defaults);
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
      await tap(tester, find.text('取消'));
      expect(container.read(dashboardModulesProvider), DashboardModule.values);
    },
  );

  testWidgets(
    'direct Bento drag live-reorders across grid, auto-scrolls, and records single undo',
    (tester) async {
      final container = await openAll(tester);
      await tester.pumpAndSettle();
      final scroller = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      final initialOffset = scroller.offset;
      final start = tester.getCenter(card(DashboardModule.traffic));
      final finger = await tester.startGesture(start);
      // Pass the snappy 120ms edit-mode drag delay.
      await tester.pump(const Duration(milliseconds: 160));
      for (int i = 0; i < 18; i++) {
        await finger.moveBy(
          Offset(0, (tester.view.physicalSize.height - 20 - start.dy) / 18),
        );
        await tester.pump(const Duration(milliseconds: 25));
      }
      for (int i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(scroller.offset, greaterThan(initialOffset + 150));
      await finger.up();
      await tester.pumpAndSettle();
      expect(find.text('以下为示例数据'), findsNothing);
      expect(container.read(dashboardModulesProvider), DashboardModule.values);

      // Save confirms live drag changed order.
      await tap(tester, find.text('完成'));
      expect(
        container
            .read(dashboardModulesProvider)
            .indexOf(DashboardModule.traffic),
        greaterThan(0),
      );
      expect(taps, 0);
    },
  );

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
      await tap(tester, find.text('取消'));
      expect(container.read(dashboardModulesProvider), _defaults);
    },
  );

  testWidgets(
    'swap, undo, bottom add, corner remove, single-tap replace, and preset bar',
    (tester) async {
      final container = await open(tester);
      await tester.longPress(find.text('live-traffic'));
      await tester.pumpAndSettle();

      // Single tap directly opens 06 library for replacing traffic.
      await tap(tester, card(DashboardModule.traffic));
      expect(find.text('一周用量'), findsOneWidget);
      expect(find.text('网络出口'), findsOneWidget);
      expect(find.text('连接与内核'), findsOneWidget);
      expect(find.text('互换'), findsNWidgets(3));
      expect(find.bySemanticsLabel('互换连接与内核'), findsOneWidget);
      expect(find.bySemanticsLabel('替换为一周用量'), findsOneWidget);

      await tap(tester, find.byKey(const ValueKey('pick-runtime')));
      expect(find.text('以下为示例数据'), findsNothing);
      expect(find.text('edit-runtime-wide'), findsOneWidget);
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

      // Switch presets via bottom segmented preset bar.
      await tap(
        tester,
        find.byKey(const ValueKey(DashboardPreset.usage), skipOffstage: false),
      );
      expect(find.text('edit-usage', skipOffstage: false), findsOneWidget);
      await tap(
        tester,
        find.byKey(const ValueKey(DashboardPreset.nodes), skipOffstage: false),
      );
      await tap(tester, find.text('完成'));
      expect(
        container.read(dashboardModulesProvider),
        DashboardPreset.nodes.modules,
      );
    },
  );

  testWidgets('320dp: remove all via corner badges, save empty, add from empty and cancel', (
    tester,
  ) async {
    final container = await open(tester, narrow: true);
    await tester.longPress(find.text('live-traffic'));
    await tester.pumpAndSettle();
    expect(find.text('Edit dashboard'), findsOneWidget);
    for (final module in _defaults) {
      await tap(tester, find.byKey(ValueKey('remove-${module.name}')));
      expect(find.text('edit-${module.name}-wide'), findsNothing, reason: module.name);
      expect(find.text('edit-${module.name}'), findsNothing, reason: module.name);
    }
    await tap(tester, find.text('Done'));
    expect(find.text('Edit dashboard'), findsNothing, reason: 'Done should exit edit mode');
    expect(container.read(dashboardModulesProvider), isEmpty);
    await tap(tester, find.byKey(const ValueKey('add-module')));
    await tap(tester, find.byKey(const ValueKey('pick-latency')));
    expect(find.text('edit-latency'), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(container.read(dashboardModulesProvider), isEmpty);
  });

  testWidgets('edit tiles expose custom semantics actions for accessibility reordering', (
    tester,
  ) async {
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
  });
}
