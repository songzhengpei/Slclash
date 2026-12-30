import 'dart:async';

import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/services/mihomo_config/structural_config_diff.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/settings/settings_apply_queue.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'action.dart';
import 'app.dart';
import 'config.dart';
import 'state.dart';
import 'smart_auto_stop.dart';

final settingsApplyProvider =
    NotifierProvider<SettingsApply, SettingsApplyStatus>(SettingsApply.new);

class SettingsApply extends Notifier<SettingsApplyStatus> {
  static const _stoppedSyncDelay = Duration(seconds: 1);

  late SettingsApplyQueue _queue;
  Timer? _stoppedSyncTimer;
  int _stoppedSyncGeneration = 0;

  bool get _canSyncStopped =>
      ref.read(initProvider) &&
      !ref.read(isStartProvider) &&
      !ref.read(isSmartStoppedProvider) &&
      ref.read(currentProfileIdProvider) != null;

  void _cancelStoppedSync({bool clearPending = false}) {
    _stoppedSyncTimer?.cancel();
    _stoppedSyncTimer = null;
    _stoppedSyncGeneration++;
    if (clearPending) {
      ref.read(setupActionProvider.notifier).clearStoppedSyncPending();
    }
  }

  void _scheduleStoppedSync(int profileId) {
    if (!_canSyncStopped || ref.read(currentProfileIdProvider) != profileId) {
      return;
    }
    _stoppedSyncTimer?.cancel();
    final generation = ++_stoppedSyncGeneration;
    _stoppedSyncTimer = Timer(_stoppedSyncDelay, () {
      _stoppedSyncTimer = null;
      unawaited(_runStoppedSync(profileId, generation));
    });
  }

  Future<void> _runStoppedSync(int profileId, int generation) async {
    if (!ref.mounted ||
        generation != _stoppedSyncGeneration ||
        !_canSyncStopped ||
        ref.read(currentProfileIdProvider) != profileId) {
      return;
    }
    final setupAction = ref.read(setupActionProvider.notifier);
    try {
      if (coreController.isCompleted &&
          ref.read(coreStatusProvider) == CoreStatus.connected) {
        await setupAction.syncStoppedProfile(profileId: profileId);
      } else {
        await setupAction.refreshStoppedDocument(profileId: profileId);
      }
    } catch (error) {
      commonPrint.log(
        'stopped settings sync failed: $error',
        logLevel: LogLevel.warning,
      );
    }
  }

  @override
  SettingsApplyStatus build() {
    _queue = SettingsApplyQueue(
      baseline: settingsRuntimeRecord.value?.config ?? ref.read(configProvider),
      read: () => ref.read(configProvider),
      canApply: () =>
          ref.read(initProvider) &&
          ref.read(isStartProvider) &&
          !ref.read(isSmartStoppedProvider) &&
          ref.read(currentProfileIdProvider) != null,
      apply: (candidate, kind, latest) => ref
          .read(setupActionProvider.notifier)
          .applySettingsSnapshot(
            candidate: candidate,
            kind: kind,
            isLatest: latest,
          ),
      restorePreferences: (config) async {
        ref.read(configOverridesProvider.notifier).value =
            config.configOverrides;
        ref.read(patchClashConfigProvider.notifier).value =
            config.patchClashConfig;
        ref.read(vpnSettingProvider.notifier).value = config.vpnProps;
        ref.read(networkSettingProvider.notifier).value = config.networkProps;
        await requireConfigSave(
          preferences.saveConfig(ref.read(configProvider)),
        );
      },
      onStatus: (next) {
        StartupTrace.mark(
          'settings_apply_state',
          extras: {
            'phase': next.phase.name,
            'reconnect': next.reconnect,
            if (next.error != null) 'error': next.error,
          },
        );
        state = next;
      },
    );
    ref.listen(configProvider, (previous, next) {
      if (previous == null) return;
      _queue.change(previous, next);
      if (previous.currentProfileId != next.currentProfileId) {
        _cancelStoppedSync(clearPending: true);
        stoppedRuntimeDocument.value = null;
        return;
      }
      if (_canSyncStopped &&
          !deepConfigEquals(runtimeSettings(previous), runtimeSettings(next))) {
        _scheduleStoppedSync(next.currentProfileId!);
      }
    });
    ref.listen(isStartProvider, (_, next) {
      if (next) _cancelStoppedSync(clearPending: true);
      _queue.sessionChanged();
    });
    ref.listen(initProvider, (_, _) => _queue.sessionChanged());
    ref.listen(isSmartStoppedProvider, (_, next) {
      if (next) _cancelStoppedSync();
      _queue.sessionChanged();
    });
    ref.listen(coreStatusProvider, (_, next) {
      final pendingProfileId = ref
          .read(setupActionProvider.notifier)
          .pendingStoppedSyncProfileId;
      if (next == CoreStatus.connected &&
          pendingProfileId != null &&
          _canSyncStopped &&
          ref.read(currentProfileIdProvider) == pendingProfileId) {
        _scheduleStoppedSync(pendingProfileId);
      }
    });
    void committed() {
      final record = settingsRuntimeRecord.value;
      if (record == null ||
          record.config.currentProfileId !=
              ref.read(currentProfileIdProvider)) {
        return;
      }
      stoppedRuntimeDocument.value = null;
      _queue.acknowledged(
        record.config,
        savedRevision: record.savedEditRevision,
      );
      ref.invalidate(sharedStateProvider);
      ref.invalidate(sharedEffectiveConfigProvider);
      ref.invalidate(effectiveConfigProvider);
    }

    settingsRuntimeRecord.addListener(committed);
    ref.onDispose(() {
      _stoppedSyncTimer?.cancel();
      _stoppedSyncTimer = null;
      _stoppedSyncGeneration++;
      settingsRuntimeRecord.removeListener(committed);
      _queue.dispose();
    });
    return const SettingsApplyStatus(SettingsApplyPhase.idle);
  }

  void retry() => _queue.retry();

  void savedEdit(int profileId, Future<void> Function() rollback) {
    if (profileId == ref.read(currentProfileIdProvider)) {
      _queue.savedEdit(rollback);
      if (_canSyncStopped) {
        _scheduleStoppedSync(profileId);
      }
    }
  }
}

final effectiveConfigProvider = FutureProvider.autoDispose<EffectiveConfig?>(
  (ref) => _preview(ref, false),
);

// Editing shared defaults must not display a local edit as a shared value.
final sharedEffectiveConfigProvider = FutureProvider.autoDispose<EffectiveConfig?>(
  (ref) => _preview(ref, true),
);

Future<EffectiveConfig?> _preview(Ref ref, bool shared) async {
  final profile = ref.watch(currentProfileProvider);
  if (profile == null) return null;
  final snapshot = ref.watch(configProvider);
  final settings = shared
      ? snapshot.copyWith(
          configOverrides: ConfigOverrides(global: snapshot.configOverrides.global),
        )
      : snapshot;
  ref.watch(coreStatusProvider);
  final action = ref.read(setupActionProvider.notifier);
  final setup = await ref.watch(setupStateProvider(profile.id).future);
  if (!ref.mounted) return null;
  EffectiveConfig? result;
  await action.getProfile(
    setupState: setup,
    patchConfig: settings.patchClashConfig.copyWith.tun(enable: false),
    settingsSnapshot: settings,
    preview: true,
    onEffective: (config) => result = config,
  );
  return result;
}
