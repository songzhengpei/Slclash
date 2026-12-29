import 'dart:async';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/dashboard_insights.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/overview_traffic_history.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules.dart';
import 'package:fl_clash/views/dashboard/widgets/dashboard_bento_grid.dart';
import 'package:fl_clash/views/dashboard/widgets/network_overview_card.dart';
import 'package:fl_clash/views/dashboard/widgets/overview_probe_display.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(ProviderContainer container, Widget child, {bool zh = true}) {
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
      home: Scaffold(body: child),
    ),
  );
}

class _ControlledDetection extends NetworkDetection {
  int forcedChecks = 0;

  @override
  void startCheck({bool force = false}) {
    if (force) {
      forcedChecks++;
      state = state.copyWith(isLoading: true);
    }
  }
}

class _ScriptedIpAdapter implements HttpClientAdapter {
  _ScriptedIpAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(String body) => ResponseBody.fromString(
  body,
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() => overviewTrafficHistory.syncSession(null, null));

  group('Dashboard resume anti-flash', () {
    testWidgets(
      'ExitTile keeps last flag and IP with spinner across background connectivity change until fresh check completes',
      (tester) async {
        final detection = _ControlledDetection();
        final container = ProviderContainer(
          overrides: [
            isMobileViewProvider.overrideWithValue(true),
            networkDetectionProvider.overrideWith(() => detection),
            initProvider.overrideWithValue(true),
          ],
        );
        globalState.container = container;
        addTearDown(container.dispose);
        container.read(runTimeProvider.notifier).value = 100;
        container.read(connectivityResultsProvider.notifier).value = [
          ConnectivityResult.wifi,
        ];

        final layout = DashboardResponsiveLayout.fromViewport(
          viewportWidth: 384,
          viewportHeight: 854,
          textScaler: TextScaler.noScaling,
        );

        await tester.pumpWidget(
          _app(
            container,
            SizedBox(
              width: 352,
              child: DashboardBentoGrid(
                layout: layout,
                modules: const [DashboardModule.exit],
                tileBuilder: (l, m) => OverviewModuleBlock(layout: l, module: m),
              ),
            ),
          ),
        );

        detection.value = const NetworkDetectionState(
          isLoading: false,
          hasChecked: true,
          ipInfo: IpInfo(
            ip: '203.0.113.27',
            countryCode: 'SG',
            organization: 'Oracle Corporation',
          ),
        );
        await tester.pump();
        expect(find.byKey(const ValueKey('dashboard-exit-flag')), findsOneWidget);
        expect(find.text('新加坡'), findsOneWidget);
        expect(find.text('203.0.113.27'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);

        // Background connectivity change must NOT wipe the displayed exit.
        container.read(appForegroundProvider.notifier).set(false);
        await tester.pump();
        container.read(connectivityResultsProvider.notifier).value = [
          ConnectivityResult.mobile,
        ];
        await tester.pump();
        expect(detection.forcedChecks, 0);
        expect(find.byKey(const ValueKey('dashboard-exit-flag')), findsOneWidget);
        expect(find.text('新加坡'), findsOneWidget);
        expect(find.text('203.0.113.27'), findsOneWidget);
        expect(find.text('点按检测'), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsNothing);

        // Frame 1 on resume: still shows previous flag & IP + spinner, never empty.
        container.read(appForegroundProvider.notifier).set(true);
        await tester.pump();
        expect(find.byKey(const ValueKey('dashboard-exit-flag')), findsOneWidget);
        expect(find.text('新加坡'), findsOneWidget);
        expect(find.text('203.0.113.27'), findsOneWidget);
        expect(find.text('点按检测'), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        // Post-frame callback triggers startCheck(force: true) without flashing.
        await tester.pump();
        expect(detection.forcedChecks, 1);
        expect(find.byKey(const ValueKey('dashboard-exit-flag')), findsOneWidget);
        expect(find.text('新加坡'), findsOneWidget);
        expect(find.text('203.0.113.27'), findsOneWidget);
        expect(find.text('点按检测'), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        // New check resolves -> clean swap to new flag & IP, spinner gone.
        detection.value = const NetworkDetectionState(
          isLoading: false,
          hasChecked: true,
          ipInfo: IpInfo(
            ip: '198.51.100.88',
            countryCode: 'JP',
            organization: 'Cloudflare, Inc.',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('dashboard-exit-flag')), findsOneWidget);
        expect(find.text('日本'), findsOneWidget);
        expect(find.text('198.51.100.88'), findsOneWidget);
        expect(find.text('203.0.113.27'), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsNothing);
      },
    );

    test(
      'OverviewProbeDisplay.invalidate keeps previous latency/country while ignoring late old-path updates',
      () {
        final display = OverviewProbeDisplay();
        final store = NetworkDiagnosticsStore();
        final oldPath = display.path;

        store.beginRefresh(routeChange: false);
        for (final (name, ms, cc) in const [
          ('GitHub', 68, 'HK'),
          ('YouTube', 142, 'JP'),
          ('ChatGPT', 103, 'SG'),
        ]) {
          store.commitLatency(
            target: name,
            generation: store.generation,
            latencyMs: ms,
            measuredAt: DateTime(2026),
          );
          store.commitRoute(
            target: name,
            generation: store.generation,
            countryCode: cc,
            countrySource: NetworkDiagnosticCountrySource.coreTracker,
            countryConfidence: NetworkDiagnosticConfidence.high,
            measuredAt: DateTime(2026),
          );
          store.finishTarget(
            target: name,
            generation: store.generation,
            routeChange: false,
            gotRoute: true,
          );
        }
        display.update(oldPath, store.states);

        display.invalidate();
        expect(display.path, oldPath + 1);
        expect(display.results['GitHub']!.refreshing, isTrue);
        expect(
          display.results['GitHub']!.latencyStatus,
          NetworkDiagnosticLatencyStatus.refreshing,
        );
        expect(display.results['GitHub']!.latencyMs, 68);
        expect(display.results['GitHub']!.countryCode, 'HK');
        expect(display.results['YouTube']!.latencyMs, 142);
        expect(display.results['YouTube']!.countryCode, 'JP');
        expect(display.results['ChatGPT']!.latencyMs, 103);
        expect(display.results['ChatGPT']!.countryCode, 'SG');

        // Late old-path update must be ignored.
        store.commitLatency(
          target: 'GitHub',
          generation: store.generation,
          latencyMs: 999,
          measuredAt: DateTime(2026),
        );
        display.update(oldPath, store.states);
        expect(display.results['GitHub']!.latencyMs, 68);

        // New-path update replaces cleanly.
        final newPath = display.path;
        store.beginRefresh(routeChange: true);
        display.update(newPath, store.states);
        expect(display.results['GitHub']!.latencyMs, 68);
        expect(display.results['GitHub']!.countryCode, 'HK');

        store.commitLatency(
          target: 'GitHub',
          generation: store.generation,
          latencyMs: 55,
          measuredAt: DateTime(2026),
        );
        store.commitRoute(
          target: 'GitHub',
          generation: store.generation,
          countryCode: 'US',
          countrySource: NetworkDiagnosticCountrySource.coreTracker,
          countryConfidence: NetworkDiagnosticConfidence.high,
          measuredAt: DateTime(2026),
        );
        store.finishTarget(
          target: 'GitHub',
          generation: store.generation,
          routeChange: true,
          gotRoute: true,
        );
        display.update(newPath, store.states);
        expect(display.results['GitHub']!.refreshing, isFalse);
        expect(
          display.results['GitHub']!.latencyStatus,
          NetworkDiagnosticLatencyStatus.fresh,
        );
        expect(display.results['GitHub']!.latencyMs, 55);
        expect(display.results['GitHub']!.countryCode, 'US');

        // Auto-refresh disabled invalidation keeps readings without locking busy.
        display.invalidate(refreshing: false);
        expect(display.path, newPath + 1);
        expect(display.results['GitHub']!.refreshing, isFalse);
        expect(display.results['GitHub']!.latencyMs, 55);
        expect(display.results['GitHub']!.countryCode, 'US');
      },
    );

    testWidgets(
      'NetworkDetection preserves ipInfo during startCheck(force: true) until completion or timeout',
      (tester) async {
        final originalAdapter = request.dio.httpClientAdapter;
        addTearDown(() => request.dio.httpClientAdapter = originalAdapter);

        var phase = 0;
        final secondGate = Completer<void>();
        request.dio.httpClientAdapter = _ScriptedIpAdapter((options) async {
          if (phase == 0) {
            return _jsonResponse('{"ip":"1.1.1.1","country_code":"SG"}');
          }
          if (phase == 1) {
            await secondGate.future;
            return _jsonResponse('{"ip":"2.2.2.2","country_code":"JP"}');
          }
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionTimeout,
          );
        });

        final container = ProviderContainer(
          overrides: [
            initProvider.overrideWithBuild((_, _) => true),
            runTimeProvider.overrideWithBuild((_, _) => 1),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(networkDetectionProvider.notifier);
        notifier.startCheck(force: true);
        await tester.pump(commonDuration + const Duration(milliseconds: 500));
        expect(container.read(networkDetectionProvider).ipInfo?.ip, '1.1.1.1');
        expect(container.read(networkDetectionProvider).isLoading, isFalse);

        // Forced re-check keeps ipInfo immediately and throughout the in-flight request.
        phase = 1;
        notifier.startCheck(force: true);
        expect(container.read(networkDetectionProvider).isLoading, isTrue);
        expect(container.read(networkDetectionProvider).ipInfo?.ip, '1.1.1.1');

        await tester.pump(commonDuration + const Duration(milliseconds: 50));
        expect(container.read(networkDetectionProvider).isLoading, isTrue);
        expect(container.read(networkDetectionProvider).ipInfo?.ip, '1.1.1.1');

        secondGate.complete();
        await tester.pump(const Duration(milliseconds: 500));
        expect(container.read(networkDetectionProvider).isLoading, isFalse);
        expect(container.read(networkDetectionProvider).ipInfo?.ip, '2.2.2.2');
        expect(container.read(networkDetectionProvider).hasChecked, isTrue);

        // Failing forced re-check keeps ipInfo while loading, then clears on timeout delay.
        phase = 2;
        notifier.startCheck(force: true);
        expect(container.read(networkDetectionProvider).isLoading, isTrue);
        expect(container.read(networkDetectionProvider).ipInfo?.ip, '2.2.2.2');

        await tester.pump(commonDuration + const Duration(milliseconds: 50));
        expect(container.read(networkDetectionProvider).isLoading, isTrue);
        expect(container.read(networkDetectionProvider).ipInfo?.ip, '2.2.2.2');

        await tester.pump(const Duration(seconds: 2, milliseconds: 50));
        expect(container.read(networkDetectionProvider).isLoading, isFalse);
        expect(container.read(networkDetectionProvider).ipInfo, isNull);
        expect(container.read(networkDetectionProvider).hasChecked, isTrue);
      },
    );

    testWidgets(
      'connections readout renders updated count directly without AnimatedSwitcher opacity dip',
      (tester) async {
        final next = Completer<DashboardInsights?>();
        var calls = 0;
        overviewTrafficHistory.syncSession(DateTime(2026), 1);
        final container = ProviderContainer(
          overrides: [
            isMobileViewProvider.overrideWithValue(true),
            dashboardInsightsReaderProvider.overrideWithValue((_) async {
              if (++calls == 1) {
                return const DashboardInsights(connections: 19, tcp: 15, udp: 4);
              }
              return next.future;
            }),
          ],
        );
        globalState.container = container;
        addTearDown(container.dispose);
        container.read(runTimeProvider.notifier).value = 100;

        final layout = DashboardResponsiveLayout.fromViewport(
          viewportWidth: 384,
          viewportHeight: 854,
          textScaler: TextScaler.noScaling,
        );
        await tester.pumpWidget(
          _app(
            container,
            SizedBox(
              width: 352,
              child: DashboardBentoGrid(
                layout: layout,
                modules: const [DashboardModule.runtime],
                tileBuilder: (l, m) => OverviewModuleBlock(layout: l, module: m),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('19'), findsOneWidget);
        expect(find.byType(AnimatedSwitcher), findsNothing);

        container.read(appForegroundProvider.notifier).set(false);
        await tester.pump();
        container.read(appForegroundProvider.notifier).set(true);
        await tester.pump();
        expect(find.text('19'), findsOneWidget);
        expect(find.text('—'), findsNothing);

        next.complete(const DashboardInsights(connections: 27, tcp: 20, udp: 7));
        await tester.pump();
        await tester.pump();
        expect(find.text('27'), findsOneWidget);
        expect(find.byType(AnimatedSwitcher), findsNothing);
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'station grid keeps previous latency readings during refresh instead of flashing 检测中',
      (tester) async {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        final layout = DashboardResponsiveLayout.fromViewport(
          viewportWidth: 384,
          viewportHeight: 854,
          textScaler: TextScaler.noScaling,
        );

        await tester.pumpWidget(
          _app(
            container,
            SizedBox(
              width: 352,
              child: stationGridForTest(
                layout: layout,
                results: {
                  'GitHub': NetworkDiagnosticTargetState(
                    target: NetworkDiagnosticTarget.all[0],
                    latencyStatus: NetworkDiagnosticLatencyStatus.refreshing,
                    latencyMs: 68,
                    countryCode: 'HK',
                    refreshing: true,
                  ),
                  'YouTube': NetworkDiagnosticTargetState(
                    target: NetworkDiagnosticTarget.all[1],
                    latencyStatus: NetworkDiagnosticLatencyStatus.refreshing,
                    latencyMs: null,
                    countryCode: null,
                    refreshing: true,
                  ),
                },
              ),
            ),
          ),
        );

        expect(find.bySemanticsLabel('GitHub, 香港, 68 ms'), findsOneWidget);
        expect(find.bySemanticsLabel('YouTube, 未知, 检测中'), findsOneWidget);
      },
    );

    testWidgets(
      'ruleHits module retains previous breakdown while reloading on resume',
      (tester) async {
        final reload = StreamController<DashboardRuleHits?>();
        addTearDown(reload.close);
        var subscription = 0;

        final container = ProviderContainer(
          overrides: [
            isMobileViewProvider.overrideWithValue(true),
            isStartProvider.overrideWithValue(true),
            isSmartStoppedProvider.overrideWithValue(false),
            effectiveModeProvider.overrideWithValue(Mode.rule),
            dashboardRuleHitsProvider.overrideWith((ref) {
              if (++subscription == 1) {
                return Stream.value((
                  policy: 6,
                  direct: 3,
                  reject: 1,
                  other: 0,
                ));
              }
              return reload.stream;
            }),
          ],
        );
        globalState.container = container;
        addTearDown(container.dispose);

        final layout = DashboardResponsiveLayout.fromViewport(
          viewportWidth: 384,
          viewportHeight: 854,
          textScaler: TextScaler.noScaling,
        );

        await tester.pumpWidget(
          _app(
            container,
            SizedBox(
              width: 352,
              child: DashboardBentoGrid(
                layout: layout,
                modules: const [DashboardModule.ruleHits],
                tileBuilder: (l, m) => OverviewModuleBlock(layout: l, module: m),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('60%'), findsOneWidget);
        expect(find.text('30%'), findsOneWidget);
        expect(find.text('10%'), findsOneWidget);
        expect(find.text('读取中'), findsNothing);

        // Backgrounding detaches the autoDispose provider without clearing cached hits.
        container.read(appForegroundProvider.notifier).set(false);
        await tester.pump();
        expect(find.text('60%'), findsOneWidget);
        expect(find.text('30%'), findsOneWidget);
        expect(find.text('10%'), findsOneWidget);
        expect(find.text('读取中'), findsNothing);

        // Resuming re-subscribes dashboardRuleHitsProvider while stream is still loading.
        container.read(appForegroundProvider.notifier).set(true);
        await tester.pump();
        expect(subscription, 2);
        expect(find.text('60%'), findsOneWidget);
        expect(find.text('30%'), findsOneWidget);
        expect(find.text('10%'), findsOneWidget);
        expect(find.text('读取中'), findsNothing);

        // Fresh snapshot arrives -> updates cleanly.
        reload.add((policy: 8, direct: 1, reject: 1, other: 0));
        await tester.pump();
        await tester.pump();
        expect(find.text('80%'), findsOneWidget);
        expect(find.text('10%'), findsNWidgets(2));
        await tester.pumpWidget(const SizedBox());
      },
    );
  });
}
