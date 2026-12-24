import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/network_diagnostics_http.dart';
import 'package:fl_clash/services/agent/agent_service.dart';
import 'package:fl_clash/services/agent/mcp_protocol.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_agent_data_source.dart';
import 'override_fixture.dart';

void main() {
  test('pinned HTTPS negotiates TLS before sending any HTTP data', () async {
    final local = InternetAddress.loopbackIPv4;
    final server = await ServerSocket.bind(local, 0);
    addTearDown(server.close);
    final first = Completer<int>();
    server.listen((socket) async {
      try {
        first.complete((await socket.first).first);
      } finally {
        socket.destroy();
      }
    });
    final result = await diagnosticsHttpGet(
      uri: Uri.parse('https://probe.invalid:${server.port}/'),
      pinnedAddress: local,
      timeout: const Duration(seconds: 3),
    );
    expect(await first.future.timeout(const Duration(seconds: 3)), 0x16);
    expect(result, isNull);
  });

  test(
    'pinned HTTP keeps original Host, reads headers and never follows redirects',
    () async {
      final local = InternetAddress.loopbackIPv4;
      final server = await HttpServer.bind(local, 0);
      addTearDown(() => server.close(force: true));
      final requests = <String?>[];
      server.listen((request) async {
        requests.add(request.headers.host);
        request.response.statusCode = 302;
        request.response.headers.set('Location', '/elsewhere');
        await request.response.close();
      });
      final result = await diagnosticsHttpGet(
        uri: Uri.parse('http://probe.invalid:${server.port}/'),
        pinnedAddress: local,
        timeout: const Duration(seconds: 3),
      );
      expect(result?.statusCode, 302);
      expect(requests, ['probe.invalid']);
    },
  );

  late AgentService agent;
  late OverrideFixture fixture;
  const preview = 'preview_config_override';
  const apply = 'apply_config_override';
  const edit = {
    'setFields': {'mode': 'direct'},
  };

  setUp(() {
    fixture = OverrideFixture();
    agent = AgentService(source: FakeAgentDataSource(), overrides: fixture);
  });
  tearDown(() async {
    fixture.dispose();
    await agent.stop();
  });

  Future<JsonMap> tool(String name, JsonMap args) async {
    final response = await agent.protocol.handle({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'tools/call',
      'params': {'name': name, 'arguments': args},
    });
    return jsonDecode(response!['result']['content'][0]['text']);
  }

  test(
    'craft prompt requires evidence, impact review, confirmation and undo',
    () async {
      final response = await agent.protocol.handle({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'prompts/get',
        'params': {
          'name': 'slclash_craft_override',
          'arguments': {'goal': 'test goal', 'scope': 'global'},
        },
      });
      final text =
          response!['result']['messages'].single['content']['text'] as String;
      for (final term in [
        'test goal',
        'global',
        'get_effective_config',
        'trace_target',
        preview,
        'Diff',
        'applyKind',
        '确认',
        apply,
        'rollbackLast: true',
      ]) {
        expect(text, contains(term));
      }
    },
  );

  test(
    'reset and clear preserve other owners and never remove credentials',
    () async {
      const empty = ConfigOverrides.empty();
      final base = empty
          .setField('mode', 'rule', scope: '1:other')
          .setField('log-level', 'warning');
      fixture.config = fixture.config.copyWith(
        configOverrides: base.setField('mode', 'direct', scope: fixture.scope),
      );
      fixture.settings.running = false;
      final proposal = await tool(preview, {'resetScope': true});
      expect(proposal['valid'], true);
      await tool(apply, {'proposalId': proposal['proposalId']});
      expect(fixture.config.configOverrides, base);
      for (final data in <JsonMap>[
        {},
        {'resetScope': true},
        {
          'clearFields': ['mode'],
        },
        {'yamlPatch': ''},
      ]) {
        final result = await tool(preview, data);
        expect(result['noChanges'], true);
        expect(result, isNot(contains('proposalId')));
      }
      for (final yaml in [
        'authentication: [alice:privateToken]',
        'secret: privateToken',
        'proxies: [{name: Home, type: tailscale, auth-key: privateToken}]',
      ]) {
        final stored = base.setYamlPatch(fixture.scope!, yaml);
        fixture.config = fixture.config.copyWith(configOverrides: stored);
        for (final args in [
          {'resetScope': true},
          {'yamlPatch': ''},
        ]) {
          final invalid = await tool(preview, args);
          expect(invalid['valid'], false);
          expect(invalid['error'], contains('客户端本地管理'));
          expect(invalid, isNot(contains('proposalId')));
          expect(invalid.toString(), isNot(contains('privateToken')));
          expect(fixture.config.configOverrides, stored);
        }
      }
    },
  );

  test(
    'routing field wins over patch, unrelated YAML survives, empty string clears patch',
    () async {
      fixture.settings.running = false;
      fixture.config = fixture.config.copyWith(
        configOverrides: const ConfigOverrides.empty().setYamlPatch(
          fixture.scope!,
          'mode: global\nrules: [old]\nsniffer:\n  enable: true',
        ),
      );
      final proposal = await tool(preview, {
        'setFields': {
          'mode': 'direct',
          'rules': ['MATCH,DIRECT'],
        },
      });
      expect(fixture.candidate!.resolved['mode'], 'direct');
      expect(fixture.candidate!.resolved['rules'], ['MATCH,DIRECT']);
      await tool(apply, {'proposalId': proposal['proposalId']});
      final patch =
          fixture.config.configOverrides.profiles[fixture.scope]!.yamlPatch!;
      expect(patch, contains('sniffer'));
      expect(patch, isNot(contains('mode')));
      final clear = await tool(preview, {
        'yamlPatch': '',
        'clearFields': ['rules'],
      });
      await tool(apply, {'proposalId': clear['proposalId']});
      final entry = fixture.config.configOverrides.profiles[fixture.scope]!;
      expect(entry.yamlPatch, isNull);
      expect(entry.fields, {'mode': 'direct'});
    },
  );

  test(
    'stop while validation is pending cannot repopulate the cache',
    () async {
      final wait = fixture.validating = Completer<void>();
      final pending = tool(preview, edit);
      await Future<void>.delayed(Duration.zero);
      expect(fixture.validations, 1);
      await agent.stop();
      wait.complete();
      final result = await pending;
      expect(result['error'], 'stale_proposal');
      expect(result, isNot(contains('proposalId')));
    },
  );

  test(
    'parallel submit consumes once and service stop also invalidates undo',
    () async {
      final proposal = await tool(preview, edit);
      final args = {'proposalId': proposal['proposalId']};
      final results = await Future.wait([tool(apply, args), tool(apply, args)]);
      expect(results.where((r) => r['confirmed'] == true), hasLength(1));
      expect(fixture.writes, 1);
      await agent.stop();
      expect(
        (await tool(apply, {'rollbackLast': true}))['error'],
        'nothing_to_rollback',
      );
    },
  );

  test(
    'failed preference recovery is not reported as a successful rollback',
    () async {
      fixture.settings.reject = true;
      fixture.settings.failRestore = true;
      final proposal = await tool(preview, edit);
      final result = await tool(apply, {'proposalId': proposal['proposalId']});
      expect(result['confirmed'], false);
      expect(result['rolledBack'], false);
      expect(result.toString(), isNot(contains('privateToken')));
    },
  );
}
