import 'package:fl_clash/services/mihomo_config/effective_config.dart';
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
  late SettingsApplyQueue _queue;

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
      if (previous != null) _queue.change(previous, next);
    });
    ref.listen(isStartProvider, (_, _) => _queue.sessionChanged());
    ref.listen(initProvider, (_, _) => _queue.sessionChanged());
    ref.listen(isSmartStoppedProvider, (_, _) => _queue.sessionChanged());
    void committed() {
      final record = settingsRuntimeRecord.value;
      if (record == null ||
          record.config.currentProfileId !=
              ref.read(currentProfileIdProvider)) {
        return;
      }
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
      settingsRuntimeRecord.removeListener(committed);
      _queue.dispose();
    });
    return const SettingsApplyStatus(SettingsApplyPhase.idle);
  }

  void retry() => _queue.retry();

  void savedEdit(int profileId, Future<void> Function() rollback) {
    if (profileId == ref.read(currentProfileIdProvider)) {
      _queue.savedEdit(rollback);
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
