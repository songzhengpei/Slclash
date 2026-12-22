import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/services/agent/agent_redaction.dart';
import 'package:fl_clash/services/agent/agent_service.dart';
import 'package:fl_clash/services/agent/mcp_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_agent_data_source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeAgentDataSource fake;
  late AgentService agent;
  setUp(() {
    fake = FakeAgentDataSource();
    agent = AgentService(source: fake);
  });
  tearDown(() async {
    await agent.stop();
    CoreEventTypeLease.resetForTest();
  });

  Future<JsonMap> invoke(String method, String name, JsonMap args) async {
    final response = await agent.protocol.handle({
      'jsonrpc': '2.0',
      'id': 42,
      'method': method,
      'params': {'name': name, 'arguments': args},
    });
    expect(response, isNot(contains('error')));
    return response!['result'];
  }

  Future<JsonMap> call(String name, [JsonMap args = const {}]) async {
    final result = await invoke('tools/call', name, args);
    expect(result['isError'], isFalse, reason: name);
    return jsonDecode(result['content'].single['text']);
  }

  test('a missing profile does not hide other checkup evidence', () async {
    fake.config = null;
    fake.diagnosticsAvailable = false;
    final data = await call('run_full_checkup');
    expect(data['configAudit']['available'], false);
    expect(data['configAudit']['reason'], 'config_unavailable');
    expect(data['healthCheckup']['status'], 'unavailable');
    expect(data['healthCheckup'], isNot(contains('interpretationRules')));
    expect(data['session']['vpnState'], 'RUNNING');
    expect((await call('get_effective_config'))['available'], false);
    expect(fake.probes, 0);
  });

  test(
    'MCP log capture resumes after a core reconnect without a page change',
    () {
      final changes = <bool>[];
      var ready = false;
      CoreEventTypeLease.readyForTest = () => ready;
      CoreEventTypeLease.setLoggingForTest = changes.add;
      agent.logs.start();
      expect(changes, isEmpty);
      ready = true;
      CoreEventTypeLease.syncLogStream(CoreStatus.connected);
      CoreEventTypeLease.syncLogStream(CoreStatus.disconnected);
      CoreEventTypeLease.syncLogStream(CoreStatus.connected);
      CoreEventTypeLease.syncLogStream(CoreStatus.connected);
      agent.logs.stop();
      expect(changes, [true, true, false]);
    },
  );

  test(
    'all projections preserve routing data, mask credentials and never mutate the source',
    () async {
      final before = jsonEncode(fake.config!.resolved);
      for (final section in configSections) {
        final data = await call('get_effective_config', {'section': section});
        expect(data['secretsIncluded'], false);
        expect(
          jsonEncode(data),
          isNot(matches(RegExp('private[A-Z]'))),
          reason: section,
        );
        if (section == 'all') {
          expect(data['authentication'].first, 'alice:••••••');
          expect(data['secret'], isNot('privateSecret'));
          expect(data['external-controller'], '');
          expect(
            data['fields']['external-controller']['configuredValue'],
            '0.0.0.0:9090',
          );
          final node = data['proxies'].single;
          for (final key in credentialKeys) {
            expect(node[key], '******', reason: key);
          }
          expect(node['name'], 'Node');
          expect(node['server'], 'proxy.test');
          expect(node['type'], 'vless');
          expect(node['port'], 443);
          expect(node['tls'], true);
          expect(data['rules'], hasLength(3));
          expect(data['dns']['nameserver'], contains('1.1.1.1'));
          expect(data['sniffer']['enable'], true);
          final url = data['proxy-providers']['nodes']['url'];
          expect(url, startsWith('https://feed.test/list'));
          expect(url, contains('lang=en'));
          final field = data['fields']['dns.ipv6'];
          expect(field['configuredValue'], true);
          expect(field['value'], false);
          expect(field['source'], 'profileOverride');
          expect(field['constraint'], isNotEmpty);
        }
      }
      final full = await call('get_effective_config', {
        'section': 'all',
        'includeSecrets': true,
      });
      expect(full['secretsIncluded'], true);
      for (final entry in fake.config!.resolved.entries) {
        expect(full[entry.key], entry.value, reason: entry.key);
      }
      expect(jsonEncode(fake.config!.resolved), before);
    },
  );

  test('rule query matches before limiting and reports totals', () async {
    final data = await call('get_effective_config', {
      'section': 'rules',
      'ruleQuery': 'EXAMPLE',
      'ruleLimit': 1,
    });
    expect(data['totalRules'], 3);
    expect(data['returnedRules'], 1);
    expect(data['truncated'], true);
    expect(data['rules'], ['DOMAIN,example.org,DIRECT']);
    expect((await call('get_effective_config'))['section'], 'overview');
  });

  test(
    'full checkup starts independent reads together and probes only on request',
    () async {
      fake.config = configFixture(empty: true);
      fake.barrier = Completer();
      final pending = call('run_full_checkup');
      await Future<void>.delayed(Duration.zero);
      fake.barrier!.complete();
      expect(fake.started, {'session', 'config', 'pause', 'runtime', 'health'});
      final data = await pending;
      expect(data.containsKey('networkProbe'), false);
      expect(fake.probes, 0);
      expect(data['smartPause']['entries'], hasLength(10));
      expect(data['smartPause']['entries'].first['timestamp'], 11);
      expect(
        data['session']['settingsFence']['vpn']['receipt']['tunStarted'],
        true,
      );
      expect(data['runtime']['dashboardInsights']['tcp'], 5);
      expect(data['healthCheckup']['sections'], isNull);
      expect(data['healthCheckup']['attentionSections'], isNotEmpty);
      expect(
        data['healthCheckup']['interpretationRules'],
        contains(contains('无样本')),
      );
      final audit = data['configAudit'];
      expect(audit['profile'], {'id': 1, 'type': 'url', 'name': 'demo'});
      for (final key in [
        'isMinimalNoRules',
        'dnsIpv6Suppressed',
        'controllerBlocked',
        'mixedPortAutomatic',
        'systemDnsAppended',
      ]) {
        expect(audit[key], true, reason: key);
      }
      expect(audit['overrideCounts'], {'global': 1, 'profile': 1});
      expect(jsonEncode(data), isNot(contains('private')));
      final probed = await call('run_full_checkup', {
        'probeNetwork': true,
        'smartPauseLimit': 1,
        'hours': 168,
      });
      expect(fake.probes, 1);
      expect(probed['networkProbe']['targets']['GitHub']['chains'], ['Node']);
      expect(probed['smartPause']['entries'], hasLength(1));
      expect(probed['healthCheckup']['hours'], 168);
    },
  );

  test(
    'health handles unsupported, disabled, failed, 24h and 168h snapshots',
    () async {
      fake.diagnosticsAvailable = false;
      expect((await call('get_health_checkup'))['status'], 'unavailable');
      expect(fake.reads, 0);
      fake.diagnosticsAvailable = true;
      fake.enabled = false;
      expect((await call('get_health_checkup'))['status'], 'disabled');
      fake.enabled = true;
      fake.failRead = true;
      expect((await call('get_health_checkup'))['status'], 'unavailable');
      fake.failRead = false;
      final data = await call('get_health_checkup');
      expect(data['hours'], 24);
      expect(data['status'], 'ok');
      expect(data['build'], 123);
      expect(data['version'], '1.2.3');
      expect(data['window']['startMs'], 77 * Duration.millisecondsPerHour);
      expect(data['coverage'], {
        'lost': 2,
        'unconfirmed': 3,
        'exitHistoryAvailable': true,
        'remoteLastConfirmedMs': 100 * Duration.millisecondsPerHour + 1,
        'hasSamples': true,
      });
      expect(data['attentionCount'], 1);
      expect(data['attentionSections'].single['attention'], true);
      expect(data['sections'].toString(), contains('1 / 5'));
      expect(data['sections'].toString(), contains('64 MiB'));
      for (final term in ['分母', '不可相加', '无样本', '切网清理']) {
        expect(data['interpretationRules'].toString(), contains(term));
      }
      final week = await call('get_health_checkup', {
        'hours': 168,
        'zh': false,
      });
      expect(week['sections'].last['title'], 'Daily overview');
      expect(week['interpretationRules'].first, contains('Denominators'));
    },
  );

  test(
    'connections combine process, rule and host filters without hiding traffic',
    () async {
      final data = await call('get_connections', {
        'query': 'EXAMPLE',
        'process': 'APP',
        'rule': 'domain',
      });
      final item = data['connections'].single;
      expect(item['metadata']['host'], 'example.org');
      expect(item['metadata']['destinationIP'], '192.0.2.1');
      expect(item['metadata']['destinationPort'], '443');
      expect(item['metadata']['process'], 'com.app');
      expect(item['chains'], ['Node', 'Auto']);
      expect(item['upload'], 100);
      expect(item['download'], 200);
      for (final key in ['query', 'process', 'rule']) {
        expect(
          (await call('get_connections', {key: 'missing'}))['connections'],
          isEmpty,
        );
      }
      expect(
        (await call('get_connections', {'limit': 1}))['connections'],
        hasLength(1),
      );
    },
  );

  test(
    'provider and Geo history inspection keeps backoff and hides URL tokens',
    () async {
      final data = await call('get_providers_and_resources');
      expect(data['providers'].single['count'], 3);
      expect(data['rule-providers']['ads']['url'], contains('feed.test/list'));
      expect(jsonEncode(data), isNot(contains('private')));
      final plan = data['resourceUpdatePlan'];
      expect(plan['mode'], 'daily');
      expect(
        plan['resources'].keys,
        unorderedEquals(['geoip', 'geosite', 'mmdb', 'asn']),
      );
      expect(plan['resources']['geoip']['due'], false);
      expect(plan['resources']['geoip']['failure'], 'timeout');
      expect(plan['resources']['geoip']['retryAt'], 4000);
      expect(fake.probes, 0);
    },
  );

  test(
    'two log owners remain independent through delayed readiness and release',
    () {
      const log = CoreEventType.log;
      final page = Object();
      final changes = <bool>[];
      var ready = false;
      CoreEventTypeLease.readyForTest = () => ready;
      CoreEventTypeLease.setLoggingForTest = changes.add;
      CoreEventTypeLease.acquire(log, page);
      agent.logs.start();
      agent.logs.start();
      expect(changes, isEmpty);
      ready = true;
      CoreEventTypeLease.release(log, page);
      expect(changes, [true]);
      expect(CoreEventTypeLease.hasOwner(log), true);
      CoreEventTypeLease.acquire(log, page);
      agent.logs.stop();
      expect(changes, [true]);
      CoreEventTypeLease.release(log, page);
      expect(changes, [true, false]);
      expect(CoreEventTypeLease.hasOwner(log), false);
      agent.logs.start();
      agent.logs.stop();
      expect(changes, [true, false, true, false]);
    },
  );

  test(
    'real event batches evict at 500, filter newest first and stop collecting',
    () async {
      final buffer = agent.logs;
      buffer.start();
      coreEventManager.sendEvent(
        CoreEvent(
          type: CoreEventType.log,
          data: [
            for (var i = 0; i <= 500; i++)
              {'Payload': 'DNS $i', 'LogLevel': i.isEven ? 'error' : 'info'},
          ],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(buffer.bufferedCount, 500);
      expect(buffer.query(limit: 501).last.payload, 'DNS 1');
      expect(buffer.query(), hasLength(100));
      final data = await call('get_logs', {
        'query': 'dNs',
        'level': 'warning',
        'limit': 2,
      });
      expect(data['capturing'], true);
      expect(data['bufferCapacity'], 500);
      expect(data['bufferedCount'], 500);
      expect(data['logs'].map((e) => e['payload']), ['DNS 500', 'DNS 498']);
      expect(buffer.query(text: 'other'), isEmpty);
      buffer.stop();
      buffer.onLogs([Log.app('after')]);
      expect(buffer.query().first.payload, 'DNS 500');
      expect((await call('get_logs'))['capturing'], false);
    },
  );

  test(
    'both prompts specify evidence, inputs, reporting guidance and defaults',
    () async {
      Future<String> prompt(String name, JsonMap args) async => (await invoke(
        'prompts/get',
        name,
        args,
      ))['messages'].single['content']['text'];
      final issue = await prompt('slclash_diagnose_issue', {
        'symptom': 'slow',
        'target': 'foo.test',
      });
      for (final term in [
        'slow',
        'foo.test',
        'run_full_checkup',
        'get_connections',
        'get_logs',
        'get_effective_config',
        'get_providers_and_resources',
      ]) {
        expect(issue, contains(term));
      }
      const review = 'slclash_review_health_report';
      final health = await prompt(review, {});
      for (final term in [
        'get_health_checkup',
        '24',
        '分母',
        '用户配置建议',
        '开发者 App Bug 线索',
      ]) {
        expect(health, contains(term));
      }
      expect(await prompt(review, {'hours': '168'}), contains('168'));
    },
  );

  test(
    'Android read bridge tolerates absent, malformed and valid snapshots',
    () async {
      final bridge = Service();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(
        () => messenger.setMockMethodCallHandler(bridge.methodChannel, null),
      );
      for (final raw in [null, '{', '[]', '{"entries":[]}']) {
        messenger.setMockMethodCallHandler(bridge.methodChannel, (call) async {
          expect(call.method, 'getSmartPauseDiagnostics');
          return raw;
        });
        expect(
          await bridge.getSmartPauseDiagnostics(),
          raw == '{"entries":[]}' ? {'entries': []} : null,
        );
      }
    },
  );
}
