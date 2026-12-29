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
import 'package:fl_clash/views/config/config_field_tile.dart';
import 'package:fl_clash/views/config/config_hierarchy.dart';
import 'package:fl_clash/views/config/dns_page.dart';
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
  ConfigOverrides edits = const ConfigOverrides.empty(),
}) async {
  final size = Size(width, 824);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      overrideScopeProvider.overrideWith((_) async => selected ? _scope : null),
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
  matching: find.byType(SurgeSwitch),
);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, String text) async {
  final target = find.text(text).last;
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

void main() {
  testWidgets(
    'DNS separates device enhancement from profile scope, removes shared button, and groups Hosts',
    (tester) async {
      await _mount(tester);
      expect(find.text('本机增强'), findsOneWidget);
      expect(find.text('订阅 DNS 配置'), findsOneWidget);
      expect(find.text('仅当前订阅 · 日常线路'), findsOneWidget);
      expect(find.text('共用覆写'), findsNothing);
      expect(find.text('开启订阅覆写'), findsNothing);
      expect(find.text('YAML'), findsNothing);
      expect(find.byTooltip('查看生效 YAML'), findsOneWidget);
      expect(find.byType(ConfigSourceBadge), findsNothing);
      expect(find.byType(ConfigEmphasisGroup), findsWidgets);
      expect(
        tester.getTopLeft(find.text('Fake-IP 设置')).dx,
        closeTo(tester.getTopLeft(find.text('解析模式')).dx, 0.5),
      );

      await tester.drag(find.byType(ListView), const Offset(0, -590));
      await tester.pumpAndSettle();
      for (final key in [
        '域名解析策略',
        '启用自定义 Hosts',
        '节点域名 DNS',
        '优先 HTTP/3',
        '启用系统 Hosts',
      ]) {
        expect(find.text(key), findsOneWidget);
      }
      expect(find.text('dns.prefer-h3'), findsNothing);
    },
  );

  testWidgets('only four necessary DNS additions are marked', (tester) async {
    await _mount(tester, source: const {}, dark: true);
    expect(find.text('自动补全'), findsNWidgets(4));
    for (final title in ['启用 DNS', '解析模式', '默认 DNS', '基础 DNS']) {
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

  testWidgets('disabling DNS dims subordinate options without hiding them', (
    tester,
  ) async {
    final c = await _mount(tester);
    await _toggleEdit(tester);
    await _tap(tester, _switch('启用 DNS'));
    expect(c.read(configOverridesProvider).global, isEmpty);
    expect(
      c.read(configOverridesProvider).profiles[_scope]!.fields['dns.enable'],
      isFalse,
    );
    expect(
      tester
          .widget<ConfigEmphasisGroup>(find.byType(ConfigEmphasisGroup).first)
          .dimmed,
      isTrue,
    );
    expect(find.text('解析模式'), findsOneWidget);
    await _tap(tester, _switch('启用 DNS'));
    expect(c.read(configOverridesProvider).profiles, isEmpty);
    expect(
      tester
          .widget<ConfigEmphasisGroup>(find.byType(ConfigEmphasisGroup).first)
          .dimmed,
      isFalse,
    );
  });

  testWidgets(
    'clear affects only the current DNS overrides and retains unrelated keys',
    (tester) async {
      final original = const ConfigOverrides.empty()
          .setField('ipv6', true, scope: _scope)
          .setField('dns.enable', true, scope: '2:owner')
          .setYamlPatch(_scope, 'log-level: info');
      final container = await _mount(tester, edits: original);
      await _toggleEdit(tester);
      await _tap(tester, _switch('IPv6 解析'));
      await _toggleEdit(tester);
      _dialog(tester, '关闭DNS编辑？');
      expect(find.textContaining('1 项修改'), findsOneWidget);
      await _press(tester, '取消');
      expect(container.read(configOverridesProvider), isNot(original));
      await _toggleEdit(tester);
      await _press(tester, '恢复默认');
      expect(container.read(configOverridesProvider), original);
    },
  );

  testWidgets(
    'IPv6 intent remains on, YAML icon shows top-level constraint and hosts',
    (tester) async {
      await _mount(tester, source: {..._complete, 'ipv6': false});
      expect(tester.widget<SurgeSwitch>(_switch('IPv6 解析')).value, isTrue);
      await _tap(tester, find.byTooltip('查看生效 YAML'));
      _dialog(tester, '生效 YAML');
      final doc = loadYaml(
        tester.widget<SelectableText>(find.byType(SelectableText)).data!,
      );
      expect(doc['ipv6'], isFalse);
      expect(doc['dns']['ipv6'], isFalse);
      expect(doc['hosts'], isA<Map>());
      await _press(tester, '关闭');
    },
  );

  testWidgets(
    'centered mode, scoped reset and preset touch only current profile',
    (tester) async {
      final container = await _mount(tester);
      await _toggleEdit(tester);
      await _press(tester, '解析模式');
      _dialog(tester, '解析模式');
      await _press(tester, 'Redir-Host');
      expect(find.text('Fake-IP 设置'), findsNothing);
      await _press(tester, '套用常用预设');
      _dialog(tester, '套用常用预设');
      await _press(tester, '国内推荐');
      expect(container.read(configOverridesProvider).global, isEmpty);
      expect(
        container.read(configOverridesProvider).profiles[_scope]!.fields.keys,
        unorderedEquals([
          'dns.enhanced-mode',
          'dns.nameserver',
          'dns.default-nameserver',
        ]),
      );
      await _press(tester, '解析模式');
      await tester.tap(find.byTooltip('恢复订阅默认').last);
      await tester.pumpAndSettle();
      expect(find.text('Fake-IP 设置'), findsOneWidget);
    },
  );

  testWidgets('Hosts stays grouped directly beneath use-hosts toggle', (
    tester,
  ) async {
    final container = await _mount(tester);
    await _toggleEdit(tester);
    await tester.ensureVisible(find.text('启用自定义 Hosts'));
    await tester.pumpAndSettle();
    expect(find.text('自定义 Hosts'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('自定义 Hosts')).dy,
      greaterThan(tester.getTopLeft(find.text('启用自定义 Hosts')).dy),
    );
    await _press(tester, '启用自定义 Hosts');
    expect(find.text('自定义 Hosts'), findsNothing);
    await _press(tester, '启用自定义 Hosts');
    expect(find.text('自定义 Hosts'), findsOneWidget);
    await _press(tester, '自定义 Hosts');
    await _tap(tester, find.byTooltip('添加规则'));
    await tester.enterText(find.byType(TextFormField).first, 'host.example');
    await tester.enterText(find.byType(TextFormField).last, '192.0.2.2');
    await _press(tester, '确定');
    await _press(tester, '保存');
    final edits = container.read(configOverridesProvider);
    expect(edits.profiles[_scope]!.fields['hosts'], {
      'host.example': '192.0.2.2',
    });
    expect(edits.global, isEmpty);
  });

  testWidgets('no subscription never shows synthetic defaults', (tester) async {
    await _mount(tester, selected: false);
    expect(find.text('本机增强'), findsOneWidget);
    expect(find.text('追加系统 DNS'), findsOneWidget);
    expect(find.text('订阅 DNS 配置'), findsNothing);
    expect(find.byTooltip('查看生效 YAML'), findsNothing);
  });

  for (final dark in [false, true]) {
    testWidgets('320 dp, dark $dark, device preference remains independent', (
      tester,
    ) async {
      final container = await _mount(
        tester,
        width: 320,
        dark: dark,
        source: dark ? const {} : _complete,
      );
      final before = container.read(networkSettingProvider).appendSystemDns;
      await _tap(tester, _switch('追加系统 DNS'));
      expect(container.read(networkSettingProvider).appendSystemDns, !before);
      expect(
        container.read(configOverridesProvider),
        const ConfigOverrides.empty(),
      );
      expect(tester.takeException(), isNull);
    });
  }
}
