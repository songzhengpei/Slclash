import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/settings/vpn_receipt.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/access.dart';
import 'package:fl_clash/views/config/network.dart';
import 'package:fl_clash/views/config/network_evidence.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const request = {
  'enable': true,
  'port': 7892,
  'ipv6': true,
  'mtu': 9000,
  'stack': 'mixed',
  'systemProxyRequested': true,
  'accessControl': true,
  'accessMode': 'allow',
  'dnsServerCount': 2,
  'routeCount': 3,
};
const receipt = {
  ...request,
  'sessionId': 7,
  'instance': 1,
  'tunStarted': true,
  'established': true,
  'proxy': 'associated',
  'appsAccepted': 2,
  'appsSkipped': 1,
};
const established = {...request, 'receipt': receipt};

SettingsFence fence({
  String state = 'RUNNING',
  Map<String, dynamic>? vpn = established,
  String? listenerFailureRevision,
}) => SettingsFence(
  sessionId: state == 'STOPPED' ? 0 : 7,
  state: state,
  epoch: 'session:1',
  configRevision: 'v1',
  listenerFailureRevision: listenerFailureRevision,
  vpn: vpn,
);

Future<ProviderContainer> showPage(
  WidgetTester tester,
  Widget child, {
  double width = 384,
  double scale = 1,
  StaticThemeSpec spec = StaticThemeSpec.grayBlackLight,
  Locale locale = const Locale('zh', 'CN'),
}) async {
  await tester.binding.setSurfaceSize(Size(width, 803));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [viewSizeProvider.overrideWithBuild((_, _) => Size(width, 803))],
  );
  addTearDown(container.dispose);
  globalState.container = container;
  final text = buildSlclashTextTheme();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: globalState.navigatorKey,
        theme: ThemeData(
          colorScheme: spec.colorScheme,
          textTheme: text,
          extensions: [
            SurgeTypography.fromTextTheme(text),
            SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
          ],
        ),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        locale: locale,
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: Scaffold(
              backgroundColor: spec.colors.background,
              body: child,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Widget details(Object? vpn) => ListView(
  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
  children: [AndroidVpnEvidenceView(vpn: vpn, configuredMtu: 1400)],
);

void main() {
  setUpAll(() => globalState.mihomoVersion = '1.19.30');
  test(
    'fresh fence binds successful receipts and drops targets, malformed and stale data',
    () {
      Map<String, dynamic>? decode(
        Object? raw, {
        String state = 'RUNNING',
        bool denied = false,
      }) => decodeVpnReadback(
        raw,
        sessionId: 7,
        state: state,
        permissionMissing: denied,
      );
      final valid = decode({
        ...request,
        'packages': ['secret.app'],
        'dnsServers': ['192.0.2.1'],
        'bypassDomain': ['private.test'],
        'receipt': {...receipt, 'stack': 'private', 'extra': 'secret'},
      });
      expect(
        jsonEncode(valid),
        isNot(contains(RegExp(r'private|secret|192\.0\.2'))),
      );
      expect(androidVpnIpv6(valid), isTrue);
      expect(androidVpnIpv6(decode(request)), isNull);
      expect(decode(established, state: 'PAUSED'), isNull);
      expect(decode(established, state: 'STOPPED', denied: true), {
        'failure': 'permission',
      });
      for (final bad in [
        {...receipt, 'sessionId': 8},
        {...receipt, 'instance': 0},
        {...receipt, 'tunStarted': false},
        {...receipt, 'established': false},
      ]) {
        expect(decode({...request, 'receipt': bad})?['receipt'], isNull);
      }
      for (final code in ['establish', 'listener', 'tun', 'revoked']) {
        expect(
          decode({'failure': code, 'message': 'secret'}, state: 'STOPPED'),
          {'failure': code},
        );
      }
    },
  );

  test(
    'readback equality includes instance and listener but write fences stay stable',
    () {
      final before = fence();
      final changed = fence(
        vpn: {
          ...request,
          'receipt': {...receipt, 'instance': 2},
        },
      );
      expect(before, changed);
      expect(before.sameReadback(changed), isFalse);
      expect(
        before.sameReadback(fence(listenerFailureRevision: 'v1')),
        isFalse,
      );
      expect(
        before.sameReadback(fence(vpn: jsonDecode(jsonEncode(established)))),
        isTrue,
      );
      expect(before.sameReadback(fence(state: 'PAUSED')), isFalse);
      expect(before.sameReadback(null), isFalse);
    },
  );

  testWidgets(
    'read-only network check opens app scope, returns stale and never writes',
    (tester) async {
      final calls = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      const serviceChannel = MethodChannel('com.follow.clash/service');
      const appChannel = MethodChannel('com.follow.clash/app');
      messenger.setMockMethodCallHandler(serviceChannel, (call) async {
        calls.add(call.method);
        return jsonEncode({
          'fence': fence().toJson(),
          'vpn': {
            ...established,
            'bypassDomain': ['secret.test'],
          },
        });
      });
      messenger.setMockMethodCallHandler(appChannel, (call) async {
        calls.add(call.method);
        return '[]';
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(serviceChannel, null);
        messenger.setMockMethodCallHandler(appChannel, null);
      });
      final container = await showPage(
        tester,
        const NetworkListView(renewal: true),
      );
      final initial = container.read(vpnSettingProvider);
      expect(calls, isEmpty);
      await tester.tap(find.text('检查 VPN'));
      await tester.pumpAndSettle();
      expect(calls, ['freshSettingsFence', 'freshSettingsFence']);
      expect(find.textContaining('检测到关联用户'), findsOneWidget);
      expect(find.textContaining('secret'), findsNothing);
      await tester.tap(find.text('查看应用范围'));
      await tester.pumpAndSettle();
      expect(find.byType(AccessView), findsOneWidget);
      expect(calls.last, 'getPackages');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('检查结果已过期'), findsOneWidget);
      expect(container.read(vpnSettingProvider), initial);
      expect(calls, [
        'freshSettingsFence',
        'freshSettingsFence',
        'getPackages',
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'an earlier receipt cannot mask revoked access or a proxy-only request',
    () {
      final revoked = {...established, 'failure': 'revoked'};
      expect(androidVpnSummary(revoked, zh: true), contains('撤销'));
      expect(androidVpnIpv6(revoked), isNull);
      expect(
        androidVpnSummary({...established, 'enable': false}, zh: true),
        '仅使用代理',
      );
    },
  );

  testWidgets(
    'failed read and stopped service do not report an established VPN',
    (tester) async {
      var failed = true;
      await showPage(
        tester,
        ListView(
          children: [
            NetworkVpnCheck(
              read: () async {
                if (failed) throw StateError('private-marker');
                return fence(state: 'STOPPED');
              },
            ),
          ],
        ),
      );
      await tester.tap(find.text('检查 VPN'));
      await tester.pumpAndSettle();
      expect(find.textContaining('尚未确认 VPN 状态'), findsOneWidget);
      expect(find.textContaining('private-marker'), findsNothing);
      failed = false;
      await tester.tap(find.text('重新检查 VPN'));
      await tester.pumpAndSettle();
      expect(find.textContaining('服务未运行'), findsOneWidget);
      expect(find.textContaining('VPN 已建立'), findsNothing);
    },
  );

  testWidgets('plan and configured MTU do not prove attachment or app usage', (
    tester,
  ) async {
    await showPage(tester, details(request));
    expect(find.textContaining('设置 · MTU 1400'), findsOneWidget);
    expect(find.textContaining('预计接口 · MTU 9000'), findsOneWidget);
    expect(find.textContaining('已请求系统代理'), findsOneWidget);
    expect(find.textContaining('尚未确认 VPN 状态'), findsOneWidget);
    expect(find.textContaining('已附加'), findsNothing);
    expect(find.textContaining('已建立'), findsNothing);
    await tester.tap(find.text('设备网络设置'));
    await tester.pumpAndSettle();
    expect(find.byType(NetworkListView), findsOneWidget);
    globalState.navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.textContaining('尚未确认 VPN 状态'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (branch, label) in [
    ('unsupported', '需要 Android 10'),
    ('associated', '检测到关联用户'),
    ('unverified', '无法确认关联用户状态'),
    ('attached', '已附加 · 端口 7892'),
    ('off', '建立时未请求'),
  ]) {
    testWidgets('only a confirmed $branch builder outcome reports its branch', (
      tester,
    ) async {
      await showPage(
        tester,
        details({
          ...request,
          'receipt': {...receipt, 'proxy': branch},
        }),
      );
      expect(find.textContaining(label), findsOneWidget);
      expect(find.textContaining('已添加 2 条规则，跳过 1 条'), findsOneWidget);
      expect(find.textContaining('系统接口实测值未知'), findsOneWidget);
      expect(find.textContaining('接管 UDP/53'), findsOneWidget);
      expect(find.textContaining('实测 9000'), findsNothing);
    });
  }

  testWidgets(
    'device verification withdraws stale readings and permits a fresh retry',
    (tester) async {
      final queued = <SettingsFence?>[
        null,
        fence(state: 'STOPPED', vpn: {'failure': 'permission'}),
        fence(state: 'STOPPED', vpn: {'failure': 'permission'}),
        fence(),
        fence(state: 'PAUSED', vpn: null),
        fence(state: 'PAUSED', vpn: null),
        fence(state: 'PAUSED', vpn: null),
        fence(vpn: {'enable': false}),
        fence(vpn: {'enable': false}),
        fence(),
        fence(),
        fence(),
        fence(),
      ];
      final container = await showPage(
        tester,
        ListView(
          children: [NetworkVpnCheck(read: () async => queued.removeAt(0))],
        ),
      );
      expect(find.textContaining('订阅共用'), findsOneWidget);
      Future<void> check(String expected) async {
        await tester.tap(find.text('重新检查 VPN'));
        await tester.pumpAndSettle();
        expect(find.textContaining(expected), findsOneWidget);
      }

      await tester.tap(find.text('检查 VPN'));
      await tester.pumpAndSettle();
      expect(find.textContaining('尚未确认 VPN 状态'), findsOneWidget);
      await check('未获 VPN 授权');
      await check('检查结果已过期');
      await check('已暂停');
      await check('仅使用代理');
      await check('检测到关联用户');
      container.read(isSmartStoppedProvider.notifier).set(true);
      await tester.pumpAndSettle();
      expect(find.textContaining('检测到关联用户'), findsNothing);
      container.read(isSmartStoppedProvider.notifier).set(false);
      await check('检测到关联用户');
      await tester.pump(const Duration(seconds: 31));
      expect(find.text('检查结果已过期'), findsOneWidget);
      await tester.tap(find.text('收起'));
      await tester.pumpAndSettle();
      expect(find.text('检查 VPN'), findsOneWidget);
      expect(queued, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a late response after backgrounding cannot restore the receipt',
    (tester) async {
      final pending = Completer<SettingsFence?>();
      await showPage(
        tester,
        ListView(children: [NetworkVpnCheck(read: () => pending.future)]),
      );
      await tester.tap(find.text('检查 VPN'));
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      pending.complete(fence());
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.textContaining('已建立'), findsNothing);
      expect(find.text('检查结果已过期'), findsOneWidget);
    },
  );

  for (final spec in StaticThemeSpec.values) {
    for (final width in [320.0, 384.0]) {
      testWidgets('${spec.preset} ${spec.brightness} $width dp reflow', (
        tester,
      ) async {
        await showPage(
          tester,
          details(established),
          width: width,
          scale: width == 320 ? 1.6 : 1,
          locale: spec.preset == StaticThemePreset.blueWhite
              ? const Locale('en')
              : const Locale('zh', 'CN'),
          spec: spec,
        );
        await tester.scrollUntilVisible(find.byType(TextButton), 200);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
