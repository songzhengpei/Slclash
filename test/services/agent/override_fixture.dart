import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/agent/agent_override_source.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/services/settings/settings_apply_queue.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Keep the real queue and notifier write path. Replace only Android transport
// and preference persistence with observable in-memory endpoints.
class TestSettings extends SettingsApply {
  bool running = true;
  bool reject = false;
  bool failRestore = false;
  int attempts = 0;
  Completer<void>? holdApply;
  @override
  SettingsApplyStatus build() {
    final queue = SettingsApplyQueue(
      baseline: ref.read(configProvider),
      read: () => ref.read(configProvider),
      canApply: () => running,
      apply: (candidate, kind, latest) async {
        attempts++;
        await holdApply?.future;
        if (reject) throw StateError('privateToken');
      },
      restorePreferences: (before) async {
        ref.read(configOverridesProvider.notifier).value =
            before.configOverrides;
        if (failRestore) throw StateError('privateToken');
      },
      onStatus: (next) => state = next,
    );
    ref.listen(configProvider, (previous, next) {
      if (previous != null) queue.change(previous, next);
    });
    ref.onDispose(queue.dispose);
    return const SettingsApplyStatus(SettingsApplyPhase.idle);
  }
}

class OverrideFixture implements AgentOverrideSource {
  final settings = TestSettings();
  ProviderContainer? _container;
  String? get queuePhase => _container?.read(settingsApplyProvider).phase.name;
  void dispose() => _container?.dispose();
  Config config = const Config(
    currentProfileId: 1,
    themeProps: defaultThemeProps,
  );
  String? scope = '1:owner';
  int ownerWrites = 0, writes = 0, validations = 0;
  bool valid = true;
  bool coreReady = true;
  Completer<void>? validating;
  final base = <String, dynamic>{
    'ipv6': false,
    'mode': 'rule',
    'mixed-port': 7893,
    'secret': 'privateSecret',
    'authentication': ['alice:privatePass'],
    'rules': ['MATCH,DIRECT'],
    'dns': {
      'enable': true,
      'nameserver': ['1.1.1.1'],
    },
  };
  EffectiveConfig? candidate;

  @override
  Future<OverrideSnapshot> snapshot() async => OverrideSnapshot(
    config,
    scope,
    sha256.convert(utf8.encode(jsonEncode(base))).toString(),
  );

  @override
  Future<EffectiveConfig> compose(OverrideSnapshot input) async =>
      candidate = synthesizeEffectiveConfig(
        source: base,
        scopeKey: input.local,
        overrides: input.overrides,
      );

  @override
  Future<CoreValidation> validate(String yaml) async {
    if (!coreReady) return CoreValidation.skipped;
    validations++;
    await validating?.future;
    return valid ? CoreValidation.passed : CoreValidation.rejected;
  }

  @override
  Future<String> createScope(int id) async {
    ownerWrites++;
    return scope = '$id:new';
  }

  @override
  Future<OverrideResult> submit(
    OverrideSnapshot expected,
    ConfigOverrides next,
    bool Function() live,
  ) async {
    if (!expected.same(await snapshot()) || !live()) throw staleProposal;
    writes++;
    final container = _container ??= ProviderContainer(
      overrides: [
        ...buildConfigOverrides(config),
        settingsApplyProvider.overrideWith(() => settings),
      ],
    );
    final result = await submitAgentOverrides(container, expected, next);
    config = container.read(configProvider);
    return result;
  }
}
