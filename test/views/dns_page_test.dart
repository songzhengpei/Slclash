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
import 'package:fl_clash/views/config/dns_page.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

const _scope = '9:owner';
const _complete = {
  'ipv6': true,
  'dns': {
    'enable': true,
    'enhanced-mode': 'fake-ip',
    'ipv6': true,
    'nameserver': ['1.1.1.1', '9.9.9.9'],
    'default-nameserver': ['223.5.5.5'],
    'respect-rules': false,
    'prefer-h3': true,
    'use-hosts': true,
    'use-system-hosts': false,
  },
};

Future<ProviderContainer> _mount(
  WidgetTester tester, {
  Map<String, dynamic> source = _complete,
  bool dark = false,
  double width = 384,
  bool selected = true,
  ConfigOverrides edits = const ConfigOverrides.empty(),
}) async {
  final size = Size(width, 824);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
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
        locale: const Locale('zh', 'CN'),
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
    MaterialPageRoute<void>(builder: (_) => const DnsPage()),
  );
  await tester.pumpAndSettle();
  return container;
}

Finder _switch(String title) => find.descendant(
  of: find.widgetWithText(ConfigSwitchTile, title),
  matching: find.byType(Switch),
);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows authored DNS directly without badges', (tester) async {
    await _mount(tester);
    expect(find.text('1.1.1.1 · 9.9.9.9'), findsOneWidget);
    expect(find.text('未启用'), findsOneWidget);
    for (final key in [
      'dns.enable',
      'enhanced-mode',
      'nameserver',
      'fallback',
      'default-nameserver',
      'respect-rules',
    ]) {
      expect(find.text(key), findsOneWidget);
    }
    expect(find.byType(ConfigSourceBadge), findsNothing);
    expect(find.byTooltip('恢复跟随'), findsNothing);
    expect(find.textContaining('当前订阅未提供'), findsNothing);
    expect(find.text('备用过滤策略'), findsNothing);
  });

  testWidgets('missing DNS explains each automatic value', (tester) async {
    await _mount(tester, source: const {}, dark: true);
    expect(find.text('当前订阅未提供 DNS，应用已自动补全可用配置。'), findsOneWidget);
    for (final title in ['启用 DNS', '解析模式', '默认服务器']) {
      expect(
        find.descendant(
          of: find.widgetWithText(
            title == '启用 DNS' ? ConfigSwitchTile : ConfigSelectTile,
            title,
          ),
          matching: find.text('自动补全'),
        ),
        findsOneWidget,
      );
    }
  });

  testWidgets('switch, undo, and page reset affect only this DNS scope', (
    tester,
  ) async {
    final original = const ConfigOverrides.empty()
        .setField('ipv6', true, scope: _scope)
        .setField('dns.enable', true, scope: '2:owner')
        .setYamlPatch(_scope, 'log-level: info');
    final container = await _mount(tester, edits: original);
    ConfigOverrides data() => container.read(configOverridesProvider);
    await _tap(tester, _switch('启用 DNS'));
    expect(data().profiles[_scope]!.fields['dns.enable'], false);
    expect(find.text('已修改'), findsOneWidget);
    await _tap(tester, find.text('撤销'));
    expect(data(), original);
    await _tap(tester, _switch('启用 DNS'));
    await _tap(tester, _switch('IPv6 地址解析'));
    await _tap(tester, find.byTooltip('恢复跟随'));
    expect(data(), original);
    expect(find.byTooltip('恢复跟随'), findsNothing);
  });

  testWidgets(
    'IPv6 preserves requested value but YAML uses the constrained value',
    (tester) async {
      await _mount(tester, source: {..._complete, 'ipv6': false});
      expect(tester.widget<Switch>(_switch('IPv6 地址解析')).value, isTrue);
      expect(find.textContaining('暂不解析 IPv6'), findsOneWidget);
      await _tap(tester, find.byTooltip('生效 YAML'));
      final yaml = tester
          .widget<SelectableText>(find.byType(SelectableText))
          .data!;
      expect(loadYaml(yaml)['dns']['ipv6'], isFalse);
      expect(find.byType(TextFormField), findsNothing);
    },
  );

  testWidgets(
    'shared defaults exclude local values and non-whitelisted controls',
    (tester) async {
      final original = const ConfigOverrides.empty().setField(
        'dns.enable',
        false,
        scope: _scope,
      );
      final container = await _mount(tester, edits: original);
      expect(tester.widget<Switch>(_switch('启用 DNS')).value, isFalse);
      await _tap(tester, find.text('所有订阅'));
      expect(tester.widget<Switch>(_switch('启用 DNS')).value, isTrue);
      expect(find.text('Fake-IP 设置'), findsNothing);
      expect(find.text('更多服务器与映射'), findsNothing);
      expect(find.textContaining('单独改过'), findsOneWidget);
      await _tap(tester, _switch('启用 DNS'));
      expect(container.read(configOverridesProvider).global, {
        'dns.enable': false,
      });
      expect(find.text('共用设置'), findsOneWidget);
      await _tap(tester, find.byTooltip('恢复跟随'));
      expect(container.read(configOverridesProvider), original);
      await _tap(tester, find.byTooltip('生效 YAML'));
      final yaml = tester
          .widget<SelectableText>(find.byType(SelectableText))
          .data!;
      expect(loadYaml(yaml)['dns']['enable'], false);
    },
  );

  testWidgets('mode and preset only change their own keys', (tester) async {
    final container = await _mount(tester);
    await _tap(tester, find.text('解析模式'));
    await _tap(tester, find.text('Redir-Host'));
    expect(find.text('Fake-IP 设置'), findsNothing);
    await _tap(tester, find.text('套用常用预设'));
    await _tap(tester, find.text('国内推荐'));
    expect(
      container.read(configOverridesProvider).profiles[_scope]!.fields.keys,
      unorderedEquals([
        'dns.enhanced-mode',
        'dns.nameserver',
        'dns.default-nameserver',
      ]),
    );
    await _tap(tester, find.text('解析模式'));
    await _tap(tester, find.text('恢复跟随'));
    expect(find.text('Fake-IP 设置'), findsOneWidget);
  });

  testWidgets('fallback filter appears only for a populated local list', (
    tester,
  ) async {
    final container = await _mount(tester);
    await _tap(tester, find.text('备用服务器'));
    expect(find.text('备用过滤策略'), findsNothing);
    await tester.enterText(find.byType(TextFormField), 'tls://1.1.1.1');
    await tester.pumpAndSettle();
    expect(find.text('备用过滤策略'), findsOneWidget);
    await _tap(tester, find.text('保存'));
    expect(container.read(configOverridesProvider).profiles[_scope]!.fields, {
      'dns.fallback': ['tls://1.1.1.1'],
    });
  });

  testWidgets('maps stay local and reset independently from other keys', (
    tester,
  ) async {
    final container = await _mount(tester, width: 320);
    await _tap(tester, find.text('更多服务器与映射'));
    expect(find.text('nameserver-policy'), findsOneWidget);
    expect(find.text('proxy-server-nameserver'), findsOneWidget);
    await _tap(tester, find.text('Hosts 映射'));
    await _tap(tester, find.text('添加'));
    await tester.enterText(find.byType(TextFormField).first, 'host.example');
    await tester.enterText(find.byType(TextFormField).last, '192.0.2.2');
    await _tap(tester, find.text('保存'));
    expect(container.read(configOverridesProvider).profiles[_scope]!.fields, {
      'hosts': {'host.example': '192.0.2.2'},
    });
    expect(container.read(configOverridesProvider).global, isEmpty);
    await _tap(tester, find.text('更多服务器与映射'));
    await _tap(tester, find.text('恢复跟随'));
    expect(container.read(configOverridesProvider).profiles, isEmpty);
  });

  testWidgets('fake IP validates CIDR and edits only the changed field', (
    tester,
  ) async {
    final container = await _mount(tester);
    await _tap(tester, find.text('Fake-IP 设置'));
    await tester.enterText(find.byType(TextFormField).first, 'not-a-range');
    await _tap(tester, find.text('保存'));
    expect(find.textContaining('请输入 IPv4 网段'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, '198.19.0.1/16');
    await _tap(tester, find.text('保存'));
    expect(container.read(configOverridesProvider).profiles[_scope]!.fields, {
      'dns.fake-ip-range': '198.19.0.1/16',
    });
  });

  testWidgets('server credentials cannot be saved as a shared default', (
    tester,
  ) async {
    final container = await _mount(tester);
    await _tap(tester, find.text('所有订阅'));
    await _tap(tester, find.text('默认服务器'));
    await tester.enterText(
      find.byType(TextFormField),
      'https://resolver.example/dns-query?token=private',
    );
    await _tap(tester, find.text('保存'));
    expect(find.text('共用地址不能包含账号或密钥'), findsOneWidget);
    expect(container.read(configOverridesProvider).global, isEmpty);
  });

  testWidgets('no selected subscription never shows synthetic defaults', (
    tester,
  ) async {
    await _mount(tester, selected: false);
    expect(find.textContaining('请先选择订阅'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
  });

  for (final dark in [false, true]) {
    testWidgets('320 dp, dark $dark, all groups and phone setting', (
      tester,
    ) async {
      final container = await _mount(
        tester,
        width: 320,
        dark: dark,
        source: dark ? const {} : _complete,
      );
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(ListView), const Offset(0, -660));
      await tester.pumpAndSettle();
      final before = container.read(networkSettingProvider).appendSystemDns;
      await _tap(tester, _switch('追加系统 DNS'));
      expect(container.read(networkSettingProvider).appendSystemDns, !before);
      expect(
        container.read(configOverridesProvider),
        const ConfigOverrides.empty(),
      );
      await _tap(tester, find.text('撤销'));
      expect(container.read(networkSettingProvider).appendSystemDns, before);
      expect(tester.takeException(), isNull);
    });
  }
}
