import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:fl_clash/common/yaml.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:path/path.dart' as p;
import '../mihomo_config/runtime_config_commit.dart';
import 'settings_contract.dart';
import 'settings_runtime.dart';

/// Go's UpdateParams uses pointers. Omit unchanged fields, in particular TUN
/// and the controller, whose setters can have unrelated side effects.
Map<String, Object> _hotScalars(Config config) {
  final patch = config.patchClashConfig;
  return {
    'allow-lan': patch.allowLan,
    'log-level': patch.logLevel.name,
    'mode': patch.mode.name,
    'find-process-mode': patch.findProcessMode.name,
    'tcp-concurrent': patch.tcpConcurrent,
    'unified-delay': patch.unifiedDelay,
    'mixed-port': patch.mixedPort,
  };
}

/// Both documents come from SlClash's block-style YamlWriter. Accept only
/// exact substitutions of unique, top-level scalar lines produced by that
/// same writer. This also checks rule order, script output, unknown fields,
/// and numeric/string distinctions without parsing an entire YAML tree.
Map<String, Object>? hotSettingsDelta(
  SettingsRuntimeRecord previous,
  Config candidate,
  String materialized,
) {
  final old = _hotScalars(previous.config);
  final next = _hotScalars(candidate);
  final delta = <String, Object>{};
  final changes = <String, String>{};
  for (final entry in next.entries) {
    final key = entry.key;
    if (old[key] == entry.value) continue;
    delta[key] = entry.value;
    changes[yaml.encode({key: old[key]}).trimRight()] = yaml.encode({
      key: entry.value,
    }).trimRight();
  }
  if (delta.isEmpty) return null;
  final before = previous.yaml.split('\n');
  final after = materialized.split('\n');
  if (before.length != after.length) return null;
  final seen = <String>{};
  for (var i = 0; i < before.length; i++) {
    final line = before[i];
    final replacement = changes[line];
    if (replacement != null) {
      if (after[i] != replacement || !seen.add(line)) return null;
    } else if (line != after[i]) {
      return null;
    } else if (line.isNotEmpty && !line.startsWith(' ')) {
      final colon = line.indexOf(':');
      if (colon > 0 && delta.containsKey(line.substring(0, colon))) return null;
    }
  }
  return seen.length == changes.length ? delta : null;
}

/// No subscription is a normal failed setup. Never ask the service to
/// publish an empty document, including on an explicit (forced) start.
SetupConfigOutcome? profileSetupFailure(int? profileId, String materialized) =>
    profileId == null || materialized.isEmpty
    ? SetupConfigOutcome.failed
    : null;

/// Observe the profile request. During A -> B the settings queue waits for
/// B's acknowledgement to reschedule any pending edit. On a cold attach no
/// record exists, so only a full setup can establish the first baseline.
int captureSettingsGeneration(
  RuntimeConfigCommitOwner owner,
  SettingsRuntimeRecord? record,
  int profileId, {
  required bool activated,
}) {
  if (record != null &&
      (record.config.currentProfileId != profileId || !activated)) {
    throw const SettingsApplyCancelled();
  }
  return owner.currentGeneration;
}

bool canSkipProfileSetup({
  required SettingsRuntimeRecord? record,
  required SettingsFence? remote,
  required int? profileId,
  required String materialized,
  required String? acknowledgedDigest,
  required String digest,
}) =>
    profileSetupFailure(profileId, materialized) == null &&
    remote != null &&
    remote.configRevision.isNotEmpty &&
    record != null &&
    record.configRevision == remote.configRevision &&
    record.config.currentProfileId == profileId &&
    record.yaml == materialized &&
    digest == acknowledgedDigest;

String _sha(String text) => sha256.convert(utf8.encode(text)).toString();

/// The service performs the final rename under the same ownership check as
/// the core write. The Binder request contains a basename and digest only.
Future<SettingsWriteResult> writeRuntimeYaml({
  required Service channel,
  required SettingsFence expected,
  required String operation,
  required String data,
  required String materialized,
  required File configFile,
  String? expectedCurrent,
}) async {
  final random = Random.secure();
  final id = List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  final name = '.settings-$id.yaml';
  final staged = File(p.join(configFile.parent.path, name));
  final bytes = utf8.encode(materialized);
  try {
    await staged.writeAsBytes(bytes, flush: true);
    return await channel.conditionalSettingsWrite(
      expected,
      operation,
      data,
      stagedName: name,
      expectedSha256: sha256.convert(bytes).toString(),
      currentSha256: expectedCurrent == null ? null : _sha(expectedCurrent),
    );
  } finally {
    try {
      if (await staged.exists()) await staged.delete();
    } on FileSystemException {
      // A concurrent rename consumed this unique file. Cleanup must not
      // obscure the acknowledgement of a write already made by the service.
    }
  }
}

/// Runs inside the shared RuntimeConfigCommitOwner lease. A fresh read is
/// evidence about the service, never permission to adopt a different writer's
/// revision. Only the result of our last write can advance that permission.
Future<void> commitRunningSettings({
  required Service channel,
  required SettingsFence initial,
  required SettingsRuntimeRecord? previous,
  required SettingsApplyKind kind,
  required Config candidate,
  required String materialized,
  required File configFile,
  required String setupData,
  required String Function(Config) syncData,
  required bool Function() active,
  required void Function() invalidateDigest,
  required void Function() replacedProviders,
  required void Function(Config, String, String) acknowledge,
}) async {
  if (initial.state != 'RUNNING' ||
      initial.sessionId <= 0 ||
      initial.configRevision.isEmpty ||
      (previous != null &&
          previous.config.currentProfileId != candidate.currentProfileId) ||
      await channel.freshSettingsFence() != initial ||
      !active()) {
    throw const SettingsApplyCancelled();
  }

  // A fresh request may replace an uncertain runtime in full, but it may
  // never use an older record as a rollback image for a different revision.
  final baseline = previous?.configRevision == initial.configRevision
      ? previous
      : null;
  final delta = baseline != null && kind == SettingsApplyKind.hot
      ? hotSettingsDelta(baseline, candidate, materialized)
      : null;
  SettingsFence? owner = initial;
  var reconfigured = false;
  Future<void> write(
    String operation,
    String data, {
    String? document,
    String? expectedCurrent,
  }) async {
    if (!active()) throw const SettingsApplyCancelled();
    final expected = owner!;
    // If a transport fails we cannot infer whether the operation ran.
    owner = null;
    final result = document != null
        ? await writeRuntimeYaml(
            channel: channel,
            expected: expected,
            operation: operation,
            data: data,
            materialized: document,
            configFile: configFile,
            expectedCurrent: expectedCurrent,
          )
        : await channel.conditionalSettingsWrite(expected, operation, data);
    final next = result.fence;
    if (next == null ||
        next.state != 'RUNNING' ||
        next.sessionId != initial.sessionId ||
        next.configRevision.isEmpty ||
        (operation != 'reconfigure' && next.epoch != expected.epoch) ||
        (document == null && next.configRevision != expected.configRevision) ||
        (document != null && next.configRevision == expected.configRevision)) {
      throw const SettingsApplyCancelled();
    }
    owner = next;
    if (result.message.isNotEmpty) throw StateError(result.message);
  }

  Future<void> confirm() async {
    final expected = owner;
    if (expected == null ||
        await channel.freshSettingsFence() != expected ||
        !active()) {
      owner = null;
      throw const SettingsApplyCancelled();
    }
  }

  invalidateDigest();
  try {
    if (delta == null) replacedProviders();
    await write(
      delta == null ? 'setupConfig' : 'updateConfig',
      delta == null ? setupData : jsonEncode(delta),
      document: materialized,
      expectedCurrent: baseline?.yaml,
    );
    if (baseline == null || kind == SettingsApplyKind.vpn) {
      await write('reconfigure', jsonEncode(settingsVpnOptions(candidate)));
      reconfigured = true;
    }
    await write('sync', syncData(candidate));
    await confirm();
    acknowledge(candidate, materialized, owner!.configRevision);
  } catch (error) {
    if (owner == null || baseline == null || !active()) {
      throw const SettingsApplyCancelled();
    }
    try {
      await confirm();
      replacedProviders();
      await write(
        'setupConfig',
        setupData,
        document: baseline.yaml,
        expectedCurrent: materialized,
      );
      if (reconfigured) {
        await write(
          'reconfigure',
          jsonEncode(settingsVpnOptions(baseline.config)),
        );
      }
      await write('sync', syncData(baseline.config));
      await confirm();
      acknowledge(baseline.config, baseline.yaml, owner!.configRevision);
    } on SettingsApplyCancelled {
      throw const SettingsApplyCancelled();
    } catch (restoreError) {
      throw SettingsApplyFailure(error, restoreError: restoreError);
    }
    throw SettingsApplyFailure(error);
  }
}
