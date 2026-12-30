import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/manager/status_manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/home_network.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/config/tailscale.dart';
import 'package:fl_clash/widgets/list.dart' show SurgeSwitch;
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _config = HomeNetworkConfig(
  hostname: 'SlClash',
  targets: ['100.64.0.5', '192.168.12.0/24', 'storage.test-lab.ts.net'],
  probeHost: '192.168.12.10',
  probePort: 8443,
  scopes: ['current'],
);

class _Network extends Fake implements HomeNetworkService {
  HomeNetworkConfig config = _config;
  bool identity = false, running = true, ruleMode = true;
  String status = 'off';
  String? currentScope = 'current';
  Object? loginError;
  int reads = 0, saves = 0, retries = 0, removed = 0, logins = 0;
  HomeWifi wifi = (ssid: '家庭 Wi-Fi 5G', gateway: '192.168.12.1', prefix: 24);
  final requests = <bool>[];
  List<String> routes = const [];
  String derp = '';
  HomeSelfInfo? self;
  List<HomePeerInfo> peers = const [];
  Map<String, String> profiles = {'current': '日常订阅', 'other': '周末线路'};

  @override
  Future<HomeWifi> currentWifi({required bool requestPermission}) async {
    requests.add(requestPermission);
    return wifi;
  }

  @override
  Future<HomeNetworkSnapshot> read() async {
    reads++;
    return HomeNetworkSnapshot(
      currentScope: currentScope, revision: 'revision-$saves', config: config,
      status: status, hasIdentity: identity, running: running, ruleMode: ruleMode,
      profiles: profiles, routes: routes, derp: derp, self: self, peers: peers,
    );
  }

  @override
  Future<HomePingResult> ping(String ip) async =>
      const HomePingResult(ok: true, path: 'direct', latencyMs: 12);

  @override
  Future<void> login(HomeNetworkConfig config, bool Function() visible) async {
    if (!visible()) return;
    if (loginError case final error?) throw error;
    logins++;
    identity = true;
    await save(config.copyWith(enabled: true));
  }

  @override
  Future<void> save(HomeNetworkConfig config, {String? expectedRevision}) async {
    if (expectedRevision != null && expectedRevision != 'revision-$saves') {
      throw const HomeNetworkException('apply');
    }
    saves++;
    this.config = config;
    if (status != 'connected' || !config.enabled) status = config.enabled ? 'connecting' : 'off';
  }

  @override
  Future<void> retry() async => retries++;

  @override
  Future<void> forget() async {
    removed++;
    identity = false;
    config = config.copyWith(enabled: false);
    status = 'off';
  }
}

Future<void> _mount(
  WidgetTester tester, _Network service, {
  bool english = false, bool dark = false, bool narrow = false, bool withStatus = false,
  List<Group> groups = const [], Widget home = const TailscaleSettings(),
}) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  final size = narrow ? const Size(320, 690) : const Size(384, 824);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final c = ProviderContainer(
    overrides: [
      viewSizeProvider.overrideWithBuild((_, _) => size),
      isMobileViewProvider.overrideWithValue(true),
      homeNetworkProvider.overrideWithValue(service),
      groupsProvider.overrideWithBuild((_, _) => groups),
      if (withStatus) overlayTopOffsetProvider.overrideWithValue(56),
    ],
  );
  globalState.container = c;
  addTearDown(c.dispose);
  final spec = dark ? StaticThemeSpec.grayBlackDark : StaticThemeSpec.grayBlackLight;
  final text = buildSlclashTextTheme();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        navigatorKey: globalState.navigatorKey,
        debugShowCheckedModeBanner: false,
        builder: (context, child) {
          final body = MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(narrow ? 1.2 : 1)),
            child: child!,
          );
          return withStatus ? StatusManager(child: body) : body;
        },
        locale: english ? const Locale('en') : const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        theme: ThemeData(
          colorScheme: spec.colorScheme,
          textTheme: text,
          extensions: [
            SurgeTypography.fromTextTheme(text),
            SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
          ],
        ),
        home: const SizedBox.shrink(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  globalState.navigatorKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => home));
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, String label) async {
  final match = find.text(label).last;
  if (match.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(match);
    await tester.pumpAndSettle();
  }
  await tester.tap(match);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('binding is explicit and never changes targets', (tester) async {
    final service = _Network();
    await _mount(tester, service, narrow: true, dark: true);
    expect(service.requests, isEmpty);
    await _press(tester, '家庭网络本地优先');
    expect(find.text('绑定家庭 Wi-Fi'), findsOneWidget);
    expect(find.text('192.168.12.1'), findsOneWidget);
    expect(find.text('192.168.12.0/24'), findsNothing);
    await _press(tester, '取消');
    expect(service.saves, 0);
    await _press(tester, '家庭网络本地优先');
    await _press(tester, '绑定');
    expect(service.requests, [true, true, false]);
    final original = service.wifi;
    expect(service.config.homeWifi, original);
    expect(find.text(original.ssid), findsOneWidget);
    service.wifi = (ssid: '新的家庭网络', gateway: '192.168.12.254', prefix: 24);
    await _press(tester, '家庭 Wi-Fi');
    expect(find.text('新的家庭网络'), findsOneWidget);
    service.wifi = original;
    await _press(tester, '重新绑定');
    expect(service.saves, 1);
    expect(service.config.homeWifi, original);
    await tester.pump(const Duration(seconds: 3));
    service.wifi = (ssid: '新网络', gateway: '192.168.12.254', prefix: 24);
    await _press(tester, '家庭 Wi-Fi');
    await _press(tester, '重新绑定');
    expect(service.config.homeWifi, service.wifi);
    await _press(tester, '家庭网络本地优先');
    expect(service.config.homeWifi, isNull);
    expect(service.config.targets, _config.targets);
    expect(service.saves, 3);
  });

  test('discovery waits for login and respects manual choices', () async {
    final service = _Network()
      ..identity = true
      ..routes = ['192.168.55.0/24']
      ..config = const HomeNetworkConfig(enabled: true, scopes: ['current'])
      ..status = 'connecting';
    expect((await service.read()).automaticSelection, isNull);
    service.status = 'connected';
    service.config = service.config.copyWith(allowSubnets: false);
    expect((await service.read()).automaticSelection, isNull);
    service.config = _config.copyWith(enabled: true);
    expect((await service.read()).automaticSelection, isNull);
    service.config = const HomeNetworkConfig(scopes: ['current']);
    expect((await service.read()).automaticSelection, isNull);
  });

  testWidgets(
    'authorization is unavailable before startup or in non-rule mode',
    (tester) async {
      final service = _Network()..running = false;
      await _mount(tester, service);
      await _press(tester, '随代理连接');
      expect(find.byType(TextField), findsNothing);
      service.running = true;
      service.ruleMode = false;
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      await _press(tester, '随代理连接');
      expect(find.byType(TextField), findsNothing);
      expect(service.saves, 0);
      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets('pausing the app suspends reads until it resumes', (t) async {
    final service = _Network();
    await _mount(t, service);
    final reads = service.reads;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump(const Duration(seconds: 15));
    expect(service.reads, reads);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(service.reads, greaterThan(reads));
  });

  testWidgets('entry reports status and navigation pauses reads', (t) async {
    final service = _Network()..status = 'waiting';
    await _mount(t, service, home: const Scaffold(body: TailscaleSettings.entry()));
    expect(find.text('等待代理'), findsOneWidget);
    await _press(t, 'Tailscale');
    expect(find.byType(SurgeSwitch), findsNWidgets(4));
    final reads = service.reads;
    service.status = 'failed';
    await t.pump(const Duration(seconds: 6));
    await t.pumpAndSettle();
    expect(service.reads, reads + 1);
    expect(find.text('服务不可达'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('服务不可达'), findsOneWidget);
  });

  testWidgets('first switch opens sign-in without target or probe', (t) async {
    final service = _Network()
      ..config = const HomeNetworkConfig(scopes: ['current']);
    await _mount(t, service);
    expect(t.widget<SurgeSwitch>(find.byType(SurgeSwitch).first).value, isFalse);
    expect(find.text('日常订阅'), findsOneWidget);
    expect(find.text('登录'), findsOneWidget);
    expect(find.text('一次性授权密钥'), findsNothing);
    expect(find.text('检测连接'), findsNothing);
    await _press(t, '随代理连接');
    expect(service.logins, 1);
    expect(service.config.enabled, isTrue);
    expect(find.byType(TextField), findsNothing);
    service.status = 'connected';
    service.routes = ['192.168.55.0/24'];
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text('已连接'), findsOneWidget);
    expect(service.saves, 2);
    expect(service.config.targets, ['192.168.55.0/24']);
    await t.pump();
    expect(find.text('192.168.55.0/24'), findsOneWidget);
    await _press(t, '访问家庭子网');
    expect(service.config.activeTargets, isEmpty);
    await _press(t, '随代理连接');
    await _press(t, '随代理连接');
    expect(service.logins, 1);
    expect(service.config.targets, ['192.168.55.0/24']);
  });

  testWidgets('pending identities can retry without leaving the page', (t) async {
    final service = _Network()
      ..identity = true
      ..config = _config.copyWith(enabled: true)
      ..status = 'connecting';
    await _mount(t, service);
    await _press(t, 'Tailscale 账号');
    expect(service.logins, 1);
    service.status = 'paused';
    service.running = false;
    await t.pump(const Duration(seconds: 6));
    await t.pumpAndSettle();
    await _press(t, 'Tailscale 账号');
    expect(service.logins, 1);
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('only discovered home routes are selected and clearing is sticky', (t) async {
    final service = _Network()
      ..identity = true
      ..config = HomeNetworkConfig.forDevice(null, ['current', 'other']).copyWith(enabled: true)
      ..routes = ['0.0.0.0/0', '8.8.8.0/24', '100.64.0.0/10', '192.168.55.0/24', '192.168.55.0/24']
      ..status = 'connected';
    await _mount(t, service);
    expect(find.text('全部订阅'), findsOneWidget);
    expect(service.config.targets, ['192.168.55.0/24']);
    await _press(t, '目标地址');
    await t.tap(find.byTooltip('删除地址'));
    await t.pumpAndSettle();
    await _press(t, '保存');
    await t.pump(const Duration(seconds: 6));
    await t.pumpAndSettle();
    expect(service.config.targets, isEmpty);
    expect(service.config.autoTargets, isFalse);
    expect(service.saves, 2);
  });

  testWidgets('login renewal and explicit sign-out confirmation', (t) async {
    final service = _Network()
      ..identity = true
      ..config = _config.copyWith(enabled: true)
      ..status = 'login';
    await _mount(t, service);
    await _press(t, '重新登录');
    expect(service.logins, 1);
    expect(find.byType(TextField), findsNothing);
    await _press(t, '注销账号');
    await _press(t, '取消');
    expect(service.removed, 0);
    await _press(t, '注销账号');
    await _press(t, '注销');
    expect(service.removed, 1);
    expect(service.config.enabled, isFalse);
    expect(service.config.targets, _config.targets);
  });

  testWidgets('address editor preserves draft across refreshes', (t) async {
    final service = _Network()
      ..config = const HomeNetworkConfig(scopes: ['current']);
    await _mount(t, service);
    await _press(t, '目标地址');
    final reads = service.reads;
    await t.enterText(find.byType(TextField), '8.8.8.8');
    await _press(t, '保存');
    expect(service.saves, 0);
    await t.pump(const Duration(seconds: 10));
    expect(service.reads, reads);
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, '8.8.8.8');
    await t.enterText(find.byType(TextField), '192.168.12.0/24');
    await t.tap(find.byTooltip('添加地址'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'storage.test-lab.ts.net');
    await _press(t, '保存');
    expect(service.config.targets, ['192.168.12.0/24', 'storage.test-lab.ts.net']);
    await _press(t, '目标地址');
    await t.tap(find.byTooltip('删除地址').first);
    await t.pumpAndSettle();
    await _press(t, '取消');
    expect(service.config.targets, hasLength(2));
    await _press(t, '目标地址');
    await t.tap(find.byTooltip('删除地址').first);
    await t.pumpAndSettle();
    await _press(t, '保存');
    expect(service.config.targets, ['storage.test-lab.ts.net']);
  });

  testWidgets('probe validates allowed host and port; checks are explicit', (t) async {
    final service = _Network()
      ..config = _config.copyWith(enabled: true)
      ..identity = true
      ..status = 'reachable';
    await _mount(t, service, dark: true);
    expect(service.retries, 0);
    await _press(t, '检测连接');
    expect(service.retries, 1);
    await _press(t, '连接检测');
    await t.enterText(find.byType(TextField).first, '192.168.15.1');
    await t.enterText(find.byType(TextField).last, '65536');
    await _press(t, '保存');
    expect(service.saves, 0);
    await t.enterText(find.byType(TextField).first, 'storage.test-lab.ts.net');
    await t.enterText(find.byType(TextField).last, '443');
    await _press(t, '保存');
    expect(service.config.probeHost, 'storage.test-lab.ts.net');
    expect(service.config.probePort, 443);
    await _press(t, '连接检测');
    await t.enterText(find.byType(TextField).first, '');
    await _press(t, '保存');
    expect(service.config.probeEnabled, isFalse);
    expect(find.text('检测连接'), findsNothing);
  });

  testWidgets('narrow English form keeps scope private and edits device name', (t) async {
    final service = _Network()
      ..profiles = {'current': 'Daily', 'other': 'Home'};
    await _mount(t, service, narrow: true, english: true);
    expect(find.text('Connection via'), findsOneWidget);
    expect(find.text('Direct'), findsOneWidget);
    await _press(t, 'Allowed profiles');
    expect(find.text('current'), findsNothing);
    await _press(t, 'Home');
    await _press(t, 'Cancel');
    expect(service.saves, 0);
    await _press(t, 'Allowed profiles');
    await _press(t, 'Home');
    await _press(t, 'Save');
    expect(service.config.scopes, ['current', 'other']);
    expect(service.config.allProfiles, isTrue);
    await _press(t, 'Allowed profiles');
    await _press(t, 'Home');
    await _press(t, 'Save');
    expect(service.config.allProfiles, isFalse);
    expect(service.config.scopes, ['current']);
    await _press(t, 'Device name');
    await t.enterText(find.byType(TextField), 'home-phone');
    await _press(t, 'Save');
    expect(service.config.hostname, 'home-phone');
    expect(t.takeException(), isNull);
  });

  testWidgets('connection via defaults to direct, saves per-scope proxy, and clears', (t) async {
    final service = _Network();
    const groups = [
      Group(name: 'GLOBAL', type: GroupType.Selector, all: [Proxy(name: 'NodeA', type: 'Shadowsocks')]),
      Group(
        name: 'ProxyGroup',
        type: GroupType.Selector,
        now: 'NodeA',
        all: [Proxy(name: 'NodeA', type: 'Shadowsocks'), Proxy(name: 'DIRECT', type: 'Direct')],
      ),
      Group(name: 'Relay', type: GroupType.URLTest, all: [Proxy(name: 'NodeB', type: 'VMess')]),
      Group(name: 'sl-home-self', type: GroupType.Selector),
    ];
    await _mount(t, service, groups: groups);
    expect(find.text('连接通道'), findsOneWidget);
    expect(find.text('直连'), findsOneWidget);
    expect(find.byType(SurgeSwitch), findsNWidgets(4));
    await _press(t, '连接通道');
    expect(find.text('仅通过所选代理连接控制服务器与中继（DERP），直连打洞仍走本机网络。'), findsOneWidget);
    expect(find.text('GLOBAL'), findsNothing);
    expect(find.text('DIRECT'), findsNothing);
    expect(find.text('sl-home-self'), findsNothing);
    expect(find.text('ProxyGroup'), findsOneWidget);
    expect(find.text('Relay'), findsOneWidget);
    await _press(t, 'ProxyGroup');
    expect(service.config.dialerProxyFor('current'), 'ProxyGroup');
    expect(service.config.dialerProxyFor('other'), isEmpty);
    expect(find.text('ProxyGroup'), findsOneWidget);
    await _press(t, '连接通道');
    await _press(t, '直连');
    expect(service.config.dialerProxies, isEmpty);
    expect(find.text('直连'), findsOneWidget);
  });

  testWidgets('missing proxy falls back cleanly and timeout guides to connection via', (t) async {
    final service = _Network()
      ..config = _config.withDialerProxy('current', 'RemovedGroup')
      ..loginError = const HomeNetworkException('timeout');
    const groups = [Group(name: 'ProxyGroup', type: GroupType.Selector)];
    await _mount(t, service, groups: groups, withStatus: true);
    expect(find.text('RemovedGroup（未找到，已直连）'), findsOneWidget);
    await _press(t, '随代理连接');
    expect(find.text('未取得登录链接，请点账号重试；若当前网络拦截 Tailscale，可在连接通道中选择代理后重试'), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    service.currentScope = null;
    await t.pump(const Duration(seconds: 6));
    await t.pumpAndSettle();
    expect(find.text('直连'), findsOneWidget);
    await _press(t, '连接通道');
    expect(find.text('策略组'), findsNothing);
  });

  testWidgets('allowDevices toggle and status & devices entry work', (t) async {
    final service = _Network()
      ..identity = true
      ..status = 'connected'
      ..config = _config.copyWith(enabled: true)
      ..self = const HomeSelfInfo(name: 'phone', ips: ['100.64.0.1'], online: true)
      ..peers = const [
        HomePeerInfo(id: 'p1', name: 'nas', os: 'linux', ips: ['100.64.0.2'], online: true),
        HomePeerInfo(id: 'p2', name: 'laptop', os: 'macos', ips: ['100.64.0.3'], online: false),
      ];
    await _mount(t, service);
    expect(find.text('状态与设备'), findsOneWidget);
    expect(find.text('1 台在线'), findsOneWidget);
    expect(service.config.allowDevices, isFalse);
    await _press(t, '访问 Tailscale 设备');
    expect(service.config.allowDevices, isTrue);
    expect(service.config.activeTargets, containsAll(['100.64.0.0/10', 'fd7a:115c:a1e0::/48']));
    await _press(t, '状态与设备');
    expect(find.text('100.64.0.1'), findsOneWidget);
    expect(find.text('nas'), findsOneWidget);
  });

  testWidgets(
    'probe dialog accepts Tailscale device IP when allowDevices is true and targets is empty',
    (t) async {
      final service = _Network()
        ..identity = true
        ..status = 'connected'
        ..config = const HomeNetworkConfig(
          enabled: true,
          allowDevices: true,
          targets: [],
          scopes: ['current'],
        );
      await _mount(t, service);
      await _press(t, '连接检测');
      await t.enterText(find.byType(TextField).first, '100.64.0.2');
      await t.enterText(find.byType(TextField).last, '443');
      await _press(t, '保存');
      expect(service.saves, 1);
      expect(service.config.probeHost, '100.64.0.2');
      expect(service.config.probePort, 443);
      expect(service.config.probeEnabled, isTrue);
    },
  );
}
