import 'dart:async';
import 'dart:io';
import 'package:fl_clash/services/profile_source_mutation.dart';
import 'package:fl_clash/services/mihomo_config/runtime_preflight.dart';
export 'package:fl_clash/services/mihomo_config/runtime_preflight.dart';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/structural_config_diff.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'providers.dart';

enum InspectionStatus { preview, stopped, stale, failed, received }

class RuntimeInspection {
  RuntimeInspection(
    this.draft, {
    this.confirmed,
    this.readback = const {},
    this.status = InspectionStatus.preview,
    this.profileName,
  });
  final InspectionStatus status;
  final String? profileName;
  final RuntimeDraft draft;
  final SettingsRuntimeRecord? confirmed;
  final Document readback;
}

typedef InspectionResult = (InspectionStatus, Document);

Future<InspectionResult> verifyRuntimeReadback({
  required SettingsRuntimeRecord record,
  required Future<SettingsFence?> Function() fence,
  required Future<Document?> Function(String) read,
  required bool Function() isCurrent,
}) async {
  const stale = (InspectionStatus.stale, <String, dynamic>{});
  const failed = (InspectionStatus.failed, <String, dynamic>{});
  try {
    final before = await fence();
    if (before == null) return failed;
    if (before.state != 'RUNNING') {
      return (InspectionStatus.stopped, <String, dynamic>{});
    }
    if (!isCurrent() || before.configRevision != record.configRevision) {
      return stale;
    }
    final digest = sha256.convert(utf8.encode(record.yaml)).toString();
    final snapshot = await read(digest);
    final after = await fence();
    if (before != after || !isCurrent()) return stale;
    if (snapshot == null) return failed;
    if (snapshot['digest'] != digest) return stale;
    return (
      InspectionStatus.received,
      <String, dynamic>{
        ...snapshot,
        if (after?.vpn != null) 'android': after!.vpn,
      },
    );
  } catch (_) {
    return failed;
  }
}

Future<InspectionResult> readRuntimeEvidence(
  SettingsRuntimeRecord? record,
) async {
  final channel = service;
  if (channel == null || record == null || record.configRevision == null) {
    return (InspectionStatus.preview, <String, dynamic>{});
  }
  return verifyRuntimeReadback(
    record: record,
    fence: channel.freshSettingsFence,
    read: coreController.readEffectiveRuntime,
    isCurrent: () => identical(record, settingsRuntimeRecord.value),
  );
}

Future<RuntimeDocument> _preview(WidgetRef ref, Config config) async {
  final id = config.currentProfileId!;
  final setup = await ref.read(setupStateProvider(id).future);
  if (!ref.context.mounted) throw StateError('closed');
  late RuntimeDocument doc;
  await ref
      .read(setupActionProvider.notifier)
      .getProfile(
        setupState: setup,
        preview: true,
        settingsSnapshot: config,
        patchConfig: config.patchClashConfig.copyWith.tun(enable: false),
        onDocument: (d) => doc = d,
      );
  return doc;
}

Future<RuntimeInspection> inspectRuntime(WidgetRef ref) async {
  final config = ref.read(configProvider);
  final id = config.currentProfileId;
  if (id == null) throw StateError('profile');
  final ready = await ref.read(coreActionProvider.notifier).ensureCoreReady();
  if (!ready || !ref.context.mounted) throw StateError('core');
  final doc = await _preview(ref, config);
  final record = settingsRuntimeRecord.value;
  final confirmed =
      record?.config.currentProfileId == id &&
          record?.document?.input.scope == doc.input.scope
      ? record
      : null;
  final result = await readRuntimeEvidence(confirmed);
  if (!ref.context.mounted || ref.read(currentProfileIdProvider) != id) {
    throw StateError('stale');
  }
  return RuntimeInspection(
    RuntimeDraft(doc, config),
    confirmed: confirmed,
    readback: result.$2,
    status: result.$1,
    profileName: ref.read(currentProfileProvider)?.realLabel,
  );
}

Future<void> commitDraft(
  WidgetRef ref,
  RuntimeDraft draft, {
  required Future<bool> Function(List<int>) acceptUnverified,
}) async {
  final id = draft.settings.currentProfileId!;
  final store = draft.proposed;
  final profiles = ref.read(profilesProvider);
  final targets = draft.global ? profiles.map((p) => p.id).toList() : [id];
  void check() {
    if (!ref.context.mounted) throw StaleDraft();
    final now = ref.read(configProvider);
    if (!deepConfigEquals(profiles, ref.read(profilesProvider)) ||
        now.currentProfileId != id ||
        !deepConfigEquals(
          runtimeSettings(now),
          runtimeSettings(draft.settings),
        )) {
      throw StaleDraft();
    }
  }

  check();
  final ticket = await profileSourceMutationOwner.readAllCommitted(
    (revision) async => revision,
  );
  await preflightProfiles(
    profiles: targets,
    active: id,
    original: draft.document,
    acceptUnverified: acceptUnverified,
    materialize: (target) {
      check();
      return _preview(
        ref,
        draft.settings.copyWith(
          currentProfileId: target,
          runtimeOverrides: store,
        ),
      );
    },
    validate: (result) {
      projectPatch(result, draft.settings.patchClashConfig);
      return coreController.validateConfigWithData(
        yaml.encode(result),
        preflight: true,
      );
    },
    current: (target, scope, version) async {
      check();
      final setup = await ref.read(setupStateProvider(target).future);
      final script = await setup.script?.content;
      final home = await appPath.homeDirPath;
      final owner = await captureProfileOwner(home, target);
      if (profileScope(target, owner) != scope) return false;
      return profileSourceMutationOwner.readCommitted(target, () async {
        await requireSettledProfileSource(home, target);
        final file = File(await appPath.getProfilePath(target.toString()));
        return version == sourceVersion(await file.readAsBytes(), script);
      });
    },
  );
  late Future<void> saving;
  await publishRuntimeEdits(profileSourceMutationOwner, ticket, () {
    check();
    final notifier = ref.read(runtimeOverridesProvider.notifier);
    saving = notifier.persist(
      store,
      () => requireConfigSave(preferences.saveConfig(ref.read(configProvider))),
    );
  });
  await saving;
}

// Do not call the core or wait for preference IO inside the source gate.
Future<void> publishRuntimeEdits(
  ProfileSourceMutationOwner owner,
  int ticket,
  void Function() publish,
) => owner.readAllCommitted((revision) async {
  if (revision != ticket) throw StaleDraft();
  publish();
});
