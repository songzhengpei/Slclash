import 'dart:convert';

import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/runtime_editor.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/runtime_schema.dart';
import 'package:fl_clash/services/mihomo_config/source_config.dart';
import 'package:fl_clash/views/config/runtime_field_spec.dart';
import 'package:fl_clash/views/config/runtime_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'tools_settings_test.dart' show mountTools;

Future<RuntimeDraft> _mount(
  WidgetTester tester,
  Document extra, {
  bool dark = false,
  bool blue = false,
}) async {
  final data = <String, dynamic>{
    'mixed-port': 7890,
    'ipv6': true,
    'vendor': {
      'empty': null,
      'flags': [false, 0, ''],
    },
    ...extra,
  };
  final doc = RuntimeDocument(
    RuntimeInput((source: data, normalized: data), {}, '1/sample'),
    data,
    data,
    {},
    false,
    false,
  );
  final draft = RuntimeDraft(
    doc,
    const Config(currentProfileId: 1, themeProps: ThemeProps()),
  );
  await mountTools(
    tester,
    dark: dark,
    blue: blue,
    width: dark ? 320 : 384,
    scale: dark ? 1.3 : 1,
    page: RuntimeView(preview: RuntimeInspection(draft)),
  );
  return draft;
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester, String key, String title) async {
  await tester.enterText(find.byType(TextField), key);
  await tester.pumpAndSettle();
  final result = find.byKey(
    ValueKey('runtime-field-${jsonEncode(key.split('.'))}'),
  );
  await _tap(
    tester,
    result.evaluate().isNotEmpty ? result : find.text(title).last,
  );
}

Future<void> _apply(WidgetTester tester) => _tap(tester, find.text('确定'));
Finder get _input => find.descendant(
  of: find.byType(AlertDialog),
  matching: find.byType(TextField),
);

void main() {
  test(
    'pinned protocols include embedded options and distinct nested types',
    () {
      expect(runtimeProtocolFields['proxies/*'], hasLength(28));
      expect(runtimeProtocolFields['listeners/*'], hasLength(20));
      expect(runtimeProtocolFields['proxy-groups/*'], hasLength(4));
      expect(runtimeProtocolFields['proxy-groups/*'], isNot(contains('relay')));
      expect(runtimeRuleTypes, hasLength(37));
      expect(runtimeSchema['proxies/*'], isNot(contains('brutal-opts')));
      expect(runtimeSchema['proxies/*/smux']!['brutal-opts'], 'map');
      expect(runtimeSchema['tunnels/*']!['network'], 'list');
      for (final root in ['proxies', 'listeners', 'proxy-groups']) {
        for (final e in runtimeProtocolFields['$root/*']!.entries) {
          final data = <String, dynamic>{
            root: [
              {'type': e.key},
            ],
          };
          final path = [root, '0'];
          final options = runtimeFieldsFor(data, path);
          expect(options.keys, containsAll(['type', 'name']), reason: e.key);
          expect(
            RuntimeFieldSpec(data, [...path, 'type']).choices,
            contains(e.key),
          );
          for (final field in options.entries) {
            final spec = RuntimeFieldSpec(data, [...path, field.key]);
            expect(
              spec.schema,
              field.value,
              reason: '$root ${e.key} ${field.key}',
            );
          }
        }
      }
    },
  );

  test('provider names and domain keys stay atomic through nested arrays', () {
    const key = 'edge/a.b';
    final data = <String, dynamic>{
      'proxy-providers': {
        key: {
          'payload': [
            {'type': 'vless'},
            {'type': 'ss', 'plugin': 'obfs'},
          ],
        },
      },
      'listeners': [
        {'type': 'mixed', 'users': []},
        {'type': 'tuic', 'users': {}},
        {'type': 'vless', 'users': []},
      ],
    };
    const payload = ['proxy-providers', key, 'payload'];
    expect(RuntimeFieldSpec(data, [...payload, '0']).schema, 'map');
    final vless = runtimeFieldsFor(data, [...payload, '0']);
    expect(vless, contains('ws-opts'));
    expect(vless, isNot(contains('plugin-opts')));
    expect(
      runtimeFieldsFor(data, [...payload, '1', 'plugin-opts']).keys,
      unorderedEquals(['mode', 'host']),
    );
    expect(
      RuntimeFieldSpec(data, ['listeners', '0', 'users', '0']).schema,
      'map',
    );
    expect(
      RuntimeFieldSpec(data, ['listeners', '1', 'users', 'id']).schema,
      'string',
    );
    expect(
      runtimeFieldsFor(data, ['listeners', '2', 'users', '0']),
      contains('uuid'),
    );
    expect(
      runtimeFieldsFor(data, ['listeners', '2', 'users', '0']),
      isNot(contains('password')),
    );
    expect(
      RuntimeFieldSpec(data, [
        'proxy-providers',
        key,
        'header',
        'X-Extra',
      ]).schema,
      'list',
    );
    expect(
      RuntimeFieldSpec(data, [
        'proxy-providers',
        key,
        'header',
        'X-Extra',
        '0',
      ]).schema,
      'string',
    );
    expect(
      RuntimeFieldSpec(data, [
        'dns',
        'nameserver-policy',
        'geosite:a/b',
        '1',
      ]).resolver,
      isTrue,
    );
    expect(RuntimeFieldSpec(data, ['sub-rules', key, '1']).rule, isTrue);
    expect(RuntimeFieldSpec(data, ['tun', 'include-uid', '1']).schema, 'int');
    expect(RuntimeFieldSpec(data, ['dns/ipv6']).schema, isNull);
    expect(
      RuntimeFieldSpec(data, ['proxy-providers', key, 'interval']).unit,
      's',
    );
    expect(RuntimeFieldSpec(data, ['ntp', 'interval']).unit, 'min');
    expect(RuntimeFieldSpec(data, ['geo-update-interval']).unit, 'h');
    expect(RuntimeFieldSpec(data, ['dns', 'ipv6-timeout']).unit, 'ms');
  });

  test('rule payloads with commas retain their target and flags', () {
    final logical = splitRuntimeRule(
      'AND,((NETWORK,TCP),(DST-PORT,53)),REJECT',
    );
    expect(logical.match, '((NETWORK,TCP),(DST-PORT,53))');
    expect(logical.target, 'REJECT');
    expect(splitRuntimeRule('DOMAIN-REGEX,a{1,4},DIRECT').match, 'a{1,4}');
    expect(
      splitRuntimeRule('IP-CIDR,192.0.2.0/24,REJECT,no-resolve').flags,
      'no-resolve',
    );
    expect(splitRuntimeRule('MATCH,DIRECT').target, 'DIRECT');
    expect(validRuntimeRanges('1/2-65535'), isTrue);
    for (final raw in ['2-1', '1-65536', '443/0', '8080-', '-1', 'x', '']) {
      expect(validRuntimeRanges(raw), isFalse, reason: raw);
    }
    expect(validRuntimeCidr('2001:db8::/64', version: 6), isTrue);
    expect(validRuntimeCidr('192.0.2.0/33'), isFalse);
  });

  for (final dark in [false, true]) {
    testWidgets(
      'port and duration reject invalid values and preserve zero, dark=$dark',
      (tester) async {
        final draft = await _mount(
          tester,
          {
            'dns': {'ipv6-timeout': 80},
          },
          dark: dark,
          blue: true,
        );
        await _open(tester, 'mixed-port', '混合端口');
        await tester.enterText(_input, '65536');
        await _apply(tester);
        expect(find.text('端口范围为 0 至 65535'), findsOneWidget);
        expect(draft.dirty, isFalse);
        await tester.enterText(_input, '0');
        await _apply(tester);
        expect(draft.values['mixed-port'], 0);
        await _open(tester, 'dns.ipv6-timeout', 'IPv6 超时');
        expect(find.text('毫秒'), findsOneWidget);
        await tester.enterText(_input, '-2');
        await _apply(tester);
        expect(find.text('时间不能小于零'), findsOneWidget);
        await tester.enterText(_input, '120');
        await _apply(tester);
        expect(draft.values['dns']['ipv6-timeout'], 120);
        expect(draft.values['vendor'], draft.initial['vendor']);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'listener creation selects protocol before editing a port range',
    (tester) async {
      final draft = await _mount(tester, {'listeners': []}, dark: true);
      await _open(tester, 'listeners', '自定义监听');
      await _tap(tester, find.byTooltip('添加字段'));
      await tester.enterText(_input, 'local');
      await _tap(tester, find.byType(DropdownButton<String>));
      await _tap(tester, find.text('socks').last);
      await _apply(tester);
      expect(draft.values['listeners'], [
        {'name': 'local', 'type': 'socks'},
      ]);
      await _open(tester, 'listeners.0.port', '端口');
      await tester.enterText(_input, '9000-8000');
      await _apply(tester);
      expect(find.textContaining('端口范围无效'), findsOneWidget);
      await tester.enterText(_input, '8081/9000-9001');
      await _apply(tester);
      expect(draft.values['listeners'][0]['port'], '8081/9000-9001');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'rule controls update a nested predicate without rewriting other rules',
    (tester) async {
      const initial = 'AND,((NETWORK,TCP),(DST-PORT,53)),REJECT';
      final draft = await _mount(tester, {
        'rules': [initial, 'MATCH,DIRECT'],
      }, dark: true);
      await _open(tester, 'rules.0', initial);
      expect(_input, findsNWidgets(2));
      await tester.enterText(_input.last, 'DIRECT');
      await _apply(tester);
      expect(draft.values['rules'], [
        'AND,((NETWORK,TCP),(DST-PORT,53)),DIRECT',
        'MATCH,DIRECT',
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('DNS policy controls share the YAML draft in both directions', (
    tester,
  ) async {
    const domain = 'geosite:sample';
    final draft = await _mount(tester, {
      'dns': {
        'nameserver-policy': {domain: 'tls://192.0.2.1#h3=true'},
      },
    });
    await _open(tester, 'dns.nameserver-policy.$domain', domain);
    await tester.enterText(_input, '192.0.2.2#h3=true');
    await _apply(tester);
    expect(
      draft.values['dns']['nameserver-policy'][domain],
      'tls://192.0.2.2#h3=true',
    );
    await _tap(tester, find.byTooltip('更多设置'));
    await _tap(tester, find.text('查看或编辑 YAML'));
    await _tap(tester, find.text('编辑设置'));
    await _tap(tester, find.text('继续'));
    final editor = tester.widget<EditorPage>(find.byType(EditorPage));
    final data = parseMihomoSourceConfig(editor.content!);
    expect(data, draft.values);
    data['dns']['ipv6-timeout'] = 45;
    editor.onSave!(
      tester.element(find.byType(EditorPage)),
      '',
      jsonEncode(data),
    );
    await tester.pumpAndSettle();
    await _open(tester, 'dns.ipv6-timeout', 'IPv6 超时');
    expect(tester.widget<TextField>(_input).controller!.text, '45');
    await tester.enterText(_input, '77');
    await _tap(tester, find.text('取消').last);
    expect(draft.values, data);
    expect(draft.values['vendor'], draft.initial['vendor']);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'exact path precedes longer names and missing ancestors are created on apply only',
    (tester) async {
      final draft = await _mount(tester, {
        'dns': {'ipv6-timeout': 42, 'ipv6': true},
      });
      await tester.enterText(find.byType(TextField), 'dns.ipv6');
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('DNS IPv6')).dy,
        lessThan(tester.getTopLeft(find.text('IPv6 超时')).dy),
      );
      await _open(tester, 'ntp.interval', '校时间隔');
      await tester.enterText(_input, '10');
      await _tap(tester, find.text('取消').last);
      expect(draft.values.containsKey('ntp'), isFalse);
      await _open(tester, 'ntp.interval', '校时间隔');
      await tester.enterText(_input, '5');
      await _apply(tester);
      expect(draft.values['ntp'], {'interval': 5});
    },
  );

  testWidgets('sniffer dynamic key, nested list and add use typed fields', (
    tester,
  ) async {
    final draft = await _mount(tester, {
      'sniffer': {'sniff': {}},
    });
    await _open(tester, 'sniffer.sniff', '嗅探协议');
    await _tap(tester, find.byTooltip('添加字段'));
    await _tap(tester, find.text('TLS'));
    await _apply(tester);
    await _tap(tester, find.text('端口范围'));
    await _apply(tester);
    await _tap(tester, find.byTooltip('添加字段'));
    await tester.enterText(_input, '8443-8445');
    await _apply(tester);
    expect(draft.values['sniffer']['sniff']['TLS'], {
      'ports': ['8443-8445'],
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'dynamic user identifiers and credentials stay out of rows and detail paths',
    (tester) async {
      await _mount(tester, {
        'listeners': [
          {
            'name': 'local',
            'type': 'tuic',
            'users': {'id-sentinel': 'password-sentinel'},
          },
        ],
      });
      await _open(tester, 'listeners.0.users', '用户');
      expect(find.textContaining('id-sentinel'), findsNothing);
      expect(find.textContaining('password-sentinel'), findsNothing);
      await _tap(tester, find.text('#1'));
      expect(find.textContaining('id-sentinel'), findsNothing);
      expect(tester.widget<TextField>(_input).obscureText, isTrue);
    },
  );

  test('every generated row and list item maps to the intended path', () {
    for (final entry in runtimeSchema.entries) {
      final p = entry.key.isEmpty
          ? <String>[]
          : entry.key
                .split('/')
                .map((part) => part == '*' ? 'a.b/edge' : part)
                .toList();
      expect(runtimePattern(p), entry.key, reason: entry.key);
      for (final key in entry.value.keys) {
        expect(
          runtimePattern([...p, key]),
          entry.key.isEmpty ? key : '${entry.key}/$key',
          reason: '${entry.key}/$key',
        );
      }
    }
    for (final path in runtimeTimeUnits.keys) {
      final parts = path.split('/');
      final key = parts.removeLast();
      expect(
        runtimeSchema[parts.join('/')]?[key],
        isIn(['int', 'any']),
        reason: path,
      );
    }
    for (final path in runtimeItemTypes.keys) {
      final p = path
          .split('/')
          .map((part) => part == '*' ? 'a.b/edge' : part)
          .toList();
      expect(
        runtimePattern([...p, '0']),
        path == 'proxy-providers/*/payload' ? 'proxies/*' : '$path/*',
      );
    }
  });

  testWidgets(
    'unit selection converts once and overflow is rejected before drafting',
    (tester) async {
      final draft = await _mount(tester, {
        'dns': {'ipv6-timeout': 20},
      });
      await _open(tester, 'dns.ipv6-timeout', 'IPv6 超时');
      await _tap(tester, find.byType(DropdownButton<String>));
      await _tap(tester, find.text('s').last);
      await tester.enterText(_input, '9223372037');
      await _apply(tester);
      expect(find.text('时间超出范围'), findsOneWidget);
      expect(draft.dirty, isFalse);
      await tester.enterText(_input, '2');
      await _apply(tester);
      expect(draft.values['dns']['ipv6-timeout'], 2000);
      await _open(tester, 'dns.ipv6-timeout', 'IPv6 超时');
      expect(tester.widget<TextField>(_input).controller!.text, '2000');
    },
  );

  testWidgets(
    'numeric booleans and quoted ports survive an unchanged protocol form',
    (tester) async {
      final draft = await _mount(tester, {
        'proxies': [
          {
            'name': 'edge',
            'type': 'socks5',
            'server': '192.0.2.1',
            'port': '443',
            'udp': 1,
            'vendor': {'future': 1},
          },
        ],
      });
      await _open(tester, 'proxies.0.udp', 'UDP');
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      await _apply(tester);
      await _open(tester, 'proxies.0.port', '端口');
      await _apply(tester);
      expect(draft.values, draft.initial);
      await _open(tester, 'proxies.0.udp', 'UDP');
      await _tap(tester, find.byType(Switch));
      await _apply(tester);
      expect(draft.values['proxies'][0]['udp'], isFalse);
      expect(draft.values['proxies'][0]['vendor'], {'future': 1});
    },
  );

  testWidgets('classical providers skip the target and preserve regex commas', (
    tester,
  ) async {
    const raw = 'DOMAIN-REGEX,a{1,4}';
    final draft = await _mount(tester, {
      'rule-providers': {
        'sample': {
          'type': 'inline',
          'behavior': 'classical',
          'payload': [raw],
        },
      },
    });
    await _open(tester, 'rule-providers.sample.payload.0', raw);
    expect(_input, findsOneWidget);
    expect(tester.widget<TextField>(_input).controller!.text, 'a{1,4}');
    await tester.enterText(_input, 'b{1,5}');
    await _apply(tester);
    expect(draft.values['rule-providers']['sample']['payload'], [
      'DOMAIN-REGEX,b{1,5}',
    ]);
  });

  test('DNS filter rule target and TUN ranges use dedicated syntax', () {
    final spec = RuntimeFieldSpec(
      {
        'dns': {'fake-ip-filter-mode': 'rule'},
      },
      ['dns', 'fake-ip-filter', '0'],
    );
    expect(spec.ruleTypes, containsAll(['DOMAIN', 'MATCH', 'GEOSITE']));
    expect(spec.ruleTypes, isNot(contains('DST-PORT')));
    expect(
      RuntimeFieldSpec({}, ['tun', 'exclude-src-port-range', '0']).rangeHint,
      '8000:8100',
    );
    expect(
      RuntimeFieldSpec({}, [
        'sniffer',
        'sniff',
        'HTTP',
        'ports',
        '0',
      ]).rangeHint,
      '8000-8100',
    );
    expect(
      RuntimeFieldSpec({}, ['proxies', '0', 'ports']).rangeHint,
      '80,443,8000-8100',
    );
  });

  testWidgets('long reference lists filter without writing until confirmed', (
    tester,
  ) async {
    final draft = await _mount(
      tester,
      {
        'rules': ['MATCH,DIRECT'],
        'proxies': [
          for (int i = 0; i < 500; i++)
            {'name': 'Example-$i', 'type': 'direct'},
        ],
      },
      dark: true,
      blue: true,
    );
    await _open(tester, 'rules.0', 'MATCH,DIRECT');
    await _tap(tester, find.byTooltip('从草稿选择'));
    expect(find.text('Example-499'), findsNothing);
    await tester.enterText(find.byType(TextField).last, 'Example-499');
    await tester.pumpAndSettle();
    await _tap(tester, find.widgetWithText(ListTile, 'Example-499'));
    expect(draft.dirty, isFalse);
    await _apply(tester);
    expect(draft.values['rules'], ['MATCH,Example-499']);
    expect(tester.takeException(), isNull);
  });
}
