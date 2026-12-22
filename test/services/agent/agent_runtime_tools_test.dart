import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/core/event_lease.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/services/agent/agent_redaction.dart';
import 'package:fl_clash/services/agent/agent_service.dart';
import 'package:fl_clash/services/agent/mcp_http_server.dart';
import 'package:fl_clash/services/agent/mcp_protocol.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_agent_data_source.dart';

void main() {
  late FakeAgentDataSource fake;
  late AgentService agent;
  const select = 'select_or_benchmark_proxy';
  const media = 'probe_media_node';
  const control = 'control_runtime';

  setUp(() {
    fake = FakeAgentDataSource();
    agent = AgentService(source: fake);
  });
  tearDown(() async {
    await agent.stop();
    CoreEventTypeLease.resetForTest();
  });

  Future<JsonMap> rpc(String method, [JsonMap params = const {}]) async {
    return (await agent.protocol.handle({
      'jsonrpc': '2.0',
      'id': 1,
      'method': method,
      'params': params,
    }))!;
  }

  Future<JsonMap> call(
    String name, [
    JsonMap args = const {},
    bool failure = false,
  ]) async {
    final response = await rpc('tools/call', {'name': name, 'arguments': args});
    expect(response, isNot(contains('error')), reason: response.toString());
    final result = response['result'];
    expect(result['isError'], failure, reason: result.toString());
    return jsonDecode(result['content'].single['text']);
  }

  Future<void> reject(String name, JsonMap args) async {
    final response = await rpc('tools/call', {'name': name, 'arguments': args});
    expect(response['error']?['code'], -32602, reason: args.toString());
  }

  test(
    'M1 preserves configured and empty addresses, empty credentials and valid rule providers',
    () async {
      for (final address in ['', '127.0.0.1:9090']) {
        final config = synthesizeEffectiveConfig(
          source: {
            'external-controller': address,
            'external-controller-tls': address,
            'secret': '',
            'proxies': [
              {'name': 'A', 'type': 'ss', 'password': ''},
            ],
          },
        );
        final data = projectEffectiveConfig(config, section: 'all');
        expect(data['external-controller'], address);
        expect(data['external-controller-tls'], address);
        expect(
          data['fields']['external-controller']['configuredValue'],
          address,
        );
        expect(data['secret'], '');
        expect(data['fields']['secret']['value'], '');
        expect(data['proxies'].single['password'], '');
      }
      fake.config!.resolved['rule-providers'] = {
        'bad': true,
        'null': null,
        'good': {'type': 'http', 'url': 'https://feed.test/r?token=private'},
      };
      final providers = (await call(
        'get_providers_and_resources',
      ))['rule-providers'];
      expect(providers.keys, ['good']);
      expect(providers['good']['type'], 'http');
      expect(providers.toString(), isNot(contains('private')));
    },
  );

  test('M1 concurrent starts and stops do not strand a log lease', () async {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    agent = AgentService(
      source: fake,
      config: McpServerConfig(port: port),
    );
    final changes = <bool>[];
    CoreEventTypeLease.readyForTest = () => true;
    CoreEventTypeLease.setLoggingForTest = changes.add;
    await Future.wait([
      agent.start(),
      agent.stop(),
      agent.start(),
      agent.start(),
      agent.stop(),
      agent.stop(),
    ]);
    expect(changes, [true, false, true, false]);
    expect(agent.running, false);
    expect(agent.logs.capturing, false);
    expect(CoreEventTypeLease.hasOwner(CoreEventType.log), false);
  });

  test('required fields and string array schemas are published', () async {
    final tools = (await rpc('tools/list'))['result']['tools'] as List;
    JsonMap schema(String name) =>
        tools.singleWhere((t) => t['name'] == name)['inputSchema'];
    expect(schema(control)['required'], ['action']);
    expect(schema(media)['required'], ['proxies', 'kind']);
    final proxies = schema(media)['properties']['proxies'];
    expect(proxies['type'], 'array');
    expect(proxies['items']['type'], 'string');
    expect(proxies['minItems'], 1);
    expect(proxies['maxItems'], 5);
    expect(schema(select)['properties']['proxies']['maxItems'], 30);
    final custom = McpTool(
      'example',
      '',
      const {},
      (_) async => {},
      readOnly: false,
      destructive: true,
    );
    expect(custom.describe()['annotations']['destructiveHint'], true);
  });

  test(
    'get_proxies exposes runtime groups and cached provider leaves only',
    () async {
      final data = await call('get_proxies', {
        'group': 'si',
        'query': 'provider',
      });
      final group = data['groups'].single;
      expect(group, {
        'name': 'Asia',
        'type': 'Selector',
        'now': 'A',
        'allCount': 3,
        'members': ['Provider HK'],
      });
      final leaf = data['leaves'].single;
      expect(leaf['name'], 'Provider HK');
      expect(leaf['type'], 'Vmess');
      expect(leaf['delay'], 20);
      expect(leaf['media']['gpt']['status'], 'clean');
      expect(leaf['media']['gpt']['expired'], true);
      expect(leaf['media']['health']['delay'], 36);
      expect(leaf['media'].containsKey('youtube'), false);
      final onlyGroups = await call('get_proxies', {
        'includeLeaves': false,
        'limit': 1,
      });
      expect(onlyGroups['groups'], hasLength(1));
      expect(onlyGroups['leaves'], isEmpty);
      expect(fake.cacheReads, 1);
      expect(
        (await call('get_proxies', {'group': 'missing'}))['leaves'],
        isEmpty,
      );
      expect((await call('get_proxies', {'limit': 2}))['leaves'], hasLength(2));
      expect(fake.checks, isEmpty);
      expect(fake.measurements, isEmpty);
    },
  );

  test('all nine control actions dispatch just the typed parameters', () async {
    const commands = [
      {'action': 'start_vpn'},
      {'action': 'stop_vpn'},
      {'action': 'smart_pause'},
      {'action': 'smart_resume'},
      {'action': 'set_mode', 'mode': 'direct'},
      {'action': 'set_log_level', 'logLevel': 'warning'},
      {'action': 'close_connection', 'connectionId': 'abc'},
      {'action': 'close_all_connections'},
      {'action': 'reset_connections'},
    ];
    for (final command in commands) {
      final data = await call(control, command);
      expect(data['action'], command['action']);
      expect(data['sessionSnapshot']['sessionId'], 2);
    }
    expect(fake.controls, commands);
    for (final args in <JsonMap>[
      {},
      {'action': 'unknown'},
      {'action': 'set_mode'},
      {'action': 'set_mode', 'mode': 'Rule'},
      {'action': 'set_log_level'},
      {'action': 'set_log_level', 'logLevel': 'trace'},
      {'action': 'close_connection'},
      {'action': 'close_connection', 'connectionId': '  '},
      {'action': 'stop_vpn', 'mode': 'direct'},
    ]) {
      await reject(control, args);
    }
    expect(fake.controls, commands);
  });

  test(
    'direct selection requires exact membership and uses confirmation',
    () async {
      const args = {'group': 'Asia', 'proxy': 'Provider HK'};
      final data = await call(select, args);
      expect(data['before'], 'A');
      expect(data['after'], 'Provider HK');
      expect(data['confirmed'], true);
      expect(fake.selected, [('Asia', 'Provider HK')]);
      fake.confirm = false;
      expect((await call(select, args))['confirmed'], false);
      await call(select, {'group': 'Asia', 'proxy': 'N1'}, true);
      await call(select, {'group': 'Balance', 'proxy': 'B'}, true);
      await call(select, {'group': 'As', 'proxy': 'A'}, true);
      expect(fake.selected, hasLength(2));
      expect(fake.measurements, isEmpty);
    },
  );

  test(
    'benchmark sorts successful delays first, times out last, no implicit switch',
    () async {
      final data = await call(select, {'group': 'Asia', 'benchmark': true});
      expect(data['totalEligible'], 3);
      expect(data['testedCount'], 3);
      expect(data['truncated'], false);
      expect(data['results'], [
        {'name': 'Provider HK', 'delay': 20},
        {'name': 'A', 'delay': 120},
        {'name': 'B', 'delay': -1},
      ]);
      expect(
        fake.measurements.map((m) => m.$1),
        everyElement('https://test.example/'),
      );
      expect(fake.selected, isEmpty);
      final auto = await call(select, {
        'group': 'Asia',
        'proxies': ['A', 'Provider HK'],
        'autoSelectBest': true,
        'testUrl': 'https://override.test/',
      });
      expect(fake.measurements.last.$1, 'https://override.test/');
      expect(auto['before'], 'A');
      expect(auto['after'], 'Provider HK');
      expect(auto['best'], 'Provider HK');
      expect(auto['totalEligible'], 3);
      expect(auto['testedCount'], 2);
      expect(auto['truncated'], true);
      expect(auto['confirmed'], true);
      expect(fake.selected, [('Asia', 'Provider HK')]);
      final none = await call(select, {
        'group': 'Asia',
        'proxies': ['B'],
        'autoSelectBest': true,
      });
      expect(none['best'], isNull);
      expect(none['confirmed'], false);
      expect(fake.selected, hasLength(1));
    },
  );

  test(
    'at most 30 candidates and 6 workers, with no dispatch for invalid arrays',
    () async {
      for (final args in <JsonMap>[
        {},
        {'proxy': 'A'},
        {'autoSelectBest': true},
        {'benchmark': true, 'testUrl': 'file:///a'},
        {'benchmark': true, 'proxies': fake.names.take(31).toList()},
        {
          'benchmark': true,
          'proxies': ['A', 1],
        },
      ]) {
        await reject(select, args);
      }
      await call(select, {
        'group': 'Asia',
        'autoSelectBest': true,
        'proxies': ['N3'],
      }, true);
      expect(fake.measurements, isEmpty);
      final data = await call(select, {'group': 'Big', 'benchmark': true});
      expect(data['totalEligible'], fake.names.length);
      expect(data['testedCount'], 30);
      expect(data['truncated'], true);
      expect(data['results'], hasLength(30));
      expect(fake.measurements, hasLength(30));
      expect(fake.peak, inInclusiveRange(2, 6));
      expect(fake.selected, isEmpty);
    },
  );

  test(
    'overlapping requests and service stop cannot expand a benchmark',
    () async {
      final gate = fake.waitForDelay = Completer<void>();
      const args = {'group': 'Big', 'autoSelectBest': true};
      final pending = call(select, args, true);
      await Future<void>.delayed(Duration.zero);
      expect(fake.inFlight, 6);
      expect(
        (await call(select, args, true))['error'],
        contains('in progress'),
      );
      await agent.stop();
      gate.complete();
      expect((await pending)['error'], contains('Runtime changed'));
      expect(fake.measurements, hasLength(6));
      expect(fake.selected, isEmpty);
    },
  );

  test('a timed out benchmark cannot dispatch later waves or switch', () async {
    agent = AgentService(
      source: fake,
      toolTimeout: const Duration(milliseconds: 50),
    );
    final gate = fake.waitForDelay = Completer<void>();
    final timeout = await call(select, {
      'group': 'Big',
      'autoSelectBest': true,
    }, true);
    expect(timeout['error'], contains('timeout'));
    gate.complete();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(fake.inFlight, 0);
    expect(fake.measurements.length, lessThanOrEqualTo(6));
    expect(fake.selected, isEmpty);
  });

  test(
    'probe_media_node checks only one requested mode on 1–5 named leaves',
    () async {
      for (final args in <JsonMap>[
        {},
        {
          'proxies': ['A'],
        },
        {'kind': 'health'},
        {
          'kind': 'full',
          'proxies': ['A'],
        },
        for (final invalid in [
          [],
          [''],
          ['A', 7],
          'A',
          fake.names.take(6).toList(),
        ])
          {'kind': 'gpt', 'proxies': invalid},
      ]) {
        await reject(media, args);
      }
      await call(media, {
        'kind': 'gpt',
        'proxies': ['missing'],
      }, true);
      expect(fake.checks, isEmpty);
      for (final kind in ['health', 'gpt', 'youtube']) {
        fake.checks.clear();
        final names = fake.names.take(kind == 'health' ? 5 : 1).toList();
        final data = await call(media, {'kind': kind, 'proxies': names});
        expect(fake.checks, [for (final name in names) (kind, name)]);
        expect(data['results'], hasLength(names.length));
        final first = data['results'].first;
        expect(
          first.keys,
          unorderedEquals(['name', 'outcome', 'checkedAt', kind]),
        );
        expect(first['outcome'], 'success');
        if (kind == 'health') expect(first[kind]['delay'], 70);
        if (kind == 'gpt') expect(first[kind]['region'], 'HK');
        if (kind == 'youtube') expect(first[kind]['region'], 'JP');
      }
      expect(fake.measurements, isEmpty);
    },
  );

  test(
    'pick best prompt scopes discovery, checks and final confirmation',
    () async {
      final result = (await rpc('prompts/get', {
        'name': 'slclash_pick_best_node',
        'arguments': {'group': 'Asia', 'requirement': 'ChatGPT'},
      }))['result'];
      final text = result['messages'].single['content']['text'];
      for (final term in [
        'Asia',
        'ChatGPT',
        'get_proxies',
        select,
        media,
        '确认',
      ]) {
        expect(text, contains(term));
      }
    },
  );
}
