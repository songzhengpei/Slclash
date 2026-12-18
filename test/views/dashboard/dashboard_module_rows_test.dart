import 'dart:async';

import 'package:fl_clash/common/preferences.dart';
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
  bool compactWide = false,
}) {
  final layout = DashboardResponsiveLayout.fromViewport(
    viewportWidth: width,
    viewportHeight: 854,
    textScaler: TextScaler.linear(scale),
  );
  return SizedBox(
    width: layout.cardInnerWidth,
    child: DashboardModuleRow(
      module: module,
      layout: layout,
      compactWide: compactWide,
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

  testWidgets(
    'sample library renders all 9 star modules at narrow and enlarged widths without reading live data',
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
          expect(find.byType(OverviewModuleBlock), findsNWidgets(9));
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
          expect(find.text('2h 16m'), findsOneWidget);
          expect(find.text('↑ 86.4 MB · ↓ 1.7 GB'), findsOneWidget);
          expect(find.text('63.8 GB'), findsOneWidget);
          expect(find.text('194'), findsOneWidget);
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
          dashboardNodesForProvider((
            health: true,
            providers: false,
          )).overrideWith((ref) async {
            reads++;
            ref.onDispose(() => releases++);
            return const DashboardNodes(
              health: (passed: 15, failed: 2, expired: 0, untested: 4),
              policies: [(name: 'My Policy', delay: 92)],
            );
          }),
          dashboardArchiveProvider.overrideWith((ref) async {
            reads++;
            ref.onDispose(() => releases++);
            return DashboardArchive(
              onlyProxy: true,
              usage: const [4, 8, null, null, 15, 16, 23],
              last: (
                start: DateTime(2026, 11, 20, 11),
                end: DateTime(2026, 11, 20, 12),
                up: 512,
                down: 1024,
              ),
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
                        child: OverviewModuleBlock(
                          key: keys[m],
                          layout: layout,
                          module: m,
                          preview: editing,
                        ),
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
      for (final entry in ['My Policy', '42', '12:00', '1h']) {
        expect(find.text(entry), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'node cards distinguish cold start, unavailable data and a loaded empty inventory',
    (tester) async {
      final source = dashboardNodesForProvider((
        health: true,
        providers: false,
      ));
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
          _row(DashboardModule.policies),
          _row(DashboardModule.health),
        ],
      );
      await tester.pumpWidget(_app(container, rows));
      await tester.pumpAndSettle();
      for (final hint in ['启动后读取策略', '启动后统计节点']) {
        expect(find.text(hint), findsOneWidget);
      }
      container.read(runTimeProvider.notifier).value = 1;
      await tester.pump();
      expect(find.textContaining('暂不可用'), findsNWidgets(2));
      expect(find.textContaining('启动后'), findsNothing);
      nodes = const DashboardNodes();
      container.invalidate(source);
      await tester.pumpAndSettle();
      for (final hint in ['暂无测速记录', '暂无健康记录']) {
        expect(find.text(hint), findsOneWidget);
      }
      nodes = const DashboardNodes(policies: [(name: 'Cached', delay: 23)]);
      container.invalidate(source);
      container.read(runTimeProvider.notifier).value = null;
      await tester.pumpAndSettle();
      expect(find.text('Cached'), findsOneWidget);
      expect(find.textContaining('启动后'), findsNothing);
    },
  );

  testWidgets(
    'health Bento tile renders 6x3 dot matrix and summary across 1x1 and compactWide',
    (tester) async {
      for (final compactWide in [false, true]) {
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
              dashboardNodesForProvider((
                health: true,
                providers: false,
              )).overrideWith(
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
                    compactWide: compactWide,
                  ),
                ),
              ),
              scale: scale,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('节点健康'), findsOneWidget);
          expect(find.text('达标 ${count + 1} · 异常 6'), findsOneWidget);
          if (compactWide) {
            expect(find.text('${count + 1} / $total'), findsOneWidget);
          } else {
            expect(find.text('$total'), findsOneWidget);
          }
          await tester.pumpWidget(const SizedBox());
        }
      }
    },
  );

  testWidgets(
    'runtime Bento tile shows calm idle/paused state without legacy copy and renders compactWide cleanly',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final layout = DashboardResponsiveLayout.fromViewport(
        viewportWidth: 384,
        viewportHeight: 854,
        textScaler: TextScaler.noScaling,
      );

      for (final compactWide in [false, true]) {
        await tester.pumpWidget(
          _app(
            container,
            SizedBox(
              width: compactWide ? 352 : 170,
              child: OverviewModuleBlock(
                layout: layout,
                module: DashboardModule.runtime,
                compactWide: compactWide,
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
    'exit Bento tile removes nested frosted card and supports 1x1 and compactWide',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final layout = DashboardResponsiveLayout.fromViewport(
        viewportWidth: 384,
        viewportHeight: 854,
        textScaler: TextScaler.noScaling,
      );

      for (final compactWide in [false, true]) {
        await tester.pumpWidget(
          _app(
            container,
            SizedBox(
              width: compactWide ? 352 : 170,
              child: OverviewModuleBlock(
                layout: layout,
                module: DashboardModule.exit,
                compactWide: compactWide,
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
      for (final compactWide in [false, true]) {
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
              _row(DashboardModule.subscription, compactWide: compactWide),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(find.text(label), findsOneWidget);
          expect(find.text(footer), findsOneWidget);
          expect(
            find.text(compactWide ? '订阅信息' : '订阅'),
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
          for (final compactWide in [false, true]) {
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
                _row(DashboardModule.subscription, compactWide: compactWide),
                zh: zh,
              ),
            );
            expect(tester.takeException(), isNull);
            final expectedHeading = compactWide
                ? (remote
                      ? (zh ? '订阅信息' : 'Subscription info')
                      : (zh ? '配置信息' : 'Profile info'))
                : (remote
                      ? (zh ? '订阅' : 'Plan')
                      : (zh ? '配置' : 'Profile'));
            expect(find.text(expectedHeading), findsOneWidget);
            expect(find.text('2026-12-16'), findsOneWidget);
            expect(
              find.text('2027-11'),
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
    'all 5 remaining star Bento modules render with zero overflow across 384dp/320dp and 1.0x/1.15x/1.2x',
    (tester) async {
      const modules = [
        DashboardModule.policies,
        DashboardModule.usage,
        DashboardModule.health,
        DashboardModule.subscription,
        DashboardModule.last,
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
            dashboardNodesForProvider((
              health: true,
              providers: false,
            )).overrideWith(
              (ref) async => empty
                  ? null
                  : const DashboardNodes(
                      policies: [
                        (name: '自动选择 · 超长策略组名测试截断', delay: 41),
                        (name: '流媒体', delay: 320),
                        (name: 'AI', delay: -1),
                      ],
                      health: (
                        passed: 162,
                        failed: 8,
                        untested: 24,
                        expired: 0,
                      ),
                    ),
            ),
            dashboardArchiveProvider.overrideWith(
              (ref) async => empty
                  ? const DashboardArchive(onlyProxy: true, usage: [null, null, null, null, null, null, null])
                  : DashboardArchive(
                      onlyProxy: true,
                      usage: const [
                        251658240,
                        429916160,
                        null,
                        188743680,
                        346030080,
                        173015040,
                        134217728,
                      ],
                      last: (
                        start: DateTime(2026, 12, 16, 16, 24),
                        end: DateTime(2026, 12, 16, 18, 40),
                        up: 90596966,
                        down: 1825361101,
                      ),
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
                    tileBuilder: (layout, module, {required compactWide}) =>
                        OverviewModuleBlock(
                          layout: layout,
                          module: module,
                          compactWide: compactWide,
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
            expect(find.text('启动后读取策略'), findsOneWidget);
            expect(find.text('启动后统计节点'), findsOneWidget);
            expect(find.text('未选择配置'), findsOneWidget);
            expect(find.text('停止代理后记录'), findsOneWidget);
          } else {
            expect(find.text('达标 162 · 异常 8'), findsOneWidget);
            expect(find.text('2h 16m'), findsOneWidget);
            expect(find.text('18:40'), findsOneWidget);
            expect(find.text('↑ 86.4 MB · ↓ 1.7 GB'), findsOneWidget);
            expect(find.text('今日 128 MB'), findsOneWidget);
          }
          await tester.pumpWidget(const SizedBox());
        }
      }
    },
  );

  testWidgets(
    'short, long, and unavailable connection snapshots stay legible across 1x1 and compactWide',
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
                    compactWide: width < 360,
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
}
