import 'dart:async';
import 'package:fl_clash/services/mihomo_config/runtime_trial.dart';
export 'package:fl_clash/services/mihomo_config/runtime_trial.dart';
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
    this.sampledAt,
  });
  final DateTime? sampledAt;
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
    if (!before.sameReadback(after) || !isCurrent()) return stale;
    if (before.listenerFailureRevision != after?.listenerFailureRevision ||
        before.listenerFailureRevision == before.configRevision) {
      return failed;
    }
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

Future<RuntimeDocument> _preview(
  WidgetRef ref,
  Config config, {
  SetupState? frozen,
}) async {
  final id = config.currentProfileId!;
  final SetupState setup =
      frozen ??
      await ref.read<Future<SetupState>>(setupStateProvider(id).future);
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
    sampledAt: result.$1 == InspectionStatus.received ? DateTime.now() : null,
    profileName: ref.read(currentProfileProvider)?.realLabel,
  );
}

Future<SetupState> _freshPolicy(WidgetRef ref, int id) => readProfileSetup(
  id,
  ref.read(profileProvider(id)),
  ref.read(effectivePatchProvider).dns,
  ref.read(scopedOverrideDnsProvider),
);

Future<RuntimeTrial> trialDraft(
  WidgetRef ref,
  RuntimeDraft draft, {
  Set<String>? owners,
  bool Function()? cancelled,
}) async {
  final id = draft.settings.currentProfileId;
  if (id == null) throw StaleDraft();
  final profiles = List<Profile>.of(ref.read(profilesProvider));
  final targets = draft.global ? profiles.map((p) => p.id).toList() : [id];
  if (!targets.contains(id)) throw StaleDraft();
  final revision = settingsSavedEditRevision;
  final incompatible = draft.endpointConflicts.isNotEmpty;
  final requiredOwners = needsOwnerSelection(draft);
  final proposed = deepCopyConfigValue(draft.proposed) as Document;
  final store = requiredOwners ? draft.forRecipients(owners ?? {}) : proposed;
  final ticket = await profileSourceMutationOwner.readAllCommitted(
    (r) async => r,
  );
  void check() {
    if (!ref.context.mounted || cancelled?.call() == true) throw StaleDraft();
  }

  check();
  final fence = await service?.freshSettingsFence();
  final guard = <int, ({String scope, String version, String policy})>{};
  final impacts = <TrialImpact>[];
  final eligible = <int, String>{};
  var kind = SettingsApplyKind.none;
  for (final (i, target) in targets.indexed) {
    check();
    final ordinal = i + 1;
    try {
      final setup = await _freshPolicy(ref, target);
      check();
      final cfg = draft.settings.copyWith(currentProfileId: target);
      final before = await _preview(ref, cfg, frozen: setup);
      final input = before.input;
      if (input.version == null || input.parts == null) {
        throw InvalidDraft(ordinal, 'source');
      }
      if (target == id &&
          (input.scope != draft.document.input.scope ||
              input.version != draft.document.input.version ||
              !deepConfigEquals(before.inherited, draft.document.inherited))) {
        throw StaleDraft();
      }
      guard[target] = (
        scope: input.scope,
        version: input.version!,
        policy: policyRevision(setup),
      );
      if (!requiredOwners || draft.allowsRecipient(input.scope)) {
        eligible[ordinal] = input.scope;
      }
      if (requiredOwners && owners == null) continue;
      if (incompatible) {
        impacts.add(
          TrialImpact(ordinal, TrialEffect.conflict, field: 'shared-endpoint'),
        );
        continue;
      }
      check();
      final after = await _preview(
        ref,
        cfg.copyWith(runtimeOverrides: store),
        frozen: setup,
      );
      if (after.input.scope != input.scope ||
          after.input.version != input.version) {
        throw StaleDraft();
      }
      check();
      await validatePreview(after, ordinal, (result) {
        projectPatch(result, cfg.patchClashConfig);
        return coreController.validateConfigWithData(
          yaml.encode(result),
          preflight: true,
        );
      });
      impacts.add(
        TrialImpact.compare(ordinal, before, after, global: draft.global),
      );
      if (target == id) {
        final old = cfg.copyWith(
          patchClashConfig: projectPatch(
            before.submitted,
            cfg.patchClashConfig,
          ),
        );
        final next = cfg.copyWith(
          patchClashConfig: projectPatch(after.submitted, cfg.patchClashConfig),
        );
        kind = settingsApplyKind(old, next);
        if (kind == SettingsApplyKind.none &&
            !deepConfigEquals(before.submitted, after.submitted)) {
          kind = SettingsApplyKind.reload;
        }
      }
    } on StaleDraft {
      rethrow;
    } on UnverifiedScript {
      if (target == id) throw StaleDraft();
      impacts.add(TrialImpact(ordinal, TrialEffect.unchecked));
    } on InvalidDraft catch (e) {
      impacts.add(
        TrialImpact(
          ordinal,
          e.field == 'conflict' ? TrialEffect.conflict : TrialEffect.invalid,
          field: e.field,
        ),
      );
    } on FormatException catch (e) {
      final key = e.message.split(' · ').last;
      impacts.add(
        TrialImpact(
          ordinal,
          TrialEffect.invalid,
          field:
              const {
                'port',
                'socks-port',
                'mixed-port',
                'redir-port',
                'tproxy-port',
                'dns.listen',
                'external-controller',
              }.contains(key)
              ? key
              : 'config',
        ),
      );
    } catch (_) {
      impacts.add(TrialImpact(ordinal, TrialEffect.invalid, field: 'config'));
    }
  }
  check();
  if (requiredOwners &&
      owners != null &&
      (owners.isEmpty || !eligible.values.toSet().containsAll(owners))) {
    throw StaleDraft();
  }
  return RuntimeTrial(
    sourceTicket: ticket,
    store: store,
    profiles: profiles,
    guard: guard,
    impacts: impacts,
    fence: fence,
    kind: kind,
    settingsRevision: revision,
    eligible: eligible,
    requested: proposed,
    scope: draft.scope,
  );
}

Future<void> commitDraft(
  WidgetRef ref,
  RuntimeDraft draft, {
  required Future<bool> Function(List<int>) acceptUnverified,
  RuntimeTrial? trial,
}) async {
  final result = trial ?? await trialDraft(ref, draft);
  if (result.blocked) {
    final issue = result.impacts.firstWhere((e) => e.blocked);
    throw InvalidDraft(issue.ordinal, issue.field ?? 'config');
  }
  if (result.impacts.length != result.guard.length + result.skipped.length ||
      result.guard.isEmpty) {
    throw StaleDraft();
  }
  void check() {
    if (!ref.context.mounted) throw StaleDraft();
    result.verify(
      draft,
      ref.read(configProvider),
      ref.read(profilesProvider),
      settingsSavedEditRevision,
    );
  }

  check();
  if (result.skipped.isNotEmpty && !await acceptUnverified(result.skipped)) {
    throw const UnverifiedScript();
  }
  final home = await appPath.homeDirPath;
  for (final entry in result.guard.entries) {
    check();
    final target = entry.key, guard = entry.value;
    final setup = await _freshPolicy(ref, target);
    if (policyRevision(setup) != guard.policy) throw StaleDraft();
    final script = await setup.script?.content;
    final owner = await captureProfileOwner(home, target);
    if (profileScope(target, owner) != guard.scope) throw StaleDraft();
    final version = await profileSourceMutationOwner.readCommitted(
      target,
      () async {
        await requireSettledProfileSource(home, target);
        return sourceVersion(
          await File(
            await appPath.getProfilePath(target.toString()),
          ).readAsBytes(),
          script,
        );
      },
    );
    if (version != guard.version) throw StaleDraft();
  }
  final currentFence = await service?.freshSettingsFence();
  if (result.fence == null
      ? currentFence != null
      : !result.fence!.sameReadback(currentFence)) {
    throw StaleDraft();
  }
  late Future<void> saving;
  await publishRuntimeEdits(
    profileSourceMutationOwner,
    result.sourceTicket,
    () {
      check();
      final notifier = ref.read(runtimeOverridesProvider.notifier);
      saving = notifier.persist(
        checkpointEdits(draft, result.store, result.skipped.length),
        () =>
            requireConfigSave(preferences.saveConfig(ref.read(configProvider))),
      );
    },
  );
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
