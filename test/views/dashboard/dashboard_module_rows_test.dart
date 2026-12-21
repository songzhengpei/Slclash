import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

import 'package:fl_clash/common/preferences.dart';
import 'package:fl_clash/common/network_diagnostics_revision.dart';
import 'package:fl_clash/common/network_diagnostics_http.dart';
import 'package:fl_clash/common/network_diagnostics_session.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/dashboard_insights.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/overview_traffic_history.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules_rows.dart';
import 'package:fl_clash/views/dashboard/widgets/dashboard_bento_grid.dart';
import 'package:fl_clash/views/dashboard/widgets/network_overview_card.dart';
import 'package:fl_clash/views/dashboard/widgets/overview_traffic_chart.dart';
import 'package:fl_clash/widgets/surge/dashboard_frosted_surface.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

Widget _row(
  DashboardModule module, {
  double width = 384,
  double scale = 1,
  double? tileWidth,
}) {
  final layout = DashboardResponsiveLayout.fromViewport(
    viewportWidth: width,
    viewportHeight: 854,
    textScaler: TextScaler.linear(scale),
  );
  return SizedBox(
    width: tileWidth ?? layout.cardInnerWidth,
    child: DashboardModuleRow(
      module: module,
      layout: layout,
    ),
  );
}

class _TestDetection extends NetworkDetection {
  int checks = 0;

  @override
  void startCheck({bool force = false}) {
    if (force) checks++;
  }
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

  testWidgets('exit marks previous results and rejects them after a route change', (tester) async {
    final detection = _TestDetection();
    final container = ProviderContainer(overrides: [
      networkDetectionProvider.overrideWith(() => detection),
      initProvider.overrideWithValue(true),
    ]);
    addTearDown(container.dispose);
    container.read(runTimeProvider.notifier).value = 100;
    final layout = DashboardResponsiveLayout.fromViewport(
      viewportWidth: 320, viewportHeight: 854, textScaler: TextScaler.noScaling,
    );
    await tester.pumpWidget(_app(container, SizedBox(
      width: 288,
      child: DashboardBentoGrid(layout: layout, modules: const [DashboardModule.exit],
        tileBuilder: (l,m) => OverviewModuleBlock(layout: l, module: m)),
    )));
    detection.value = const NetworkDetectionState(
      isLoading: false, hasChecked: true,
      ipInfo: IpInfo(ip: '203.0.113.72', countryCode: 'SG', organization: 'Example', asn: 'AS123'),
    );
    await tester.pump();
    expect(find.text('AS123'), findsOneWidget);
    detection.value = const NetworkDetectionState(isLoading: true, ipInfo: null);
    await tester.pump();
    expect(find.text('上次检测'), findsOneWidget);
    detection.value = const NetworkDetectionState(isLoading: false, ipInfo: null, hasChecked: true);
    await tester.pumpAndSettle();
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('203.0.113.72'), findsOneWidget);
    container.read(appForegroundProvider.notifier).set(false);
    NetworkDiagnosticsRevision.bump(reason: 'selection_success');
    await tester.pumpAndSettle();
    expect(find.text('203.0.113.72'), findsNothing);
    expect(detection.checks, 0);
    container.read(appForegroundProvider.notifier).set(true);
    await tester.pumpAndSettle();
    expect(detection.checks, 1);
    expect(find.text('上次检测'), findsNothing);
  });

  testWidgets('health detail shows the visible sample without new probes', (tester) async {
    var reads = 0;
    final container = ProviderContainer(overrides: [
      isMobileViewProvider.overrideWithValue(true),
      dashboardHealthProvider.overrideWith((ref) async {
        reads++;
        return const DashboardNodes(health: (passed: 14, failed: 2, untested: 1, expired: 4));
      }),
    ]);
    globalState.container = container;
    addTearDown(container.dispose);
    final layout = DashboardResponsiveLayout.fromViewport(
      viewportWidth: 320, viewportHeight: 854, textScaler: TextScaler.noScaling,
    );
    await tester.pumpWidget(_app(container, DashboardBentoGrid(
      layout: layout, modules: const [DashboardModule.health],
      tileBuilder: (l,m) => OverviewModuleBlock(layout: l, module: m),
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('14'));
    await tester.pumpAndSettle();
    expect(find.text('记录过期'), findsOneWidget);
    expect(find.text('本机健康检测记录'), findsOneWidget);
    expect(
      tester.getTopRight(find.text('4')).dx,
      closeTo(tester.getTopRight(find.text('本机健康检测记录')).dx, 0.5),
    );
    expect(reads, 1);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  });

  testWidgets('unsaved node cards wait for live data until saving', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        dashboardModulesProvider.overrideWithBuild((_, _) => const []),
      ],
    );
    addTearDown(container.dispose);
    final layout = DashboardResponsiveLayout.fromViewport(
      viewportWidth: 320,
      viewportHeight: 854,
      textScaler: TextScaler.noScaling,
    );
    await tester.pumpWidget(
      _app(
        container,
        DashboardBentoGrid(
          layout: layout,
          editing: true,
          modules: const [DashboardModule.health],
          tileBuilder: (l, m) =>
              OverviewModuleBlock(layout: l, module: m, preview: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('保存后读取'), findsOneWidget);
  });

  testWidgets('browse puts readings first and editing restores module names', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    for (final (width, scale, editing) in [
      (384.0, 1.0, false),
      (320.0, 1.15, false),
      (384.0, 1.35, false),
      (280.0, 2.0, false),
      (320.0, 1.2, true),
      (384.0, 1.0, true),
    ]) {
      final layout = DashboardResponsiveLayout.fromViewport(
        viewportWidth: width,
        viewportHeight: 870,
        textScaler: TextScaler.linear(scale),
      );
      await tester.pumpWidget(
        _app(
          container,
          SingleChildScrollView(
            child: SizedBox(
              width: width - 2 * layout.pageHorizontalPadding,
              child: DashboardBentoGrid(
                layout: layout,
                editing: editing,
                modules: DashboardModule.values,
                tileBuilder: (l, m) =>
                    OverviewModuleBlock(
                      layout: l,
                      module: m,
                      preview: true,
                      sample: true,
                    ),
              ),
            ),
          ),
          scale: scale,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final m in DashboardModule.values) {
        final named = editing;
        expect(
          find.text(m.label(true)),
          named ? findsOneWidget : findsNothing,
          reason: '$m at $width × $scale, editing=$editing',
        );
      }
      if (!editing) {
        if (width == 320) {
          final chart = tester.getSize(find.byType(OverviewTrafficChart));
          expect(chart.height, greaterThanOrEqualTo(34));
        }
        for (final text in [
          '星云订阅',
          '近 7 天',
          'Oracle Corporation',
          'AS31898',
          'IPv4',
          'TCP 36',
          'UDP 12',
          'GitHub',
          'YouTube',
          'ChatGPT',
        ]) {
          expect(find.text(text), findsOneWidget);
        }
        expect(
          tester.getTopLeft(find.text('GitHub')).dx,
          tester.getTopLeft(find.text('ChatGPT')).dx,
        );
      }
    }
  });

  testWidgets(
    'sample library renders all seven modules at narrow and enlarged widths without reading live data',
    (tester) async {
      int reads = 0;
      final container = ProviderContainer(
        overrides: [
          dashboardInsightsReaderProvider.overrideWithValue((_) async {
            reads++;
            return null;
          }),
        ],
      );
      addTearDown(container.dispose);
      OverviewLatencyHostLifecycle.reset();
      for (final width in [280.0, 320.0, 384.0]) {
        for (final scale in [1.0, 1.5, 2.0]) {
          final layout = DashboardResponsiveLayout.fromViewport(
            viewportWidth: width,
            viewportHeight: 854,
            textScaler: TextScaler.linear(scale),
          );
          await tester.pumpWidget(
            _app(
              container,
              SingleChildScrollView(
                child: SizedBox(
                  width:
                      layout.cardInnerWidth + layout.cardHorizontalPadding * 2,
                  child: Column(
                    children: [
                      for (final module in DashboardModule.values)
                        OverviewModuleBlock(
                          layout: layout,
                          module: module,
                          preview: true,
                          sample: true,
                        ),
                    ],
                  ),
                ),
              ),
              scale: scale,
              zh: scale != 1.5,
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(find.byType(OverviewModuleBlock), findsNWidgets(7));
          expect(find.byType(OverviewTrafficBlock), findsOneWidget);
          expect(find.byType(DashboardFrostedSurface), findsNothing);
          final chart = tester.widget<OverviewTrafficChart>(
            find.byType(OverviewTrafficChart),
          );
          expect(chart.connected, isTrue);
          expect(chart.samples.length, 37);
          final zh = scale != 1.5;
          for (final module in DashboardModule.values) {
            expect(
              find.text(module.label(zh)),
              findsOneWidget,
              reason: module.name,
            );
          }
          expect(find.text('63.8 GB'), findsOneWidget);
          expect(find.text('162 / 194'), findsOneWidget);
          expect(find.text('–'), findsNothing);
        }
      }
      expect(reads, 0);
      expect(OverviewLatencyHostLifecycle.mounts, 0);
    },
  );

  testWidgets(
    'editing preserves measured module heights and values after live providers are disposed',
    (tester) async {
      var reads = 0;
      var releases = 0;
      final container = ProviderContainer(
        overrides: [
          dashboardModulesProvider.overrideWithBuild(
            (ref, notifier) => DashboardModule.values,
          ),
          dashboardInsightsReaderProvider.overrideWithValue((_) async {
            reads++;
            return const DashboardInsights(connections: 42, tcp: 34, udp: 8);
          }),
          dashboardHealthProvider.overrideWith((ref) async {
            reads++;
            ref.onDispose(() => releases++);
            return const DashboardNodes(
              health: (passed: 15, failed: 2, expired: 0, untested: 4),
            );
          }),
          dashboardArchiveProvider.overrideWith((ref) async {
            reads++;
            ref.onDispose(() => releases++);
            return const DashboardArchive(
              onlyProxy: true,
              usage: [4, 8, null, null, 15, 16, 23],
            );
          }),
          currentProfileProvider.overrideWithValue(null),
          uiAutoRefreshEnabledProvider.overrideWithValue(false),
        ],
      );
      addTearDown(container.dispose);
      container.read(runTimeProvider.notifier).value = 100;
      overviewTrafficHistory.syncSession(DateTime(2026), 1);
      overviewTrafficHistory.append(
        overviewTrafficHistory.generation,
        const Traffic(up: 42, down: 88),
      );
      final readouts = {for (final m in DashboardModule.values) m: DashboardReadout()};
      final keys = {
        for (final module in DashboardModule.values) module: GlobalKey(),
      };
      final layout = DashboardResponsiveLayout.fromViewport(
        viewportWidth: 384,
        viewportHeight: 854,
        textScaler: TextScaler.noScaling,
      );
      Future<void> render({required bool editing, bool reverse = false}) async {
        await tester.pumpWidget(
          _app(
            container,
            SingleChildScrollView(
              child: SizedBox(
                width: 352,
                child: Column(
                  children: [
                    for (final m
                        in reverse
                            ? DashboardModule.values.reversed
                            : DashboardModule.values)
                      Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: editing ? 5 : 0,
                        ),
                        child: DashboardReadoutScope(
                          readout: readouts[m]!,
                          child: OverviewModuleBlock(
                          key: keys[m],
                          layout: layout,
                          module: m,
                          preview: editing,
                        )),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      List<double> heights() => [
        for (final key in keys.values) tester.getSize(find.byKey(key)).height,
      ];
      await render(editing: false);
      expect(reads, 3);
      final original = heights();
      final chart = find.byType(OverviewTrafficChart);
      expect(
        tester.getSize(chart).width,
        closeTo(352 - 2 * layout.geometry(16), .01),
      );
      expect(
        tester.widget<OverviewTrafficChart>(chart).samples,
        overviewTrafficHistory.value,
      );
      await render(editing: true);
      expect(heights(), original);
      await tester.pump(const Duration(seconds: 12));
      await render(editing: true, reverse: true);
      expect(releases, 2);
      expect(heights(), original);
      expect(reads, 3);
      for (final entry in ['42', '15 / 21', '已记录 5/7 天']) {
        expect(find.text(entry), findsOneWidget);
      }
      // A new state in the overlay should render the same data without polling.
      for (final m in keys.keys) {
        keys[m] = GlobalKey();
      }
      await render(editing: true);
      expect(reads, 3);
      for (final entry in ['42', '15 / 21', '已记录 5/7 天']) {
        expect(find.text(entry), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'node cards distinguish cold start, unavailable data and a loaded empty inventory',
    (tester) async {
      final source = dashboardHealthProvider;
      DashboardNodes? nodes;
      final container = ProviderContainer(
        overrides: [
          dashboardModulesProvider.overrideWithBuild(
            (ref, notifier) => DashboardModule.values,
          ),
          source.overrideWith((ref) async => nodes),
        ],
      );
      addTearDown(container.dispose);
      final rows = Column(
        children: [
          _row(DashboardModule.health),
        ],
      );
      await tester.pumpWidget(_app(container, rows));
      await tester.pumpAndSettle();
      for (final hint in ['启动后统计节点']) {
        expect(find.text(hint), findsOneWidget);
      }
      container.read(runTimeProvider.notifier).value = 1;
      await tester.pump();
      expect(find.textContaining('暂不可用'), findsOneWidget);
      expect(find.textContaining('启动后'), findsNothing);
      nodes = const DashboardNodes();
      container.invalidate(source);
      await tester.pumpAndSettle();
      for (final hint in ['暂无健康记录']) {
        expect(find.text(hint), findsOneWidget);
      }
      nodes = const DashboardNodes(health: (passed: 23, failed: 1, untested: 0, expired: 0));
      container.invalidate(source);
      container.read(runTimeProvider.notifier).value = null;
      await tester.pumpAndSettle();
      expect(find.text('23 / 24'), findsOneWidget);
      expect(find.textContaining('启动后'), findsNothing);
    },
  );

  testWidgets(
    'health keeps exception counts on one line at both small tile widths',
    (tester) async {
      for (final tileWidth in [135.0, 170.0]) {
        for (final narrow in [false, true]) {
          final width = narrow ? 280.0 : 384.0;
          final scale = narrow ? 2.0 : 1.0;
          final count = narrow ? 123456789012 : 99;
          final total = count + 1 + 6 + 13;
          final container = ProviderContainer(
            overrides: [
              dashboardModulesProvider.overrideWithBuild(
                (ref, notifier) => DashboardModule.values,
              ),
              dashboardHealthProvider.overrideWith(
                (ref) async => DashboardNodes(
                  health: (
                    passed: count + 1,
                    failed: 6,
                    untested: 13,
                    expired: 0,
                  ),
                ),
              ),
            ],
          );
          addTearDown(container.dispose);
          container.read(runTimeProvider.notifier).value = 100;
          overviewTrafficHistory.syncSession(DateTime(2026), 1);
          await tester.pumpWidget(
            _app(
              container,
              SingleChildScrollView(
                child: SizedBox(
                  width: width,
                  child: _row(
                    DashboardModule.health,
                    width: width,
                    scale: scale,
                    tileWidth: tileWidth,
                  ),
                ),
              ),
              scale: scale,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('节点健康'), findsOneWidget);
          expect(find.text('异常 6'), findsOneWidget);
          expect(find.text('未测 13'), findsOneWidget);
          expect(tester.getCenter(find.text('异常 6')).dy,
              closeTo(tester.getCenter(find.text('未测 13')).dy, 0.5));
          expect(find.text('${count + 1} / $total'), findsOneWidget);
          await tester.pumpWidget(const SizedBox());
        }
      }
    },
  );

  testWidgets('health distinguishes untested from fully passing nodes', (
    tester,
  ) async {
    final source = dashboardHealthProvider;
    var passed = 0;
    final container = ProviderContainer(
      overrides: [
        source.overrideWith((ref) async => DashboardNodes(
          health: (passed: passed, failed: 0, untested: 42 - passed, expired: 0),
        )),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(_app(container, _row(DashboardModule.health)));
    await tester.pumpAndSettle();
    expect(find.text('全部未测'), findsOneWidget);
    passed = 42;
    container.invalidate(source);
    await tester.pumpAndSettle();
    expect(find.text('全部达标'), findsOneWidget);
    expect(find.text('全部未测'), findsNothing);
    expect(find.text('异常 0'), findsNothing);
  });

  testWidgets(
    'runtime Bento tile shows calm idle/paused state without legacy copy at fixed half width',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final layout = DashboardResponsiveLayout.fromViewport(
        viewportWidth: 384,
        viewportHeight: 854,
        textScaler: TextScaler.noScaling,
      );

      for (final tileWidth in [135.0, 170.0]) {
        await tester.pumpWidget(
          _app(
            container,
            SizedBox(
              width: tileWidth,
              child: OverviewModuleBlock(
                layout: layout,
                module: DashboardModule.runtime,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('代理未启动'), findsNothing);
        expect(find.text('待命'), findsOneWidget);
        expect(find.text('0'), findsOneWidget);
        expect(find.text('TCP 0 · UDP 0'), findsOneWidget);
      }

      container.read(isSmartStoppedProvider.notifier).set(true);
      await tester.pumpAndSettle();
      expect(find.text('暂停'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
    },
  );

  testWidgets(
    'exit Bento tile removes nested frosted card and stays at half width',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final layout = DashboardResponsiveLayout.fromViewport(
        viewportWidth: 384,
        viewportHeight: 854,
        textScaler: TextScaler.noScaling,
      );

      for (final tileWidth in [135.0, 170.0]) {
        await tester.pumpWidget(
          _app(
            container,
            SizedBox(
              width: tileWidth,
              child: OverviewModuleBlock(
                layout: layout,
                module: DashboardModule.exit,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byType(DashboardFrostedSurface), findsNothing);
        expect(find.text('点按检测'), findsOneWidget);
      }
    },
  );

  testWidgets(
    'subscription reports remaining bytes, clamps excess and distinguishes missing data',
    (tester) async {
      final profile = Profile.normal(url: 'https://example.invalid/');
      for (final tileWidth in [135.0, 170.0]) {
        for (final (info, label, footer)
            in <(SubscriptionInfo?, String, String)>[
              (
                const SubscriptionInfo(
                  total: 10240,
                  upload: 1024,
                  download: 2048,
                ),
                '7 KB',
                '剩余 · 共 10 KB',
              ),
              (
                const SubscriptionInfo(total: 1, download: 40),
                '0 B',
                '剩余 · 共 1 B',
              ),
              (const SubscriptionInfo(download: 2048), '2 KB', '已用流量'),
              (null, '—', '最近更新'),
            ]) {
          final container = ProviderContainer(
            overrides: [
              currentProfileProvider.overrideWithValue(
                profile.copyWith(subscriptionInfo: info),
              ),
            ],
          );
          addTearDown(container.dispose);
          await tester.pumpWidget(
            _app(
              container,
              _row(DashboardModule.subscription, tileWidth: tileWidth),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(find.text(label), findsOneWidget);
          expect(find.text(footer), findsOneWidget);
          expect(
            find.text('订阅'),
            findsOneWidget,
          );
          expect(find.text('未提供到期日'), findsNothing);
          expect(
            find.byType(LinearProgressIndicator),
            (info?.total ?? 0) > 0 ? findsOneWidget : findsNothing,
          );
          await tester.pumpWidget(const SizedBox());
        }
      }
    },
  );

  testWidgets(
    'a subscription without quota shows concise update setting and date',
    (tester) async {
      for (final (minutes, enabled, badge) in [
        (720, true, '12h'),
        (45, true, '45m'),
        (90, false, '手动'),
      ]) {
        final profile = Profile.normal(url: 'https://example.invalid/')
            .copyWith(
              lastUpdateDate: DateTime(2026, 12, 16),
              autoUpdate: enabled,
              autoUpdateDuration: Duration(minutes: minutes),
            );
        final container = ProviderContainer(
          overrides: [currentProfileProvider.overrideWithValue(profile)],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          _app(container, _row(DashboardModule.subscription)),
        );
        expect(tester.takeException(), isNull);
        expect(find.text(badge), findsOneWidget);
        expect(find.text('2026-12-16'), findsOneWidget);
        expect(find.text('最近更新'), findsOneWidget);
        expect(find.text('未提供到期日'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    },
  );

  testWidgets(
    'date-only subscriptions and local profiles identify the information shown',
    (tester) async {
      final expires = DateTime(2027, 11, 22);
      for (final zh in [true, false]) {
        for (final remote in [true, false]) {
          for (final tileWidth in [135.0, 170.0]) {
            final profile =
                Profile.normal(
                  url: remote ? 'https://example.invalid/' : '',
                ).copyWith(
                  lastUpdateDate: DateTime(2026, 12, 16),
                  subscriptionInfo: remote
                      ? SubscriptionInfo(
                          expire: expires.millisecondsSinceEpoch ~/ 1000,
                        )
                      : null,
                );
            final container = ProviderContainer(
              overrides: [currentProfileProvider.overrideWithValue(profile)],
            );
            addTearDown(container.dispose);
            await tester.pumpWidget(
              _app(
                container,
                _row(DashboardModule.subscription, tileWidth: tileWidth),
                zh: zh,
              ),
            );
            expect(tester.takeException(), isNull);
            final expectedHeading = remote
                ? (zh ? '订阅' : 'Plan')
                : (zh ? '配置' : 'Profile');
            expect(find.text(expectedHeading), findsOneWidget);
            expect(find.text('2026-12-16'), findsOneWidget);
            expect(
              find.text('2027-11-22'),
              remote ? findsOneWidget : findsNothing,
            );
            if (!remote) {
              expect(find.text(zh ? '本地' : 'Local'), findsOneWidget);
            }
            expect(find.byType(LinearProgressIndicator), findsNothing);
            await tester.pumpWidget(const SizedBox());
          }
        }
      }
    },
  );

  testWidgets(
    'the three optional Bento modules render with zero overflow across 384dp/320dp and 1.0x/1.15x/1.2x',
    (tester) async {
      const modules = [
        DashboardModule.usage,
        DashboardModule.health,
        DashboardModule.subscription,
      ];
      final profile = Profile.normal(url: 'https://example.invalid/').copyWith(
        subscriptionInfo: const SubscriptionInfo(
          total: 107374182400,
          download: 96636764160,
          expire: 1802736000,
        ),
      );
      for (final empty in [false, true]) {
        final container = ProviderContainer(
          overrides: [
            dashboardModulesProvider.overrideWithBuild(
              (ref, notifier) => modules,
            ),
            dashboardHealthProvider.overrideWith(
              (ref) async => empty
                  ? null
                  : const DashboardNodes(
                      health: (
                        passed: 162,
                        failed: 8,
                        untested: 21,
                        expired: 3,
                      ),
                    ),
            ),
            dashboardArchiveProvider.overrideWith(
              (ref) async => empty
                  ? const DashboardArchive(onlyProxy: true, usage: [null, null, null, null, null, null, null])
                  : const DashboardArchive(
                      onlyProxy: true,
                      usage: [
                        251658240,
                        429916160,
                        null,
                        188743680,
                        346030080,
                        173015040,
                        134217728,
                      ],
                    ),
            ),
            currentProfileProvider.overrideWithValue(empty ? null : profile),
          ],
        );
        addTearDown(container.dispose);

        for (final (width, scale) in const [
          (384.0, 1.0),
          (384.0, 1.15),
          (384.0, 1.2),
          (320.0, 1.0),
          (320.0, 1.15),
          (320.0, 1.2),
        ]) {
          final layout = DashboardResponsiveLayout.fromViewport(
            viewportWidth: width,
            viewportHeight: 854,
            textScaler: TextScaler.linear(scale),
          );
          final contentWidth = width - layout.pageHorizontalPadding * 2;
          await tester.pumpWidget(
            _app(
              container,
              SingleChildScrollView(
                child: SizedBox(
                  width: contentWidth,
                  child: DashboardBentoGrid(
                    layout: layout,
                    modules: modules,
                    tileBuilder: (layout, module) =>
                        OverviewModuleBlock(
                          layout: layout,
                          module: module,
                        ),
                  ),
                ),
              ),
              scale: scale,
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'empty=$empty width=$width scale=$scale',
          );
          expect(find.text('未提供到期日'), findsNothing);
          expect(find.text('–'), findsNothing);
          if (empty) {
            expect(find.text('启动后统计节点'), findsOneWidget);
            expect(find.text('未选择配置'), findsOneWidget);
          } else {
            expect(find.text('/ 194 节点达标'), findsOneWidget);
            final y = tester.getCenter(find.text('异常 8')).dy;
            for (final note in ['未测 21', '过期 3']) {
              expect(tester.getCenter(find.text(note)).dy, closeTo(y, 0.5));
            }
            expect(find.text('今天'), findsOneWidget);
            expect(find.text('128 MB'), findsOneWidget);
            expect(find.text('已记录 6/7 天'), findsOneWidget);
          }
          await tester.pumpWidget(const SizedBox());
        }
      }
    },
  );

  testWidgets(
    'short, long, and unavailable connection snapshots stay legible at both small tile widths',
    (tester) async {
      for (final (width, scale, zh) in [
        (384.0, 1.0, true),
        (320.0, 1.2, true),
        (320.0, 1.2, false),
      ]) {
        for (final count in [null, 3, 123456789]) {
          final container = ProviderContainer(
            overrides: [
              dashboardInsightsReaderProvider.overrideWithValue(
                (_) async => count == null
                    ? null
                    : DashboardInsights(
                        connections: count,
                        tcp: count,
                        udp: 0,
                        memoryBytes: 81792136,
                      ),
              ),
            ],
          );
          addTearDown(container.dispose);
          container.read(runTimeProvider.notifier).value = 1;
          final history = overviewTrafficHistory;
          history.syncSession(DateTime(2026), 1);
          await tester.pumpWidget(
            _app(
              container,
              Column(
                children: [
                  _row(
                    DashboardModule.runtime,
                    width: width,
                    scale: scale,
                    tileWidth: width < 360 ? 135 : 170,
                  ),
                ],
              ),
              scale: scale,
              zh: zh,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (count == null) {
            expect(find.text(zh ? '暂无数据' : 'No data'), findsOneWidget);
          } else {
            expect(find.text('$count'), findsOneWidget);
            expect(find.textContaining('MB'), findsOneWidget);
          }
          await tester.pumpWidget(const SizedBox());
        }
      }
    },
  );

  testWidgets('resume keeps the same session until fresh readings arrive', (tester) async {
    final next = Completer<DashboardInsights?>();
    var calls = 0;
    overviewTrafficHistory.syncSession(DateTime(2026), 1);
    final container = ProviderContainer(overrides: [
      dashboardInsightsReaderProvider.overrideWithValue((_) async {
        if (++calls == 1) return const DashboardInsights(connections: 37);
        return next.future;
      }),
    ]);
    addTearDown(container.dispose);
    container.read(runTimeProvider.notifier).value = 100;
    await tester.pumpWidget(_app(container, _row(DashboardModule.runtime)));
    await tester.pumpAndSettle();
    expect(find.text('37'), findsOneWidget);
    container.read(appForegroundProvider.notifier).set(false);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 12));
    expect(calls, 1);
    expect(find.text('37'), findsOneWidget);
    container.read(appForegroundProvider.notifier).set(true);
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('37'), findsOneWidget);
    next.complete(const DashboardInsights(connections: 53));
    await tester.pumpAndSettle();
    expect(find.text('53'), findsOneWidget);
    expect(find.text('37'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('background and refresh preserve health and archive snapshots', (tester) async {
    final next = Completer<DashboardNodes?>();
    final history = Completer<DashboardArchive>();
    var reads = 0;
    var archives = 0;
    final container = ProviderContainer(overrides: [
      dashboardModulesProvider.overrideWithBuild((_, _) => [DashboardModule.health]),
      dashboardHealthProvider.overrideWith((ref) async {
        if (++reads == 1) return const DashboardNodes(health: (passed: 37, failed: 1, untested: 0, expired: 0));
        return next.future;
      }),
      dashboardArchiveProvider.overrideWith((ref) async {
        if (++archives == 1) return const DashboardArchive(onlyProxy: true, usage: [null, null, null, null, null, 0, 2048]);
        return history.future;
      }),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(_app(container, SingleChildScrollView(child: Column(children: [
      _row(DashboardModule.health), _row(DashboardModule.usage),
    ]))));
    await tester.pumpAndSettle();
    for (final flag in [false, true]) {
      container.read(appForegroundProvider.notifier).set(flag);
      await tester.pumpAndSettle();
      expect(find.text('37 / 38'), findsOneWidget);
      expect(find.text('已记录 2/7 天'), findsOneWidget);
      expect(find.text('0 B'), findsOneWidget);
      expect(find.text('—'), findsNWidgets(5));
    }
    expect(reads, 2);
    expect(archives, 2);
    next.complete(const DashboardNodes(health: (passed: 95, failed: 1, untested: 0, expired: 0)));
    history.complete(const DashboardArchive(onlyProxy:true,usage:[1,2,3,4,5,6,7]));
    await tester.pumpAndSettle();
    expect(find.text('95 / 96'), findsOneWidget);
    expect(find.text('已记录 7/7 天'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('new session clears a visible reading even without traffic', (
    tester,
  ) async {
    final next = Completer<DashboardInsights?>();
    var calls = 0;
    final container = ProviderContainer(
      overrides: [
        dashboardInsightsReaderProvider.overrideWithValue((_) async {
          if (++calls == 1) {
            return const DashboardInsights(connections: 42, memoryBytes: null);
          }
          return next.future;
        }),
      ],
    );
    addTearDown(container.dispose);
    container.read(runTimeProvider.notifier).value = 200;
    overviewTrafficHistory.syncSession(DateTime(2026), 1);
    await tester.pumpWidget(_app(container, _row(DashboardModule.runtime)));
    await tester.pumpAndSettle();
    expect(find.text('42'), findsOneWidget);
    overviewTrafficHistory.syncSession(DateTime(2026), 2);
    await tester.pumpAndSettle();
    expect(find.text('42'), findsNothing);
    expect(calls, 2);
    next.complete(const DashboardInsights(connections: 10, memoryBytes: null));
    await tester.pumpAndSettle();
    expect(find.text('10'), findsOneWidget);
  });

  testWidgets(
    'clearing traffic scope does not refresh runtime and stop cannot query again',
    (tester) async {
      var reads = 0;
      final container = ProviderContainer(
        overrides: [
          dashboardInsightsReaderProvider.overrideWithValue(
            (_) async =>
                DashboardInsights(connections: ++reads, memoryBytes: null),
          ),
        ],
      );
      addTearDown(container.dispose);
      final history = overviewTrafficHistory;
      history.syncSession(DateTime(2026), 1);
      container.read(runTimeProvider.notifier).value = 100;
      await tester.pumpWidget(_app(container, _row(DashboardModule.runtime)));
      await tester.pumpAndSettle();
      expect(reads, 1);
      history.resetSamples();
      await tester.pumpAndSettle();
      expect(reads, 1);
      expect(find.text('1'), findsOneWidget);
      // Native stop clears history before runTimeProvider is reconciled.
      history.syncSession(null, null);
      await tester.pumpAndSettle();
      expect(find.text('1'), findsNothing);
      await tester.pump(const Duration(seconds: 10));
      expect(reads, 1);
      container.read(runTimeProvider.notifier).value = null;
      await tester.pump();
    },
  );

  testWidgets(
    'core snapshot only while visible, stale reads cannot cross sessions or overlap',
    (tester) async {
      overviewTrafficHistory.syncSession(DateTime(2026), 1);
      final pending = Completer<DashboardInsights?>();
      var calls = 0;
      final container = ProviderContainer(
        overrides: [
          dashboardInsightsReaderProvider.overrideWithValue((_) async {
            calls++;
            if (calls == 1) return pending.future;
            return DashboardInsights(connections: calls, memoryBytes: 1024);
          }),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(_app(container, _row(DashboardModule.runtime)));
      expect(calls, 0);
      container.read(runTimeProvider.notifier).value = 100;
      await tester.pump();
      await tester.pump(const Duration(seconds: 15));
      expect(calls, 1);
      overviewTrafficHistory.syncSession(DateTime(2026), 2);
      pending.complete(
        const DashboardInsights(connections: 99999, memoryBytes: null),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('99999'), findsNothing);
      expect(find.text('2'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(calls, 3);
      container.read(appForegroundProvider.notifier).set(false);
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));
      expect(calls, 3);
      expect(find.text('3'), findsOneWidget);
      container
          .read(currentPageLabelProvider.notifier)
          .toPage(PageLabel.proxies);
      container.read(appForegroundProvider.notifier).set(true);
      await tester.pump();
      expect(calls, 3);
      container
          .read(currentPageLabelProvider.notifier)
          .toPage(PageLabel.dashboard);
      await tester.pump();
      expect(calls, 4);
      container.read(isSmartStoppedProvider.notifier).set(true);
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));
      expect(calls, 4);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      container.read(isSmartStoppedProvider.notifier).set(false);
      await tester.pump(const Duration(seconds: 10));
      expect(calls, 4);
    },
  );

  testWidgets('runtime waits for the new owner and rejects late reads from A', (
    tester,
  ) async {
    final lateA = Completer<DashboardInsights?>();
    final freshB = Completer<DashboardInsights?>();
    var reads = 0;
    final container = ProviderContainer(
      overrides: [
        currentProfileIdProvider.overrideWithBuild((_, _) => 1),
        groupsOwnerProfileIdProvider.overrideWithBuild((_, _) => 1),
        coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
        dashboardInsightsReaderProvider.overrideWithValue(
          (_) async => switch (++reads) {
            1 => const DashboardInsights(connections: 71, memoryBytes: 8192),
            2 => lateA.future,
            3 => freshB.future,
            _ => const DashboardInsights(connections: 27),
          },
        ),
      ],
    );
    addTearDown(container.dispose);
    overviewTrafficHistory.syncSession(DateTime(2026), 1);
    container.read(runTimeProvider.notifier).value = 200;
    await tester.pumpWidget(_app(container, _row(DashboardModule.runtime)));
    await tester.pumpAndSettle();
    expect(find.text('71'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(reads, 2);
    container.read(currentProfileIdProvider.notifier).value = 2;
    await tester.pumpAndSettle();
    expect(find.text('71'), findsNothing);
    expect(find.text('8 KB'), findsNothing);
    expect(find.text('暂无数据'), findsOneWidget);
    expect(reads, 2);
    container.read(groupsOwnerProfileIdProvider.notifier).set(2);
    await tester.pumpAndSettle();
    lateA.complete(const DashboardInsights(connections: 93));
    await tester.pumpAndSettle();
    expect(find.text('93'), findsNothing);
    expect(reads, 3);
    freshB.complete(const DashboardInsights(connections: 0));
    await tester.pumpAndSettle();
    expect(find.text('0'), findsOneWidget);
    expect(find.text('TCP 0 · UDP 0'), findsOneWidget);
    container.read(coreStatusProvider.notifier).value = CoreStatus.connecting;
    await tester.pumpAndSettle();
    expect(find.text('0'), findsNothing);
    expect(reads, 3);
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    await tester.pumpAndSettle();
    expect(find.text('27'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('only accepted samples display a numeric rate, including zero', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final history = overviewTrafficHistory;
    final layout = DashboardResponsiveLayout.fromViewport(
      viewportWidth: 320,
      viewportHeight: 854,
      textScaler: const TextScaler.linear(1.2),
    );
    final rate = find.byWidgetPredicate(
      (widget) => widget is Text && widget.semanticsLabel == '0B/s',
    );
    final total = find.byWidgetPredicate(
      (widget) => widget is Text && widget.semanticsLabel == '0B',
    );
    await tester.pumpWidget(
      _app(
        container,
        SizedBox(width: 288, child: OverviewTrafficBlock(layout: layout)),
        scale: 1.2,
      ),
    );
    expect(rate, findsNothing);
    expect(total, findsNothing);
    history.syncSession(DateTime(2026), 1);
    final old = history.generation;
    container.read(runTimeProvider.notifier).value = 300;
    await tester.pump();
    expect(rate, findsNothing);
    history.append(old, const Traffic());
    container
        .read(overviewTotalScopeProvider.notifier)
        .publish(const Traffic(), onlyProxy: true);
    await tester.pump();
    expect(rate, findsNWidgets(2));
    expect(total, findsNWidgets(2));
    history.syncSession(DateTime(2026), 2);
    history.append(old, const Traffic());
    await tester.pump();
    expect(rate, findsNothing);
    history.append(history.generation, const Traffic());
    await tester.pump();
    container.read(isSmartStoppedProvider.notifier).set(true);
    await tester.pump();
    expect(rate, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'offline exit hides the last address and does not invite a retry',
    (tester) async {
      final detector = _TestDetection();
      final container = ProviderContainer(
        overrides: [
          networkDetectionProvider.overrideWith(() => detector),
          initProvider.overrideWithValue(true),
        ],
      );
      addTearDown(container.dispose);
      final layout = DashboardResponsiveLayout.fromViewport(
        viewportWidth: 320,
        viewportHeight: 854,
        textScaler: const TextScaler.linear(1.2),
      );
      await tester.pumpWidget(
        _app(
          container,
          SizedBox(
            width: 288,
            child: DashboardBentoGrid(
              layout: layout,
              modules: const [DashboardModule.exit],
              tileBuilder: (l, m) => OverviewModuleBlock(layout: l, module: m),
            ),
          ),
          scale: 1.2,
        ),
      );
      detector.value = const NetworkDetectionState(
        isLoading: false,
        hasChecked: true,
        ipInfo: IpInfo(ip: '203.0.113.7', countryCode: 'SG'),
      );
      await tester.pump();
      expect(find.text('203.0.113.7'), findsOneWidget);
      final network = container.read(connectivityResultsProvider.notifier);
      network.set([ConnectivityResult.none]);
      await tester.pumpAndSettle();
      expect(find.text('203.0.113.7'), findsNothing);
      expect(find.text('网络不可用'), findsOneWidget);
      await tester.tap(find.text('网络不可用'));
      expect(detector.checks, 0);
      network.set([ConnectivityResult.wifi]);
      await tester.pumpAndSettle();
      expect(detector.checks, 1);
    },
  );

  testWidgets('switching subscriptions never carries over a quota or expiry', (
    tester,
  ) async {
    final expires = DateTime(2020, 2, 29);
    final a = Profile.normal(label: 'Alpha', url: 'https://example.invalid/a')
        .copyWith(
          subscriptionInfo: SubscriptionInfo(
            total: 4096,
            download: 1024,
            expire: expires.millisecondsSinceEpoch ~/ 1000,
          ),
        );
    final b = Profile.normal(label: 'Beta', url: 'https://example.invalid/b')
        .copyWith(
          subscriptionInfo: const SubscriptionInfo(total: 0, upload: 1024),
        );
    final container = ProviderContainer(
      overrides: [
        currentProfileProvider.overrideWith(
          (ref) => switch (ref.watch(currentProfileIdProvider)) {
            1 => a,
            2 => b,
            _ => null,
          },
        ),
      ],
    );
    addTearDown(container.dispose);
    final layout = DashboardResponsiveLayout.fromViewport(
      viewportWidth: 320,
      viewportHeight: 854,
      textScaler: const TextScaler.linear(1.2),
    );
    await tester.pumpWidget(
      _app(
        container,
        SizedBox(
          width: 288,
          child: DashboardBentoGrid(
            layout: layout,
            modules: const [DashboardModule.subscription],
            tileBuilder: (l, m) => OverviewModuleBlock(layout: l, module: m),
          ),
        ),
        scale: 1.2,
      ),
    );
    expect(find.text('未选择配置'), findsOneWidget);
    final selection = container.read(currentProfileIdProvider.notifier);
    selection.value = 1;
    await tester.pumpAndSettle();
    expect(find.text('2020-02-29'), findsOneWidget);
    expect(find.text('3 KB'), findsOneWidget);
    selection.value = 2;
    await tester.pumpAndSettle();
    expect(find.text('2020-02-29'), findsNothing);
    expect(find.text('3 KB'), findsNothing);
    expect(find.text('已用流量'), findsOneWidget);
    expect(find.text('1 KB'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'three stations clear stale paths on background, offline and page changes',
    (tester) async {
      final calls = <Uri>[];
      final gate = Completer<void>();
      final session = NetworkDiagnosticsSession(
        httpGet:
            ({
              required uri,
              required timeout,
              mixedPort,
              headers = const {},
              readBody = false,
              onHeaders,
            }) async {
              calls.add(uri);
              final round = (calls.length - 1) ~/ 3;
              if (round == 0) await gate.future;
              if (round == 1 || uri.host.contains('youtube')) return null;
              final res = DiagnosticsHttpResponse(
                headerMs: round == 0 ? 907 : 74,
                statusCode: 200,
              );
              await onHeaders?.call(res);
              return res;
            },
      );
      final container = ProviderContainer(
        overrides: [
          overviewLatencySessionFactoryProvider.overrideWithValue(
            () => session,
          ),
        ],
      );
      addTearDown(container.dispose);
      final layout = DashboardResponsiveLayout.fromViewport(
        viewportWidth: 320,
        viewportHeight: 854,
        textScaler: const TextScaler.linear(1.2),
      );
      await tester.pumpWidget(
        _app(
          container,
          SizedBox(
            width: 288,
            child: DashboardBentoGrid(
              layout: layout,
              modules: const [DashboardModule.latency],
              tileBuilder: (l, m) => OverviewModuleBlock(layout: l, module: m),
            ),
          ),
          scale: 1.2,
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(calls, hasLength(3));
      expect(calls.map((u) => u.host), [
        'github.com',
        'www.youtube.com',
        'chatgpt.com',
      ]);
      final foreground = container.read(appForegroundProvider.notifier);
      foreground.set(false);
      gate.complete();
      await tester.pump(const Duration(minutes: 2));
      expect(calls, hasLength(3));
      expect(
        session.store.states.values.every((value) => value.latencyMs == null),
        isTrue,
      );
      foreground.set(true);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(calls, hasLength(6));
      expect(find.text('超时'), findsNWidgets(3));
      await tester.tap(find.text('YouTube'));
      await tester.pumpAndSettle();
      expect(calls, hasLength(9));
      expect(find.text('超时'), findsOneWidget);
      expect(
        find.byWidgetPredicate((w) => w is Text && w.semanticsLabel == '74ms'),
        findsNWidgets(2),
      );
      final network = container.read(connectivityResultsProvider.notifier);
      network.set([ConnectivityResult.none]);
      await tester.pump(const Duration(minutes: 2));
      expect(calls, hasLength(9));
      expect(find.text('超时'), findsNothing);
      network.set([ConnectivityResult.wifi]);
      final page = container.read(currentPageLabelProvider.notifier);
      page.toPage(PageLabel.proxies);
      await tester.pump(const Duration(minutes: 2));
      expect(calls, hasLength(9));
      page.toPage(PageLabel.dashboard);
      await tester.pump(const Duration(milliseconds: 250));
      expect(calls, hasLength(12));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 2));
      expect(calls, hasLength(12));
    },
  );

  testWidgets(
    'weekly chart refuses a late proxy-only snapshot in all-traffic scope',
    (tester) async {
      final pending = Completer<DashboardArchive>();
      var reads = 0;
      const proxy = DashboardArchive(
        onlyProxy: true,
        usage: [null, null, null, 1024, 1024, 0, 2048],
      );
      const all = DashboardArchive(
        onlyProxy: false,
        usage: [null, null, null, null, null, 1024, 4096],
      );
      final container = ProviderContainer(
        overrides: [
          dashboardArchiveProvider.overrideWith((ref) async {
            ref.watch(appSettingProvider.select((s) => s.onlyStatisticsProxy));
            return switch (++reads) {
              1 => proxy,
              2 => await pending.future,
              _ => all,
            };
          }),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(_app(container, _row(DashboardModule.usage)));
      await tester.pumpAndSettle();
      expect(find.text('已记录 4/7 天'), findsOneWidget);
      expect(find.text('4 KB'), findsOneWidget);
      expect(find.text('0 B'), findsOneWidget);
      expect(find.text('—'), findsNWidgets(3));
      container
          .read(appSettingProvider.notifier)
          .update((s) => s.copyWith(onlyStatisticsProxy: false));
      await tester.pumpAndSettle();
      expect(find.text('4 KB'), findsNothing);
      pending.complete(proxy);
      await tester.pumpAndSettle();
      expect(find.text('已记录 4/7 天'), findsNothing);
      expect(find.text('仅代理'), findsNothing);
      container.invalidate(dashboardArchiveProvider);
      await tester.pumpAndSettle();
      expect(find.text('含直连'), findsOneWidget);
      expect(find.text('已记录 2/7 天'), findsOneWidget);
      expect(find.text('5 KB'), findsOneWidget);
      expect(find.text('4 KB'), findsOneWidget);
      expect(find.text('—'), findsNWidgets(5));
    },
  );
}
