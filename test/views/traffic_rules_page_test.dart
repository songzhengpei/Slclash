import 'package:fl_clash/state.dart';
import 'dart:convert';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/views/config/config_dialogs.dart';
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

class _Profiles extends Profiles {
  @override
  List<Profile> build() => [];
  @override
  void put(Profile profile) => state = [profile];
}

void main() {
  testWidgets('mode transition never interpolates the surface through black', (
    tester,
  ) async {
    await mountConfigPage(
      tester,
      const TrafficRulesPage(),
      source: _complete,
      profiles: _Profiles.new,
    );
    final control = find.byType(SurgeSegmentedControl<String>);
    final track = find.byType(SurgeSlidingTrack<String>);
    expect(track, findsOneWidget);
    final title = find.text('代理模式');
    expect(
      tester.getTopLeft(control).dy - tester.getBottomLeft(title).dy,
      lessThanOrEqualTo(16),
    );
    expect(
      tester
          .widget<SurgeSegmentedControl<String>>(control)
          .items
          .map((i) => i.label),
      ['规则', '直连', '全局'],
    );
    final mask = find.descendant(of: track, matching: find.byType(ClipRRect));
    final thumb = find.descendant(
      of: mask,
      matching: find.byType(DecoratedBox),
    );
    final start = tester.getCenter(thumb).dx;
    final end = tester.getCenter(find.text('直连')).dx;
    await tester.tap(find.text('直连'));
    await tester.pump();
    var sawTransition = false;
    for (var frame = 0; frame < 16; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final box =
          tester.widget<DecoratedBox>(thumb).decoration as BoxDecoration;
      expect(box.color, Colors.white);
      expect(box.border, isNull);
      final x = tester.getCenter(thumb).dx;
      if (x > start && x < end) sawTransition = true;
    }
    expect(sawTransition, isTrue);
    expect(tester.getCenter(thumb).dx, closeTo(end, .01));
    await tester.pumpAndSettle();
  });

  testWidgets(
    'both scopes follow inherited mode after restoring the original',
    (tester) async {
      final c = await mountConfigPage(
        tester,
        const TrafficRulesPage(),
        source: _complete,
        profiles: _Profiles.new,
      );
      final sub = c.listen(effectiveModeProvider, (_, _) {});
      addTearDown(sub.close);
      void check(Mode mode) {
        expect(c.read(effectiveModeProvider), mode);
        expect(
          tester
              .widget<SurgeSegmentedControl<String>>(
                find.byType(SurgeSegmentedControl<String>),
              )
              .value,
          mode.name,
        );
      }

      check(Mode.rule);
      final selector = find.byType(SurgeSegmentedControl<String>);
      final initial = tester.getRect(selector);
      final row = tester.element(find.text('生效分流规则'));
      for (final all in [false, true]) {
        if (all) await _tap(tester, '共用覆写');
        expect(find.text('生效分流规则'), all ? findsNothing : findsOneWidget);
        final before = c.read(checkIpNumProvider);
        await _tap(tester, '全局');
        check(Mode.global);
        if (!all) {
          expect(tester.getRect(selector), initial);
          expect(tester.element(find.text('生效分流规则')), same(row));
          expect(c.read(checkIpNumProvider), before + 1);
          expect(c.read(profilesProvider).single.currentGroupName, 'GLOBAL');
        }
        expect(find.text('共用设置'), findsOneWidget);
        await _tap(tester, '直连');
        check(Mode.direct);
        await _tap(tester, '规则');
        check(Mode.rule);
        expect(find.text('清除覆写'), findsNothing);
        expect(find.text('共用设置'), findsNothing);
        expect(c.read(configOverridesProvider), const ConfigOverrides.empty());
        expect(find.text('清空覆写'), findsNothing);
      }
      await _tap(tester, '直连');
      globalState.navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      check(Mode.direct);
      expect(c.read(configOverridesProvider).profiles, isEmpty);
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
    expect(find.text('共用设置'), findsNothing);
    expect(find.text('清除覆写'), findsNothing);
  });

  testWidgets(
    'explicit profile mode wins over legacy fallback, shared edits do not erase local mode',
    (tester) async {
      final c = await mountConfigPage(
        tester,
        const TrafficRulesPage(),
        source: const {'mode': 'direct'},
        edits: const ConfigOverrides.empty().setField(
          'mode',
          'rule',
          scope: _scope,
        ),
      );
      expect(c.read(effectiveModeProvider), Mode.rule);
      await _tap(tester, '共用覆写');
      await _tap(tester, '全局');
      expect(c.read(effectiveModeProvider), Mode.rule);
      globalState.navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      await _tap(tester, '恢复原值');
      expect(c.read(effectiveModeProvider), Mode.global);
      expect(c.read(configOverridesProvider).profiles, isEmpty);
    },
  );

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
      final ip = c.read(checkIpNumProvider);
      await c.read(setupActionProvider.notifier).changeMode(Mode.global);
      expect(c.read(effectiveModeProvider), Mode.global);
      expect(c.read(checkIpNumProvider), ip + 1);
      expect(c.read(profilesProvider).single.currentGroupName, 'GLOBAL');
      await tester.pumpAndSettle();
      expect(changes, [
        initial.clearField('mode', scope: _scope).setField('mode', 'global'),
      ]);
      expect(c.read(patchClashConfigProvider).mode, Mode.rule);
      expect(find.text('共用设置'), findsOneWidget);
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

  testWidgets(
    'dashboard handles a conflicting advanced mode without deleting other YAML',
    (tester) async {
      final c = await mountConfigPage(
        tester,
        const TrafficRulesPage(),
        source: _complete,
        edits: const ConfigOverrides.empty()
            .setField('mode', 'global')
            .setYamlPatch(_scope, 'mode: direct\n# retained\nipv6: true\n'),
      );
      expect(c.read(effectiveModeProvider), Mode.direct);
      await c.read(setupActionProvider.notifier).changeMode(Mode.rule);
      await tester.pumpAndSettle();
      final edits = c.read(configOverridesProvider);
      expect(edits.profiles[_scope]!.yamlPatch, contains('# retained'));
      expect(
        synthesizeEffectiveConfig(
          source: _complete,
          scopeKey: _scope,
          overrides: edits,
        ).resolved,
        containsPair('mode', 'rule'),
      );
      expect(c.read(effectiveModeProvider), Mode.rule);
      expect(find.text('共用设置'), findsNothing);
      expect(edits.global.containsKey('mode'), isFalse);
    },
  );

  testWidgets('no subscription edits only shared mode', (tester) async {
    final c = await mountConfigPage(
      tester,
      const TrafficRulesPage(),
      selected: false,
    );
    for (final title in ['YAML', '规则集', _guide, '开启订阅覆写']) {
      expect(find.text(title), findsNothing);
    }
    await _tap(tester, '全局');
    expect(c.read(configOverridesProvider).global, {'mode': 'global'});
    await _tap(tester, '清除覆写');
    expect(c.read(configOverridesProvider).global, isEmpty);
    c
        .read(patchClashConfigProvider.notifier)
        .update((p) => p.copyWith(mode: Mode.direct));
    await tester.pumpAndSettle();
    expect(c.read(effectiveModeProvider), Mode.rule);
    expect(
      tester
          .widget<SurgeSegmentedControl<String>>(
            find.byType(SurgeSegmentedControl<String>),
          )
          .value,
      'rule',
    );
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
      await _tap(tester, '共用覆写');
      expect(find.text(_guide), findsNothing);
      globalState.navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      await _tap(tester, '直连');
      expect(find.text(_guide), findsNothing);
      await _tap(tester, '规则');
      expect(find.text('清除覆写'), findsNothing);
      expect(find.text('添加默认出口'), findsNothing);
      await _tap(tester, '开启订阅覆写');
      await _tap(tester, '添加默认出口');
      expect(find.byType(CommonDialog), findsOneWidget);
      expect(find.byType(ConfigOptionDialog<String>), findsOneWidget);
      expect(find.text('DIRECT'), findsOneWidget);
      await _tap(tester, '自动选择');
      expect(find.text(_guide), findsNothing);
      expect(find.text('1 条'), findsOneWidget);
      expect(find.text('已修改'), findsOneWidget);
      final edits = c.read(configOverridesProvider);
      expect(edits.global, isEmpty);
      expect(edits.profiles[_scope]!.fields, {
        'rules': ['MATCH,自动选择'],
      });
      expect(_minimal['rules'], isEmpty);
      await tester.longPress(find.text('生效分流规则'));
      await tester.pumpAndSettle();
      expect(find.text(_guide), findsOneWidget);
      expect(c.read(configOverridesProvider).profiles, isEmpty);
    },
  );

  testWidgets(
    'no groups offers PROXY and DIRECT and clear is limited to routing',
    (tester) async {
      final initial = const ConfigOverrides.empty().setField(
        'ipv6',
        true,
        scope: _scope,
      );
      final c = await mountConfigPage(
        tester,
        const TrafficRulesPage(),
        edits: initial,
      );
      expect(find.text('添加默认出口'), findsNothing);
      await _tap(tester, '开启订阅覆写');
      await _tap(tester, '添加默认出口');
      expect(find.text('PROXY'), findsOneWidget);
      await _tap(tester, 'DIRECT');
      expect(find.text('MATCH,DIRECT'), findsNothing);
      await _tap(tester, '开启订阅覆写');
      await _tap(tester, '关闭覆写');
      expect(c.read(configOverridesProvider), initial);
      expect(find.text(_guide), findsOneWidget);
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
      await _tap(tester, 'YAML');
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
      expect(find.text('MATCH,DIRECT'), findsNothing);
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
      await tester.enterText(find.byType(TextField), 'DIRECT');
      await tester.pumpAndSettle();
      expect(find.text('2 条规则'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'the YAML summary stops at 50 but the last rule remains searchable',
    (tester) async {
      final rules = List.generate(5000, (i) => 'DOMAIN,example-$i.net,DIRECT');
      await mountConfigPage(
        tester,
        const TrafficRulesPage(),
        source: {'rules': rules},
      );
      await _tap(tester, 'YAML');
      final summary = tester
          .widget<ConfigYamlDialog>(find.byType(ConfigYamlDialog))
          .yaml;
      expect(loadYaml(summary)['rules'], orderedEquals(rules.take(50)));
      await _tap(tester, '关闭');
      await _tap(tester, '生效分流规则');
      expect(find.text(rules.last), findsNothing);
      await tester.enterText(find.byType(TextField), '4999.net');
      await tester.pumpAndSettle();
      expect(find.text('5000'), findsOneWidget);
      expect(find.text(rules.last), findsOneWidget);
    },
  );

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
