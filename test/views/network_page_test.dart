import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/override_scope.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/config/config_dialogs.dart';
import 'package:fl_clash/views/config/config_field_tile.dart';
import 'package:fl_clash/views/config/network_page.dart';
import 'package:fl_clash/views/config/network_trigger_preview.dart';
import 'package:fl_clash/views/config/sniffer_page.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/list.dart' show SurgeSwitch;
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

Future<void> _toggleEdit(WidgetTester tester) async {
  await _tap(tester, find.byTooltip('编辑此订阅配置'));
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

  testWidgets(
    'network page uses master-detail cards, profile scope header, single sniffer entry and custom YAML icon',
    (tester) async {
      final c = await _mount(tester, height: 1400);
      expect(find.text('共用覆写'), findsNothing);
      expect(find.text('YAML'), findsNothing);
      expect(find.text('开启订阅覆写'), findsNothing);
      expect(find.text('仅当前订阅 · 日常线路'), findsOneWidget);
      expect(find.text('订阅网络配置'), findsOneWidget);
      expect(find.text('家庭网络'), findsOneWidget);
      final masterLeft = tester.getTopLeft(find.text('VPN 接管（TUN）')).dx;
      for (final label in ['允许绕过', 'TUN 协议栈', '路由模式', '系统代理', '系统代理绕过域名']) {
        expect(
          tester.getTopLeft(find.text(label)).dx,
          closeTo(masterLeft, 0.5),
          reason: '$label should share the single 16dp axis',
        );
      }
      // Raw technical key subtitles removed from daily settings rows.
      for (final rawKey in [
        'vpn.enable',
        'allow-bypass',
        'system-proxy',
        'bypass-domain',
        'smart-auto-stop',
        'tun.stack',
        'route-mode',
        'sniffer.enable',
        'sniffer.sniff',
      ]) {
        expect(find.text(rawKey), findsNothing, reason: rawKey);
      }
      // Sniffing is collapsed into a single summary entry.
      expect(find.text('流量嗅探'), findsOneWidget);
      expect(find.text('已开启'), findsOneWidget);
      expect(find.text('跳过嗅探域名'), findsNothing);

      // IPv6 edits strictly write profile scope.
      await _toggleEdit(tester);
      await _tap(tester, _switch('IPv6'));
      expect(c.read(configOverridesProvider).global, isEmpty);
      expect(c.read(configOverridesProvider).profiles[_scope]!.fields, {
        'ipv6': false,
      });

      // Custom YAML icon renders merged network & sniffer YAML.
      await _tap(tester, find.byTooltip('查看生效 YAML'));
      final yaml = loadYaml(
        tester.widget<SelectableText>(find.byType(SelectableText)).data!,
      );
      expect(yaml.keys, unorderedEquals(['ipv6', 'sniffer']));
      expect(yaml['ipv6'], isFalse);
      await _press(tester, '关闭');

      // Reset button explicitly restores IPv6.
      await _tap(tester, find.byTooltip('恢复订阅默认'));
      expect(c.read(configOverridesProvider).profiles, isEmpty);
    },
  );

  testWidgets('sniffer sub-page edits and resets all 9 sniffing options in profile scope', (
    tester,
  ) async {
    final c = await _mount(tester, source: const {}, height: 1400);
    await _press(tester, '流量嗅探');
    expect(find.byType(SnifferPage), findsOneWidget);
    expect(find.text('仅当前订阅 · 日常线路'), findsOneWidget);
    expect(find.text('共用覆写'), findsNothing);
    expect(_on(tester, '启用流量嗅探'), isFalse);

    // Locked tap shows toast, no mutation, no dialog.
    await _press(tester, '启用流量嗅探');
    expect(c.read(configOverridesProvider), const ConfigOverrides.empty());
    expect(find.byType(CommonDialog), findsNothing);
    await tester.pump(const Duration(seconds: 3));

    // Read-only list tap inspects YAML.
    await _press(tester, '跳过嗅探域名');
    expect(find.byType(ConfigYamlDialog), findsOneWidget);
    await _press(tester, '关闭');

    await _toggleEdit(tester);
    for (final name in ['覆盖目标地址', '强制 DNS 映射嗅探', '纯 IP 流量嗅探']) {
      expect(_on(tester, name), isTrue);
      await _press(tester, name);
      expect(_on(tester, name), isFalse);
      await _press(tester, name);
      expect(c.read(configOverridesProvider).profiles, isEmpty);
    }
    await _press(tester, '启用流量嗅探');
    expect(c.read(configOverridesProvider).global, isEmpty);
    expect(
      c.read(configOverridesProvider).profiles[_scope]!.fields['sniffer.enable'],
      isTrue,
    );
    await _tap(tester, find.byTooltip('恢复订阅默认'));
    expect(c.read(configOverridesProvider).profiles, isEmpty);
  });

  testWidgets('sniffer protocol ports validate, retain flags, and reset', (
    tester,
  ) async {
    final c = await _mount(tester, width: 320, height: 1000);
    await _press(tester, '流量嗅探');
    await _toggleEdit(tester);
    await _press(tester, '嗅探协议与端口');
    _dialog(tester, '嗅探协议与端口');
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
    final changes = c.read(configOverridesProvider).profiles[_scope]!.fields;
    expect(changes['sniffer.sniff'], {
      'HTTP': {
        'ports': ['80', '8080-8880', '9999'],
        'override-destination': false,
      },
      'QUIC': {
        'ports': ['443', '8443'],
      },
    });
    await _press(tester, '嗅探协议与端口');
    await tester.tap(find.byTooltip('恢复订阅默认').last);
    await tester.pumpAndSettle();
    expect(c.read(configOverridesProvider), const ConfigOverrides.empty());
  });

  testWidgets('sniffer domain and CIDR edits validate and reset', (
    tester,
  ) async {
    final c = await _mount(tester, height: 1300);
    await _press(tester, '流量嗅探');
    await _toggleEdit(tester);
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
      final changes = c.read(configOverridesProvider).profiles[_scope]!.fields;
      expect(changes['sniffer.$key'], contains(item));
      await tester.ensureVisible(find.text(title));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('恢复订阅默认'));
      await tester.pumpAndSettle();
      expect(c.read(configOverridesProvider), const ConfigOverrides.empty());
    }
  });

  testWidgets('VPN master switch collapses subordinate rows when turned off', (
    tester,
  ) async {
    final c = await _mount(tester, selected: false, height: 1400);
    expect(find.text('订阅网络配置'), findsNothing);
    expect(find.byTooltip('查看生效 YAML'), findsNothing);
    expect(find.text('允许绕过'), findsOneWidget);
    expect(find.text('TUN 协议栈'), findsOneWidget);
    expect(find.text('路由模式'), findsOneWidget);
    expect(find.text('系统代理'), findsOneWidget);

    await _tap(tester, _switch('VPN 接管（TUN）'));
    expect(c.read(vpnSettingProvider).enable, isFalse);
    expect(find.text('允许绕过'), findsNothing);
    expect(find.text('TUN 协议栈'), findsNothing);
    expect(find.text('路由模式'), findsNothing);
    expect(find.text('系统代理'), findsNothing);

    await _tap(tester, _switch('VPN 接管（TUN）'));
    await _press(tester, 'TUN 协议栈');
    _dialog(tester, 'TUN 协议栈');
    await _press(tester, 'gvisor');
    expect(c.read(patchClashConfigProvider).tun.stack, TunStack.gvisor);
    await _press(tester, '路由模式');
    await _press(tester, '自定义路由');
    expect(find.text('自定义路由地址'), findsOneWidget);
    await _press(tester, '自定义路由地址');
    await tester.enterText(find.byType(TextField), '2001:db8::/32');
    await _press(tester, '保存');
    expect(c.read(patchClashConfigProvider).tun.routeAddress, [
      '2001:db8::/32',
    ]);
  });

  testWidgets(
    'bypass only expands with system proxy, validates, saves and resets',
    (tester) async {
      final c = await _mount(tester, selected: false, height: 1200);
      await _press(tester, '系统代理');
      expect(c.read(vpnSettingProvider).systemProxy, isFalse);
      expect(find.text('系统代理绕过域名'), findsNothing);
      await _press(tester, '系统代理');
      await _press(tester, '系统代理绕过域名');
      _dialog(tester, '系统代理绕过域名');
      await tester.enterText(find.byType(TextField), 'a b');
      await _press(tester, '保存');
      expect(find.textContaining('不含空格'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'internal.test');
      await _press(tester, '保存');
      expect(c.read(networkSettingProvider).bypassDomain.last, 'internal.test');
      await _press(tester, '系统代理绕过域名');
      await tester.tap(find.byTooltip('恢复默认'));
      await tester.pumpAndSettle();
      expect(c.read(networkSettingProvider).bypassDomain, defaultBypassDomain);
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
      final c = await _mount(
        tester,
        vpn: initial,
        selected: false,
        height: 1200,
      );
      await _press(tester, '智能暂停');
      expect(find.byType(NetworkTriggerPreview), findsNothing);
      expect(
        c.read(vpnSettingProvider),
        initial.copyWith(smartAutoStop: false),
      );
      await _press(tester, '智能暂停');
      expect(find.byType(NetworkTriggerPreview), findsOneWidget);
      await _press(tester, '可信网络');
      await tester.enterText(find.byType(TextField), '198。51。100。9');
      await _press(tester, '保存');
      expect(c.read(vpnSettingProvider).smartAutoStopNetworks, [
        ...initial.smartAutoStopNetworks,
        '198.51.100.9',
      ]);
    },
  );

  for (final dark in [false, true]) {
    testWidgets('320 dp, dark $dark, large text scrolls without overflow', (
      tester,
    ) async {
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
      final label = dark ? 'Trusted Networks' : '可信网络';
      await tester.scrollUntilVisible(
        find.text(label),
        320,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
