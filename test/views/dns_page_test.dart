import 'package:fl_clash/views/config/config_dialogs.dart';
import 'package:fl_clash/widgets/list.dart' show SurgeSwitch;
import 'package:fl_clash/providers/override_scope.dart';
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

void main() {
  testWidgets(
    'optional defaults stay quiet, DNS and mappings are directly accessible',
    (tester) async {
      await _mount(tester);
      expect(find.text('订阅配置'), findsOneWidget);
      expect(find.text('1.1.1.1 · 9.9.9.9'), findsNothing);
      expect(find.text('更多服务器与映射'), findsNothing);
      expect(find.text('清空覆写'), findsNothing);
      expect(find.byType(ConfigSourceBadge), findsNothing);
      await tester.drag(find.byType(ListView), const Offset(0, -590));
      await tester.pumpAndSettle();
      for (final key in [
        '域名解析策略',
        '自定义 Hosts',
        '节点域名 DNS',
        '优先 HTTP/3',
        '启用系统 Hosts',
      ]) {
        expect(find.text(key), findsOneWidget);
      }
      expect(find.text('dns.prefer-h3'), findsNothing);
      expect(find.text('自动补全'), findsNothing);
    },
  );

  testWidgets('only four necessary DNS additions are marked', (tester) async {
    await _mount(tester, source: const {}, dark: true);
    expect(find.textContaining('当前订阅未提供 DNS'), findsNothing);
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

  testWidgets(
    'changing back to inherited false clears the stored key without a snackbar',
    (tester) async {
      final original = const ConfigOverrides.empty().setField(
        'dns.enable',
        false,
      );
      final container = await _mount(tester, edits: original);
      expect(tester.widget<SurgeSwitch>(_switch('启用 DNS')).value, isFalse);
      await _tap(tester, _switch('启用 DNS'));
      expect(container.read(configOverridesProvider).global, isEmpty);
      expect(find.text('共用设置'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      await _tap(tester, _switch('启用 DNS'));
      expect(container.read(configOverridesProvider), original);
      expect(find.text('已修改'), findsNothing);
      expect(find.text('共用设置'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    },
  );

  testWidgets(
    'clear affects only the current DNS overrides and retains unrelated keys',
    (tester) async {
      final original = const ConfigOverrides.empty()
          .setField('ipv6', true, scope: _scope)
          .setField('dns.enable', true, scope: '2:owner')
          .setYamlPatch(_scope, 'log-level: info');
      final container = await _mount(tester, edits: original);
      await _press(tester, '开启订阅覆写');
      await _tap(tester, _switch('IPv6 解析'));
      await _press(tester, '开启订阅覆写');
      _dialog(tester, '关闭DNS覆写？');
      expect(find.textContaining('1 项修改'), findsOneWidget);
      await _press(tester, '取消');
      expect(container.read(configOverridesProvider), isNot(original));
      await _press(tester, '开启订阅覆写');
      await _press(tester, '关闭覆写');
      expect(container.read(configOverridesProvider), original);
      expect(find.text('清空覆写'), findsNothing);
    },
  );

  testWidgets(
    'IPv6 intent remains on, YAML includes top-level constraint and hosts',
    (tester) async {
      await _mount(tester, source: {..._complete, 'ipv6': false});
      expect(tester.widget<SurgeSwitch>(_switch('IPv6 解析')).value, isTrue);
      expect(find.text('dns.ipv6'), findsNothing);
      await _press(tester, 'YAML');
      _dialog(tester, '生效 YAML');
      final doc = loadYaml(
        tester.widget<SelectableText>(find.byType(SelectableText)).data!,
      );
      expect(doc['ipv6'], isFalse);
      expect(doc['dns']['ipv6'], isFalse);
      expect(doc['hosts'], isA<Map>());
      expect(find.byType(TextFormField), findsNothing);
      await _press(tester, '关闭');
    },
  );

  testWidgets(
    'shared scope shows DNS defaults, not the local edit, and clears independently',
    (tester) async {
      final original = const ConfigOverrides.empty().setField(
        'dns.enable',
        false,
        scope: _scope,
      );
      final container = await _mount(tester, edits: original);
      await _press(tester, '共用覆写');
      expect(tester.widget<SurgeSwitch>(_switch('启用 DNS')).value, isTrue);
      for (final title in ['Fake-IP 设置', '节点域名 DNS', '域名解析策略', '自定义 Hosts']) {
        expect(find.text(title), findsOneWidget);
      }
      await _tap(tester, _switch('启用 DNS'));
      expect(container.read(configOverridesProvider).global, {
        'dns.enable': false,
      });
      await tester.longPress(find.text('启用 DNS'));
      await tester.pumpAndSettle();
      globalState.navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(container.read(configOverridesProvider), original);
      await _press(tester, 'YAML');
      final yaml = tester
          .widget<SelectableText>(find.byType(SelectableText))
          .data!;
      expect(loadYaml(yaml)['dns']['enable'], false);
    },
  );

  testWidgets(
    'centered mode, scoped reset and preset touch only their own keys',
    (tester) async {
      final container = await _mount(tester);
      await _press(tester, '开启订阅覆写');
      await _press(tester, '解析模式');
      _dialog(tester, '解析模式');
      await _press(tester, 'Redir-Host');
      expect(find.text('Fake-IP 设置'), findsNothing);
      await _press(tester, '套用常用预设');
      _dialog(tester, '套用常用预设');
      await _press(tester, '国内推荐');
      expect(
        container.read(configOverridesProvider).profiles[_scope]!.fields.keys,
        unorderedEquals([
          'dns.enhanced-mode',
          'dns.nameserver',
          'dns.default-nameserver',
        ]),
      );
      await _press(tester, '解析模式');
      await _press(tester, '恢复原值');
      expect(find.text('Fake-IP 设置'), findsOneWidget);
    },
  );

  testWidgets('list adds edits deletes and clears on deep equality', (
    tester,
  ) async {
    final container = await _mount(tester, width: 320);
    await _press(tester, '开启订阅覆写');
    await _press(tester, '默认 DNS');
    _dialog(tester, '默认 DNS');
    final input = find.byType(TextField);
    expect(tester.widget<TextField>(input).maxLines, 1);
    expect(tester.widget<TextField>(input).decoration!.hintText, '添加地址');
    await tester.enterText(input, '8.8.8.8');
    await _tap(tester, find.byTooltip('添加'));
    await _press(tester, '8.8.8.8');
    expect(tester.widget<TextField>(input).decoration!.hintText, '编辑地址');
    await tester.enterText(input, '1.0.0.1');
    await _tap(tester, find.byTooltip('完成编辑'));
    await _tap(tester, find.byTooltip('删除').first);
    await _press(tester, '保存');
    expect(
      container
          .read(configOverridesProvider)
          .profiles[_scope]!
          .fields['dns.nameserver'],
      ['9.9.9.9', '1.0.0.1'],
    );
    await _press(tester, '默认 DNS');
    await _tap(tester, find.byTooltip('删除').last);
    await _press(tester, '9.9.9.9');
    await tester.enterText(input, '1.1.1.1');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.enterText(input, '9.9.9.9');
    await _press(tester, '保存');
    expect(container.read(configOverridesProvider).profiles, isEmpty);
  });

  testWidgets('shared fallback filters only appear for populated lists', (
    tester,
  ) async {
    final container = await _mount(tester);
    await _press(tester, '共用覆写');
    await _press(tester, '备用 DNS');
    expect(find.text('备用过滤策略'), findsNothing);
    expect(find.text('备用查询方式'), findsNothing);
    await tester.enterText(find.byType(TextField), 'tls://1.1.1.1');
    await _tap(tester, find.byTooltip('添加'));
    expect(find.byTooltip('内核默认 · 并行'), findsOneWidget);
    expect(find.text('内核默认 · 并行'), findsNothing);
    await _press(tester, '按需');
    await _press(tester, '备用过滤策略');
    _dialog(tester, '备用过滤策略');
    _externalLabel(tester, '地区代码', find.byType(TextField).last);
    await tester.enterText(find.byType(TextFormField), 'US');
    await _press(tester, '保存');
    expect(container.read(configOverridesProvider).global, isEmpty);
    await _press(tester, '保存');
    expect(container.read(configOverridesProvider).global, {
      'dns.fallback': ['tls://1.1.1.1'],
      'dns.fallback-filter.geoip-code': 'US',
      'dns.fallback-lazy-query': true,
    });
    await _press(tester, '备用 DNS');
    await _tap(tester, find.byTooltip('重置全部备用 DNS 设置'));
    expect(container.read(configOverridesProvider).global, isEmpty);
  });

  const lazy = 'dns.fallback-lazy-query';
  testWidgets('fallback respects readonly and can pin an inherited false', (
    tester,
  ) async {
    final container = await _mount(
      tester,
      width: 320,
      source: const {
        'dns': {
          'enable': true,
          'fallback': ['tls://1.1.1.1'],
          'fallback-lazy-query': false,
        },
      },
    );
    await _press(tester, '备用 DNS');
    expect(find.text('备用查询方式'), findsNothing);
    final yaml = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(loadYaml(yaml.data!)[lazy], false);
    await _press(tester, '关闭');
    await _press(tester, '开启订阅覆写');
    await _press(tester, '备用 DNS');
    expect(find.byTooltip('订阅 · 并行'), findsOneWidget);
    expect(find.text('订阅 · 并行'), findsNothing);
    expect(
      find.byWidgetPredicate((widget) =>
          widget is Semantics &&
          widget.properties.label == '备用查询方式' &&
          widget.properties.value == '订阅 · 并行'),
      findsOneWidget,
    );
    await tester.longPress(find.text('跟随'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('订阅 · 并行', findRichText: true), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('订阅 · 并行', findRichText: true), findsNothing);
    expect(find.byType(SurgeSlidingTrack<bool?>), findsOneWidget);
    await _press(tester, '并行');
    await _press(tester, '取消');
    expect(container.read(configOverridesProvider).profiles, isEmpty);
    await _press(tester, '备用 DNS');
    await _press(tester, '并行');
    await _press(tester, '保存');
    expect(container.read(configOverridesProvider).profiles[_scope]!.fields, {
      lazy: false,
    });
  });

  for (final empty in [false, true]) {
    testWidgets('follow clears only fallback query mode, empty=$empty', (
      tester,
    ) async {
      var original = const ConfigOverrides.empty()
          .setField(lazy, true)
          .setField('dns.fallback-filter.geoip-code', 'US', scope: _scope);
      if (!empty) {
        original = original.setField('dns.fallback', [
          '9.9.9.9',
        ], scope: _scope);
      }
      final container = await _mount(
        tester,
        edits: original.setField(lazy, false, scope: _scope),
        dark: true,
      );
      await _press(tester, '备用 DNS');
      expect(find.text('共用设置 · 按需'), findsNothing);
      expect(find.byTooltip('未生效'), empty ? findsOneWidget : findsNothing);
      await _press(tester, '跟随');
      expect(find.byTooltip(empty ? '未生效' : '共用设置 · 按需'), findsOneWidget);
      await _press(tester, '保存');
      expect(container.read(configOverridesProvider), original);
      await _press(tester, '备用 DNS');
      expect(find.text('备用查询方式'), empty ? findsNothing : findsOneWidget);
    });
  }

  testWidgets(
    'shared policy list opens a two-field editor and supports removal',
    (tester) async {
      final container = await _mount(tester, width: 320, dark: true);
      await _press(tester, '共用覆写');
      await _press(tester, '域名解析策略');
      expect(find.byType(ConfigAddDialog), findsOneWidget);
      expect(find.byType(TextFormField), findsNothing);
      await _tap(tester, find.byTooltip('添加规则'));
      _dialog(tester, '添加规则');
      final fields = find.byType(TextFormField);
      expect(fields, findsNWidgets(2));
      _externalLabel(tester, '域名或规则', find.byType(TextField).first);
      _externalLabel(tester, '服务器地址', find.byType(TextField).last);
      await tester.enterText(fields.first, '+.example.org');
      await tester.enterText(fields.last, '1.1.1.1');
      await _press(tester, '确定');
      await _press(tester, '+.example.org');
      _dialog(tester, '编辑规则');
      await tester.enterText(fields.last, '9.9.9.9');
      await _press(tester, '确定');
      await _press(tester, '保存');
      expect(
        container.read(configOverridesProvider).global['dns.nameserver-policy'],
        {'+.example.org': '9.9.9.9'},
      );
      await _press(tester, '域名解析策略');
      await _tap(tester, find.byTooltip('删除'));
      expect(find.text('+.example.org'), findsNothing);
      await _press(tester, '清除覆写');
      expect(container.read(configOverridesProvider).global, isEmpty);
    },
  );

  testWidgets('Hosts stays local and is not saved on cancel', (tester) async {
    final container = await _mount(tester);
    await _press(tester, '开启订阅覆写');
    await _press(tester, '自定义 Hosts');
    await _tap(tester, find.byTooltip('添加规则'));
    await tester.enterText(find.byType(TextFormField).first, 'host.example');
    await tester.enterText(find.byType(TextFormField).last, '192.0.2.2');
    await _press(tester, '确定');
    await _press(tester, '保存');
    final edits = container.read(configOverridesProvider);
    expect(edits.profiles[_scope]!.fields, {
      'hosts': {'host.example': '192.0.2.2'},
    });
    expect(edits.global, isEmpty);
    await _press(tester, '自定义 Hosts');
    await _tap(tester, find.byTooltip('删除'));
    await _press(tester, '取消');
    expect(container.read(configOverridesProvider), edits);
  });

  const mapping = 'dns.fake-ip-disable-mapping';
  testWidgets('mapping follows the shared value and resets only itself', (
    tester,
  ) async {
    final original = const ConfigOverrides.empty()
        .setField(mapping, true)
        .setField('dns.fake-ip-range', '198.19.0.1/16', scope: _scope)
        .setField('dns.fake-ip-filter', ['*.lan'], scope: _scope);
    final container = await _mount(tester, width: 320, edits: original);
    await _press(tester, 'Fake-IP 设置');
    _dialog(tester, 'Fake-IP 设置');
    expect(find.byType(SurgeSlidingTrack<bool?>), findsOneWidget);
    expect(find.byTooltip('共用设置 · 关闭'), findsOneWidget);
    await _press(tester, '开启');
    await _press(tester, '取消');
    expect(container.read(configOverridesProvider), original);
    await _press(tester, 'Fake-IP 设置');
    await _press(tester, '开启');
    await _press(tester, '保存');
    expect(
      container.read(configOverridesProvider),
      original.setField(mapping, false, scope: _scope),
    );
    await _press(tester, 'Fake-IP 设置');
    await _press(tester, '跟随');
    await _press(tester, '保存');
    expect(container.read(configOverridesProvider), original);
    await _press(tester, 'Fake-IP 设置');
    const label = '重置全部 Fake-IP 设置';
    final reset = find.byTooltip(label);
    final heading = find.text('Fake-IP 设置').last;
    expect(find.text(label), findsNothing);
    expect(find.bySemanticsLabel(label), findsOneWidget);
    expect(tester.getSize(reset).shortestSide, greaterThanOrEqualTo(44));
    expect(tester.getCenter(heading).dx, closeTo(160, 1));
    expect(
      tester.getCenter(reset).dy,
      closeTo(tester.getCenter(heading).dy, 1),
    );
    expect(tester.getRect(reset).overlaps(tester.getRect(heading)), isFalse);
    expect(tester.getCenter(reset).dx, greaterThan(160));
    await _tap(tester, reset);
    expect(container.read(configOverridesProvider).profiles, isEmpty);
    expect(container.read(configOverridesProvider).global, {mapping: true});
  });

  testWidgets('a mapping choice matching its source remains explicit', (
    tester,
  ) async {
    final container = await _mount(
      tester,
      source: const {
        'dns': {'enable': true, 'fake-ip-disable-mapping': false},
      },
      dark: true,
    );
    await _press(tester, 'Fake-IP 设置');
    expect(find.byType(TextFormField), findsNothing);
    final yaml = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(loadYaml(yaml.data!)[mapping], false);
    await _press(tester, '关闭');
    await _press(tester, '共用覆写');
    await _press(tester, 'Fake-IP 设置');
    expect(find.byTooltip('订阅 · 开启'), findsOneWidget);
    expect(find.byTooltip('重置全部 Fake-IP 设置'), findsNothing);
    await _press(tester, '开启');
    await _press(tester, '保存');
    expect(container.read(configOverridesProvider).global, {mapping: false});
    await _press(tester, 'Fake-IP 设置');
    await _press(tester, '关闭');
    await _press(tester, '保存');
    expect(container.read(configOverridesProvider).global, {mapping: true});
    await _press(tester, 'Fake-IP 设置');
    await _press(tester, '跟随');
    await _press(tester, '保存');
    expect(container.read(configOverridesProvider).global, isEmpty);
  });

  testWidgets('following releases only the mapping key from advanced YAML', (
    tester,
  ) async {
    final original = const ConfigOverrides.empty().setYamlPatch(
      _scope,
      'dns:\n  fake-ip-disable-mapping: true\n  fake-ip-ttl: 10\n',
    );
    final container = await _mount(tester, edits: original);
    for (final confirm in [false, true]) {
      await _press(tester, 'Fake-IP 设置');
      await _press(tester, '跟随');
      await _press(tester, '保存');
      _dialog(tester, '解除高级覆写控制');
      await _press(tester, confirm ? '解除高级覆写控制' : '取消');
      final current = container.read(configOverridesProvider);
      if (!confirm) {
        expect(current, original);
      } else {
        expect(current.profiles[_scope]!.patchMap, {
          'dns': {'fake-ip-ttl': 10},
        });
        expect(current.profiles[_scope]!.fields, isEmpty);
      }
    }
  });

  testWidgets('Redir-Host keeps a stale mapping override resettable', (
    tester,
  ) async {
    final container = await _mount(
      tester,
      source: const {
        'dns': {'enable': true, 'enhanced-mode': 'redir-host'},
      },
      edits: const ConfigOverrides.empty().setField(
        mapping,
        true,
        scope: _scope,
      ),
    );
    expect(find.text('仅在 Fake-IP 模式下生效'), findsNothing);
    await _press(tester, 'Fake-IP 设置');
    expect(find.byTooltip('未生效'), findsOneWidget);
    await _press(tester, '跟随');
    await _press(tester, '保存');
    expect(container.read(configOverridesProvider).profiles, isEmpty);
    expect(find.text('Fake-IP 设置'), findsNothing);
  });

  testWidgets('shared Fake-IP validates CIDR and saves its list', (
    tester,
  ) async {
    final container = await _mount(tester);
    await _press(tester, '共用覆写');
    await _press(tester, 'Fake-IP 设置');
    _dialog(tester, 'Fake-IP 设置');
    _externalLabel(tester, 'Fake-IP 网段', find.byType(TextField).first);
    expect(
      tester
          .widget<TextField>(find.byType(TextField).last)
          .decoration!
          .hintText,
      '添加过滤规则',
    );
    await tester.enterText(find.byType(TextFormField), 'not-a-range');
    await _press(tester, '保存');
    expect(find.textContaining('请输入 IPv4 网段'), findsOneWidget);
    _externalLabel(tester, 'Fake-IP 网段', find.byType(TextField).first);
    await tester.enterText(find.byType(TextFormField), '198.19.0.1/16');
    await tester.enterText(find.byType(TextField).last, '*.home');
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    expect(find.text('保存').hitTestable(), findsOneWidget);
    await _press(tester, '保存');
    expect(container.read(configOverridesProvider).global, {
      'dns.fake-ip-range': '198.19.0.1/16',
      'dns.fake-ip-filter': ['*.home'],
    });
  });

  testWidgets('shared addresses reject credentials and explain basic DNS', (
    tester,
  ) async {
    final container = await _mount(tester);
    await _press(tester, '共用覆写');
    await _press(tester, '基础 DNS');
    expect(find.text('仅用于解析上方加密 DNS 域名的纯 IP 服务器'), findsNothing);
    await _press(tester, '取消');
    await _press(tester, '节点域名 DNS');
    await tester.enterText(
      find.byType(TextField),
      'https://resolver.example/dns-query?token=private',
    );
    await _press(tester, '保存');
    expect(find.text('含个人路径、参数或认证信息的 DNS 仅支持在当前订阅中设置'), findsOneWidget);
    expect(container.read(configOverridesProvider).global, isEmpty);
  });

  testWidgets('no subscription never shows synthetic defaults', (tester) async {
    await _mount(tester, selected: false);
    expect(find.text('开启订阅覆写'), findsNothing);
    expect(find.text('追加系统 DNS'), findsOneWidget);
    expect(find.text('通用设置'), findsOneWidget);
    expect(find.text('本机设置'), findsNothing);
    expect(find.text('订阅配置'), findsNothing);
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
      expect(find.text('追加系统 DNS'), findsOneWidget);
      expect(find.text('通用设置'), findsOneWidget);
      expect(find.text('本机设置'), findsNothing);
      final before = container.read(networkSettingProvider).appendSystemDns;
      await tester.ensureVisible(_switch('追加系统 DNS'));
      await tester.pumpAndSettle();
      await _tap(tester, _switch('追加系统 DNS'));
      expect(container.read(networkSettingProvider).appendSystemDns, !before);
      expect(
        container.read(configOverridesProvider),
        const ConfigOverrides.empty(),
      );
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
