import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/override_scope.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/services/mihomo_config/structural_config_diff.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:fl_clash/services/profile_source_mutation.dart';
import 'package:fl_clash/services/settings/settings_apply_queue.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'mcp_protocol.dart';

const staleProposal = McpToolFailure('stale_proposal');

class OverrideSnapshot {
  const OverrideSnapshot(this.config, this.scopeKey, this.sourceDigest);
  final Config config;
  final String? scopeKey;
  final String sourceDigest;
  int get id => config.currentProfileId!;
  ConfigOverrides get overrides => config.configOverrides;

  // No valid owner token can be this value. This key is never persisted.
  String get local => scopeKey ?? profileScopeKey(id, 'preview');

  bool matches(Config current) =>
      current.currentProfileId == id &&
      current.configOverrides == overrides &&
      deepConfigEquals(runtimeSettings(config), runtimeSettings(current));

  bool same(OverrideSnapshot other) =>
      sourceDigest == other.sourceDigest &&
      scopeKey == other.scopeKey &&
      matches(other.config);

  OverrideSnapshot after(ConfigOverrides next) => OverrideSnapshot(
    config.copyWith(configOverrides: next),
    scopeKey,
    sourceDigest,
  );

  OverrideSnapshot bind(String key) {
    if (scopeKey != null ||
        !key.startsWith('$id:') ||
        overrides.profiles.containsKey(key)) {
      throw staleProposal;
    }
    final profiles = {...overrides.profiles};
    final entry = profiles.remove(local);
    if (entry != null) profiles[key] = entry;
    return OverrideSnapshot(
      config.copyWith(
        configOverrides: ConfigOverrides(
          global: overrides.global,
          profiles: profiles,
        ),
      ),
      key,
      sourceDigest,
    );
  }
}

typedef OverrideResult = ({String phase, bool rolledBack});

enum CoreValidation { skipped, passed, rejected }

abstract interface class AgentOverrideSource {
  Future<OverrideSnapshot> snapshot();
  Future<EffectiveConfig> compose(OverrideSnapshot input);
  Future<CoreValidation> validate(String yaml);
  Future<String> createScope(int id);
  Future<OverrideResult> submit(
    OverrideSnapshot expected,
    ConfigOverrides next,
    bool Function() live,
  );
}

class SlClashOverrideSource implements AgentOverrideSource {
  const SlClashOverrideSource();
  ProviderContainer get _container => globalState.container;

  void _check(OverrideSnapshot expected) {
    final profile = _container.read(currentProfileProvider);
    if (profile == null ||
        profile.id != expected.id ||
        !expected.matches(_container.read(configProvider))) {
      throw staleProposal;
    }
    if (profile.overwriteType == OverwriteType.script) {
      throw const McpToolFailure(
        'Script profiles require local preview to avoid executing XHR',
      );
    }
  }

  // Caller holds the profile's source gate. A refresh can replace the bytes
  // without changing either the URL or the owner marker.
  Future<OverrideSnapshot> _readCommitted(Config config) async {
    final id = config.currentProfileId!;
    final home = await appPath.homeDirPath;
    await requireSettledProfileSource(home, id);
    final owner = await readProfileOwner(home, id);
    final file = File(await appPath.getProfilePath(id.toString()));
    final String digest;
    try {
      digest = (await sha256.bind(file.openRead()).single).toString();
    } on FileSystemException {
      throw staleProposal;
    }
    final value = OverrideSnapshot(
      config,
      owner == null ? null : profileScopeKey(id, owner),
      digest,
    );
    _check(value);
    return value;
  }

  @override
  Future<OverrideSnapshot> snapshot() async {
    final config = _container.read(configProvider);
    final id = config.currentProfileId;
    if (id == null) throw const McpToolFailure('No active profile');
    return profileSourceMutationOwner.readCommitted(
      id,
      () => _readCommitted(config),
    );
  }

  @override
  Future<EffectiveConfig> compose(OverrideSnapshot input) async {
    final setup = await _container.read(setupStateProvider(input.id).future);
    if (setup.profileId != input.id ||
        setup.overwriteType == OverwriteType.script) {
      throw staleProposal;
    }
    EffectiveConfig? result;
    await _container
        .read(setupActionProvider.notifier)
        .getProfile(
          setupState: setup,
          patchConfig: input.config.patchClashConfig.copyWith.tun(
            enable: false,
          ),
          settingsSnapshot: input.config,
          preview: true,
          unownedPreviewScope: input.local,
          onEffective: (value) => result = value,
        );
    if (result?.scopeKey != input.local) throw staleProposal;
    return result!;
  }

  @override
  Future<CoreValidation> validate(String yaml) async {
    if (!coreController.isCompleted) return CoreValidation.skipped;
    return (await coreController.validateConfigWithData(yaml)).isEmpty
        ? CoreValidation.passed
        : CoreValidation.rejected;
  }

  @override
  Future<String> createScope(int id) async {
    final key = profileScopeKey(
      id,
      await captureProfileOwner(await appPath.homeDirPath, id),
    );
    _container.invalidate(overrideScopeProvider);
    return key;
  }

  @override
  Future<OverrideResult> submit(
    OverrideSnapshot expected,
    ConfigOverrides next,
    bool Function() live,
  ) async {
    late Future<OverrideResult> result;
    // Close the final check/write race under the source gate. Release it
    // before waiting for the queue, whose materializer reads the same gate.
    await profileSourceMutationOwner.readCommitted(expected.id, () async {
      final current = await _readCommitted(expected.config);
      if (!expected.same(current) || !live()) {
        throw staleProposal;
      }
      result = submitAgentOverrides(_container, expected, next);
    });
    return result;
  }
}

Future<OverrideResult> submitAgentOverrides(
  ProviderContainer container,
  OverrideSnapshot expected,
  ConfigOverrides next,
) async {
  final initial = container.read(settingsApplyProvider);
  if (initial.phase == SettingsApplyPhase.applying ||
      initial.phase == SettingsApplyPhase.pending) {
    throw const McpToolFailure('settings_busy');
  }
  final done = Completer<OverrideResult>();
  int? revision;
  final listener = container.listen(settingsApplyProvider, (_, state) {
    if (done.isCompleted) return;
    final current = container.read(configProvider);
    final failed = state.phase == SettingsApplyPhase.failed;
    // Failures from the queue carry revision 0 after preference recovery.
    if (current.currentProfileId != expected.id ||
        (!failed &&
            (state.phase == SettingsApplyPhase.idle ||
                (revision != null && revision != state.revision) ||
                current.configOverrides != next))) {
      done.completeError(staleProposal);
      return;
    }
    if (failed) {
      done.complete((
        phase: 'failed',
        rolledBack:
            current.configOverrides == expected.overrides &&
            !(state.error ?? '').contains('restore failed'),
      ));
      return;
    }
    revision ??= state.revision;
    if (state.phase == SettingsApplyPhase.applied ||
        state.phase == SettingsApplyPhase.deferred) {
      done.complete((phase: state.phase.name, rolledBack: false));
    }
  });
  try {
    if (!expected.matches(container.read(configProvider))) throw staleProposal;
    container.read(configOverridesProvider.notifier).value = next;
    return await done.future.timeout(
      const Duration(seconds: 12),
      onTimeout: () => (phase: 'timeout', rolledBack: false),
    );
  } finally {
    listener.close();
  }
}
