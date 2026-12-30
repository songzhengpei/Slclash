import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/agent/agent_override_source.dart';
import 'package:fl_clash/services/agent/agent_service.dart';
import 'package:fl_clash/services/agent/mcp_http_server.dart';
import 'package:fl_clash/services/agent/mcp_protocol.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/services/profile_source_mutation.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_agent_data_source.dart';
import 'override_fixture.dart';

const preview = 'preview_config_override';
const apply = 'apply_config_override';
const edit = {
  'setFields': {'mode': 'direct'},
};

Future<JsonMap> call(
  AgentService agent,
  String name,
  JsonMap args, {
  bool error = false,
}) async {
  final reply = await agent.protocol.handle({
    'jsonrpc': '2.0',
    'id': 1,
    'method': 'tools/call',
    'params': {'name': name, 'arguments': args},
  });
  final result = reply!['result'];
  expectSync(result['isError'], error, reason: reply.toString());
  return jsonDecode(result['content'].single['text']);
}

class _Unavailable extends FakeAgentDataSource {
  @override
  Future<JsonMap> runtime() async => {'available': false};

  @override
  Future<JsonMap> session() async => throw StateError('sensitive');
}

ProviderContainer mountSettings(OverrideFixture fixture) {
  final container = ProviderContainer(
    overrides: [
      ...buildConfigOverrides(fixture.config),
      currentProfileProvider.overrideWithValue(
        const Profile(
          id: 1,
          url: 'https://example.org/feed',
          autoUpdateDuration: Duration.zero,
        ),
      ),
      effectiveConfigProvider.overrideWith(
        (ref) async => synthesizeEffectiveConfig(
          source: fixture.base,
          scopeKey: fixture.scope!,
          overrides: ref.watch(configOverridesProvider),
        ),
      ),
      settingsApplyProvider.overrideWith(() => fixture.settings),
    ],
  );
  globalState.container = container;
  addTearDown(container.dispose);
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late OverrideFixture fixture;
  setUp(() {
    fixture = OverrideFixture();
    addTearDown(fixture.dispose);
  });

  for (final config in const [
    McpServerConfig(),
    McpServerConfig(host: '0.0.0.0', bearerToken: 'key'),
    McpServerConfig(host: '0.0.0.0'),
  ]) {
    final blocked = config.host == '0.0.0.0' && config.bearerToken.isEmpty;
    test(
      'secret access on ${config.host} token set: ${config.bearerToken.isNotEmpty}',
      () async {
        final fake = FakeAgentDataSource();
        final agent = AgentService(
          source: fake,
          overrides: fixture,
          config: config,
        );
        addTearDown(agent.stop);
        for (final name in [
          'run_full_checkup',
          'get_effective_config',
          preview,
        ]) {
          final data = await call(agent, name, {
            'includeSecrets': true,
            if (name == 'get_effective_config') 'section': 'general',
            if (name == preview) ...edit,
          }, error: blocked);
          if (blocked) {
            expect(data['error'], contains('局域网免密'));
            expect(data['error'], contains('ADB'));
            expect(data, isNot(contains('proposalId')));
            expect(fake.started, isEmpty);
            expect(fixture.validations, 0);
          } else if (name == preview) {
            expect(data['proposalId'], isNotEmpty);
          } else {
            expect(data['secretsIncluded'], true);
          }
        }
        final masked = await call(agent, 'get_effective_config', {
          'section': 'general',
        });
        expect(masked['secret'], '******');
        expect((await call(agent, preview, edit))['valid'], true);
      },
    );
  }

  test(
    'unavailable sections preserve other evidence and omit raw exceptions',
    () async {
      final agent = AgentService(source: _Unavailable());
      addTearDown(agent.stop);
      final data = await call(agent, 'run_full_checkup', {});
      expect(data['session']['reason'], 'read_failed');
      expect(data['runtime']['reason'], 'service_unavailable');
      expect(data['configAudit']['available'], true);
      expect(data.toString(), isNot(contains('sensitive')));
    },
  );

  test('same owner refresh rejects both stale apply and undo', () async {
    final agent = AgentService(
      source: FakeAgentDataSource(),
      overrides: fixture,
    );
    addTearDown(agent.stop);
    fixture.settings.running = false;
    final first = await call(agent, preview, edit);
    expect(first['coreValidated'], true);
    fixture.base['log-level'] = 'info';
    final stale = await call(agent, apply, {
      'proposalId': first['proposalId'],
    }, error: true);
    expect(stale['error'], 'stale_proposal');
    expect(fixture.writes, 0);

    fixture.coreReady = false;
    final fresh = await call(agent, preview, edit);
    expect(fresh['valid'], true);
    expect(fresh['coreValidated'], false);
    expect(fixture.validations, 1);
    final result = await call(agent, apply, {
      'proposalId': fresh['proposalId'],
    });
    expect(result['confirmed'], true);
    fixture.base['log-level'] = 'debug';
    final undo = await call(agent, apply, {'rollbackLast': true}, error: true);
    expect(undo['error'], 'stale_proposal');
    expect(fixture.writes, 1);
  });

  test(
    'final commit gate rechecks actual subscription bytes after a queued refresh',
    () async {
      final home = await Directory.systemTemp.createTemp('mcp-digest-');
      AppPath.useDirectoryForTesting(home);
      addTearDown(() async {
        AppPath.resetForTesting();
        await home.delete(recursive: true);
      });
      final file = File(await appPath.getProfilePath('1'));
      await file.parent.create(recursive: true);
      await file.writeAsString('mode: rule\n');
      final container = mountSettings(fixture);
      const source = SlClashOverrideSource();
      await source.createScope(1);
      final before = await source.snapshot();
      expect(
        before.sourceDigest,
        sha256.convert(await file.readAsBytes()).toString(),
      );
      final next = before.overrides.setField('log-level', 'debug');
      final gate = Completer<void>();
      final refresh = profileSourceMutationOwner.readCommitted(1, () async {
        await gate.future;
        await file.writeAsString('mode: direct\n');
      });
      final submitting = source.submit(before, next, () => true);
      gate.complete();
      await refresh;
      await expectLater(submitting, throwsA(same(staleProposal)));
      expect(container.read(configOverridesProvider), before.overrides);
      final after = await source.snapshot();
      expect(after.scopeKey, before.scopeKey);
      expect(after.same(before), false);
      expect(await file.readAsString(), 'mode: direct\n');
    },
  );

  test(
    'runtime controls scope log-level to active profile and round-trip set_mode cleanly',
    () async {
      fixture.settings.running = false;
      fixture.base['log-level'] = 'warning';
      final container = mountSettings(fixture);
      final agent = AgentService();
      addTearDown(agent.stop);
      Future<JsonMap> level(String value) => call(agent, 'control_runtime', {
        'action': 'set_log_level',
        'logLevel': value,
      });
      final debug = await level('debug');
      expect(debug['persisted'], true);
      expect(debug['scope'], 'profile');
      expect(debug['profileId'], 1);
      expect(debug['previousValue'], 'warning');
      expect(debug['previousSource'], 'profile');
      expect(debug['afterValue'], 'debug');
      expect(debug['phase'], 'deferred');
      expect(
        container.read(configOverridesProvider).global.containsKey('log-level'),
        false,
      );
      expect(
        container
            .read(configOverridesProvider)
            .profiles[fixture.scope]
            ?.fields['log-level'],
        'debug',
      );
      final direct = await call(agent, 'control_runtime', {
        'action': 'set_mode',
        'mode': 'direct',
      });
      expect(direct['persisted'], true);
      expect(direct['scope'], 'global');
      expect(direct['previousValue'], 'rule');
      expect(direct['previousSource'], 'profile');
      expect(direct['afterValue'], 'direct');
      expect(direct['effectiveMode'], 'direct');
      expect(direct['phase'], 'deferred');
      final backToRule = await call(agent, 'control_runtime', {
        'action': 'set_mode',
        'mode': 'rule',
      });
      expect(backToRule['persisted'], true);
      expect(backToRule['scope'], 'global');
      expect(backToRule['previousValue'], 'direct');
      expect(backToRule['previousSource'], 'globalOverride');
      expect(backToRule['afterValue'], 'rule');
      expect(backToRule['clearedOverride'], true);
      expect(backToRule['global'], isNull);
      expect(backToRule['effectiveMode'], 'rule');
      expect(container.read(configOverridesProvider).global, isEmpty);
      final clear = await level('default');
      expect(clear['scope'], 'profile');
      expect(clear['previousSource'], 'profileOverride');
      expect(clear['previousValue'], 'debug');
      expect(clear['clearedOverride'], true);
      expect(clear.containsKey('afterValue'), false);
      expect(container.read(configOverridesProvider).profiles, isEmpty);
      final effective = await container.read(effectiveConfigProvider.future);
      expect(effective!.resolved['log-level'], 'warning');
    },
  );

  test('set_log_level fails cleanly when there is no active profile', () async {
    fixture.settings.running = false;
    final container = ProviderContainer(
      overrides: [
        ...buildConfigOverrides(const Config(themeProps: defaultThemeProps)),
        currentProfileProvider.overrideWithValue(null),
        settingsApplyProvider.overrideWith(() => fixture.settings),
      ],
    );
    globalState.container = container;
    addTearDown(container.dispose);
    final agent = AgentService();
    addTearDown(agent.stop);
    final missing = await call(agent, 'control_runtime', {
      'action': 'set_log_level',
      'logLevel': 'debug',
    }, error: true);
    expect(missing['error'], 'No active profile');
  });

  testWidgets('12s timeout is unconfirmed and the queue may finish later', (
    tester,
  ) async {
    final agent = AgentService(
      source: FakeAgentDataSource(),
      overrides: fixture,
    );
    final hold = fixture.settings.holdApply = Completer<void>();
    try {
      final proposal = await call(agent, preview, edit);
      final pending = call(agent, apply, {
        'proposalId': proposal['proposalId'],
      });
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(fixture.settings.attempts, 1);
      await tester.pump(const Duration(seconds: 11));
      final result = await pending;
      expect(result['phase'], 'timeout');
      expect(result['confirmed'], false);
      expect(result['unconfirmed'], true);
      expect(result['mayStillApply'], true);
      expect(result['rolledBack'], false);
      expect(result['error'], contains('run_full_checkup'));
      expect(fixture.writes, 1);
    } finally {
      hold.complete();
      await tester.pump();
      await tester.pump(Duration.zero);
      await agent.stop();
    }
    expect(fixture.queuePhase, 'applied');
  });
}
