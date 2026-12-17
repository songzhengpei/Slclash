import 'dart:async';

import 'package:fl_clash/common/preferences.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/overview_traffic_history.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules_editor.dart';
import 'package:fl_clash/views/dashboard/widgets/network_overview_card.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = 'dashboard.modules.v1';
const _defaults = [
  DashboardModule.traffic,
  DashboardModule.latency,
  DashboardModule.exit,
  DashboardModule.runtime,
];
const _custom = [DashboardModule.peak, DashboardModule.runtime];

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

  test(
    'unknown, duplicate and malformed choices safely restore curated defaults',
    () async {
      for (final raw in [
        'bad',
        '[1,2]',
        '["runtime"]',
        '["peak","peak"]',
        '["gone","peak"]',
      ]) {
        await preferences.setString(_key, raw);
        final container = ProviderContainer();
        addTearDown(container.dispose);
        expect(container.read(dashboardModulesReadyProvider), isFalse);
        await container.pump();
        expect(container.read(dashboardModulesReadyProvider), isTrue);
        expect(container.read(dashboardModulesProvider), _defaults);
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
        await notifier.save([DashboardModule.peak, DashboardModule.peak]),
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
    'v1 and v2 restore fixed modules once, v3 remembers deletions',
    () async {
      for (final (raw, expected) in [
        (
          '["peak","runtime"]',
          [DashboardModule.traffic, ..._custom, DashboardModule.exit],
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
        await preferences.setString(_key, raw);
        final container = ProviderContainer();
        addTearDown(container.dispose);
        container.read(dashboardModulesProvider);
        await container.pump();
        expect(container.read(dashboardModulesProvider), expected);
        expect(await preferences.getString('dashboard.modules.v2'), isNull);
      }
      for (final (raw, expected) in [
        ('["peak","runtime"]', [DashboardModule.traffic, ..._custom]),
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
        await preferences.setString('dashboard.modules.v2', raw);
        final container = ProviderContainer();
        addTearDown(container.dispose);
        container.read(dashboardModulesProvider);
        await container.pump();
        expect(container.read(dashboardModulesProvider), expected);
        expect(await preferences.getString('dashboard.modules.v3'), isNull);
      }
      for (final preset in DashboardPreset.values) {
        expect(preset.modules.first, DashboardModule.traffic);
        expect(preset.modules.toSet(), hasLength(preset.modules.length));
      }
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
              : SizedBox(
                  height: switch (module) {
                    DashboardModule.traffic => 150,
                    DashboardModule.latency => 144,
                    _ => 100,
                  },
                  child: Center(
                    child: GestureDetector(
                      onTap: () => taps++,
                      child: Text(
                        '${preview ? "edit" : "live"}-${module.name}',
                      ),
                    ),
                  ),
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
    'short press retests, stationary long press edits and back discards',
    (tester) async {
      final container = await open(tester);
      await tester.tap(find.text('live-latency'));
      expect(taps, 1);
      await tester.longPress(find.text('live-latency'));
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(find.text('编辑仪表盘'), findsOneWidget);
      expect(find.text('替换'), findsOneWidget);
      await tap(tester, find.byTooltip('移除'));
      expect(find.text('edit-latency'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('live-latency'), findsOneWidget);
      expect(container.read(dashboardModulesProvider), _defaults);
      expect(taps, 1);
    },
  );

  testWidgets(
    'long press directly drags from a reading, no retest or save until Done',
    (tester) async {
      final container = await open(tester);
      final center = tester.getCenter(find.text('live-latency'));
      final finger = await tester.startGesture(center);
      await tester.pump(const Duration(milliseconds: 620));
      for (int i = 0; i < 20; i++) {
        await finger.moveBy(const Offset(0, 11));
        await tester.pump(const Duration(milliseconds: 18));
      }
      await tester.pump(const Duration(milliseconds: 450));
      await finger.up();
      await tester.pumpAndSettle();
      expect(taps, 0);
      expect(container.read(dashboardModulesProvider), _defaults);
      expect(
        tester.getCenter(find.text('edit-latency')).dy,
        greaterThan(
          tester.getCenter(find.text('edit-runtime', skipOffstage: false)).dy,
        ),
      );
      await tap(tester, find.text('完成'));
      expect(container.read(dashboardModulesProvider), [
        DashboardModule.traffic,
        DashboardModule.exit,
        DashboardModule.runtime,
        DashboardModule.latency,
      ]);
    },
  );

  Future<ProviderContainer> openAll(WidgetTester tester) async {
    final container = await open(tester);
    await container
        .read(dashboardModulesProvider.notifier)
        .save(DashboardModule.values);
    await tester.pumpAndSettle();
    final chart = find.byKey(const ValueKey(DashboardModule.traffic));
    final finger = await tester.startGesture(
      tester.getTopLeft(chart) + const Offset(18, 6),
    );
    await tester.pump(const Duration(milliseconds: 620));
    await finger.up();
    await tester.pump();
    return container;
  }

  Finder card(DashboardModule module) =>
      find.byKey(ValueKey('edit-card-${module.name}'), skipOffstage: false);

  testWidgets(
    'every card selects from margins, content and toolbar gaps, then replaces on second press',
    (tester) async {
      final container = await openAll(tester);
      await tester.tap(find.byKey(const ValueKey('move-traffic')));
      await tester.pumpAndSettle();
      expect(find.text('以下为示例数据'), findsNothing);
      var index = 0;
      for (final module in [
        ...DashboardModule.values.skip(1),
        DashboardModule.traffic,
      ]) {
        final target = card(module);
        await Scrollable.ensureVisible(tester.element(target), alignment: .4);
        await tester.pumpAndSettle();
        final rect = tester.getRect(target);
        final spot = switch (index++ % 4) {
          0 => rect.bottomLeft + const Offset(90, -20),
          1 => rect.topCenter + const Offset(0, 1),
          2 => rect.bottomCenter - const Offset(0, 1),
          _ => tester.getCenter(find.text('edit-${module.name}')),
        };
        await tester.tapAt(spot);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: target,
            matching: find.byKey(const ValueKey('remove-module')),
          ),
          findsOneWidget,
          reason: module.name,
        );
        expect(find.text('以下为示例数据'), findsNothing);
        await tester.tapAt(tester.getCenter(find.text('edit-${module.name}')));
        await tester.pumpAndSettle();
        expect(find.text('替换${module.label(true)}'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      expect(taps, 0);
      await tap(tester, find.text('取消'));
      expect(container.read(dashboardModulesProvider), DashboardModule.values);
    },
  );

  testWidgets(
    'chart handle crosses dividers and auto-scrolls to lower items without opening library',
    (tester) async {
      final container = await openAll(tester);
      await tester.pumpAndSettle();
      final scroller = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      final offset = scroller.offset;
      final center = tester.getCenter(
        find.byKey(const ValueKey('move-traffic')),
      );
      final finger = await tester.startGesture(center);
      for (int i = 0; i < 18; i++) {
        await finger.moveBy(
          Offset(0, (tester.view.physicalSize.height - 5 - center.dy) / 18),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(scroller.offset, greaterThan(offset + 200));
      await finger.up();
      await tester.pumpAndSettle();
      expect(find.text('以下为示例数据'), findsNothing);
      expect(container.read(dashboardModulesProvider), DashboardModule.values);
      await tap(tester, find.text('完成'));
      expect(
        container
            .read(dashboardModulesProvider)
            .indexOf(DashboardModule.traffic),
        greaterThan(3),
      );
      expect(taps, 0);
    },
  );

  testWidgets('swap, undo, insert, remove, replace and apply preset', (
    tester,
  ) async {
    final container = await open(tester);
    await tester.longPress(find.text('live-traffic'));
    await tester.pumpAndSettle();
    await tap(tester, find.text('替换'));
    expect(find.text('图内峰值'), findsOneWidget);
    expect(find.text('网络出口'), findsOneWidget);
    expect(find.text('连接与内核'), findsOneWidget);
    expect(find.text('互换'), findsNWidgets(3));
    expect(find.bySemanticsLabel('互换连接与内核'), findsOneWidget);
    expect(find.bySemanticsLabel('替换为图内峰值'), findsOneWidget);
    await tester.ensureVisible(find.text('连接与内核'));
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.text('连接与内核')));
    await tester.pumpAndSettle();
    expect(find.text('以下为示例数据'), findsNothing);
    expect(
      tester.getCenter(find.text('edit-traffic', skipOffstage: false)).dy,
      greaterThan(
        tester.getCenter(find.text('edit-runtime', skipOffstage: false)).dy,
      ),
    );
    await tap(tester, find.byTooltip('撤销'));
    await tap(tester, find.byKey(const ValueKey('insert-0')));
    await tap(tester, find.byKey(const ValueKey('pick-peak')));
    expect(find.text('edit-peak'), findsOneWidget);
    await tap(tester, find.byTooltip('移除'));
    await tap(tester, find.text('替换'));
    await tap(tester, find.byKey(const ValueKey('pick-subscription')));
    expect(find.text('edit-subscription'), findsOneWidget);
    await tap(
      tester,
      find.byKey(const ValueKey(DashboardPreset.monitor), skipOffstage: false),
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
  });

  testWidgets('320dp: remove last, save, add from empty and cancel', (
    tester,
  ) async {
    final container = await open(tester, narrow: true);
    await tester.longPress(find.text('live-traffic'));
    await tester.pumpAndSettle();
    for (int i = 0; i < _defaults.length; i++) {
      await tap(tester, find.byTooltip('Remove'));
    }
    await tap(tester, find.text('Done'));
    expect(container.read(dashboardModulesProvider), isEmpty);
    await tap(tester, find.text('Add widget'));
    await tap(tester, find.byKey(const ValueKey('pick-latency')));
    expect(find.text('edit-latency'), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(container.read(dashboardModulesProvider), isEmpty);
  });
}
