import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/widgets/list.dart' show SurgeSwitch;
import 'package:fl_clash/providers/override_scope.dart';
import 'package:fl_clash/views/config/config_dialogs.dart';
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

const _scope = '9:owner';
const _complete = {
  'ipv6': true,
  'sniffer': {
    'enable': true,
    'force-dns-mapping': false,
    'sniff': {
      'HTTP': {
        'ports': [80, '8080-8880'],
        'override-destination': false,
      },
      'TLS': {
        'ports': [443, 8443],
      },
      'QUIC': {
        'ports': [443],
      },
    },
    'skip-domain': ['+.example.org', 'api.example.net'],
    'force-domain': ['+.example.com'],
    'skip-src-address': ['192.0.2.0/24'],
    'skip-dst-address': ['2001:db8::/32'],
  },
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
  List<String> routes = const [],
  ConfigOverrides edits = const ConfigOverrides.empty(),
}) async {
  final size = Size(width, height);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      overrideScopeProvider.overrideWith((_) async => selected ? _scope : null),
      patchClashConfigProvider.overrideWithBuild(
        (_, _) => defaultClashConfig.copyWith.tun(routeAddress: routes),
      ),
      vpnSettingProvider.overrideWithBuild((_, _) => vpn),
      networkSettingProvider.overrideWithBuild(
        (_, _) => const NetworkProps(bypassDomain: ['*.lan', '*.example.org']),
      ),
      viewSizeProvider.overrideWithBuild((_, _) => size),
      currentProfileProvider.overrideWith(
        (ref) => selected
            ? const Profile(
                id: 9,
                label: '日常线路',
                autoUpdateDuration: Duration.zero,
              )
            : null,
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
          overrides: ConfigOverrides(
            global: ref.watch(configOverridesProvider).global,
          ),
        ),
      ),
    ],
  );
  globalState.container = container;
  addTearDown(container.dispose);
  final text = buildSlclashTextTheme();
  final spec = dark
      ? StaticThemeSpec.grayBlackDark
      : StaticThemeSpec.grayBlackLight;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: globalState.navigatorKey,
        locale: locale,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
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
        home: const SizedBox.shrink(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  globalState.navigatorKey.currentState!.push(
    MaterialPageRoute<void>(builder: (_) => const NetworkPage()),
  );
  await tester.pumpAndSettle();
  return container;
}

Finder _switch(String title) => find.descendant(
  of: find.widgetWithText(ConfigSwitchTile, title),
  matching: find.byType(SurgeSwitch),
);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, String text) async {
  final matches = find.text(text);
  if (matches.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      matches,
      250,
      scrollable: find.byType(Scrollable).first,
    );
  }
  final target = matches.last;
  if (target.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(target);
  }
  await tester.pumpAndSettle();
  await _tap(tester, target);
}

void _dialog(WidgetTester tester, String title) {
  expect(
    tester.widgetList<CommonDialog>(find.byType(CommonDialog)).last.title,
    title,
  );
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

bool _on(WidgetTester tester, String name) =>
    tester.widget<SurgeSwitch>(_switch(name)).value;

void main() {
  setUpAll(() => globalState.mihomoVersion = '');

  testWidgets('missing IPv6 and optional switches are reversible', (
    tester,
  ) async {
    final container = await _mount(tester, source: const {}, height: 2200);
    expect(find.text('开启订阅覆写'), findsOneWidget);
    await _press(tester, '启用流量嗅探');
    expect(
      container.read(configOverridesProvider),
      const ConfigOverrides.empty(),
    );
    await _press(tester, '开启订阅覆写');
    expect(
      container.read(configOverridesProvider),
      const ConfigOverrides.empty(),
    );
    expect(find.text('自动补全'), findsOneWidget);
    expect(_on(tester, 'IPv6'), isFalse);
    expect(_on(tester, '启用流量嗅探'), isFalse);
    expect(find.text('sniffer.enable'), findsOneWidget);
    for (final name in ['覆盖目标地址', '强制 DNS 映射嗅探', '纯 IP 流量嗅探']) {
      expect(_on(tester, name), isTrue);
      await _press(tester, name);
      expect(_on(tester, name), isFalse);
      expect(find.text('已修改'), findsOneWidget);
      await _press(tester, name);
      expect(container.read(configOverridesProvider).profiles, isEmpty);
      expect(find.text('已修改'), findsNothing);
    }
    await _tap(tester, _switch('IPv6'));
    expect(container.read(configOverridesProvider).global, {'ipv6': true});
    await tester.longPress(find.text('IPv6'));
    await tester.pumpAndSettle();
    expect(
      container.read(configOverridesProvider),
      const ConfigOverrides.empty(),
    );
    await _press(tester, '启用流量嗅探');
    expect(find.text('已修改'), findsOneWidget);
    await tester.longPress(find.text('启用流量嗅探'));
    await tester.pumpAndSettle();
    expect(container.read(configOverridesProvider).profiles, isEmpty);
  });

  testWidgets(
    'device controls occur once, locked subscription lists are view-only',
    (tester) async {
      final c = await _mount(tester, height: 2300);
      for (final name in [
        '通用设置',
        '订阅配置',
        'VPN 接管（TUN）',
        '系统代理',
        '智能暂停',
        'TUN 协议栈',
        '路由模式',
        'IPv6',
        'sniffer.enable',
        'sniffer.sniff',
        'sniffer.skip-domain',
        'sniffer.skip-src-address',
      ]) {
        expect(find.text(name), findsOneWidget, reason: name);
      }
      expect(find.text('本机设置'), findsNothing);
      expect(find.text('HTTP · TLS · QUIC'), findsNothing);
      expect(find.textContaining('+.example.org'), findsNothing);
      await _press(tester, '跳过嗅探域名');
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(ConfigYamlDialog), findsOneWidget);
      await _press(tester, '关闭');
      await _press(tester, 'IPv6');
      expect(c.read(configOverridesProvider).global, {'ipv6': false});
      await _press(tester, 'YAML');
      final yaml = loadYaml(
        tester.widget<SelectableText>(find.byType(SelectableText)).data!,
      );
      expect(yaml.keys, unorderedEquals(['ipv6', 'sniffer']));
      expect(yaml['ipv6'], isFalse);
      expect(yaml['sniffer']['skip-domain'], [
        '+.example.org',
        'api.example.net',
      ]);
      await _press(tester, '关闭');
      await _press(tester, '共用覆写');
      expect(find.text('VPN 接管（TUN）'), findsNothing);
      expect(find.text('开启订阅覆写'), findsNothing);
      expect(_on(tester, 'IPv6'), isFalse);
    },
  );

  testWidgets(
    'protocol ports validate, retain flags, remove individual protocols and reset',
    (tester) async {
      final c = await _mount(tester, width: 320);
      for (final all in [false, true]) {
        await _press(tester, all ? '共用覆写' : '开启订阅覆写');
        await _press(tester, '嗅探协议与端口');
        _dialog(tester, '嗅探协议与端口');
        expect(find.textContaining('用逗号或空格分隔'), findsNothing);
        final fields = find.byType(TextField);
        expect(fields, findsNWidgets(3));
        for (final (i, name) in ['HTTP', 'TLS', 'QUIC'].indexed) {
          _externalLabel(tester, '$name 端口', fields.at(i));
          await tester.enterText(fields.at(i), ['65536', '443-80', 'abc'][i]);
        }
        await _press(tester, '保存');
        expect(find.textContaining('1–65535'), findsNWidgets(3));
        expect(c.read(configOverridesProvider), const ConfigOverrides.empty());
        await tester.enterText(fields.first, '80,  8080-8880  9999');
        await tester.enterText(fields.at(1), '');
        await tester.enterText(fields.last, '443，8443');
        await _press(tester, '保存');
        final edits = c.read(configOverridesProvider);
        final changes = all ? edits.global : edits.profiles[_scope]!.fields;
        expect(changes['sniffer.sniff'], {
          'HTTP': {
            'ports': ['80', '8080-8880', '9999'],
            'override-destination': false,
          },
          'QUIC': {
            'ports': ['443', '8443'],
          },
        });
        expect(find.text('HTTP · QUIC'), findsNothing);
        await _press(tester, '嗅探协议与端口');
        await _press(tester, all ? '清除覆写' : '恢复原值');
        expect(c.read(configOverridesProvider), const ConfigOverrides.empty());
      }
    },
  );

  testWidgets(
    'domain and CIDR edits validate and reset independently in both scopes',
    (tester) async {
      final c = await _mount(tester, height: 1300);
      for (final all in [false, true]) {
        await _press(tester, all ? '共用覆写' : '开启订阅覆写');
        for (final (title, key) in [
          ('跳过嗅探域名', 'skip-domain'),
          ('强制嗅探域名', 'force-domain'),
          ('跳过源 IP 网段', 'skip-src-address'),
          ('跳过目标 IP 网段', 'skip-dst-address'),
        ]) {
          final domain = key.endsWith('domain');
          final item = domain ? '+.test.local' : '198.51.100.0/24';
          await _press(tester, title);
          _dialog(tester, title);
          await tester.enterText(
            find.byType(TextField),
            domain ? 'user:secret@example.com' : '198.51.100.0/55',
          );
          await _press(tester, '保存');
          expect(find.byType(ConfigListDialog), findsOneWidget);
          await tester.enterText(find.byType(TextField), item);
          await _press(tester, '保存');
          final edits = c.read(configOverridesProvider);
          final changes = all ? edits.global : edits.profiles[_scope]!.fields;
          expect(changes['sniffer.$key'], contains(item));
          await tester.ensureVisible(find.text(title));
          await tester.pumpAndSettle();
          await tester.longPress(find.text(title));
          await tester.pumpAndSettle();
          expect(
            c.read(configOverridesProvider),
            const ConfigOverrides.empty(),
          );
        }
      }
    },
  );

  testWidgets('clear only removes network fields in the selected scope', (
    tester,
  ) async {
    final before = const ConfigOverrides.empty()
        .setField('dns.prefer-h3', true, scope: _scope)
        .setField('dns.ipv6', true)
        .setYamlPatch(_scope, 'log-level: info')
        .setField('ipv6', true, scope: '42:other');
    final c = await _mount(tester, width: 320, edits: before);
    final vpn = c.read(vpnSettingProvider);
    await _press(tester, '开启订阅覆写');
    await _press(tester, 'IPv6');
    await _press(tester, '启用流量嗅探');
    await tester.drag(find.byType(ListView), const Offset(0, 1000));
    await tester.pumpAndSettle();
    final edited = c.read(configOverridesProvider);
    await _press(tester, '开启订阅覆写');
    _dialog(tester, '关闭网络与 VPN覆写？');
    await _press(tester, '取消');
    expect(c.read(configOverridesProvider), edited);
    await _press(tester, '开启订阅覆写');
    await _press(tester, '关闭覆写');
    expect(c.read(configOverridesProvider), before.setField('ipv6', false));
    expect(c.read(vpnSettingProvider), vpn);
  });

  testWidgets(
    'no profile allows shared edits, device controls and both route modes',
    (tester) async {
      final c = await _mount(tester, selected: false, height: 2100);
      expect(find.text('开启订阅覆写'), findsNothing);
      expect(find.text('YAML'), findsNothing);
      expect(find.text('订阅配置'), findsNothing);
      await _press(tester, '共用覆写');
      await _press(tester, '启用流量嗅探');
      expect(c.read(configOverridesProvider).global, {'sniffer.enable': true});
      globalState.navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      await _press(tester, 'VPN 接管（TUN）');
      await _press(tester, '允许绕过');
      await _press(tester, '智能暂停');
      expect(
        c.read(vpnSettingProvider),
        const VpnProps(enable: false, allowBypass: false, smartAutoStop: true),
      );
      await _press(tester, 'TUN 协议栈');
      _dialog(tester, 'TUN 协议栈');
      expect(find.byType(ConfigOptionDialog<TunStack>), findsOneWidget);
      expect(c.read(patchClashConfigProvider).tun.stack, TunStack.mips);
      expect(find.text('mips'), findsWidgets);
      expect(find.text('默认协议栈，与 Mihomo 保持一致'), findsOneWidget);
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
      expect(
        tester.widget<TextField>(find.byType(TextField)).decoration!.hintText,
        '添加网段',
      );
      expect(find.byType(ConfigListDialog), findsOneWidget);
      await tester.enterText(find.byType(TextField), '2001:db8::/129');
      await _press(tester, '保存');
      expect(find.textContaining('CIDR:'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '2001:db8::/32');
      await _press(tester, '保存');
      expect(c.read(patchClashConfigProvider).tun.routeAddress, [
        '2001:db8::/32',
      ]);
      expect(c.read(configOverridesProvider).profiles, isEmpty);
      expect(find.textContaining('mtu'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    },
  );

  testWidgets(
    'bypass only expands with system proxy, validates, saves and resets',
    (tester) async {
      final c = await _mount(tester, selected: false);
      await _press(tester, '系统代理');
      expect(c.read(vpnSettingProvider).systemProxy, isFalse);
      expect(find.text('系统代理绕过域名'), findsNothing);
      await _press(tester, '系统代理');
      expect(find.text('*.lan · *.example.org'), findsNothing);
      await _press(tester, '系统代理绕过域名');
      _dialog(tester, '系统代理绕过域名');
      expect(find.textContaining('不影响订阅的 skip-domain'), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField)).decoration!.hintText,
        '添加域名或网段',
      );
      await tester.enterText(find.byType(TextField), 'a b');
      await _press(tester, '保存');
      expect(find.textContaining('不含空格'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'internal.test');
      await _press(tester, '保存');
      expect(c.read(networkSettingProvider).bypassDomain.last, 'internal.test');
      await _press(tester, '系统代理绕过域名');
      await _press(tester, '恢复默认');
      expect(c.read(networkSettingProvider).bypassDomain, defaultBypassDomain);
      expect(find.byType(CommonDialog), findsNothing);
    },
  );

  testWidgets(
    'trusted editor normalizes only new inputs and keeps dormant settings',
    (tester) async {
      const initial = VpnProps(
        smartAutoStop: true,
        smartAutoStopNetworks: ['192.0.2.0/24', '10。0。0。5'],
        smartAutoStopApplications: ['example.app1', 'example.app2'],
      );
      final c = await _mount(tester, vpn: initial, selected: false);
      await _press(tester, '智能暂停');
      expect(find.byType(NetworkTriggerPreview), findsNothing);
      expect(
        c.read(vpnSettingProvider),
        initial.copyWith(smartAutoStop: false),
      );
      await _press(tester, '智能暂停');
      expect(find.byType(NetworkTriggerPreview), findsOneWidget);
      expect(find.byKey(const ValueKey('example.app1')), findsOneWidget);
      await _press(tester, '可信网络');
      _dialog(tester, '可信网络');
      expect(
        tester.widget<TextField>(find.byType(TextField)).decoration!.hintText,
        '添加 IP 或网段',
      );
      expect(find.byType(ConfigListDialog), findsOneWidget);
      await tester.enterText(find.byType(TextField), '192。0。2。0/24');
      await _tap(tester, find.byTooltip('添加'));
      expect(find.text('当前已存在'), findsOneWidget);
      await tester.enterText(find.byType(TextField), ' 198。51．100。8 ');
      await _tap(tester, find.byTooltip('添加'));
      await _press(tester, '198.51.100.8');
      expect(
        tester.widget<TextField>(find.byType(TextField)).decoration!.hintText,
        '编辑 IP 或网段',
      );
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
    },
  );

  for (final dark in [false, true]) {
    testWidgets(
      '320 dp, dark $dark, large text and long previews scroll without overflow',
      (tester) async {
        await _mount(
          tester,
          selected: false,
          dark: dark,
          width: 320,
          scale: 1.6,
          routes: const ['0.0.0.0/0', '::/0'],
          locale: dark ? const Locale('en') : const Locale('zh', 'CN'),
          vpn: const VpnProps(
            smartAutoStop: true,
            smartAutoStopNetworks: ['198.51.100.128/25', '192.0.2.0/24'],
          ),
        );
        for (final sample in [
          'smart-auto-stop-networks',
          'tun.route-address',
        ]) {
          final text = find.text(sample);
          await tester.scrollUntilVisible(
            text,
            320,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          final row = find.widgetWithText(ConfigSelectTile, sample);
          expect(
            tester.widget<ConfigSelectTile>(row).value,
            dark ? '2' : '2 项',
          );
          expect(tester.widget<Text>(text).maxLines, 1);
          expect(tester.widget<Text>(text).overflow, TextOverflow.ellipsis);
        }
        expect(tester.takeException(), isNull);
        expect(find.byType(SnackBar), findsNothing);
      },
    );
  }
}
