import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/yaml.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/runtime_schema.dart';
import 'package:fl_clash/services/mihomo_config/source_config.dart';
import 'package:fl_clash/services/mihomo_config/structural_config_diff.dart';
import 'package:fl_clash/views/config/runtime_field_spec.dart';
import 'package:fl_clash/views/config/runtime_view.dart';
import 'package:flutter_test/flutter_test.dart';

import '../mihomo/runtime_control_kind.dart';

String _english(String zh, String en) => en;

Document _roundTrip(Document input) {
  try {
    final decoded = parseMihomoSourceConfig(yaml.encode(input));
    if (deepConfigEquals(input, decoded)) return decoded;
  } catch (_) {
    // Same lossless JSON-compatible YAML fallback as RuntimeView._yaml.
  }
  return parseMihomoSourceConfig(jsonEncode(input));
}

const _server = {'server': '192.0.2.7', 'port': 443};
const _pair = {'username': 'example', 'password': 'synthetic'};
const _cert = {'certificate': 'test-cert', 'private-key': 'test-key'};
const _id = 'd7dcb6ab-548a-4522-afc3-41f1c347fe23';
const _key = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=';
const _samples = <String, Map<String, Document>>{
  'proxies': {
    'ss': {..._server, 'cipher': 'aes-128-gcm', 'password': 'x'},
    'ssr': {
      ..._server,
      'cipher': 'aes-128-cfb',
      'password': 'x',
      'protocol': 'origin',
      'obfs': 'plain',
    },
    'socks5': _server,
    'http': _server,
    'vmess': {..._server, 'alterId': 0, 'uuid': _id, 'cipher': 'auto'},
    'vless': {..._server, 'uuid': _id},
    'snell': {..._server, 'psk': 'x'},
    'trojan': {..._server, 'password': 'x'},
    'hysteria': {..._server, 'up': '10 Mbps', 'down': '20 Mbps'},
    'hysteria2': {'server': '192.0.2.7', 'ports': '443,4000-4010'},
    'wireguard': {
      ..._server,
      'private-key': _key,
      'public-key': _key,
      'ip': '192.0.2.8',
    },
    'tuic': {..._server, 'token': 'x'},
    'shadowquic': _server,
    'gost-relay': _server,
    'direct': {},
    'dns': {},
    'reject': {},
    'rematch': {'target-rematch-name': 'test'},
    'ssh': {..._server, ..._pair},
    'mieru': {..._server, ..._pair, 'transport': 'TCP'},
    'anytls': {..._server, 'password': 'x'},
    'sudoku': {..._server, 'key': 'x'},
    'masque': {
      ..._server,
      'private-key': _key,
      'public-key': _key,
      'ip': '192.0.2.9',
    },
    'trusttunnel': _server,
    'openvpn': {..._server, 'ca': 'synthetic'},
    'tailscale': {},
    'zerotier': {'network': '0123456789abcdef'},
    'easytier': {},
  },
  'listeners': {
    'socks': {},
    'http': {},
    'tproxy': {},
    'redir': {},
    'mixed': {},
    'tunnel': {
      'network': ['tcp'],
      'target': '192.0.2.7:443',
    },
    'tun': {},
    'shadowsocks': {'cipher': 'aes-128-gcm', 'password': 'x'},
    'snell': {'psk': 'x'},
    'vmess': {
      'users': [
        {'uuid': _id},
      ],
    },
    'vless': {
      'users': [
        {'uuid': _id},
      ],
    },
    'trojan': {
      'users': [
        {'password': 'x'},
      ],
    },
    'hysteria2': _cert,
    'hysteria2-realm': {'token': 'x'},
    'tuic': _cert,
    'shadowquic': {
      'jls-upstream': {'addr': '192.0.2.3:443'},
    },
    'anytls': {},
    'mieru': {
      'port': 443,
      'transport': 'UDP',
      'users': {'example': 'x'},
    },
    'sudoku': {'key': 'x'},
    'trusttunnel': _cert,
  },
  'proxy-groups': {
    'url-test': {
      'proxies': ['DIRECT'],
    },
    'select': {
      'proxies': ['DIRECT'],
    },
    'fallback': {
      'proxies': ['DIRECT'],
    },
    'load-balance': {
      'proxies': ['DIRECT'],
      'strategy': 'round-robin',
    },
  },
};

const _rules = <String, String>{
  'DOMAIN': 'example.invalid',
  'DOMAIN-SUFFIX': 'example.invalid',
  'DOMAIN-KEYWORD': 'example',
  'DOMAIN-REGEX': 'x{2,4}',
  'DOMAIN-WILDCARD': '*.invalid',
  'GEOSITE': 'cn',
  'GEOIP': 'cn',
  'SRC-GEOIP': 'cn',
  'IP-ASN': '64512',
  'SRC-IP-ASN': '64512',
  'IP-CIDR': '192.0.2.0/24',
  'IP-CIDR6': '2001:db8::/64',
  'SRC-IP-CIDR': '192.0.2.0/24',
  'IP-SUFFIX': '192.0.2.1/32',
  'SRC-IP-SUFFIX': '192.0.2.1/32',
  'SRC-PORT': '80/443',
  'DST-PORT': '53',
  'IN-PORT': '8080-8084',
  'DSCP': '0-63',
  'PROCESS-NAME': 'demo',
  'PROCESS-PATH': '/tmp/demo',
  'PROCESS-NAME-REGEX': 'x{2,4}',
  'PROCESS-PATH-REGEX': '^/tmp/a',
  'PROCESS-NAME-WILDCARD': 'de*',
  'PROCESS-PATH-WILDCARD': '/tmp/*',
  'NETWORK': 'UDP',
  'UID': '10000-10009',
  'IN-TYPE': 'SOCKS/HTTP',
  'IN-USER': 'test',
  'IN-NAME': 'example',
  'REMATCH-NAME': 'second',
  'SUB-RULE': '(OR,((NETWORK,UDP),(DST-PORT,53)))',
  'AND': '((NETWORK,TCP),(DST-PORT,443))',
  'OR': '((NETWORK,UDP),(DST-PORT,53))',
  'NOT': '((RULE-SET,local))',
  'RULE-SET': 'local',
  'MATCH': '',
};

void main() {
  test('decoder hints are protocol-specific and leave user values intact', () {
    final row = <String, dynamic>{'type': 'tuic'};
    final root = {
      'listeners': [row],
    };
    String? hint(String key) =>
        RuntimeFieldSpec(root, ['listeners', '0', key]).decoderNote(_english);
    expect(hint('max-idle-time'), contains('15000 ms'));
    row['max_idle_time'] = 5000;
    expect(hint('max-idle-time'), contains('alias'));
    row['MAX-IDLE-TIME'] = 4000;
    expect(hint('max-idle-time'), contains('Multiple'));
    row['max-idle-time'] = 0;
    expect(hint('max-idle-time'), isNull);
    row.removeWhere((key, _) => key != 'type');
    expect(hint('max-udp-relay-packet-size'), contains('1400'));
    row['type'] = 'shadowquic';
    expect(hint('max-idle-time'), contains('30000 ms'));
    expect(hint('alpn'), contains('h3'));
    for (final v in [false, null, 0, []]) {
      row['zero-rtt'] = v;
      expect(hint('zero-rtt'), isNull);
    }
    row['type'] = 'http';
    expect(hint('max-idle-time'), isNull);
    String? proxy(String type, String field) => RuntimeFieldSpec(
      {
        'proxy-providers': {
          'p': {
            'payload': [
              {'type': type},
            ],
          },
        },
      },
      ['proxy-providers', 'p', 'payload', '0', field],
    ).decoderNote(_english);
    expect(proxy('masque', 'name-cert-verify'), contains('placeholder'));
    expect(proxy('openvpn', 'udp'), contains('always enables UDP'));
    expect(proxy('socks5', 'udp'), isNull);
  });

  test(
    'tunnel listener must start at least one distinct supported network',
    () {
      for (final net in [
        [],
        ['tcp', 'tcp'],
        ['tcp', 'other'],
        ['tcp', 'udp'],
      ]) {
        final row = RuntimeProtocolDraft(
          {
            'listeners': [
              {
                'name': 't',
                'type': 'tunnel',
                'network': net,
                'target': '127.0.0.1:80',
              },
            ],
          },
          ['listeners', '0'],
        );
        expect(row.validate() == null, net.contains('udp'));
      }
    },
  );
  final export = Platform.environment['SLCLASH_DECODER_FIXTURES'];
  if (export != null) {
    test('export only synthetic round-tripped protocol samples', () {
      final fixtures = <String, dynamic>{};
      for (final section in _samples.entries) {
        fixtures[section.key] = [
          for (final entry in section.value.entries)
            _roundTrip({'type': entry.key, 'name': 'edge', ...entry.value}),
        ];
      }
      File(export).writeAsStringSync(jsonEncode(fixtures));
    });
  }

  for (final section in _samples.entries) {
    test(
      'decoder keys, required fields and isolated drafts · ${section.key}',
      () {
        final key = section.key;
        expect(
          section.value.keys,
          unorderedEquals(runtimeProtocolFields['$key/*']!.keys),
        );
        for (final entry in section.value.entries) {
          final type = entry.key;
          final input = <String, dynamic>{
            key: [
              {
                'type': type,
                'name': 'edge',
                ...entry.value,
                'x-private': {
                  'token': 'SYNTHETIC',
                  'items': [false, 0, null, '', 1.00000000001],
                },
              },
            ],
          };
          final row = RuntimeProtocolDraft(input, [key, '0']);
          expect(row.validate(), isNull, reason: type);
          expect(row.root, _roundTrip(input), reason: type);
          for (final k in row.requiredFields) {
            final value = row.row.remove(k);
            expect(row.validate(), isNotNull, reason: '$type · $k');
            row.row[k] = value;
          }
          final peers = row.root[key] as List;
          peers.add({'name': 'edge', 'type': type});
          expect(
            row.validate()?.problem,
            ProtocolProblem.duplicate,
            reason: type,
          );
          peers.removeLast();
          row.row['name'] = 'new';
          final next = section.value.keys.firstWhere((v) => v != type);
          row.select('type', next);
          expect(row.row, {'type': next, 'name': 'new'});
          expect(row.excluded, contains('x-private'));
          row.row['name'] = '';
          expect(row.validate(), isNotNull);
          row.select('type', type);
          expect(row.row, {...row.original, 'name': 'new'});
          expect(input[key][0]['name'], 'edge');
          expect(_roundTrip(row.root), row.root);
        }
      },
    );
  }
  test(
    'mutual exclusions, dependencies, group cycles and inactive options',
    () {
      RuntimeProtocolDraft proxy(String type, Document values) =>
          RuntimeProtocolDraft(
            {
              'proxies': [
                {
                  'type': type,
                  'name': 'edge',
                  ..._samples['proxies']![type]!,
                  ...values,
                },
              ],
            },
            ['proxies', '0'],
          );
      expect(
        proxy('mieru', {'port-range': '80-81'}).validate()?.problem,
        ProtocolProblem.conflict,
      );
      expect(
        proxy('tuic', {'uuid': _id}).validate()?.problem,
        ProtocolProblem.conflict,
      );
      expect(
        proxy('vmess', {'jls-opts': _pair}).validate()?.problem,
        ProtocolProblem.tls,
      );
      expect(
        proxy('vless', {
          'tls': true,
          'jls-opts': _pair,
          'reality-opts': {'public-key': _key},
        }).validate()?.problem,
        ProtocolProblem.conflict,
      );
      final v = proxy('vmess', {
        'network': 'ws',
        'ws-opts': {
          'headers': {'X-Secret': 'x'},
        },
      });
      expect(v.available('ws-opts'), isTrue);
      v.select('network', 'grpc');
      expect(v.available('ws-opts'), isFalse);
      expect(v.row.containsKey('ws-opts'), isFalse);
      v.select('network', 'ws');
      expect(v.row, v.original);
      final plugin = proxy('ss', {'plugin': 'jls', 'plugin-opts': _pair});
      plugin.select('plugin', 'obfs');
      expect(plugin.row.containsKey('plugin-opts'), isFalse);
      plugin.select('plugin', 'jls');
      expect(plugin.row, plugin.original);
      final group = RuntimeProtocolDraft(
        {
          'proxy-groups': [
            {
              'name': 'A',
              'type': 'select',
              'proxies': ['B'],
            },
            {
              'name': 'B',
              'type': 'fallback',
              'proxies': ['C'],
            },
            {
              'name': 'C',
              'type': 'url-test',
              'proxies': ['A'],
            },
          ],
        },
        ['proxy-groups', '0'],
      );
      expect(group.validate()?.problem, ProtocolProblem.cycle);
      final member = RuntimeFieldSpec(group.root, [
        'proxy-groups',
        '0',
        'proxies',
        '0',
      ]);
      expect(groupReferenceProblem(member, 'B'), ProtocolProblem.cycle);
      expect(
        groupReferenceProblem(member, 'missing'),
        ProtocolProblem.reference,
      );
      expect(groupReferenceProblem(member, 'DIRECT'), isNull);
      group.row['proxies'] = ['lost'];
      expect(group.validate()?.problem, ProtocolProblem.reference);
      group.row['proxies'] = [];
      expect(group.validate()?.problem, ProtocolProblem.alternative);
      group.row['include-all-proxies'] = 1;
      expect(group.validate(), isNull);
      group.row['empty-fallback'] = 'B';
      expect(group.validate()?.field, 'empty-fallback');
      final provider = RuntimeProtocolDraft(
        {
          'rule-providers': {
            'a/b.c': {
              'type': 'inline',
              'behavior': 'domain',
              'payload': ['example.invalid'],
            },
          },
        },
        ['rule-providers', 'a/b.c'],
      );
      provider.select('behavior', 'classical');
      expect(provider.row.containsKey('payload'), isFalse);
      provider.select('behavior', 'domain');
      expect(provider.row, provider.original);
      provider.select('type', 'http');
      expect(provider.managed([...provider.path, 'path']), isTrue);
      expect(provider.available('payload'), isTrue);
      expect(provider.fallbackPayload, isTrue);
      expect(provider.row.keys, ['type']);
    },
  );

  test('providers retain local fallback and isolate managed HTTP paths', () {
    for (final section in ['rule-providers', 'proxy-providers']) {
      for (final type in ['file', 'http', 'inline']) {
        final isRule = section == 'rule-providers';
        final input = <String, dynamic>{
          section: {
            'edge/a.b': {
              'type': type,
              if (type == 'file') 'path': 'local.yaml',
              if (type == 'http') 'url': 'https://example.invalid/data',
              if (isRule) 'behavior': 'domain',
              'payload': [
                if (isRule)
                  'example.invalid'
                else
                  {'type': 'direct', 'name': 'local'},
              ],
            },
          },
        };
        final row = RuntimeProtocolDraft(input, [section, 'edge/a.b']);
        expect(row.validate(), isNull);
        expect(row.fallbackPayload, type != 'inline');
        expect(row.managed([...row.path, 'path']), type == 'http');
        for (final k in row.requiredFields) {
          final value = row.row.remove(k);
          expect(row.validate(), isNotNull, reason: '$type · $k');
          row.row[k] = value;
        }
        row.select('type', type == 'file' ? 'inline' : 'file');
        expect(row.row.keys, ['type']);
        row.select('type', type);
        expect(row.validate(), isNull);
        expect(_roundTrip(row.root), input);
        row.row['payload'] = 'invalid';
        expect(row.validate()?.field, 'payload');
      }
    }
  });

  test(
    'all pinned rules round trip through the editor and reject incomplete input',
    () {
      expect(_rules.keys, unorderedEquals(runtimeRuleTypes));
      for (final e in _rules.entries) {
        final target = e.key == 'SUB-RULE' ? 'local' : 'DIRECT';
        final line = [e.key, if (e.value.isNotEmpty) e.value, target].join(',');
        final doc = <String, dynamic>{
          'rules': [line],
          'sub-rules': {
            'local': ['MATCH,DIRECT'],
          },
          'rule-providers': {
            'local': {
              'type': 'inline',
              'behavior': 'domain',
              'payload': ['example.invalid'],
            },
          },
        };
        final spec = RuntimeFieldSpec(_roundTrip(doc), ['rules', '0']);
        final control = RuntimeFieldControl(spec, line, _english);
        expect(control.parse(), line, reason: '$line · ${control.error}');
        control.selectRule(e.key == 'MATCH' ? 'DOMAIN' : 'MATCH');
        expect(control.match, isEmpty);
        expect(control.flags, isEmpty);
        control.selectRule(e.key);
        expect(control.parse(), line, reason: line);
        control.target = '';
        expect(control.parse(), isNull, reason: line);
        if (e.key != 'MATCH') {
          control.target = target;
          control.match = '';
          expect(control.parse(), isNull, reason: line);
        }
        control.target = 'DIRECT';
        control.flags = 'unknown';
        control.match = e.value;
        expect(control.parse(), isNull, reason: line);
      }
    },
  );

  test('nested predicates preserve siblings and reject unsafe edits', () {
    const raw =
        '((OR,((NETWORK,UDP),(DST-PORT,53))),(NOT,((DOMAIN-REGEX,x(a,b){1,2}))))';
    expect(joinRuntimeConditions('AND', runtimeConditions('AND', raw)!), raw);
    final spec = RuntimeFieldSpec(
      {
        'sub-rules': {
          'a': [],
          'b': ['SUB-RULE,(NETWORK,TCP),a'],
        },
      },
      ['sub-rules', 'a', '0'],
    );
    expect(runtimeRuleError(spec, splitRuntimeRule('AND,$raw,DIRECT')), isNull);
    expect(
      runtimeRuleError(spec, splitRuntimeRule('SUB-RULE,(NETWORK,TCP),b')),
      RuntimeRuleError.cycle,
    );
    for (final raw in [
      'AND,((MATCH)),DIRECT',
      'NOT,((DOMAIN,x),(DOMAIN,y)),DIRECT',
      'OR,(),DIRECT',
      'SUB-RULE,(NETWORK,TCP),missing',
      'AND,((FUTURE,x)),DIRECT',
      'AND,((NETWORK,ICMP)),DIRECT',
      'AND,((DOMAIN,x),extra),DIRECT',
      'UID,4294967296,DIRECT',
      'DSCP,64,DIRECT',
      'DST-PORT,99999,DIRECT',
      'RULE-SET,missing,DIRECT',
      'NETWORK,TCP,missing',
    ]) {
      expect(
        runtimeRuleError(spec, splitRuntimeRule(raw)),
        isNotNull,
        reason: raw,
      );
    }
    final unsupported = RuntimeFieldControl(
      spec,
      'AND,((FUTURE,x)),DIRECT',
      _english,
    );
    expect(unsupported.ready, isFalse);
    expect(unsupported.parse(), isNull);
    expect(unsupported.value, 'AND,((FUTURE,x)),DIRECT');
  });
  test(
    'all reachable leaf controls round trip through YAML in both directions',
    _leaves,
  );
}

// Traverse the same typed parents as the field browser. The matrix is counted
// by path AND decoder branch, so alternatives (users, peers, hop-interval)
// cannot silently disappear into the union schema.
void _leaves() {
  final controls = <String, Map<String, Set<String>>>{};
  final catalog = File(
    'docs/runtime-audit/field-inventory.tsv',
  ).readAsLinesSync().skip(1).map((line) => line.split('\t'));
  final reached = <String>{}, locked = <String>{}, containers = <String>{};
  var count = 0;
  for (final row in catalog) {
    final pattern = row[0];
    final parts = pattern.split('/');
    final key = parts.first;
    if (runtimeManaged({}, parts)) {
      expect(row[2], '只读', reason: pattern);
      locked.add(pattern);
      continue;
    }
    final variants = runtimeProtocolFields['$key/*'];
    final protocols = parts.length >= 3 && variants != null
        ? variants.keys.where((name) => variants[name]!.containsKey(parts[2]))
        : <String>[''];
    for (final protocol in protocols) {
      final nested = parts.take(4).join('/');
      if (nested == 'listeners/*/users/*' &&
          parts.length > 4 &&
          runtimeProtocolFields[nested]?[protocol]?.containsKey(parts[4]) !=
              true) {
        continue;
      }
      if (nested == 'proxies/*/peers/*' &&
          parts.length > 4 &&
          protocol != 'wireguard') {
        continue;
      }
      final plugins =
          parts.length >= 4 &&
              parts.take(3).join('/') == 'proxies/*/plugin-opts'
          ? runtimeProtocolFields['proxies/*/plugin-opts']!.entries
                .where((e) => e.value.containsKey(parts[3]))
                .map((e) => e.key)
          : <String>[''];
      for (final plugin in plugins) {
        final root = <String, dynamic>{
          if (key == 'proxy-groups') 'proxy-providers': {'a': {}, 'b': {}},
        };
        final p = <String>[];
        dynamic parent = root;
        final trace = '$pattern · $protocol · $plugin';
        for (final (i, segment) in parts.indexed) {
          final label = segment != '*'
              ? segment
              : parent is List
              ? '0'
              : 'edge/a.b';
          p.add(label);
          final spec = RuntimeFieldSpec(root, [...p]);
          final schema = spec.schema;
          expect(schema, isNotNull, reason: trace);
          void put(dynamic next) {
            if (parent is List) {
              if (parent.isEmpty) {
                parent.add(next);
              } else {
                parent[0] = next;
              }
            } else {
              parent[label] = next;
            }
          }

          if (i < parts.length - 1) {
            final child = schema == 'list'
                ? <dynamic>[]
                : <String, dynamic>{
                    if (i == 1 && protocol.isNotEmpty) 'type': protocol,
                    if (i == 1 && plugin.isNotEmpty) 'plugin': plugin,
                  };
            put(child);
            parent = child;
            continue;
          }
          if (protocol.isNotEmpty) {
            final byProtocol = controls.putIfAbsent(pattern, () => {});
            byProtocol
                .putIfAbsent(protocol, () => {})
                .add(runtimeControlKind(spec, schema!));
          }
          if (schema == 'list' || schema == 'map') {
            containers.add(pattern);
            continue;
          }
          final old = _value(spec, false);
          put(old);
          final control = RuntimeFieldControl(spec, old, _english);
          expect(control.parse(), old, reason: '$trace · ${control.error}');
          final next = _value(spec, true);
          if (spec.rule) {
            control.target = 'REJECT';
          } else if (next is bool) {
            control.flag = next;
          } else {
            control.text = next.toString();
          }
          final updated = control.parse();
          expect(updated, next, reason: '$trace · ${control.error}');
          put(updated);
          final written = _roundTrip(root);
          expect(valueAt(written, p), next, reason: trace);
          final returned = RuntimeFieldControl(
            RuntimeFieldSpec(written, p),
            valueAt(written, p),
            _english,
          );
          expect(returned.parse(), next, reason: trace);
          put(old);
          final restored = parseMihomoSourceConfig(jsonEncode(root));
          expect(
            RuntimeFieldControl(
              RuntimeFieldSpec(restored, p),
              valueAt(restored, p),
              _english,
            ).parse(),
            old,
            reason: trace,
          );
          reached.add(pattern);
          count++;
        }
      }
    }
  }
  expect(controls['proxies/*/obfs']?['hysteria2'], {'分支切换'});
  expect(controls['proxies/*/obfs']?['ssr'], {'文本'});
  expect(controls['listeners/*/users']?['tuic'], {'对象'});
  expect(controls['listeners/*/users']?['vmess'], {'列表'});
  expect(controls['proxies/*/handshake-mode']?['mieru'], {'选项'});
  expect(controls['proxies/*/hop-interval']?['hysteria2'], {'秒数或范围'});
  final export = Platform.environment['SLCLASH_DECODER_FIXTURES'];
  if (export != null) {
    File('$export.controls.json').writeAsStringSync(
      jsonEncode(
        controls,
        toEncodable: (v) => (v as Set<String>).toList()..sort(),
      ),
    );
  }
  expect(
    catalog.map((e) => e[0]).toSet().difference({
      ...locked,
      ...containers,
      ...reached,
    }),
    isEmpty,
  );
  expect(
    (
      count,
      reached.length,
      containers.length,
      locked.length,
      containers.intersection(reached).length,
    ),
    (2357, 1000, 249, 15, 3),
  );
}

dynamic _value(RuntimeFieldSpec spec, bool second) {
  if (spec.rule) return second ? 'MATCH,REJECT' : 'MATCH,DIRECT';
  if (spec.pattern == 'proxy-groups/*/proxies/*' ||
      spec.pattern == 'proxy-groups/*/empty-fallback') {
    return second ? 'DIRECT' : 'REJECT';
  }
  if (spec.pattern == 'proxy-groups/*/use/*') return second ? 'a' : 'b';
  if (spec.resolver ||
      spec.pattern == 'listeners/*/listen' ||
      spec.pattern == 'proxies/*/server') {
    return second ? '192.0.2.1' : '192.0.2.2';
  }
  if (spec.endpoint) return second ? '127.0.0.1:8080' : '[::1]:8081';
  if (spec.packetVersion) return second ? 2 : 0;
  if (spec.choices case final options?) {
    return second ? options.last : options.first;
  }
  if (spec.tunRange) return second ? '40:45' : '41:46';
  if (spec.range) {
    return spec.schema == 'int'
        ? (second ? 43 : 44)
        : (second ? '42-45' : '43-44');
  }
  if (spec.pattern == 'proxies/*/hop-interval' && spec.schema == 'string') {
    return second ? '10-20' : '12';
  }
  if (spec.pattern == 'dns/fake-ip-range6') {
    return second ? '2001:db8::/64' : '2001:db8::/48';
  }
  if (spec.pattern == 'dns/fake-ip-range' ||
      spec.pattern.endsWith('ipcidr/*') ||
      spec.pattern.endsWith('-ips/*') ||
      spec.pattern == 'skip-auth-prefixes/*') {
    return second ? '192.0.2.0/24' : '198.51.100.0/24';
  }
  return switch (spec.schema) {
    'bool' => second,
    'int' => second ? 2 : 1,
    'number' => second ? 0.25 : 0.125,
    _ => second ? 'example/a.b' : 'edge:#[]',
  };
}
