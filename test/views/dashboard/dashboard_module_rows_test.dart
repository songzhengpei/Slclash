import 'dart:async';

import 'package:fl_clash/common/preferences.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/overview_traffic_history.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules_rows.dart';
import 'package:fl_clash/views/dashboard/widgets/network_overview_card.dart';
import 'package:fl_clash/views/dashboard/widgets/overview_traffic_chart.dart';
import 'package:fl_clash/providers/dashboard_insights.dart';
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

Widget _row(DashboardModule module, {double width = 384, double scale = 1}) {
  final layout = DashboardResponsiveLayout.fromViewport(
    viewportWidth: width,
    viewportHeight: 854,
    textScaler: TextScaler.linear(scale),
  );
  return SizedBox(
    width: layout.cardInnerWidth,
    child: DashboardModuleRow(module: module, layout: layout),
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
    'sample library renders all 13 modules at narrow and enlarged widths without reading live data',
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
          expect(find.byType(OverviewModuleBlock), findsNWidgets(13));
          expect(find.byType(OverviewTrafficBlock), findsOneWidget);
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
          expect(find.text(zh ? '1时42分' : '1 h 42 min'), findsOneWidget);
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
            return const DashboardInsights(
              connections: 42,
              tcp: 34,
              udp: 8,
              rules: (domain: 100, ip: 5, other: 0),
              ranking: [(name: 'Sample HK', bytes: 1234)],
            );
          }),
          dashboardNodesForProvider((
            health: true,
            providers: true,
          )).overrideWith((ref) async {
            reads++;
            ref.onDispose(() => releases++);
            return const DashboardNodes(
              health: (passed: 15, failed: 2, expired: 0, untested: 4),
              policies: [(name: 'My Policy', delay: 92)],
              providers: [(name: 'My Provider', count: 21, updated: null)],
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
                width: 348,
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
        closeTo(348 - 2 * layout.cardHorizontalPadding, .01),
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
      for (final entry in [
        'My Policy',
        'My Provider',
        'Sample HK',
        '42',
        '11:00',
      ]) {
        expect(find.text(entry), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'node cards distinguish cold start, unavailable data and a loaded empty inventory',
    (tester) async {
      final source = dashboardNodesForProvider((health: true, providers: true));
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
          _row(DashboardModule.providers),
        ],
      );
      await tester.pumpWidget(_app(container, rows));
      await tester.pumpAndSettle();
      for (final hint in ['启动后读取策略', '启动后统计节点', '启动后读取来源']) {
        expect(find.text(hint), findsOneWidget);
      }
      container.read(runTimeProvider.notifier).value = 1;
      await tester.pump();
      expect(find.textContaining('暂不可用'), findsNWidgets(3));
      expect(find.textContaining('启动后'), findsNothing);
      nodes = const DashboardNodes();
      container.invalidate(source);
      await tester.pumpAndSettle();
      for (final hint in ['暂无测速记录', '暂无健康记录', '暂无代理集']) {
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

  testWidgets('rules and health stay grouped with aligned labels and counts', (
    tester,
  ) async {
    for (final narrow in [false, true]) {
      final width = narrow ? 280.0 : 384.0;
      final scale = narrow ? 2.0 : 1.0;
      final count = narrow ? 123456789012 : 99;
      final container = ProviderContainer(
        overrides: [
          dashboardModulesProvider.overrideWithBuild(
            (ref, notifier) => DashboardModule.values,
          ),
          dashboardInsightsReaderProvider.overrideWithValue(
            (_) async => DashboardInsights(
              connections: 0,
              rules: (domain: 0, ip: 0, other: count),
            ),
          ),
          dashboardNodesForProvider((
            health: true,
            providers: true,
          )).overrideWith(
            (ref) async => DashboardNodes(
              health: (passed: count + 1, failed: 6, untested: 13, expired: 0),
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
              child: Column(
                children: [
                  _row(DashboardModule.rules, width: width, scale: scale),
                  _row(DashboardModule.health, width: width, scale: scale),
                ],
              ),
            ),
          ),
          scale: scale,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final ring = tester.getRect(find.text('$count').first);
      final first = tester.getRect(find.text('域名'));
      final last = tester.getRect(find.text('其他'));
      final health = tester.getRect(find.text('达标'));
      expect(first.left, closeTo(last.left, .01));
      expect(health.left, closeTo(tester.getTopLeft(find.text('未测')).dx, .01));
      double right(Finder f) => tester.getTopRight(f).dx;
      expect(
        right(find.text('0').first),
        closeTo(right(find.text('$count').last), .01),
      );
      expect(
        right(find.text('6')),
        closeTo(right(find.text('${count + 1}')), .01),
      );
      if (narrow) {
        expect(first.top, greaterThan(ring.bottom));
        expect(ring.center.dx, closeTo(width / 2, .01));
      } else {
        expect(ring.center.dx, inInclusiveRange(108, 114));
        expect(first.left, inInclusiveRange(208, 222));
        expect(health.left, inInclusiveRange(220, 242));
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets(
    'one snapshot feeds three blocks and provider list limits long names to the latest three',
    (tester) async {
      var reads = 0;
      final container = ProviderContainer(
        overrides: [
          dashboardModulesProvider.overrideWithBuild(
            (ref, notifier) => DashboardModule.values,
          ),
          dashboardInsightsReaderProvider.overrideWithValue((fields) async {
            reads++;
            return DashboardInsights(
              connections: 42,
              tcp: 32,
              udp: 9,
              rules: (domain: 1000, ip: 2, other: 123456),
              ranking: [(name: 'very long node ' * 20, bytes: 1234567890123)],
            );
          }),
          dashboardNodesForProvider((
            health: true,
            providers: true,
          )).overrideWith(
            (ref) async => DashboardNodes(
              health: (passed: 12345, failed: 9, untested: 0, expired: 63),
              policies: [(name: '中文长策略组' * 20, delay: 12345)],
              providers: [
                for (var i = 1; i <= 10; i++)
                  (
                    name: 'provider-$i',
                    count: i,
                    updated: DateTime(2026, 1, i),
                  ),
              ],
            ),
          ),
          uiAutoRefreshEnabledProvider.overrideWithValue(false),
          currentProfileProvider.overrideWithValue(null),
        ],
      );
      addTearDown(container.dispose);
      container.read(runTimeProvider.notifier).value = 100;
      overviewTrafficHistory.syncSession(DateTime(2026), 1);
      final layout = DashboardResponsiveLayout.fromViewport(
        viewportWidth: 320,
        viewportHeight: 853,
        textScaler: const TextScaler.linear(1.5),
      );
      await tester.pumpWidget(
        _app(
          container,
          SingleChildScrollView(
            child: SizedBox(
              width: 280,
              child: Column(
                children: [
                  for (final module in DashboardModule.values.where(
                    (m) => ![
                      DashboardModule.last,
                      DashboardModule.usage,
                    ].contains(m),
                  ))
                    OverviewModuleBlock(layout: layout, module: module),
                ],
              ),
            ),
          ),
          scale: 1.5,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(reads, 1);
      expect(find.text('42'), findsOneWidget);
      expect(find.text('provider-10'), findsOneWidget);
      expect(find.text('provider-7'), findsNothing);
      expect(find.textContaining('provider-'), findsNWidgets(3));
      expect(find.text('GitHub'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'subscription reports remaining bytes, clamps excess and distinguishes missing data',
    (tester) async {
      final profile = Profile.normal(url: 'https://example.invalid/');
      for (final (info, label) in <(SubscriptionInfo?, String)>[
        (
          const SubscriptionInfo(total: 10240, upload: 1024, download: 2048),
          '剩余 7 KB',
        ),
        (const SubscriptionInfo(total: 1, download: 40), '剩余 0 B'),
        (const SubscriptionInfo(download: 2048), '2 KB'),
        (null, '—'),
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
          _app(container, _row(DashboardModule.subscription)),
        );
        await tester.pump();
        expect(find.text(label), findsOneWidget);
        expect(find.text('订阅信息'), findsOneWidget);
        expect(find.text('未提供到期日'), findsNothing);
        if (info == null) expect(find.text('最近更新'), findsOneWidget);
        if (info?.download == 2048 && info?.total == 0) {
          expect(find.text('已用流量'), findsOneWidget);
        }
        expect(
          find.byType(LinearProgressIndicator),
          (info?.total ?? 0) > 0 ? findsOneWidget : findsNothing,
        );
        await tester.pumpWidget(const SizedBox());
      }
    },
  );

  testWidgets(
    'a subscription without quota shows the actual update setting and date',
    (tester) async {
      for (final (minutes, enabled, detail) in [
        (720, true, '更新间隔 12 小时'),
        (45, true, '更新间隔 45 分钟'),
        (90, false, '手动更新'),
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
        expect(find.text(detail), findsOneWidget);
        expect(find.text('未提供到期日'), findsNothing);
        final section = tester.getRect(find.byType(DashboardModuleRow));
        final date = tester.getRect(find.text('2026-12-16'));
        final label = tester.getRect(find.text('最近更新'));
        expect(label.left, closeTo(section.left, .01));
        expect(date.right, closeTo(section.right, .01));
        expect(label.center.dy, closeTo(date.center.dy, .01));
        expect(section.height, greaterThan(date.height + 12));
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
            _app(container, _row(DashboardModule.subscription), zh: zh),
          );
          expect(
            find.text(
              remote
                  ? (zh ? '订阅信息' : 'Subscription info')
                  : (zh ? '配置信息' : 'Profile info'),
            ),
            findsOneWidget,
          );
          expect(find.textContaining('2026-12-16'), findsOneWidget);
          expect(
            find.textContaining('2027-11-22'),
            remote ? findsOneWidget : findsNothing,
          );
          expect(find.byType(LinearProgressIndicator), findsNothing);
          expect(
            find.text(DashboardModule.subscription.label(zh)),
            remote ? findsOneWidget : findsNothing,
          );
          await tester.pumpWidget(const SizedBox());
        }
      }
    },
  );

  testWidgets(
    'short, long, and unavailable connection snapshots stay legible beside peaks',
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
                        memoryBytes: 81792136,
                      ),
              ),
            ],
          );
          addTearDown(container.dispose);
          container.read(runTimeProvider.notifier).value = 1;
          final history = overviewTrafficHistory;
          history.syncSession(DateTime(2026), 1);
          history.append(
            history.generation,
            const Traffic(up: 8000, down: 5000),
          );
          await tester.pumpWidget(
            _app(
              container,
              Column(
                children: [
                  _row(DashboardModule.peak, width: width, scale: scale),
                  _row(DashboardModule.runtime, width: width, scale: scale),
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

  testWidgets(
    'peak remains independent when the chart is removed and clears when paused',
    (tester) async {
      final container = ProviderContainer(
        overrides: [
          dashboardModulesProvider.overrideWithBuild(
            (ref, notifier) => const [DashboardModule.peak],
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(runTimeProvider.notifier).value = 1;
      final history = overviewTrafficHistory;
      history.syncSession(DateTime(2026), 1);
      history.append(history.generation, const Traffic(up: 8000, down: 5000));
      for (int i = 0; i < 37; i++) {
        history.append(history.generation, Traffic(up: i, down: 40 - i));
      }
      await tester.pumpWidget(_app(container, _row(DashboardModule.peak)));
      expect(find.text('速率峰值'), findsOneWidget);
      expect(find.text('最近 37 个样本'), findsOneWidget);
      expect(find.byType(OverviewTrafficChart), findsNothing);
      for (final value in ['36B/s', '40B/s']) {
        expect(
          find.byWidgetPredicate((w) => w is Text && w.semanticsLabel == value),
          findsOneWidget,
        );
      }
      container.read(isSmartStoppedProvider.notifier).set(true);
      await tester.pump();
      expect(find.text('暂无速率样本'), findsOneWidget);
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
