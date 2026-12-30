import 'dart:convert';

import 'package:fl_clash/core/event_lease.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/agent/agent_runtime_source.dart';
import 'package:fl_clash/services/agent/agent_service.dart';
import 'package:fl_clash/services/agent/mcp_protocol.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_agent_data_source.dart';
import 'override_fixture.dart';

void main() {
  test(
    'selectProxy skips dispatch and confirmation if preview was not written',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final result = await awaitAgentSelection(
        container,
        'group',
        'proxy',
        () => fail('unexpected dispatch'),
        () => fail('unexpected confirmation'),
      ).timeout(const Duration(seconds: 1));
      expect(result, isNull);
    },
  );

  late OverrideFixture fixture;
  late FakeAgentDataSource fake;
  late AgentService agent;
  late DateTime now;
  const trace = 'trace_target';
  const preview = 'preview_config_override';
  const apply = 'apply_config_override';
  const hot = {
    'setFields': {'mode': 'direct'},
  };
  const rollback = {'rollbackLast': true};

  setUp(() {
    now = DateTime.utc(2026);
    fixture = OverrideFixture();
    fake = FakeAgentDataSource();
    agent = AgentService(source: fake, overrides: fixture, now: () => now);
  });
  tearDown(() async {
    await agent.stop();
    fixture.dispose();
    CoreEventTypeLease.resetForTest();
  });

  Future<JsonMap> rpc(String name, JsonMap args) async =>
      (await agent.protocol.handle({
        'jsonrpc': '2.0',
        'id': 2,
        'method': 'tools/call',
        'params': {'name': name, 'arguments': args},
      }))!;
  Future<JsonMap> call(
    String name,
    JsonMap args, {
    bool failure = false,
  }) async {
    final response = await rpc(name, args);
    expect(response['error'], isNull, reason: args.toString());
    final result = response['result'];
    expect(result['isError'], failure, reason: result.toString());
    return jsonDecode(result['content'].single['text']);
  }

  Future<String> propose([JsonMap args = hot]) async {
    final result = await call(preview, args);
    expect(result['valid'], true, reason: result.toString());
    expect(result['expiresInSeconds'], 300);
    return result['proposalId'];
  }

  Future<JsonMap> commit(String id, {bool failure = false}) =>
      call(apply, {'proposalId': id}, failure: failure);

  test(
    'target evidence preserves order, matches policy, connections and newest logs',
    () async {
      fake.config!.resolved.addAll({
        'rules': [
          'DOMAIN,wrong.example.org,Proxy',
          'DOMAIN,example.org,A',
          'DOMAIN-SUFFIX,org,B',
          'DOMAIN-KEYWORD,ample,C',
          'RULE-SET,example.org,D',
          'MATCH,Auto',
        ],
        'hosts': {'example.org': '1.1.1.1', 'other.org': '8.8.8.8'},
        'dns': {
          'nameserver-policy': {'+.example.org': '1.1.1.1'},
          'fake-ip-filter': ['example.org', 'unrelated'],
        },
        'sniffer': {
          'force-domain': ['+.example.org'],
          'skip-domain': ['*.org'],
        },
      });
      CoreEventTypeLease.readyForTest = () => false;
      agent.logs.start();
      agent.logs.onLogs([
        for (final text in ['example.org', 'EXAMPLE.ORG latest', 'irrelevant'])
          Log.app(text),
      ]);
      final result = await call(trace, {
        'target': 'https://EXAMPLE.org/path',
        'logLimit': 1,
      });
      expect(result['target'], {
        'kind': 'url',
        'raw': 'https://EXAMPLE.org/path',
        'host': 'example.org',
      });
      final config = result['config'];
      for (final term in [
        'MATCH',
        'RULE-SET',
        'GEOSITE',
        'GEOIP',
        'activeProbe: true',
        '实时连接',
      ]) {
        expect(result['staticMatchNote'], contains(term));
      }
      expect((config['rules'] as List).map((v) => v['index']), [2, 3, 4, 5]);
      expect(config['fallback'], {'index': 6, 'rule': 'MATCH,Auto'});
      expect(config['dns']['nameserver-policy'], {'+.example.org': '1.1.1.1'});
      expect(config['dns']['fake-ip-filter'], ['example.org']);
      expect(config['hosts'], {'example.org': '1.1.1.1'});
      expect(config['sniffer']['force-domain'], ['+.example.org']);
      expect(config['sniffer']['skip-domain'], ['*.org']);
      expect(result['connections'].single['id'], 'example.org');
      expect(result['logs'].single['payload'], 'EXAMPLE.ORG latest');
      final zero = await call(trace, {
        'target': 'example.org',
        'connectionLimit': 0,
        'logLimit': 0,
      });
      expect(zero['connections'], isEmpty);
      expect(zero['logs'], isEmpty);
      expect(fake.traceRequests, isEmpty);
    },
  );

  test('IPv4, IPv6 and Android process matching are semantic', () async {
    fake.config!.resolved['rules'] = [
      'IP-CIDR,192.0.2.0/25,A,no-resolve',
      'IP-CIDR6,2001:db8::/33,B',
      'PROCESS-NAME,com.openai.chatgpt,C',
      'MATCH,Auto',
    ];
    for (final (target, kind, index) in [
      ('192.0.2.1', 'ip', 1),
      ('2001:db8::a', 'ip', 2),
      ('com.openai.chatgpt', 'package', 3),
    ]) {
      final data = await call(trace, {'target': target, 'connectionLimit': 1});
      expect(data['target']['kind'], kind);
      expect(data['config']['rules'].single['index'], index);
      if (index == 1) expect(data['connections'], hasLength(1));
    }
    expect(
      (await call(trace, {'target': '192.0.2.200'}))['config']['rules'],
      isEmpty,
    );
    expect(
      (await call(trace, {'target': 'com.app'}))['connections'],
      hasLength(2),
    );
  });

  test(
    'active probe rejects non-public, ambiguous and credential-bearing destinations',
    () async {
      for (final target in [
        '127.0.0.1',
        '127.33.1.1',
        '10.0.0.1',
        '192.168.1.1',
        '172.20.0.1',
        '169.254.169.254',
        'http://[::1]/',
        '::ffff:127.0.0.1',
        'fe80::1',
        'fc00::123',
        'fd11::3',
        '0.0.0.0',
        'https://u:pass@example.org/a',
        'https://@example.org',
        'https://localhost',
        'machine.local',
        'file:///tmp/x',
        'ftp://example.org',
        'com.openai.chatgpt',
        '2130706433',
        '127.1',
        'bad host',
      ]) {
        await call(trace, {
          'target': target,
          'activeProbe': true,
        }, failure: true);
      }
      expect(fake.traceRequests, isEmpty);
      final data = await call(trace, {
        'target': 'example.org',
        'activeProbe': true,
      });
      expect(fake.traceRequests.single.host, 'example.org');
      expect(data['probe']['chains'], ['Node', 'Auto']);
      expect(data['probe']['viaProxy'], true);
      expect(data['probe']['statusCode'], 204);
    },
  );

  test(
    'object and cross-argument bounds are enforced before dispatch',
    () async {
      for (final (name, args) in <(String, JsonMap)>[
        (trace, {}),
        (trace, {'target': ' '}),
        (trace, {'target': 'x', 'logLimit': -1}),
        (preview, {'setFields': []}),
        (
          preview,
          {
            'setFields': {for (var i = 0; i < 51; i++) 'field$i': true},
          },
        ),
        (
          preview,
          {
            'setFields': {
              'dns': [
                [
                  [
                    [
                      [
                        [true],
                      ],
                    ],
                  ],
                ],
              ],
            },
          },
        ),
        (preview, {'clearFields': List.generate(51, (i) => 'key$i')}),
        (apply, {}),
        (apply, {'proposalId': ' '}),
        (apply, {'rollbackLast': false}),
        (apply, {'proposalId': 'abc', 'rollbackLast': true}),
      ]) {
        expect((await rpc(name, args))['error']['code'], -32602);
      }
      expect(fixture.validations, 0);
      expect(fixture.writes, 0);
    },
  );

  test('illegal edits never generate a proposal or echo credentials', () async {
    for (final args in <JsonMap>[
      {
        'scope': 'global',
        'setFields': {
          'rules': ['MATCH,A'],
        },
      },
      {
        'scope': 'global',
        'setFields': {'log-level': 'debug'},
      },
      {
        'scope': 'global',
        'setFields': {'ipv6': true},
      },
      {'scope': 'global', 'yamlPatch': ''},
      {
        'setFields': {'not-a-field': true},
      },
      {
        'setFields': {'mode': 'bad'},
      },
      {
        'setFields': {'dns.ipv6': 'yes'},
      },
      {
        'setFields': {
          'authentication': ['user:privateToken'],
        },
      },
      {
        'setFields': {'secret': 'privateToken'},
      },
      {
        'clearFields': ['secret'],
      },
      {'yamlPatch': 'secret: privateToken'},
      {'yamlPatch': 'authentication: [privateToken]'},
      {'yamlPatch': 'proxies: [{name: Home, type: tailscale, auth-key: privateToken}]'},
      {'yamlPatch': 'mode: privateToken'},
      {'yamlPatch': '[privateToken'},
    ]) {
      final data = await call(preview, args);
      expect(data['valid'], false, reason: args.toString());
      expect(data, isNot(contains('proposalId')));
      expect(data['error'], isNot(contains('privateToken')));
    }
    fixture.valid = false;
    final invalid = await call(preview, hot);
    expect(invalid['valid'], false);
    expect(invalid['coreValidated'], true);
    expect(invalid, isNot(contains('proposalId')));
    expect(fixture.validations, 1);
    expect(fixture.writes, 0);
  });

  test(
    'preview composes profile fields plus YAML, estimates actual VPN impact and folds diff',
    () async {
      for (final (args, kind) in <(JsonMap, String)>[
        (hot, 'hot'),
        (
          {
            'scope': 'global',
            'setFields': {'allow-lan': true},
          },
          'hot',
        ),
        (
          {
            'setFields': {'ipv6': true},
          },
          'vpn',
        ),
        (
          {
            'setFields': {'dns.ipv6': false},
            'yamlPatch': 'sniffer:\n  enable: true',
          },
          'reload',
        ),
      ]) {
        final result = await call(preview, args);
        expect(result['applyKind'], kind, reason: result.toString());
        expect(result['diff']['added'], greaterThan(0));
        expect(result['warnings'], isList);
      }
      expect(fixture.candidate!.resolved['sniffer']['enable'], true);
      expect(fixture.candidate!.resolved['dns']['ipv6'], false);
      expect(fixture.writes, 0);
      final many = await call(preview, {
        'setFields': {
          'rules': List.generate(300, (i) => 'DOMAIN,host$i.test,DIRECT'),
        },
      });
      expect(many['diff']['lines'], hasLength(200));
      expect(many['diff']['truncated'], true);
    },
  );

  test(
    'diff masks credentials before folding unless explicitly requested',
    () async {
      for (final reveal in [false, true]) {
        final result = await call(preview, {
          'yamlPatch':
              'proxies:\n  - name: A\n    type: ss\n    password: privateToken\n',
          if (reveal) 'includeSecrets': true,
        });
        expect(result['valid'], true, reason: result.toString());
        expect(
          result['diff']['lines'].toString().contains('privateToken'),
          reveal,
        );
      }
    },
  );

  test(
    'queue confirms apply, consumes ID and rolls back through same notifier',
    () async {
      final id = await propose();
      final result = await commit(id);
      expect(result['confirmed'], true);
      expect(result['phase'], 'applied');
      expect(result['canRollback'], true);
      expect(
        fixture.config.configOverrides.profiles[fixture.scope]!.fields['mode'],
        'direct',
      );
      await commit(id, failure: true);
      final undo = await call(apply, rollback);
      expect(undo['confirmed'], true);
      expect(undo['canRollback'], false);
      expect(fixture.config.configOverrides, const ConfigOverrides.empty());
      await call(apply, rollback, failure: true);
      expect(fixture.writes, 2);
    },
  );

  test(
    'unowned preview is pure and deferred commit rekeys the first local draft',
    () async {
      fixture.scope = null;
      fixture.settings.running = false;
      final id = await propose();
      expect(fixture.ownerWrites, 0);
      final result = await commit(id);
      expect(result['phase'], 'deferred');
      expect(result['confirmed'], true);
      expect(fixture.ownerWrites, 1);
      expect(fixture.config.configOverrides.profiles.keys, ['1:new']);
      expect((await call(apply, rollback))['confirmed'], true);
    },
  );

  test(
    'expired, unknown, evicted and invalidated proposals cannot write',
    () async {
      await commit('missing', failure: true);
      final expired = await propose();
      now = now.add(const Duration(minutes: 5));
      await commit(expired, failure: true);
      final ids = [for (var i = 0; i < 17; i++) await propose()];
      await commit(ids.first, failure: true);
      await agent.stop();
      await commit(ids.last, failure: true);
      expect(fixture.writes, 0);
    },
  );

  test(
    'profile, owner and override drift block submit and edits block undo',
    () async {
      final baseline = fixture.config;
      for (final drift in [
        () => fixture.scope = '1:other',
        () => fixture.config = baseline.copyWith(currentProfileId: 2),
        () => fixture.config = baseline.copyWith(
          configOverrides: baseline.configOverrides.setField('mode', 'global'),
        ),
      ]) {
        final id = await propose();
        drift();
        expect((await commit(id, failure: true))['error'], 'stale_proposal');
        fixture.scope = '1:owner';
        fixture.config = baseline;
      }
      expect(fixture.writes, 0);
      await commit(await propose());
      fixture.config = baseline;
      expect(
        (await call(apply, rollback, failure: true))['error'],
        'stale_proposal',
      );
      expect(fixture.writes, 1);
    },
  );

  test(
    'failed queue restores preferences and never leaks native errors',
    () async {
      fixture.settings.reject = true;
      final data = await commit(await propose());
      expect(data['phase'], 'failed');
      expect(data['confirmed'], false);
      expect(data['rolledBack'], true);
      expect(data.toString(), isNot(contains('privateToken')));
      expect(fixture.config.configOverrides, const ConfigOverrides.empty());
    },
  );
}
