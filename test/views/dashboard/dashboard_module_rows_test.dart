import 'dart:async';

import 'package:fl_clash/common/preferences.dart';
import 'package:fl_clash/common/network_diagnostics_revision.dart';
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
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemChannels;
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
    if (force) {
      checks++;
      state = state.copyWith(isLoading: true);
    }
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

  test('exit name keeps words and removes only trailing legal suffixes', () {
    expect(exitNetworkName('Example Co., Ltd.'), 'Example');
    expect(exitNetworkName('Cloud, Inc.'), 'Cloud');
    expect(exitNetworkName('Unlimited'), 'Unlimited');
    expect(exitNetworkName('Inc. Holdings'), 'Inc. Holdings');
    expect(exitNetworkName(null), '—');
    expect(exitCountryName(' CN '), '中国');
    expect(exitCountryName('jp'), '日本');
    expect(exitCountryName('HK'), '香港');
    expect(exitCountryName('CH'), '瑞士');
    expect(exitCountryName('ZZ'), 'ZZ');
    expect(exitRegionLabel('HK', 'Hong Kong', true), '香港');
    expect(exitRegionLabel('JP', 'Tokyo', true), '东京');
    expect(exitRegionLabel('CN', ' Nanjing ', true), '南京');
    expect(exitRegionLabel('CN', 'Nanjing', false), 'Nanjing');
    expect(exitRegionLabel('CN', 'Nanjing East', true), 'Nanjing East');
    expect(exitRegionLabel('US', 'Nanjing', true), 'Nanjing');
    expect(exitRegionLabel('CN', null, true), '中国');
  });

  test('the scrubber uses the same right-aligned slots as the chart', () {
    for (final count in [1, 12, 37]) {
      for (var i = 0; i < count; i++) {
        final x = overviewSampleX(i, 276, count);
        expect(overviewSampleIndex(x, 276, count), i);
      }
      expect(overviewSampleIndex(-10, 276, count), 0);
      expect(overviewSampleIndex(300, 276, count), count - 1);
    }
  });

  testWidgets('service RSS stays in details alongside the Go snapshot', (tester) async {
    final container = ProviderContainer(overrides: [
      isMobileViewProvider.overrideWithValue(true),
      isStartProvider.overrideWithValue(true),
      isSmartStoppedProvider.overrideWithValue(false),
      dashboardInsightsReaderProvider.overrideWithValue(
        (_) async => const DashboardInsights(
          connections: 7,
          memoryBytes: 32 << 20,
          processRssBytes: 128 << 20,
        ),
      ),
    ]);
    globalState.container = container;
    addTearDown(container.dispose);
    overviewTrafficHistory.syncSession(DateTime(2026), 2);
    final layout = DashboardResponsiveLayout.fromViewport(
      viewportWidth: 384, viewportHeight: 854, textScaler: TextScaler.noScaling,
    );
    await tester.pumpWidget(_app(container, DashboardBentoGrid(
      layout: layout, modules: const [DashboardModule.runtime],
      tileBuilder: (l,m) => OverviewModuleBlock(layout: l, module: m),
    )));
    await tester.pumpAndSettle();
    final memory = find.textContaining('内核内存  32');
    expect(memory, findsOneWidget);
    expect(find.textContaining('128'), findsNothing);
    await tester.tap(memory);
    await tester.pumpAndSettle();
    expect(find.text('内核内存'), findsOneWidget);
    expect(find.text('服务进程 (RSS)'), findsOneWidget);
    expect(find.textContaining('128'), findsOneWidget);
  });

  testWidgets('only traffic details load composition and inspect samples', (tester) async {
    var reads = 0;
    final container = ProviderContainer(overrides: [
      isMobileViewProvider.overrideWithValue(true),
      isStartProvider.overrideWithValue(true),
      isSmartStoppedProvider.overrideWithValue(false),
      dashboardTrafficCompositionProvider.overrideWith((ref) async {
        reads++;
        return (proxy: 256, total: 1024);
      }),
    ]);
    globalState.container = container;
    addTearDown(container.dispose);
    final layout = DashboardResponsiveLayout.fromViewport(
      viewportWidth: 384, viewportHeight: 854, textScaler: TextScaler.noScaling,
    );
    await tester.pumpWidget(_app(container, DashboardBentoGrid(
      layout: layout, modules: const [DashboardModule.traffic],
      tileBuilder: (l,m) => OverviewModuleBlock(layout: l, module: m),
    )));
    overviewTrafficHistory.syncSession(DateTime(2026), 2);
    for (final up in [247, 321]) {
      overviewTrafficHistory.append(overviewTrafficHistory.generation, Traffic(up: up));
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('峰值'), findsNothing);
    expect(reads, 0);
    await tester.tap(find.byType(OverviewTrafficChart));
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(find.text('代理占比 25.0%'), findsOneWidget);
    await tester.longPress(find.byType(OverviewTrafficChart).last);
    await tester.pumpAndSettle();
    expect(find.textContaining('↑ 247'), findsOneWidget);
    await tester.drag(find.text('代理占比 25.0%'), const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(find.text('峰值上传'), findsOneWidget);
    expect(find.text('峰值下载'), findsOneWidget);
  });

  testWidgets('rule hits exclude other and report unavailable states', (tester) async {
    for (final (active, paused, mode, hits, label) in <(bool, bool, Mode, DashboardRuleHits?, String)>[
      (false, false, Mode.rule, null, '未连接'),
      (false, true, Mode.rule, null, '已暂停'),
      (true, false, Mode.global, null, '全局模式'),
      (true, false, Mode.direct, null, '直连模式'),
      (true, false, Mode.rule, null, '读取失败'),
      (true, false, Mode.rule, (policy: 0, direct: 0, reject: 0, other: 0), '暂无命中'),
      (true, false, Mode.rule, (policy: 0, direct: 0, reject: 0, other: 1), '仅其他命中'),
      (true, false, Mode.rule, (policy: 6, direct: 3, reject: 1, other: 5), '60%'),
    ]) {
      var reads = 0;
      final container = ProviderContainer(overrides: [
        isStartProvider.overrideWithValue(active),
        isSmartStoppedProvider.overrideWithValue(paused),
        effectiveModeProvider.overrideWithValue(mode),
        dashboardRuleHitsProvider.overrideWith((ref) {
          reads++;
          return Stream.value(hits);
        }),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(_app(container, _row(DashboardModule.ruleHits)));
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      expect(reads, active && !paused && mode == Mode.rule ? 1 : 0);
      if (label == '60%') {
        expect(find.text('30%'), findsOneWidget);
        expect(find.text('10%'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('today uses latest day, keeps real zero and native session', (tester) async {
    for (final (usage, active, paused, session) in <(int?, bool, bool, String)>[
      (null, false, false, '未连接'),
      (0, true, false, '25:02:03'),
      (0, false, true, '已暂停'),
    ]) {
      final container = ProviderContainer(overrides: [
        isStartProvider.overrideWithValue(active),
        isSmartStoppedProvider.overrideWithValue(paused),
        dashboardSessionDurationProvider.overrideWithValue(const Duration(hours:25,minutes:2,seconds:3)),
        dashboardArchiveProvider.overrideWith((ref) async =>
          DashboardArchive(onlyProxy: true, usage: [9000, usage])),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(_app(container, _row(DashboardModule.today)));
      await tester.pumpAndSettle();
      expect(find.text(session), findsOneWidget);
      if (usage == null) {
        expect(find.text('—'), findsOneWidget);
      } else {
        expect(find.bySemanticsLabel('0B'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('short IPv6 tile keeps the full address for speech and copying', (tester) async {
    const ip = '2001:0db8:1234:5678:9abc:def0:1234:abcd';
    final copied = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add(call.arguments['text'] as String);
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final detection = _TestDetection();
    final container = ProviderContainer(overrides: [
      isMobileViewProvider.overrideWithValue(true),
      networkDetectionProvider.overrideWith(() => detection),
      initProvider.overrideWithValue(true),
    ]);
    globalState.container = container;
    addTearDown(container.dispose);
    container.read(runTimeProvider.notifier).value = 100;
    final layout = DashboardResponsiveLayout.fromViewport(
      viewportWidth: 320, viewportHeight: 854, textScaler: TextScaler.noScaling,
    );
    await tester.pumpWidget(_app(container, SizedBox(
      width: 288,
      child: DashboardBentoGrid(
        layout: layout,
        modules: const [DashboardModule.exit],
        tileBuilder: (l, m) => OverviewModuleBlock(layout: l, module: m),
      ),
    )));
    detection.value = const NetworkDetectionState(
      isLoading: false, hasChecked: true,
      ipInfo: IpInfo(ip: ip, countryCode: 'SG'),
    );
    await tester.pump();
    final address = find.text('2001:0db8…:abcd');
    expect(find.text('IPv6'), findsOneWidget);
    expect(tester.widget<Text>(address).semanticsLabel, ip);
    expect(tester.widget<Text>(address).textDirection, TextDirection.ltr);
    await tester.tap(address);
    await tester.pumpAndSettle();
    expect(find.text(ip), findsOneWidget);
    await tester.tap(find.byTooltip('复制 IP'));
    await tester.pumpAndSettle();
    expect(copied, [ip]);
    expect(find.byTooltip('复制 IP'), findsNothing);
    expect(detection.checks, 0);
  });

  testWidgets('exit marks previous results and rejects them after a route change', (tester) async {
    final detection = _TestDetection();
    final container = ProviderContainer(overrides: [
      isMobileViewProvider.overrideWithValue(true),
      networkDetectionProvider.overrideWith(() => detection),
      initProvider.overrideWithValue(true),
    ]);
    globalState.container = container;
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
      ipInfo: IpInfo(ip: '203.0.113.72', countryCode: 'US', city: 'Seattle', organization: 'Example, LLC', asn: 'AS123', timeZoneLabel: 'UTC-8'),
    );
    await tester.pump();
    expect(find.text('美国'), findsOneWidget);
    expect(tester.getSize(find.byKey(const ValueKey('dashboard-exit-flag'))).width,
        layout.geometry(26));
    expect(find.text('西雅图'), findsNothing);
    expect(find.text('Example'), findsOneWidget);
    expect(find.textContaining('AS123'), findsNothing);
    expect(find.text('IPv4'), findsOneWidget);
    expect(tester.getCenter(find.text('美国')).dy,
        lessThan(tester.getCenter(find.text('203.0.113.72')).dy));
    expect(tester.getCenter(find.text('203.0.113.72')).dy,
        lessThan(tester.getCenter(find.text('Example')).dy));
    expect(tester.getCenter(find.text('Example')).dy,
        closeTo(tester.getCenter(find.text('IPv4')).dy, .01));
    expect(find.text('UTC-8'), findsNothing);
    expect(tester.getCenter(find.text('Example')).dx,
        lessThan(tester.getCenter(find.text('IPv4')).dx));
    final ipStyle = tester.widget<Text>(find.text('203.0.113.72')).style!;
    expect(ipStyle.fontSize, 19);
    expect(ipStyle.letterSpacing, lessThan(0));
    expect(ipStyle.fontFamily, 'Roboto');
    expect(tester.widget<Text>(find.text('Example')).style,
        tester.widget<Text>(find.text('IPv4')).style);
    await tester.tap(find.text('203.0.113.72'));
    await tester.pumpAndSettle();
    expect(find.text('复制 IP'), findsNothing);
    expect(find.text('重新检测'), findsNothing);
    final timestamp = find.textContaining('打开时的读数');
    for (final label in ['复制 IP', '重新检测']) {
      final icon = find.byTooltip(label);
      expect(tester.getCenter(icon).dy, closeTo(tester.getCenter(timestamp).dy, 1));
      expect(tester.getCenter(icon).dx, greaterThan(tester.getCenter(timestamp).dx));
    }
    Navigator.pop(tester.element(timestamp));
    await tester.pumpAndSettle();
    final top = tester.getTopLeft(find.text('203.0.113.72')).dy;
    detection.value = const NetworkDetectionState(
      isLoading: false, hasChecked: true,
      ipInfo: IpInfo(ip: '203.0.113.72', countryCode: 'SG', city: 'Singapore'),
    );
    await tester.pump();
    expect(find.text('新加坡'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    expect(find.text('IPv4'), findsOneWidget);
    expect(tester.getTopLeft(find.text('203.0.113.72')).dy, closeTo(top, .01));
    detection.value = const NetworkDetectionState(isLoading: true, ipInfo: null);
    await tester.pump();
    expect(find.text('203.0.113.72'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('点按检测'), findsNothing);
    detection.value = const NetworkDetectionState(isLoading: false, ipInfo: null, hasChecked: true);
    await tester.pumpAndSettle();
    expect(find.text('上次检测'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('203.0.113.72'), findsOneWidget);
    container.read(appForegroundProvider.notifier).set(false);
    NetworkDiagnosticsRevision.bump(reason: 'selection_success');
    await tester.pumpAndSettle();
    expect(find.text('203.0.113.72'), findsOneWidget);
    expect(find.text('点按检测'), findsNothing);
    expect(detection.checks, 0);
    container.read(appForegroundProvider.notifier).set(true);
    await tester.pump();
    await tester.pump();
    expect(detection.checks, 1);
    expect(find.text('203.0.113.72'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('点按检测'), findsNothing);
    expect(find.text('上次检测'), findsNothing);
    detection.value = const NetworkDetectionState(
      isLoading: false,
      hasChecked: true,
      ipInfo: IpInfo(ip: '198.51.100.42', countryCode: 'JP', city: 'Tokyo'),
    );
    await tester.pumpAndSettle();
    expect(find.text('198.51.100.42'), findsOneWidget);
    expect(find.text('日本'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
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
        final named = editing || m == DashboardModule.ruleHits || m == DashboardModule.today;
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
          '订阅用量',
          '近七天',
          '新加坡',
          'Oracle',
          'IPv4',
          'TCP 36',
          'UDP 12',
        ]) {
          expect(find.text(text), findsOneWidget);
        }
        for (final target in const ['GitHub', 'YouTube', 'ChatGPT']) {
          expect(find.text(target), findsNothing);
          expect(find.bySemanticsLabel(RegExp(target)), findsOneWidget);
        }
      }
    }
  });

  testWidgets(
    'sample library renders all modules at narrow and enlarged widths without reading live data',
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
          expect(find.byType(OverviewModuleBlock), findsNWidgets(DashboardModule.values.length));
          expect(find.byType(OverviewTrafficBlock), findsOneWidget);
          expect(find.byType(BackdropFilter), findsNothing);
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
          expect(find.text(zh ? '剩余 63.8 GB' : '63.8 GB left'), findsOneWidget);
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
        expect(find.byType(BackdropFilter), findsNothing);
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
                '3KB',
                '剩余 7 KB',
              ),
              (
                const SubscriptionInfo(total: 1, download: 40),
                '40B',
                '剩余 0 B',
              ),
              (const SubscriptionInfo(download: 2048), '2KB', '已用流量'),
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
          expect(label == '—' ? find.text(label) : find.byWidgetPredicate((w) => w is Text && w.semanticsLabel == label), findsOneWidget);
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
        expect(find.text(badge), enabled ? findsOneWidget : findsNothing);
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
            expect(find.text('今'), findsOneWidget);
            expect(find.byKey(const ValueKey('usage-column-0')), findsOneWidget);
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
      expect(tester.getSize(find.byKey(const ValueKey('usage-column-1'))).height, 3);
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
}
