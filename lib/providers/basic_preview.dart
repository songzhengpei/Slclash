import 'dart:async';

import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/structural_config_diff.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';
import 'runtime_editor.dart';
import 'smart_auto_stop.dart';

/// One document per visit and source revision. A submission may still be
/// running after an upstream refresh, so it cannot seed this editor.
final basicPreviewProvider = FutureProvider.autoDispose<RuntimeDocument?>((
  ref,
) async {
  final id = ref.watch(currentProfileIdProvider);
  final scope = ref.watch(activeScopeProvider);
  if (id == null || scope == null || !scope.startsWith('$id/')) return null;
  final revision = profileOwnerRevisions.value[id];
  void changed() {
    if (revision != profileOwnerRevisions.value[id]) ref.invalidateSelf();
  }

  profileOwnerRevisions.addListener(changed);
  ref.onDispose(() => profileOwnerRevisions.removeListener(changed));
  final lifecycle = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(lifecycle.dispose);
  ref.watch(runtimeRecordProvider);
  ref.watch(runtimeOverridesProvider);
  ref.watch(patchClashConfigProvider);
  ref.watch(overrideDnsProvider);
  ref.watch(
    networkSettingProvider.select((v) => (v.appendSystemDns, v.routeMode)),
  );
  final config = ref.read(configProvider);
  ref.watch(currentProfileProvider);
  final setup = ref.watch(setupStateProvider(id).future);
  try {
    final state = await setup;
    if (!ref.mounted) return null;
    final ready = await ref.read(coreActionProvider.notifier).ensureCoreReady();
    if (!ref.mounted || !ready) return null;
    RuntimeDocument? doc;
    await ref
        .read(setupActionProvider.notifier)
        .getProfile(
          setupState: state,
          preview: true,
          settingsSnapshot: config,
          patchConfig: config.patchClashConfig.copyWith.tun(enable: false),
          onDocument: (value) => doc = value,
        );
    if (!ref.mounted ||
        doc?.input.scope != scope ||
        doc?.input.parts == null ||
        doc?.input.version == null) {
      return null;
    }
    return doc;
  } catch (_) {
    return null;
  }
});

/// Invalidate the gate even when Riverpod retains a previous value on refresh.
final basicDocumentProvider = Provider.autoDispose<RuntimeDocument?>((ref) {
  final preview = ref.watch(basicPreviewProvider);
  final doc = preview.asData?.value;
  if (preview.isLoading ||
      preview.hasError ||
      doc == null ||
      doc.input.scope != ref.watch(activeScopeProvider) ||
      !deepConfigEquals(doc.input.store, ref.watch(runtimeOverridesProvider))) {
    return null;
  }
  return doc;
});

final basicPatchProvider = Provider.autoDispose<PatchClashConfig?>((ref) {
  final doc = ref.watch(basicDocumentProvider);
  if (doc == null) return null;
  try {
    return projectPatch(doc.submitted, ref.watch(patchClashConfigProvider));
  } catch (_) {
    return null;
  }
});

final basicReadbackProvider =
    Provider<Future<InspectionResult> Function(SettingsRuntimeRecord)>(
      (_) => readRuntimeEvidence,
    );

typedef BasicEvidence = ({Document data, bool previous, DateTime sampled});

// Riverpod otherwise retains AsyncData during invalidateSelf, including after
// expiry and on backgrounding. No consumer may read the retired sample.
final basicEvidenceProvider = Provider.autoDispose<AsyncValue<BasicEvidence?>>(
  (ref) => ref.watch(_sessionEvidenceProvider).unwrapPrevious(),
);

/// Keep the last acknowledgement separate from the current preview. A
/// backgrounded page loses its sample. Re-read on resume, not on every row.
final _sessionEvidenceProvider = FutureProvider.autoDispose<BasicEvidence?>((
  ref,
) async {
  final record = ref.watch(runtimeRecordProvider);
  final submitted = record?.document;
  if (record == null ||
      submitted == null ||
      !ref.watch(isStartProvider) ||
      ref.watch(suspendProvider) ||
      ref.watch(isSmartStoppedProvider) ||
      submitted.input.scope != ref.watch(activeScopeProvider)) {
    return null;
  }
  final doc = await ref.watch(basicPreviewProvider.future);
  if (!ref.mounted || doc == null || doc.input.scope != submitted.input.scope) {
    return null;
  }
  final binding = WidgetsBinding.instance;
  final lifecycle = AppLifecycleListener(
    onStateChange: (_) => ref.invalidateSelf(),
  );
  ref.onDispose(lifecycle.dispose);
  if (binding.lifecycleState != AppLifecycleState.resumed) return null;
  final (status, data) = await ref.watch(basicReadbackProvider)(record);
  if (!ref.mounted ||
      binding.lifecycleState != AppLifecycleState.resumed ||
      !identical(record, settingsRuntimeRecord.value) ||
      status != InspectionStatus.received) {
    return null;
  }
  // Keep the same lifetime as the runtime view. Re-read the session only,
  // never the source, database or script on this timer.
  final expiry = Timer(const Duration(seconds: 30), ref.invalidateSelf);
  ref.onDispose(expiry.cancel);
  return (
    data: data,
    previous:
        doc.input.version != submitted.input.version ||
        !deepConfigEquals(doc.submitted, submitted.submitted),
    sampled: DateTime.now(),
  );
});
