import 'dart:async';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/media_check_data.dart';
import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/providers/override_scope.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:fl_clash/services/providers/media_probe_batch.dart';
import 'package:fl_clash/services/selection_commit.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'mcp_protocol.dart';

Future<String?> awaitAgentSelection(
  ProviderContainer container,
  String group,
  String proxy,
  void Function() dispatch,
  Future<String?> Function() confirm,
) async {
  final finished = Completer<void>();
  final subscription = container.listen(selectionPreviewProvider, (_, next) {
    if (!finished.isCompleted && next[group] != proxy) finished.complete();
  });
  try {
    if (container.read(selectionPreviewProvider)[group] != proxy) return null;
    dispatch();
    await finished.future.timeout(const Duration(seconds: 14));
  } finally {
    subscription.close();
  }
  if (container.read(selectionPreviewProvider).containsKey(group)) return null;
  return confirm();
}

class AgentProxySnapshot {
  const AgentProxySnapshot({
    required this.data,
    required this.leaves,
    required this.current,
    this.testUrl = defaultTestUrl,
    this.delays = const {},
    this.media = const {},
  });

  final ProxiesData data;
  final List<Proxy> leaves;
  final bool Function() current;
  final String testUrl;
  final Map<String, int?> delays;
  final Map<String, MediaCheckCacheEntry> media;
}

abstract interface class AgentRuntimeSource {
  Future<AgentProxySnapshot> proxySnapshot({
    required bool includeLeaves,
    required bool includeCache,
  });
  Future<JsonMap> controlRuntime(
    String action, {
    Mode? mode,
    LogLevel? logLevel,
    String? connectionId,
  });
  Future<int> measureDelay(String url, String name);
  Future<String?> selectProxy(
    String group,
    String proxy,
    bool Function() current,
  );
  Future<List<String>> probeMedia(
    List<String> names,
    String kind,
    bool Function() current,
  );
}

mixin SlClashRuntimeSource implements AgentRuntimeSource {
  Future<EffectiveConfig?> effectiveConfig();

  @override
  Future<AgentProxySnapshot> proxySnapshot({
    required bool includeLeaves,
    required bool includeCache,
  }) async {
    final container = globalState.container;
    final actions = container.read(proxiesActionProvider.notifier);
    final identity = actions.captureRuntimeProfileIdentity();
    final record = settingsRuntimeRecord.value;
    bool current() =>
        identity != null &&
        actions.isRuntimeIdentityActive(identity) &&
        identical(record, settingsRuntimeRecord.value);
    final configured = container.read(appSettingProvider).testUrl;
    final url = configured.isEmpty ? defaultTestUrl : configured;
    final (data, leaves) = await (
      coreController.getProxiesData(),
      includeLeaves
          ? coreController.getRuntimeLeafProxies()
          : Future.value(const <Proxy>[]),
    ).wait;
    if (data.proxies.isEmpty) {
      throw const McpToolFailure('Proxy runtime unavailable');
    }
    final media = <String, MediaCheckCacheEntry>{};
    if (includeCache &&
        identity != null &&
        current() &&
        record?.config.currentProfileId == identity.profileId) {
      final source = await MediaProfileSource.runtime(
        identity.profileId,
        record?.profileOwner,
      );
      if (source != null) {
        final cache = await MediaCheckCacheStore().load(source: source);
        for (final entry in cache.entries.values) {
          media[entry.proxyName] = entry;
        }
      }
    }
    final active = current();
    return AgentProxySnapshot(
      data: data,
      leaves: leaves,
      current: current,
      testUrl: url,
      delays: active
          ? container.read(delayDataSourceProvider)[url] ?? const {}
          : const {},
      media: active ? media : const {},
    );
  }

  @override
  Future<JsonMap> controlRuntime(
    String action, {
    Mode? mode,
    LogLevel? logLevel,
    String? connectionId,
  }) async {
    final container = globalState.container;
    final setup = container.read(setupActionProvider.notifier);
    switch (action) {
      case 'start_vpn':
      case 'stop_vpn':
      case 'smart_pause':
      case 'smart_resume':
        final channel = service!;
        bool? accepted;
        if (action == 'smart_pause' || action == 'smart_resume') {
          try {
            accepted = action == 'smart_pause'
                ? await channel.smartStop()
                : await channel.smartResume();
          } finally {
            await setup.reconcileNativeSession();
          }
        } else {
          await setup.updateStatus(action == 'start_vpn');
        }
        return {
          'accepted': ?accepted,
          'sessionSnapshot': await channel.getSessionSnapshot(),
        };
      case 'set_mode':
        final targetMode = mode!;
        final before = container.read(configProvider);
        EffectiveField<dynamic>? previous;
        try {
          final config = await effectiveConfig().timeout(
            const Duration(seconds: 2),
          );
          previous = config?.field<dynamic>(const ['mode']);
        } catch (_) {
          // An unavailable preview must not prevent a runtime control.
        }
        final current = container.read(configProvider);
        if (before.currentProfileId != current.currentProfileId ||
            before.configOverrides != current.configOverrides) {
          throw const McpToolFailure(
            'Settings changed, read the configuration again',
          );
        }
        // Activate the existing settings listener before changing preferences.
        container.read(settingsApplyProvider);
        final hold = container.listen(effectiveConfigProvider, (_, _) {});
        late final Mode effectiveMode;
        late final dynamic after;
        try {
          await setup.changeMode(targetMode);
          after = container.read(configOverridesProvider).global['mode'];
          if (after == null &&
              container.read(currentProfileProvider)?.scriptId == null &&
              container.read(effectiveConfigProvider).isLoading) {
            try {
              await container
                  .read(effectiveConfigProvider.future)
                  .timeout(const Duration(seconds: 2));
            } catch (_) {}
          }
          effectiveMode = container.read(effectiveModeProvider);
        } finally {
          hold.close();
        }
        if (effectiveMode != targetMode) {
          throw const McpToolFailure('Global setting change not confirmed');
        }
        final status = container.read(settingsApplyProvider);
        return {
          'persisted': true,
          'scope': 'global',
          'previousValue': previous?.value,
          'previousSource': previous?.source.name,
          'global': after,
          'afterValue': targetMode.name,
          if (after == null) 'clearedOverride': true,
          'phase': status.phase.name,
          'effectiveMode': effectiveMode.name,
        };
      case 'set_log_level':
        final profile = container.read(currentProfileProvider);
        if (profile == null) {
          throw const McpToolFailure('No active profile');
        }
        final before = container.read(configProvider);
        EffectiveConfig? preview;
        EffectiveField<dynamic>? previous;
        try {
          preview = await effectiveConfig().timeout(
            const Duration(seconds: 2),
          );
          previous = preview?.field<dynamic>(const ['log-level']);
        } catch (_) {
          // An unavailable preview must not prevent a runtime control.
        }
        String? scope;
        final previewScope = preview?.scopeKey;
        if (previewScope != null && previewScope.startsWith('${profile.id}:')) {
          scope = previewScope;
        } else {
          final activeScope = container.read(activeOverrideScopeProvider);
          if (activeScope != null &&
              activeScope.startsWith('${profile.id}:')) {
            scope = activeScope;
          } else {
            final home = await appPath.homeDirPath;
            final existing = await readProfileOwner(home, profile.id);
            if (existing != null) {
              scope = profileScopeKey(profile.id, existing);
            } else if (logLevel != null) {
              final created = await captureProfileOwner(home, profile.id);
              scope = profileScopeKey(profile.id, created);
              container.invalidate(overrideScopeProvider);
            }
          }
        }
        final current = container.read(configProvider);
        if (container.read(currentProfileProvider)?.id != profile.id ||
            before.currentProfileId != current.currentProfileId ||
            before.configOverrides != current.configOverrides) {
          throw const McpToolFailure(
            'Settings changed, read the configuration again',
          );
        }
        // Activate the existing settings listener before changing preferences.
        container.read(settingsApplyProvider);
        var next = current.configOverrides;
        if (next.global.containsKey('log-level')) {
          next = next.clearField('log-level');
        }
        // The schema requires logLevel. Only "default" maps to null here.
        if (logLevel == null) {
          if (scope != null) {
            next = next.clearField('log-level', scope: scope);
          }
        } else {
          next = next.setField('log-level', logLevel.name, scope: scope!);
        }
        container.read(configOverridesProvider.notifier).value = next;
        final after = scope == null
            ? null
            : container
                  .read(configOverridesProvider)
                  .profiles[scope]
                  ?.fields['log-level'];
        if (after != logLevel?.name) {
          throw const McpToolFailure('Profile setting change not confirmed');
        }
        final status = container.read(settingsApplyProvider);
        return {
          'persisted': true,
          'scope': 'profile',
          'profileId': profile.id,
          'previousValue': previous?.value,
          'previousSource': previous?.source.name,
          if (after == null) 'clearedOverride': true else 'afterValue': after,
          'phase': status.phase.name,
        };
      case 'close_connection':
        await coreController.closeConnection(connectionId!);
        return {'connectionId': connectionId, 'requested': true};
      case 'close_all_connections':
        return {'confirmed': await coreController.closeConnections()};
      case 'reset_connections':
        await coreController.resetConnections();
        return {'requested': true};
      default:
        throw const McpToolFailure('Unknown runtime action');
    }
  }

  @override
  Future<int> measureDelay(String url, String name) async {
    final container = globalState.container;
    final actions = container.read(proxiesActionProvider.notifier);
    final identity = actions.captureRuntimeProfileIdentity();
    final record = settingsRuntimeRecord.value;
    final result = await coreController.getDelay(url, name);
    if (result.name != name || result.url != url) return -1;
    // Keep the dashboard and subsequent get_proxies reads in sync. Do not
    // retain arbitrary client-supplied URLs or results from an old runtime.
    final configured = container.read(appSettingProvider).testUrl;
    if (identity != null &&
        identical(record, settingsRuntimeRecord.value) &&
        url == (configured.isEmpty ? defaultTestUrl : configured)) {
      actions.setDelayForRuntimeIdentity(identity, result);
    }
    return result.value ?? -1;
  }

  @override
  Future<String?> selectProxy(
    String group,
    String proxy,
    bool Function() current,
  ) async {
    final container = globalState.container;
    final actions = container.read(proxiesActionProvider.notifier);
    final identity = actions.captureRuntimeProfileIdentity();
    final owner = settingsRuntimeRecord.value?.profileOwner;
    final channel = service!;
    final fence = await channel.freshSettingsFence();
    if (fence == null || identity == null || owner == null || !current()) {
      return null;
    }

    // Let the same debounced transaction as a dashboard tap own persistence,
    // connection cleanup and mirrors. A preview is never confirmation.
    actions.captureSelectionBaseline(identity, group);
    container
        .read(profilesActionProvider.notifier)
        .updateSelectedMapEntryForProfile(identity.profileId, group, proxy);
    return awaitAgentSelection(
      container,
      group,
      proxy,
      () => actions.changeProxyDebounce(identity, group, proxy),
      () async {
        if (!current()) return null;
        Map<String, String>? runtime;
        final confirmed = await readConfirmedSelections(
          channel: channel,
          profileId: identity.profileId,
          owner: owner,
          expected: fence,
          runtimeConfirmed: (choices) => runtime = choices,
        );
        if (!current()) return null;
        return (runtime ?? confirmed)?[group];
      },
    );
  }

  @override
  Future<List<String>> probeMedia(
    List<String> names,
    String kind,
    bool Function() current,
  ) async {
    final record = settingsRuntimeRecord.value;
    bool active() =>
        current() && identical(record, settingsRuntimeRecord.value);
    // The core requires a batch tied to the active YAML. Opening the batch
    // only enumerates leaves. Only check() dispatches a network probe.
    final batch = await MediaProbeBatch.open(
      core: coreController,
      runtimeYaml: record?.yaml,
      isCurrent: active,
    );
    if (batch == null) throw const McpToolFailure('Media runtime unavailable');
    try {
      if (!batch.names.containsAll(names)) {
        throw const McpToolFailure('Unknown runtime leaf');
      }
      final replies = await Future.wait([
        for (final name in names) batch.check(name, kind),
      ]);
      if (!await batch.verify()) {
        throw const McpToolFailure('Media runtime changed');
      }
      return replies;
    } finally {
      await batch.close();
    }
  }
}
