import 'basic_preview.dart';
import 'package:fl_clash/services/mihomo_config/runtime_evidence.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/services/settings/settings_apply_queue.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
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
        ref.read(runtimeOverridesProvider.notifier).value =
            config.runtimeOverrides;
        ref.read(patchClashConfigProvider.notifier).value =
            config.patchClashConfig;
        ref.read(vpnSettingProvider.notifier).value = config.vpnProps;
        ref.read(networkSettingProvider.notifier).value = config.networkProps;
        ref.read(overrideDnsProvider.notifier).value = config.overrideDns;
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
            if (next.phase == SettingsApplyPhase.failed)
              'recovery': next.recovery.name,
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
      ref.invalidate(dnsInspectionProvider);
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

/// Only the source, outcome and a boolean from the matching native session
/// outlive this inspection. Never keep a second copy of the whole subscription.
typedef DnsInspection = ({
  DnsSettingsSource source,
  DnsIpv6Outcome ipv6,
  bool? parsed,
  bool script,
});

final dnsInspectionProvider = FutureProvider.autoDispose<DnsInspection?>((
  ref,
) async {
  final doc = await ref.watch(basicPreviewProvider.future);
  if (!ref.mounted || doc == null) return null;
  final evidence = ref.watch(basicEvidenceProvider);
  final sample = evidence.isLoading ? null : evidence.asData?.value;
  final parsed = sample != null && !sample.previous
      ? valueAt(sample.data['parsed'], dnsIpv6Path)
      : null;
  return (
    source: dnsSettingsSource(
      sourceEnabled: doc.sourceDns,
      overrideDns: doc.input.template,
    ),
    ipv6: DnsIpv6Outcome.from(doc.intent(doc.input.store), doc.submitted),
    parsed: parsed is bool ? parsed : null,
    script: doc.input.script,
  );
});

final dnsSettingsSourceProvider =
    FutureProvider.autoDispose<DnsSettingsSource?>((ref) async {
      // Evidence expiry can change a readout but never the editing gate.
      final doc = await ref.watch(basicPreviewProvider.future);
      return doc == null
          ? null
          : dnsSettingsSource(
              sourceEnabled: doc.sourceDns,
              overrideDns: doc.input.template,
            );
    });
