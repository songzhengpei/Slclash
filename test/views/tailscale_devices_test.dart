import 'dart:async';

import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/manager/status_manager.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/home_network.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/config/tailscale_devices.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeHomeService extends Fake implements HomeNetworkService {
  HomeNetworkSnapshot snapshot;
  int reads = 0;
  final List<String> pingedIps = [];
  Future<HomePingResult> Function(String ip)? onPing;

  _FakeHomeService(this.snapshot);

  @override
  Future<HomeNetworkSnapshot> read() async {
    reads++;
    return snapshot;
  }

  @override
  Future<HomePingResult> ping(String ip) async {
    pingedIps.add(ip);
    if (onPing != null) return onPing!(ip);
    return const HomePingResult(ok: true, path: 'direct', latencyMs: 18);
  }
}

HomeNetworkSnapshot _connectedSnapshot({String dialerProxy = ''}) =>
    HomeNetworkSnapshot(
      config: HomeNetworkConfig(
        enabled: true,
        hostname: 'SlClash',
        scopes: const ['current'],
        dialerProxies: dialerProxy.isEmpty ? const {} : {'current': dialerProxy},
      ),
      currentScope: 'current',
      profiles: const {'current': '日常订阅'},
      status: 'connected',
      account: 'connected',
      hasIdentity: true,
      running: true,
      ruleMode: true,
      derp: 'sin',
      self: const HomeSelfInfo(
        name: 'slclash-phone',
        ips: ['100.64.0.1'],
        online: true,
      ),
      peers: const [
        HomePeerInfo(
          id: 'peer-1',
          name: 'home-nas',
          os: 'linux',
          ips: ['100.64.0.2'],
          online: true,
          active: true,
          direct: false,
          relay: 'tok',
          routes: ['192.168.50.0/24'],
        ),
        HomePeerInfo(
          id: 'peer-2',
          name: 'work-box',
          os: 'windows',
          ips: ['100.64.0.3'],
          online: true,
          active: true,
          direct: true,
        ),
        HomePeerInfo(
          id: 'peer-3',
          name: 'sleepy-pad',
          os: 'ios',
          ips: ['100.64.0.4'],
          online: false,
        ),
      ],
    );

HomeNetworkSnapshot _disconnectedSnapshot() => const HomeNetworkSnapshot(
  config: HomeNetworkConfig(hostname: 'SlClash', scopes: ['current']),
  currentScope: 'current',
  profiles: {'current': '日常订阅'},
  status: 'off',
  hasIdentity: false,
  running: false,
  ruleMode: true,
);

Future<void> _mount(
  WidgetTester tester,
  _FakeHomeService service, {
  HomeNetworkSnapshot? initialSnapshot,
  bool dark = false,
  bool english = false,
  bool narrow = false,
}) async {
  final size = narrow ? const Size(320, 690) : const Size(384, 824);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);

  final container = ProviderContainer(
    overrides: [
      viewSizeProvider.overrideWithBuild((_, _) => size),
      isMobileViewProvider.overrideWithValue(true),
      homeNetworkProvider.overrideWithValue(service),
      overlayTopOffsetProvider.overrideWithValue(56),
    ],
  );
  globalState.container = container;
  addTearDown(container.dispose);

  final spec = dark
      ? StaticThemeSpec.grayBlackDark
      : StaticThemeSpec.grayBlackLight;
  final text = buildSlclashTextTheme();

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: globalState.navigatorKey,
        debugShowCheckedModeBanner: false,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(narrow ? 1.2 : 1),
          ),
          child: StatusManager(child: child!),
        ),
        locale: english ? const Locale('en') : const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        theme: ThemeData(
          colorScheme: spec.colorScheme,
          textTheme: text,
          extensions: [
            SurgeTypography.fromTextTheme(text),
            SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
          ],
        ),
        home: TailscaleDevicesPage(initialSnapshot: initialSnapshot),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('renders self, relay, online/offline peers and copies IPs (light)', (tester) async {
    final copied = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    final service = _FakeHomeService(
      _connectedSnapshot(dialerProxy: 'ProxyGroup'),
    );
    await _mount(tester, service, initialSnapshot: service.snapshot);

    expect(service.reads, 1);
    expect(find.text('本机'), findsOneWidget);
    expect(find.text('slclash-phone'), findsOneWidget);
    expect(find.text('100.64.0.1'), findsOneWidget);
    expect(find.text('DERP (sin)'), findsOneWidget);
    expect(find.text('ProxyGroup'), findsOneWidget);

    expect(find.text('在线设备 (2)'), findsOneWidget);
    expect(find.text('home-nas'), findsOneWidget);
    expect(find.text('linux'), findsOneWidget);
    expect(find.text('1 个子网'), findsOneWidget);
    expect(find.text('192.168.50.0/24'), findsOneWidget);
    expect(find.text('DERP (tok)'), findsOneWidget);
    expect(find.text('work-box'), findsOneWidget);
    expect(find.text('直连'), findsOneWidget);

    expect(find.text('离线设备 (1)'), findsOneWidget);
    expect(find.text('sleepy-pad'), findsOneWidget);

    await tester.tap(find.text('100.64.0.1'));
    await tester.pumpAndSettle();
    expect(copied, ['100.64.0.1']);
    expect(find.text('已复制 100.64.0.1'), findsOneWidget);

    await tester.tap(find.text('100.64.0.2'));
    await tester.pumpAndSettle();
    expect(copied, ['100.64.0.1', '100.64.0.2']);
    expect(find.text('已复制 100.64.0.2'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('disco ping shows direct, DERP, timeout, and independent loading (dark)', (tester) async {
    final directCompleter = Completer<HomePingResult>();
    final service = _FakeHomeService(_connectedSnapshot())
      ..onPing = (ip) {
        return switch (ip) {
          '100.64.0.2' => directCompleter.future,
          '100.64.0.3' => Future.value(
            const HomePingResult(ok: true, path: 'derp', via: 'sin', latencyMs: 142),
          ),
          '100.64.0.4' => Future.value(const HomePingResult.failure('timeout')),
          _ => Future.value(const HomePingResult.failure('unreachable')),
        };
      };

    await _mount(tester, service, dark: true, narrow: true);

    final ping1 = find.bySemanticsLabel('测速 home-nas');
    final ping2 = find.bySemanticsLabel('测速 work-box');
    final ping3 = find.bySemanticsLabel('测速 sleepy-pad');

    await tester.tap(ping1);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(ping1);
    await tester.pump();
    expect(service.pingedIps, ['100.64.0.2']);

    await tester.tap(ping2);
    await tester.pump();
    expect(find.text('DERP (sin) 142 ms'), findsOneWidget);

    directCompleter.complete(
      const HomePingResult(ok: true, path: 'direct', latencyMs: 18),
    );
    await tester.pumpAndSettle();
    expect(find.text('直连 18 ms'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.ensureVisible(ping3);
    await tester.pumpAndSettle();
    await tester.tap(ping3);
    await tester.pumpAndSettle();
    expect(find.text('超时'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('disconnected empty state renders in English and retries cleanly', (tester) async {
    final service = _FakeHomeService(_disconnectedSnapshot());
    await _mount(tester, service, english: true, dark: true);

    expect(find.text('Status & devices'), findsOneWidget);
    expect(find.text('Tailscale not connected'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    service.snapshot = _connectedSnapshot();
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(service.reads, 2);
    expect(find.text('This device'), findsOneWidget);
    expect(find.text('Online (2)'), findsOneWidget);
    expect(find.text('Offline (1)'), findsOneWidget);
    expect(find.text('1 subnet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
