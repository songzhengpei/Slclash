import 'dart:convert';
import 'package:flutter/foundation.dart' show listEquals;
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
  if (previous.config.configOverrides != candidate.configOverrides) {
    // A reset can inherit an explicit subscription value different from the
    // legacy patch. Compare the values actually emitted by the pipeline.
    final owner = previous.profileOwner;
    final id = candidate.currentProfileId;
    final scope = owner == null || id == null ? null : '$id:$owner';
    Object? explicit(Config config, String key) {
      final edits = config.configOverrides;
      return edits.profiles[scope]?.fields[key] ?? edits.global[key];
    }

    for (final key in next.keys) {
      final was = explicit(previous.config, key);
      final requested = explicit(candidate, key);
      if (was == requested) continue;
      final pattern = RegExp('^$key: "?([a-z0-9-]+)"?\$', multiLine: true);
      Object? scalar(String text) {
        final raw = pattern.firstMatch(text)?.group(1);
        if (raw == null) return null;
        return switch (next[key]) {
          bool() => bool.tryParse(raw),
          int() => int.tryParse(raw),
          _ => raw,
        };
      }
      final before = scalar(previous.yaml);
      final after = scalar(materialized);
      if (before == null || after == null ||
          (was != null && was != before) ||
          (requested != null && requested != after)) {
        return null;
      }
      old[key] = before;
      next[key] = after;
    }
  }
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
  String? profileOwner,
  required String digest,
}) =>
    profileSetupFailure(profileId, materialized) == null &&
    remote != null &&
    remote.configRevision.isNotEmpty &&
    record != null &&
    record.configRevision == remote.configRevision &&
    record.profileOwner == profileOwner &&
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
  required int profileId,
  required String profileOwner,
  required String setupData,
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
      profileId: profileId,
      profileOwner: profileOwner,
      setupData: setupData,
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

bool retainedPrevious(SettingsWriteResult result) =>
    const {
      'input',
      'parse',
      'dependencies',
      'listeners',
    }.contains(result.stage) &&
    (result.rollback == 'none' || result.rollback == 'restored');

/// A failed automatic update must never cause a start. Even for a user start,
/// use exactly the stopped receipt from the rejected operation, never a fresh
/// token obtained from a later session.
Future<SettingsWriteResult?> retryConfirmedProfile({
  required Service channel,
  required SettingsWriteResult rejected,
  required SettingsFence initial,
  required int profileId,
  required String profileOwner,
  required bool Function() mayStart,
}) async {
  final fence = rejected.fence;
  // A cold start has no live core to restore. A failed runtime rollback
  // permits one full replay of the independently confirmed stopped image.
  final coldFailure =
      rejected.rollback == 'failed' &&
      const {
        'input',
        'parse',
        'dependencies',
        'listeners',
      }.contains(rejected.stage);
  if ((!retainedPrevious(rejected) && !coldFailure) ||
      rejected.message.isEmpty ||
      initial.state != 'STOPPED' ||
      fence == null ||
      fence.state != 'STOPPED' ||
      initial.sessionId != fence.sessionId ||
      initial.epoch != fence.epoch ||
      fence.configRevision.isEmpty ||
      initial.configRevision == fence.configRevision ||
      !mayStart()) {
    return null;
  }
  return _replayStoppedProfile(
    channel,
    fence,
    profileId,
    profileOwner,
    mayStart,
  );
}

/// Only a failed physical listener for this exact startup may authorize a
/// second start. A normal stop, superseded revision, or failed replay cannot.
Future<SettingsWriteResult?> retryListenerFailure({
  required Service channel,
  required SettingsFence applied,
  required SettingsFence? after,
  required int profileId,
  required String profileOwner,
  required bool Function() mayStart,
}) async {
  if (applied.state != 'STOPPED' ||
      after == null ||
      after.state != 'STOPPED' ||
      applied.configRevision.isEmpty ||
      after.configRevision != applied.configRevision ||
      after.listenerFailureRevision != applied.configRevision ||
      !mayStart()) {
    return null;
  }
  return _replayStoppedProfile(
    channel,
    after,
    profileId,
    profileOwner,
    mayStart,
  );
}

Future<SettingsWriteResult?> _replayStoppedProfile(
  Service channel,
  SettingsFence fence,
  int profileId,
  String profileOwner,
  bool Function() mayStart,
) async {
  final recovered = await channel.conditionalSettingsWrite(
    fence,
    'profileFallback',
    '{}',
    profileId: profileId,
    profileOwner: profileOwner,
  );
  final after = recovered.fence;
  if (!mayStart() ||
      after == null ||
      recovered.message.isNotEmpty ||
      recovered.stage != 'applied' ||
      after.state != 'STOPPED' ||
      after.sessionId != fence.sessionId ||
      after.epoch != fence.epoch ||
      after.configRevision.isEmpty ||
      after.configRevision == fence.configRevision) {
    return null;
  }
  return recovered;
}

/// Runs inside the shared RuntimeConfigCommitOwner lease. A fresh read is
/// evidence about the service, never permission to adopt a different writer's
/// revision. Only the result of our last write can advance that permission.
Future<void> commitRunningSettings({
  required Service channel,
  required SettingsFence initial,
  required String profileOwner,
  required SettingsRuntimeRecord? previous,
  required SettingsApplyKind kind,
  required Config candidate,
  required String materialized,
  required File configFile,
  required String setupData,
  required String Function(Config) syncData,
  required bool Function() active,
  required void Function() invalidateDigest,
  required void Function() invalidateBaseline,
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
  final baseline =
      previous?.configRevision == initial.configRevision &&
          previous?.profileOwner == profileOwner
      ? previous
      : null;
  final delta = baseline != null && kind == SettingsApplyKind.hot
      ? hotSettingsDelta(baseline, candidate, materialized)
      : null;
  SettingsFence? owner = initial;
  var reconfigured = false;
  var coreRetainedPrevious = false;
  var degraded = false;

  void publish(Config config, String yaml) {
    // An explicit empty-fallback can be running while the service keeps
    // another, fully usable YAML on disk. Never use it for a hot delta.
    if (degraded) {
      invalidateBaseline();
      return;
    }
    acknowledge(config, yaml, owner!.configRevision);
  }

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
            profileId: candidate.currentProfileId!,
            profileOwner: profileOwner,
            setupData: setupData,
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
    if (document != null && result.stage != 'applied') {
      if (!retainedPrevious(result)) {
        owner = null;
        throw const SettingsApplyCancelled();
      }
      coreRetainedPrevious = true;
      throw StateError('Candidate ${result.stage}: ${result.message}');
    }
    if (result.message.isNotEmpty) throw StateError(result.message);
    if (document != null) {
      degraded = result.degraded;
    } else if (operation == 'sync') {
      degraded = degraded || result.degraded;
    }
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
    final options = settingsVpnOptions(candidate, document: materialized);
    final previousOptions = baseline == null
        ? null
        : settingsVpnOptions(baseline.config, document: baseline.yaml);
    if (baseline == null ||
        kind == SettingsApplyKind.vpn ||
        (options.enable &&
            (options.ipv6 != previousOptions?.ipv6 ||
                !listEquals(options.routeAddress, previousOptions?.routeAddress) ||
                (options.systemProxy &&
                    options.port != previousOptions?.port)))) {
      await write('reconfigure', jsonEncode(options));
      reconfigured = true;
    }
    await write('sync', syncData(candidate));
    await confirm();
    publish(candidate, materialized);
  } catch (error) {
    if (owner == null || baseline == null || !active()) {
      throw const SettingsApplyCancelled();
    }
    try {
      await confirm();
      if (coreRetainedPrevious) {
        acknowledge(baseline.config, baseline.yaml, owner!.configRevision);
      } else {
        replacedProviders();
        await write(
          'setupConfig',
          setupData,
          document: baseline.yaml,
          // The service still owns pending B until sync promotes it.
          expectedCurrent: materialized,
        );
        if (reconfigured) {
          await write(
            'reconfigure',
            jsonEncode(
              settingsVpnOptions(baseline.config, document: baseline.yaml),
            ),
          );
        }
        await write('sync', syncData(baseline.config));
        await confirm();
        publish(baseline.config, baseline.yaml);
      }
    } on SettingsApplyCancelled {
      throw const SettingsApplyCancelled();
    } catch (restoreError) {
      throw SettingsApplyFailure(error, restoreError: restoreError);
    }
    throw SettingsApplyFailure(error, previousConfirmed: true);
  }
}
