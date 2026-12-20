import 'dart:async';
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

class RuntimeInspection {
  RuntimeInspection(this.draft, {this.confirmed, this.readback = const {}});
  final RuntimeDraft draft;
  final SettingsRuntimeRecord? confirmed;
  final Document readback;
}

Future<Document> _readback(SettingsRuntimeRecord? record) async {
  final channel = service;
  if (channel == null || record == null || record.configRevision == null) {
    return {};
  }
  try {
    final before = await channel.freshSettingsFence();
    if (before == null ||
        before.state != 'RUNNING' ||
        before.configRevision != record.configRevision) {
      return {};
    }
    final digest = sha256.convert(utf8.encode(record.yaml)).toString();
    final snapshot = await coreController.readEffectiveRuntime(digest);
    if (snapshot == null ||
        await channel.freshSettingsFence() != before ||
        !identical(record, settingsRuntimeRecord.value)) {
      return {};
    }
    return {...snapshot, if (before.vpn != null) 'android': before.vpn};
  } catch (_) {
    return {};
  }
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
  final result = await _readback(confirmed);
  if (!ref.context.mounted || ref.read(currentProfileIdProvider) != id) {
    throw StateError('stale');
  }
  return RuntimeInspection(
    RuntimeDraft(doc, config),
    confirmed: confirmed,
    readback: result,
  );
}

class StaleDraft implements Exception {}

class InvalidDraft implements Exception {}

Future<void> commitDraft(WidgetRef ref, RuntimeDraft draft) async {
  final id = draft.settings.currentProfileId!;
  final store = draft.proposed;
  void check() {
    if (!ref.context.mounted) throw StaleDraft();
    final now = ref.read(configProvider);
    if (now.currentProfileId != id ||
        !deepConfigEquals(
          runtimeSettings(now),
          runtimeSettings(draft.settings),
        )) {
      throw StaleDraft();
    }
  }

  check();
  final fresh = await _preview(
    ref,
    draft.settings.copyWith(runtimeOverrides: store),
  );
  if (fresh.input.scope != draft.document.input.scope ||
      !deepConfigEquals(fresh.inherited, draft.document.inherited)) {
    throw StaleDraft();
  }
  final result = fresh.input.script ? fresh.resolve(store) : fresh.submitted;
  projectPatch(result, draft.settings.patchClashConfig);
  final error = await coreController.validateConfigWithData(
    yaml.encode(result),
  );
  if (error.isNotEmpty) throw InvalidDraft();
  final owner = await captureProfileOwner(await appPath.homeDirPath, id);
  if (profileScope(id, owner) != fresh.input.scope) throw StaleDraft();
  check();
  final notifier = ref.read(runtimeOverridesProvider.notifier);
  notifier.value = store;
  try {
    await requireConfigSave(preferences.saveConfig(ref.read(configProvider)));
  } catch (_) {
    if (ref.context.mounted && deepConfigEquals(notifier.value, store)) {
      notifier.value = draft.settings.runtimeOverrides;
    }
    rethrow;
  }
}
