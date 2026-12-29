import 'dart:convert';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/views/config/config_dialogs.dart';
import 'package:fl_clash/views/config/config_hierarchy.dart';
import 'package:fl_clash/views/config/traffic_rules_page.dart';
import 'package:fl_clash/views/config/traffic_rules_views.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

import 'config_page_harness.dart';

const _scope = configTestScope;
const _guide = '当前订阅没有分流规则';
const _minimal = {
  'mode': 'rule',
  'rules': <String>[],
  'proxy-groups': [
    {'name': '自动选择'},
    {'name': '备用线路'},
  ],
};
const _complete = {
  'mode': 'rule',
  'rules': ['DOMAIN,example.org,DIRECT', 'RULE-SET,media,自动选择', 'MATCH,DIRECT'],
  'rule-providers': {
    'media': {
      'type': 'http',
      'behavior': 'domain',
      'url':
          'https://admin:password@cdn.example.org:8443/private?token=secret#frag',
      'header': {'Authorization': 'Bearer sensitive'},
    },
    'private-ip': {
      'type': 'file',
      'behavior': 'ipcidr',
      'path': 'folder/internal',
    },
    'local': {
      'type': 'inline',
      'behavior': 'classical',
      'payload': ['sensitive'],
    },
  },
};

Future<void> _tap(WidgetTester tester, String text) async {
  final target = find.text(text).last;
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  expect(find.byType(SnackBar), findsNothing);
  expect(find.byType(BottomSheet), findsNothing);
}

Future<void> _toggleEdit(WidgetTester tester) async {
  await tester.tap(find.byTooltip('编辑此订阅配置'));
  await tester.pumpAndSettle();
}

class _Profiles extends Profiles {
  @override
  List<Profile> build() => [];
  @override
  void put(Profile profile) => state = [profile];
}

void main() {
  testWidgets(
    'global mode card stays anchored, removes shared button and uses YAML icon',
    (tester) async {
      final c = await mountConfigPage(
        tester,
        const TrafficRulesPage(),
        source: _complete,
        profiles: _Profiles.new,
      );
      expect(find.text('全局代理模式'), findsOneWidget);
      expect(find.text('订阅分流规则'), findsOneWidget);
      expect(find.text('仅当前订阅 · 日常线路'), findsOneWidget);
      expect(find.byType(ProfileEditToggle), findsNothing);
      expect(find.text('共用覆写'), findsNothing);
      expect(find.text('YAML'), findsNothing);
      expect(find.byTooltip('查看生效 YAML'), findsOneWidget);

      final control = find.byType(SurgeSegmentedControl<String>);
      final initial = tester.getRect(control);
      final row = tester.element(find.text('生效分流规则'));
      await _tap(tester, '全局');
      expect(c.read(effectiveModeProvider), Mode.global);
      expect(tester.getRect(control), initial);
      expect(tester.element(find.text('生效分流规则')), same(row));
      expect(find.text('共用设置'), findsOneWidget);
      await _tap(tester, '直连');
      expect(c.read(effectiveModeProvider), Mode.direct);
      await _tap(tester, '规则');
      expect(c.read(effectiveModeProvider), Mode.rule);
      expect(c.read(configOverridesProvider), const ConfigOverrides.empty());
    },
  );

  testWidgets('a direct source sheds the shared override on return', (
    tester,
  ) async {
    final c = await mountConfigPage(
      tester,
      const TrafficRulesPage(),
      source: const {'mode': 'DIRECT'},
      profiles: _Profiles.new,
    );
    expect(c.read(effectiveModeProvider), Mode.direct);
    await _tap(tester, '规则');
    expect(c.read(configOverridesProvider).global['mode'], 'rule');
    await _tap(tester, '直连');
    expect(c.read(configOverridesProvider).global, isEmpty);
    expect(c.read(effectiveModeProvider), Mode.direct);
  });

  testWidgets(
    'dashboard atomically changes shared mode and only removes active conflicts',
    (tester) async {
      final initial = const ConfigOverrides.empty()
          .setField('mode', 'global', scope: '9:old')
          .setField('mode', 'direct', scope: '10:other')
          .setField('mode', 'direct', scope: _scope)
          .setField('ipv6', true, scope: _scope);
      final c = await mountConfigPage(
        tester,
        const TrafficRulesPage(),
        source: _complete,
        edits: initial,
        profiles: _Profiles.new,
      );
      final changes = <ConfigOverrides>[];
      final listener = c.listen(
        configOverridesProvider,
        (_, next) => changes.add(next),
      );
      addTearDown(listener.close);
      expect(c.read(effectiveModeProvider), Mode.direct);
      await c.read(setupActionProvider.notifier).changeMode(Mode.global);
      expect(c.read(effectiveModeProvider), Mode.global);
      await tester.pumpAndSettle();
      expect(changes, [
        initial.clearField('mode', scope: _scope).setField('mode', 'global'),
      ]);
      final stored = ConfigOverrides.fromJson(
        jsonDecode(jsonEncode(changes.single)),
      );
      final restored = synthesizeEffectiveConfig(
        source: _complete,
        scopeKey: _scope,
        overrides: stored,
      );
      expect(restored.resolved['mode'], 'global');
      expect(loadYaml(restored.yaml)['mode'], 'global');
    },
  );

  testWidgets('no subscription edits only global mode', (tester) async {
    final c = await mountConfigPage(
      tester,
      const TrafficRulesPage(),
      selected: false,
    );
    expect(find.text('订阅分流规则'), findsNothing);
    expect(find.byTooltip('查看生效 YAML'), findsNothing);
    await _tap(tester, '全局');
    expect(c.read(configOverridesProvider).global, {'mode': 'global'});
    await _tap(tester, '清除覆写');
    expect(c.read(configOverridesProvider).global, isEmpty);
  });

  testWidgets(
    'minimal guide writes just one reversible profile rule and never mutates source',
    (tester) async {
      final c = await mountConfigPage(
        tester,
        const TrafficRulesPage(),
        source: _minimal,
      );
      expect(find.text(_guide), findsOneWidget);
      expect(find.text('添加默认出口'), findsNothing);
      await _toggleEdit(tester);
      await _tap(tester, '添加默认出口');
      expect(find.byType(CommonDialog), findsOneWidget);
      expect(find.byType(ConfigOptionDialog<String>), findsOneWidget);
      await _tap(tester, '自动选择');
      expect(find.text(_guide), findsNothing);
      expect(find.text('1 条'), findsOneWidget);
      final edits = c.read(configOverridesProvider);
      expect(edits.global, isEmpty);
      expect(edits.profiles[_scope]!.fields, {
        'rules': ['MATCH,自动选择'],
      });
      expect(_minimal['rules'], isEmpty);
      await tester.tap(find.byTooltip('恢复订阅默认'));
      await tester.pumpAndSettle();
      expect(find.text(_guide), findsOneWidget);
      expect(c.read(configOverridesProvider).profiles, isEmpty);
    },
  );

  for (final dark in [false, true]) {
    testWidgets('320dp redacted rule sets and searchable rules, dark=$dark', (
      tester,
    ) async {
      await mountConfigPage(
        tester,
        const TrafficRulesPage(),
        source: _complete,
        width: 320,
        dark: dark,
      );
      expect(find.text(_guide), findsNothing);
      expect(find.text('3 条'), findsOneWidget);
      expect(find.text('3 个'), findsOneWidget);
      const secret = [
        'admin',
        'password',
        '8443',
        '/private',
        'token',
        'secret',
        'frag',
        'sensitive',
        'folder/internal',
      ];
      await _tap(tester, '规则集');
      expect(find.byType(CommonDialog), findsOneWidget);
      for (final label in [
        'http · domain',
        'file · ipcidr',
        'inline · classical',
        'https://cdn.example.org',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      for (final item in secret) {
        expect(find.textContaining(item, findRichText: true), findsNothing);
      }
      await _tap(tester, '关闭');
      await tester.tap(find.byTooltip('查看生效 YAML'));
      await tester.pumpAndSettle();
      final yaml = tester
          .widget<ConfigYamlDialog>(find.byType(ConfigYamlDialog))
          .yaml;
      expect(
        loadYaml(yaml).keys,
        unorderedEquals(['rules', 'mode', 'rule-providers']),
      );
      expect(yaml, contains('https://cdn.example.org'));
      for (final item in secret) {
        expect(yaml, isNot(contains(item)));
      }
      await _tap(tester, '关闭');
      await _tap(tester, '生效分流规则');
      expect(find.byType(EffectiveRulesPage), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'MeDiA');
      await tester.pumpAndSettle();
      expect(find.text('2'), findsOneWidget);
      expect(find.text('RULE-SET,media,自动选择'), findsOneWidget);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = call.arguments['text'];
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.tap(find.byTooltip('复制规则'));
      await tester.pumpAndSettle();
      expect(copied, 'RULE-SET,media,自动选择');
      expect(tester.takeException(), isNull);
    });
  }

  test(
    'only the three modes and local non-empty rule strings can be stored',
    () {
      const empty = ConfigOverrides.empty();
      for (final bad in ['other', 1, true]) {
        expect(empty.setField('mode', bad), empty);
        expect(empty.setField('mode', bad, scope: _scope), empty);
      }
      for (final bad in [
        'MATCH,DIRECT',
        [1],
        [' '],
      ]) {
        expect(empty.setField('rules', bad, scope: _scope), empty);
      }
      expect(globalAllowedKeys, isNot(contains('rules')));
      expect(empty.setField('rules', ['MATCH,DIRECT']), empty);
      expect(
        ConfigOverrides.fromJson({
          'global': {
            'mode': 'other',
            'rules': ['MATCH,DIRECT'],
          },
        }),
        empty,
      );
    },
  );
}
