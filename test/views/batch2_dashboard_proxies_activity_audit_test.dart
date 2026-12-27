import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/connection/connections.dart';
import 'package:fl_clash/views/dashboard/widgets/network_overview_card.dart';
import 'package:fl_clash/views/dashboard/widgets/surge_dashboard_hero.dart';
import 'package:fl_clash/views/logs.dart';
import 'package:fl_clash/views/proxies/common.dart';
import 'package:fl_clash/views/proxies/providers.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

ThemeData _testTheme() {
  final text = buildSlclashTextTheme();
  const spec = StaticThemeSpec.grayBlackLight;
  return ThemeData(
    colorScheme: spec.colorScheme,
    textTheme: text,
    extensions: [
      SurgeTypography.fromTextTheme(text),
      SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
    ],
  );
}

Future<ProviderContainer> _mountApp(
  WidgetTester tester,
  Widget child, {
  List<dynamic> overrides = const [],
  Locale locale = const Locale('zh', 'CN'),
}) async {
  const size = Size(384, 803);
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [
      viewSizeProvider.overrideWithBuild((_, _) => size),
      ...overrides.cast(),
    ],
  );
  globalState.container = container;
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: globalState.navigatorKey,
        locale: locale,
        theme: _testTheme(),
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Builder(
          builder: (context) {
            globalState.measure = Measure.of(context, 1);
            return child;
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

TrackerInfo _tracker({
  required String id,
  String host = '',
  String destinationIP = '',
  String network = 'tcp',
  String process = '',
  List<String> chains = const [],
}) {
  return TrackerInfo(
    id: id,
    start: DateTime(2026, 12, 26, 11, 26, 48),
    metadata: Metadata(
      network: network,
      host: host,
      destinationIP: destinationIP,
      process: process,
    ),
    chains: chains,
    rule: 'MATCH',
    rulePayload: '',
  );
}

void main() {
  group('Batch 2 baseline: hero state, connections gating, filters, display', () {
    test('HeroSession.resolve and HeroStartAttempt cover core lifecycle transitions', () {
      expect(
        HeroSession.resolve(
          active: false,
          paused: false,
          resuming: false,
          failed: false,
        ),
        HeroSession.idle,
      );
      expect(
        HeroSession.resolve(
          active: false,
          paused: false,
          resuming: false,
          failed: false,
          action: HeroAction.start,
        ),
        HeroSession.starting,
      );
      expect(
        HeroSession.resolve(
          active: true,
          paused: false,
          resuming: false,
          failed: false,
        ),
        HeroSession.active,
      );
      expect(
        HeroSession.resolve(
          active: false,
          paused: true,
          resuming: false,
          failed: false,
        ),
        HeroSession.paused,
      );
      expect(
        HeroSession.resolve(
          active: false,
          paused: true,
          resuming: true,
          failed: false,
        ),
        HeroSession.resuming,
      );

      final attempt = HeroStartAttempt();
      attempt.observe(CoreStatus.connecting);
      attempt.observe(CoreStatus.disconnected);
      expect(attempt.failed(current: true, active: false, paused: false), isTrue);
      expect(attempt.failed(current: true, active: true, paused: false), isFalse);
      expect(attempt.failed(current: false, active: false, paused: false), isFalse);
    });

    test('shouldRefreshConnectionsView gates polling on foreground, started, active tab', () {
      expect(
        shouldRefreshConnectionsView(
          appForeground: true,
          isStart: true,
          isSuspended: false,
          currentPageLabel: PageLabel.connections,
          isMobileView: false,
        ),
        isTrue,
      );
      expect(
        shouldRefreshConnectionsView(
          appForeground: true,
          isStart: true,
          isSuspended: false,
          currentPageLabel: PageLabel.tools,
          isMobileView: true,
        ),
        isTrue,
      );
      expect(
        shouldRefreshConnectionsView(
          appForeground: false,
          isStart: true,
          isSuspended: false,
          currentPageLabel: PageLabel.connections,
          isMobileView: true,
        ),
        isFalse,
      );
      expect(
        shouldRefreshConnectionsView(
          appForeground: true,
          isStart: false,
          isSuspended: false,
          currentPageLabel: PageLabel.connections,
          isMobileView: true,
        ),
        isFalse,
      );
      expect(
        shouldRefreshConnectionsView(
          appForeground: true,
          isStart: true,
          isSuspended: true,
          currentPageLabel: PageLabel.connections,
          isMobileView: true,
        ),
        isFalse,
      );
    });

    test('proxyFullDisplayName and exitNetworkName format nested groups and ISP suffixes', () {
      expect(
        proxyFullDisplayName(
          visibleName: 'Auto',
          resolved: const SelectedProxyState(proxyName: 'HK-01', group: true),
        ),
        'Auto: HK-01',
      );
      expect(
        proxyFullDisplayName(
          visibleName: 'HK-01',
          resolved: const SelectedProxyState(proxyName: 'HK-01', group: false),
        ),
        'HK-01',
      );
      expect(exitNetworkName('Oracle Corporation'), 'Oracle');
      expect(exitNetworkName('Cloudflare, Inc.'), 'Cloudflare');
      expect(exitNetworkName(''), '—');
    });

    test('TrackerInfosStateExt.list filters by host, network, process, chains and keywords', () {
      final state = TrackerInfosState(
        trackerInfos: [
          _tracker(
            id: '1',
            host: 'api.github.com',
            destinationIP: '140.82.114.6',
            network: 'tcp',
            process: 'com.android.chrome',
            chains: const ['HK-01', 'Proxy'],
          ),
          _tracker(
            id: '2',
            host: 'dns.google',
            destinationIP: '8.8.8.8',
            network: 'udp',
            process: 'com.termux',
            chains: const ['DIRECT'],
          ),
        ],
        query: '  github  ',
        keywords: const ['Proxy'],
      );
      expect(state.list.map((e) => e.id), ['1']);
    });
  });

  group('Batch 2 fixed issues (STAB-010 ~ STAB-014)', () {
    testWidgets('STAB-010: provider updatingKey scopes by type and File-only list hides Sync', (tester) async {
      final proxyProvider = ExternalProvider(
        name: 'shared',
        type: 'Proxy',
        count: 10,
        vehicleType: 'File',
        updateAt: DateTime(2026, 12, 26),
      );
      final ruleProvider = ExternalProvider(
        name: 'shared',
        type: 'Rule',
        count: 50,
        vehicleType: 'File',
        updateAt: DateTime(2026, 12, 26),
      );

      expect(proxyProvider.updatingKey, 'provider_Proxy_shared');
      expect(ruleProvider.updatingKey, 'provider_Rule_shared');
      expect(proxyProvider.updatingKey, isNot(ruleProvider.updatingKey));

      await _mountApp(
        tester,
        const SheetProvider(
          type: SheetType.bottomSheet,
          child: ProvidersView(),
        ),
        overrides: [
          providersProvider.overrideWithBuild(
            (_, _) => [proxyProvider, ruleProvider],
          ),
        ],
      );

      final syncButton = find.byWidgetPredicate(
        (w) => w is SlIcon && w.icon == SurgeIcons.sync,
      );
      expect(syncButton, findsNothing);
    });

    test('STAB-011a: LogsStateExt.list supports multi-selected level keywords and trims query', () {
      const state = LogsState(
        logs: [
          Log(logLevel: LogLevel.info, payload: 'connected', dateTime: '2026-12-26 11:26:48'),
          Log(logLevel: LogLevel.warning, payload: 'retrying', dateTime: '2026-12-26 11:26:49'),
          Log(logLevel: LogLevel.error, payload: 'failed', dateTime: '2026-12-26 11:26:50'),
        ],
        keywords: ['info', 'warning'],
      );

      expect(state.copyWith(keywords: const ['info']).list, hasLength(1));
      expect(state.list.map((e) => e.logLevel), [LogLevel.info, LogLevel.warning]);
      expect(state.copyWith(query: '  retrying  ').list.map((e) => e.logLevel), [LogLevel.warning]);
    });

    testWidgets('STAB-011b: LogsView mounts unique Keys for logs in the same second', (tester) async {
      final sameSecond = DateTime(2026, 12, 26, 11, 26, 48).showFull;
      final logs = FixedList<Log>(10)
        ..addAll([
          Log(logLevel: LogLevel.info, payload: 'first', dateTime: sameSecond),
          Log(logLevel: LogLevel.warning, payload: 'second', dateTime: sameSecond),
        ]);

      await _mountApp(
        tester,
        const LogsView(),
        overrides: [
          logsProvider.overrideWithBuild((_, _) => logs),
        ],
      );

      final keyedItems = tester
          .widgetList<LogItem>(find.byType(LogItem))
          .map((item) => item.key)
          .toList();
      expect(keyedItems, hasLength(2));
      expect(keyedItems.toSet(), hasLength(2));
      expect(tester.takeException(), isNull);
    });

    test('STAB-012: TrackerInfosStateExt.list matches destinationIP when query has trailing whitespace', () {
      final state = TrackerInfosState(
        trackerInfos: [
          _tracker(id: 'ip-only', destinationIP: '1.1.1.1'),
          _tracker(id: 'host-only', host: 'example.com'),
        ],
      );

      expect(state.copyWith(query: 'example.com ').list.map((e) => e.id), ['host-only']);
      expect(state.copyWith(query: '1.1.1.1').list.map((e) => e.id), ['ip-only']);
      expect(state.copyWith(query: '1.1.1.1 ').list.map((e) => e.id), ['ip-only']);
    });

    testWidgets('STAB-013: DashboardNodeSelectionSheet reacts to live group and selection updates', (tester) async {
      const group = Group(
        name: 'Proxy',
        type: GroupType.Selector,
        all: [
          Proxy(name: 'HK-01', type: 'VLESS'),
          Proxy(name: 'JP-02', type: 'VLESS'),
        ],
        now: 'HK-01',
      );
      final container = await _mountApp(
        tester,
        const Scaffold(
          body: SizedBox(
            height: 520,
            child: SheetProvider(
              type: SheetType.bottomSheet,
              child: DashboardNodeSelectionSheet(
                group: group,
                currentProxyName: 'HK-01',
              ),
            ),
          ),
        ),
      );
      container.read(groupsProvider.notifier).value = [group];
      await tester.pump();

      expect(
        tester.widget<DashboardSelectionRow>(find.widgetWithText(DashboardSelectionRow, 'HK-01')).selected,
        isTrue,
      );
      expect(
        tester.widget<DashboardSelectionRow>(find.widgetWithText(DashboardSelectionRow, 'JP-02')).selected,
        isFalse,
      );

      container.read(groupsProvider.notifier).value = [
        group.copyWith(now: 'JP-02'),
      ];
      await tester.pumpAndSettle();

      expect(
        tester.widget<DashboardSelectionRow>(find.widgetWithText(DashboardSelectionRow, 'HK-01')).selected,
        isFalse,
      );
      expect(
        tester.widget<DashboardSelectionRow>(find.widgetWithText(DashboardSelectionRow, 'JP-02')).selected,
        isTrue,
      );
    });

    test('STAB-014: exitCountryName localizes English and Chinese names', () {
      expect(exitCountryName('SG'), '新加坡');
      expect(exitCountryName('US'), '美国');
      expect(exitCountryName('SG', zh: false), 'Singapore');
      expect(exitCountryName('US', zh: false), 'United States');
      expect(exitRegionLabel('US', 'Seattle', false), 'Seattle');
    });
  });
}
