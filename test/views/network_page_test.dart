import 'dart:async';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/services/settings/settings_apply_queue.dart';
import 'package:fl_clash/views/config/config_dialogs.dart';
import 'package:fl_clash/views/config/network_editors.dart';
import 'package:fl_clash/views/config/network_trigger_preview.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/config/config_field_tile.dart';
import 'package:fl_clash/views/config/network_page.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

class _Apply extends SettingsApply {
  @override
  SettingsApplyStatus build() => const SettingsApplyStatus(SettingsApplyPhase.idle);
  void applied() => state = const SettingsApplyStatus(SettingsApplyPhase.applied);
}

SettingsFence _fence({bool running = false, Map<String, dynamic>? vpn}) => SettingsFence(
  sessionId: 7,
  state: running ? 'RUNNING' : 'STOPPED',
  epoch: 'test',
  configRevision: '1',
  vpn: vpn,
);

const _receipt = {
  'sessionId': 7,
  'instance': 1,
  'enable': true,
  'established': true,
  'tunStarted': true,
  'stack': 'mixed',
  'routeCount': 4,
  'ipv6': true,
  'proxy': 'attached',
  'accessMode': 'allow',
  'appsAccepted': 8,
  'appsSkipped': 1,
  'allowBypass': false,
  'package': 'private.application',
  'ip': '192.0.2.9',
  'domain': 'private.example',
};
final _connected = _fence(running: true, vpn: {'enable': true, 'ipv6': false, 'receipt': _receipt});

const _scope = '9:owner';
const _complete = {
  'ipv6': true,
  'sniffer': {'enable': true},
  'dns': {
    'enable': true,
    'enhanced-mode': 'fake-ip',
    'ipv6': true,
    'nameserver': ['1.1.1.1', '9.9.9.9'],
    'default-nameserver': ['223.5.5.5'],
  },
};

Future<ProviderContainer> _mount(
  WidgetTester tester, {
  Map<String, dynamic> source = _complete,
  bool dark = false,
  double width = 384,
  bool selected = true,
  double height = 824,
  Locale locale = const Locale('zh', 'CN'),
  double scale = 1,
  VpnProps vpn = const VpnProps(),
  Future<SettingsFence?> Function()? reader,
  ConfigOverrides edits = const ConfigOverrides.empty(),
}) async {
  final size = Size(width, height);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      networkFenceReaderProvider.overrideWithValue(reader ?? () async => _fence()),
      settingsApplyProvider.overrideWith(_Apply.new),
      vpnSettingProvider.overrideWithBuild((_, _) => vpn),
      networkSettingProvider.overrideWithBuild(
        (_, _) => const NetworkProps(bypassDomain: ['*.lan', '*.example.org']),
      ),
      viewSizeProvider.overrideWithBuild((_, _) => size),
      currentProfileProvider.overrideWith(
        (ref) => selected ? const Profile(id: 9, label: '日常线路', autoUpdateDuration: Duration.zero) : null,
      ),
      configOverridesProvider.overrideWithBuild((_, _) => edits),
      effectiveConfigProvider.overrideWith(
        (ref) async => synthesizeEffectiveConfig(
          source: source,
          scopeKey: _scope,
          overrides: ref.watch(configOverridesProvider),
          appendSystemDns: ref.watch(networkSettingProvider).appendSystemDns,
        ),
      ),
      sharedEffectiveConfigProvider.overrideWith(
        (ref) async => synthesizeEffectiveConfig(
          source: source,
          scopeKey: _scope,
          overrides: ConfigOverrides(global: ref.watch(configOverridesProvider).global),
        ),
      ),
    ],
  );
  globalState.container = container;
  addTearDown(container.dispose);
  final text = buildSlclashTextTheme();
  final spec = dark ? StaticThemeSpec.grayBlackDark : StaticThemeSpec.grayBlackLight;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: globalState.navigatorKey,
        locale: locale,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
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
  globalState.navigatorKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => const NetworkPage()));
  await tester.pumpAndSettle();
  return container;
}

Finder _switch(String title) =>
    find.descendant(of: find.widgetWithText(ConfigSwitchTile, title), matching: find.byType(Switch));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, String text) async {
  final matches = find.text(text);
  if (matches.evaluate().isEmpty) {
    await tester.scrollUntilVisible(matches, 250, scrollable: find.byType(Scrollable).first);
  }
  final target = matches.last;
  if (target.hitTestable().evaluate().isEmpty) await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await _tap(tester, target);
}

void _dialog(WidgetTester tester, String title) {
  expect(tester.widgetList<CommonDialog>(find.byType(CommonDialog)).last.title, title);
  expect(find.byType(BottomSheet), findsNothing);
  expect(find.byType(SnackBar), findsNothing);
}

void _externalLabel(WidgetTester tester, String title, Finder field) {
  final label = find.text(title).last;
  expect(tester.getBottomLeft(label).dy, lessThan(tester.getTopLeft(field).dy));
  final decoration = tester.widget<TextField>(field).decoration!;
  expect(decoration.label, isNull);
  expect(decoration.labelText, isNull);
  expect(decoration.hintText, isNull);
}

bool _on(WidgetTester tester, String name) => tester.widget<Switch>(_switch(name)).value;

void main() {
  setUpAll(() => globalState.mihomoVersion = '1.19.30');

  testWidgets('missing proxy IPv6 is supplied, sniffing is silent and both edits are reversible', (
    tester,
  ) async {
    final container = await _mount(tester, source: const {});
    expect(find.text('当前订阅 · 日常线路'), findsOneWidget);
    expect(find.text('自动补全'), findsOneWidget);
    expect(_on(tester, '代理 IPv6'), isFalse);
    expect(_on(tester, '流量嗅探'), isFalse);
    expect(find.text('sniffer.enable'), findsOneWidget);
    await _tap(tester, _switch('代理 IPv6'));
    expect(container.read(configOverridesProvider).profiles[_scope]!.fields, {'ipv6': true});
    expect(find.text('已修改'), findsOneWidget);
    await _press(tester, '代理 IPv6');
    expect(container.read(configOverridesProvider).profiles, isEmpty);
    expect(find.text('已修改'), findsNothing);
    expect(find.text('自动补全'), findsOneWidget);
    await _press(tester, '流量嗅探');
    expect(find.text('清空覆写'), findsOneWidget);
    await tester.longPress(find.text('流量嗅探'));
    await tester.pumpAndSettle();
    expect(find.text('清空覆写'), findsNothing);
    expect(container.read(configOverridesProvider).profiles, isEmpty);
  });

  testWidgets('complete source stays silent, shared and local changes remain isolated', (tester) async {
    final c = await _mount(tester);
    expect(find.byType(ConfigSourceBadge), findsNothing);
    expect(_on(tester, '代理 IPv6'), isTrue);
    expect(_on(tester, '流量嗅探'), isTrue);
    await _press(tester, '所有订阅');
    await _press(tester, '代理 IPv6');
    expect(c.read(configOverridesProvider).profiles, isEmpty);
    expect(c.read(configOverridesProvider).global, {'ipv6': false});
    expect(find.text('共用设置'), findsOneWidget);
    expect(find.textContaining('DNS IPv6 解析不生效'), findsOneWidget);
    await _press(tester, 'VPN IPv6 接管');
    expect(c.read(vpnSettingProvider).ipv6, isTrue);
    expect(_on(tester, '代理 IPv6'), isFalse);
    await _press(tester, '当前订阅 · 日常线路');
    await _press(tester, '代理 IPv6');
    expect(c.read(configOverridesProvider).profiles[_scope]!.fields, {'ipv6': true});
    expect(find.textContaining('DNS IPv6 解析不生效'), findsNothing);
    await _press(tester, '所有订阅');
    expect(_on(tester, '代理 IPv6'), isFalse);
    expect(_on(tester, 'VPN IPv6 接管'), isTrue);
    await _press(tester, 'YAML');
    _dialog(tester, '生效 YAML');
    final yaml = loadYaml(tester.widget<SelectableText>(find.byType(SelectableText)).data!);
    expect(yaml.keys, unorderedEquals(['ipv6', 'sniffer', 'tun']));
    expect(yaml['ipv6'], isTrue);
    expect(yaml['tun']['mtu'], isNull);
    await _press(tester, '关闭');
    await _press(tester, '当前订阅 · 日常线路');
    await _press(tester, '代理 IPv6');
    expect(c.read(configOverridesProvider).profiles, isEmpty);
    expect(c.read(configOverridesProvider).global, {'ipv6': false});
  });

  testWidgets('clear only removes network fields in the selected scope', (tester) async {
    final before = const ConfigOverrides.empty()
        .setField('dns.prefer-h3', true, scope: _scope)
        .setField('dns.ipv6', true)
        .setYamlPatch(_scope, 'log-level: info')
        .setField('ipv6', true, scope: '42:other');
    final c = await _mount(tester, width: 320, edits: before);
    final vpn = c.read(vpnSettingProvider);
    for (final all in [false, true]) {
      if (all) await _press(tester, '所有订阅');
      await _press(tester, '流量嗅探');
      await _press(tester, '代理 IPv6');
      await _press(tester, '清空覆写');
      _dialog(tester, '清空覆写');
      expect(find.textContaining('DNS 和本机 VPN 设置将保留'), findsOneWidget);
      await _press(tester, '取消');
      expect(c.read(configOverridesProvider), isNot(before));
      await _press(tester, '清空覆写');
      await _press(tester, '清空覆写');
      expect(c.read(configOverridesProvider), before);
      expect(c.read(vpnSettingProvider), vpn);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('no profile allows shared edits, device controls and both route modes', (tester) async {
    final c = await _mount(tester, selected: false);
    expect(find.byType(ConfigScopeBar), findsNothing);
    expect(find.text('YAML'), findsNothing);
    expect(find.textContaining('当前未选择订阅'), findsOneWidget);
    await _press(tester, '流量嗅探');
    expect(c.read(configOverridesProvider).global, {'sniffer.enable': true});
    await _press(tester, 'VPN 接管');
    await _press(tester, '允许绕过');
    await _press(tester, '智能暂停');
    expect(
      c.read(vpnSettingProvider),
      const VpnProps(enable: false, allowBypass: false, smartAutoStop: true),
    );
    await _press(tester, 'TUN 协议栈');
    _dialog(tester, 'TUN 协议栈');
    expect(find.byType(ConfigOptionDialog<TunStack>), findsOneWidget);
    expect(find.text('mips'), findsNothing);
    await _press(tester, 'gvisor');
    expect(c.read(patchClashConfigProvider).tun.stack, TunStack.gvisor);
    await _press(tester, '路由模式');
    _dialog(tester, '路由模式');
    await _press(tester, '绕过私有地址');
    expect(c.read(networkSettingProvider).routeMode, RouteMode.bypassPrivate);
    expect(find.text('自定义路由地址'), findsNothing);
    await _press(tester, '路由模式');
    await _press(tester, '自定义路由');
    expect(c.read(networkSettingProvider).routeMode, RouteMode.config);
    await _press(tester, '自定义路由地址');
    _dialog(tester, '自定义路由地址');
    _externalLabel(tester, '添加网段', find.byType(TextField));
    expect(find.byType(ConfigListDialog), findsOneWidget);
    await tester.enterText(find.byType(TextField), '2001:db8::/129');
    await _press(tester, '保存');
    expect(find.textContaining('CIDR:'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '2001:db8::/32');
    await _press(tester, '保存');
    expect(c.read(patchClashConfigProvider).tun.routeAddress, ['2001:db8::/32']);
    expect(c.read(configOverridesProvider).profiles, isEmpty);
    expect(find.textContaining('mtu'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('bypass list validates, saves and resets with the system proxy off', (tester) async {
    final c = await _mount(tester);
    await _press(tester, '系统代理');
    expect(c.read(vpnSettingProvider).systemProxy, isFalse);
    expect(find.text('*.lan · *.example.org'), findsOneWidget);
    await _press(tester, '绕过域名');
    _dialog(tester, '绕过域名');
    _externalLabel(tester, '添加域名或网段', find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'a b');
    await _press(tester, '保存');
    expect(find.textContaining('不含空格'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'internal.test');
    await _press(tester, '保存');
    expect(c.read(networkSettingProvider).bypassDomain.last, 'internal.test');
    await _press(tester, '绕过域名');
    await _press(tester, '恢复默认');
    expect(c.read(networkSettingProvider).bypassDomain, defaultBypassDomain);
    expect(find.byType(CommonDialog), findsNothing);
  });

  testWidgets('trusted editor normalizes only new inputs and keeps dormant settings', (tester) async {
    const initial = VpnProps(
      smartAutoStop: true,
      smartAutoStopNetworks: ['192.0.2.0/24', '10。0。0。5'],
      smartAutoStopApplications: ['example.app1', 'example.app2'],
    );
    final c = await _mount(tester, vpn: initial);
    await _press(tester, '智能暂停');
    expect(find.byType(NetworkTriggerPreview), findsNothing);
    expect(c.read(vpnSettingProvider), initial.copyWith(smartAutoStop: false));
    await _press(tester, '智能暂停');
    expect(find.byType(NetworkTriggerPreview), findsOneWidget);
    expect(find.byKey(const ValueKey('example.app1')), findsOneWidget);
    await _press(tester, '可信网络');
    _dialog(tester, '可信网络');
    _externalLabel(tester, '添加 IP 或网段', find.byType(TextField));
    expect(find.byType(ConfigListDialog), findsOneWidget);
    await tester.enterText(find.byType(TextField), '192。0。2。0/24');
    await _tap(tester, find.byTooltip('添加'));
    expect(find.text('当前已存在'), findsOneWidget);
    await tester.enterText(find.byType(TextField), ' 198。51．100。8 ');
    await _tap(tester, find.byTooltip('添加'));
    await _press(tester, '198.51.100.8');
    _externalLabel(tester, '编辑 IP 或网段', find.byType(TextField));
    await tester.enterText(find.byType(TextField), '198。51。100。8/33');
    await _press(tester, '保存');
    expect(find.textContaining('有效的 IPv4'), findsOneWidget);
    expect(c.read(vpnSettingProvider), initial);
    await tester.enterText(find.byType(TextField), '198。51。100。9');
    await _press(tester, '保存');
    expect(c.read(vpnSettingProvider).smartAutoStopNetworks, [
      ...initial.smartAutoStopNetworks,
      '198.51.100.9',
    ]);
  });

  testWidgets('status reads are event driven, classify failures and ignore late replies', (tester) async {
    var next = _fence();
    var calls = 0;
    final lateReply = Completer<SettingsFence?>();
    final c = await _mount(
      tester,
      reader: () async {
        calls++;
        return calls == 1 ? lateReply.future : next;
      },
    );
    expect(calls, 1);
    expect(find.text('未运行'), findsOneWidget);
    c.read(runTimeProvider.notifier).value = 1;
    await tester.pumpAndSettle();
    expect(calls, 2);
    next = _fence(running: true, vpn: {'enable': false});
    (c.read(settingsApplyProvider.notifier) as _Apply).applied();
    await tester.pumpAndSettle();
    expect(find.text('仅代理运行中'), findsOneWidget);
    lateReply.complete(_connected);
    await tester.pumpAndSettle();
    expect(find.text('仅代理运行中'), findsOneWidget);
    next = _fence(running: true, vpn: {'enable': true});
    await _press(tester, 'VPN 接管');
    expect(find.text('等待确认'), findsOneWidget);
    for (final item in const {
      'permission': '缺少 VPN 权限',
      'establish': 'VPN 接口建立失败',
      'revoked': 'VPN 权限已撤销',
      'listener': '代理端口监听失败',
      'tun': 'TUN 启动失败',
    }.entries) {
      next = _fence(vpn: {'failure': item.key});
      c.invalidate(networkFenceProvider);
      await tester.pumpAndSettle();
      expect(find.text(item.value), findsOneWidget);
    }
    final count = calls;
    await tester.pump(const Duration(seconds: 20));
    expect(calls, count);
  });

  testWidgets('VPN facts are drawn only from the active receipt and refresh safely', (tester) async {
    var next = _connected;
    await _mount(tester, reader: () async => next, dark: true, width: 320);
    expect(find.text('已接管 · IPv6'), findsOneWidget);
    await _press(tester, 'VPN 连接状态');
    _dialog(tester, 'VPN 连接状态');
    final dialog = find.byType(CommonDialog);
    for (final text in ['已建立', 'mixed', '4 条', '已附加到 VPN', '仅选中', '生效 8 · 跳过 1', '自动接管设备常规 DNS']) {
      expect(find.descendant(of: dialog, matching: find.textContaining(text)), findsOneWidget);
    }
    next = _fence(
      running: true,
      vpn: {
        'enable': true,
        'receipt': {
          ..._receipt,
          'stack': 'private.stack',
          'accessMode': 'private.app',
          'proxy': 'private.example',
        },
      },
    );
    await _press(tester, '刷新');
    expect(find.textContaining('private.'), findsNothing);
    expect(find.textContaining('192.0.2.9'), findsNothing);
    expect(find.textContaining(RegExp('规范化|回读|基线|重放|试算|固定原值|核对依据|兜底规则')), findsNothing);
    next = _fence(
      running: true,
      vpn: {
        'enable': true,
        'receipt': {..._receipt, 'sessionId': 99},
      },
    );
    await _press(tester, '刷新');
    expect(find.text('已建立'), findsNothing);
    await _press(tester, '关闭');
    expect(find.text('等待确认'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets('320 dp, dark $dark, large text and long previews scroll without overflow', (tester) async {
      await _mount(
        tester,
        dark: dark,
        width: 320,
        scale: 1.6,
        locale: dark ? const Locale('en') : const Locale('zh', 'CN'),
        vpn: const VpnProps(
          smartAutoStop: true,
          smartAutoStopNetworks: ['198.51.100.128/25', '192.0.2.0/24'],
        ),
      );
      await tester.drag(find.byType(ListView), const Offset(0, -2400));
      await tester.pumpAndSettle();
      expect(find.text('tun.route-address'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
