import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:fl_clash/common/media_check_data.dart';
import 'package:fl_clash/core/controller.dart';

/// A core-issued capability for an exact set of proxy instances. The profile
/// ID stays local for accounting. Only an offline open receives a file path.
class MediaProbeBatch {
  MediaProbeBatch._(this._core, this._id, this.names, this._owner);

  final CoreController _core;
  final String _id;
  final Set<String> names;
  final bool Function() _owner;
  bool _invalid = false;
  bool _closed = false;

  bool get current => !_closed && !_invalid && _owner();

  static Future<MediaProbeBatch?> open({
    required CoreController core,
    required bool Function() isCurrent,
    String? runtimeYaml,
    int? offlineProfileId,
  }) async {
    if ((runtimeYaml == null) == (offlineProfileId == null) ||
        runtimeYaml?.isEmpty == true ||
        !isCurrent()) {
      return null;
    }
    String? id;
    try {
      final raw = await core.mediaCheck(
        '',
        batchOp: 'open',
        digest: runtimeYaml == null
            ? null
            : sha256.convert(utf8.encode(runtimeYaml)).toString(),
        profileId: offlineProfileId,
        isCurrent: isCurrent,
      );
      final data = jsonDecode(raw) as Map<String, dynamic>;
      id = data['batchId'] as String?;
      if (id == null || id.isEmpty) return null;
      final list = data['proxyNames'] as List;
      final names = Set<String>.unmodifiable(list.cast<String>());
      if (data['error'] == null &&
          names.isNotEmpty &&
          names.length == list.length &&
          !names.contains('') &&
          isCurrent()) {
        return MediaProbeBatch._(core, id, names, isCurrent);
      }
    } catch (_) {
      // Unconfirmed transport, unavailable target, or incompatible core.
    }
    if (id != null && id.isNotEmpty) await _release(core, id);
    return null;
  }

  Future<String> check(
    String name,
    String mode, {
    bool Function()? cancelled,
  }) async {
    bool canDispatch() => current && !(cancelled?.call() ?? false);
    if (!canDispatch() || !names.contains(name)) return '';
    final reply = await _core.mediaCheck(
      name,
      batchOp: 'check',
      batchId: _id,
      mode: mode,
      healthOnly: mode == 'health',
      isCurrent: canDispatch,
    );
    if (!canDispatch() || reply.isEmpty) return '';
    final data = jsonDecode(reply) as Map<String, dynamic>;
    if (data['batchId'] != _id) {
      // One mismatched reply invalidates even the earlier buffered samples.
      _invalid = true;
      return '';
    }
    return reply;
  }

  Future<bool> verify() async {
    if (!current) return false;
    try {
      final raw = await _core.mediaCheck(
        '',
        batchOp: 'verify',
        batchId: _id,
        isCurrent: () => current,
      );
      final data = jsonDecode(raw) as Map<String, dynamic>;
      if (data['batchId'] == _id && data['error'] == null && current) {
        return true;
      }
    } catch (_) {
      // Do not commit if the final runtime fence is unavailable.
    }
    _invalid = true;
    return false;
  }

  static Future<void> _release(CoreController core, String id) async {
    try {
      await core.mediaCheck('', batchOp: 'close', batchId: id);
    } catch (_) {
      // The core also bounds abandoned batches.
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _release(_core, _id);
  }
}

typedef MediaProbeOutcome = ({bool success, String? skipReason});

class MediaProbeStats {
  int attempted = 0;
  int valid = 0;
  int successful = 0;
  int unavailable = 0;
  bool? saved;
}

/// The check and verify functions refer to one immutable target set. A manual
/// stop keeps already confirmed samples while dropping in-flight callbacks.
Future<MediaProbeOutcome> runMediaProbeBatch({
  required int profileId,
  required String profileLabel,
  required String mode,
  required Iterable<String> proxyNames,
  required MediaCheckCacheStore cacheStore,
  required Future<int> Function(int count) readWorkerCount,
  required bool Function() isCurrent,
  required Future<String> Function(String name) check,
  required Future<bool> Function() verify,
  required int revision,
  required MediaProbeStats stats,
  bool observe = false,
  Completer<void>? stop,
  void Function(String)? onStart,
  void Function(String, MediaCheckResult?)? onFinish,
}) async {
  const changed = (success: false, skipReason: 'profileChanged');
  if (!isCurrent()) return changed;
  final eligible = proxyNames.toSet();
  if (eligible.isEmpty) return (success: false, skipReason: 'noProxies');
  if (observe) {
    try {
      final cache = await cacheStore.readLatest();
      eligible.removeWhere(
        (name) =>
            cache.entries['$profileId::$name']?.isObservationCoolingDown() ??
            false,
      );
    } catch (_) {
      return (success: false, skipReason: 'cacheReadFailed');
    }
    if (!isCurrent()) return changed;
    if (eligible.isEmpty) return (success: false, skipReason: 'allCoolingDown');
  }
  final workers = await readWorkerCount(eligible.length);
  if (!isCurrent()) return changed;
  if (workers <= 0) return (success: false, skipReason: 'observationPaused');

  final samples = <MediaCheckResult>[];
  final pending = eligible.iterator;
  bool active() => isCurrent() && !(stop?.isCompleted ?? false);
  Future<void> worker() async {
    while (active() && pending.moveNext()) {
      final name = pending.current;
      stats.attempted++;
      onStart?.call(name);
      MediaCheckResult? result;
      try {
        final raw = await check(name);
        if (!active()) return;
        final reply = classifyMediaCheckReply(raw, name, mode);
        if (reply.kind == MediaReplyKind.unavailable) stats.unavailable++;
        result = reply.result?.copyWith(
          profileId: profileId,
          profileLabel: profileLabel,
        );
        if (result != null) {
          samples.add(result);
          stats.valid++;
          if (reply.kind == MediaReplyKind.success) stats.successful++;
        }
      } catch (_) {
        // Transport and malformed replies cannot count against a node.
      } finally {
        if (active()) onFinish?.call(name, result);
      }
    }
  }

  final all = Future.wait(
    List.generate(workers.clamp(1, eligible.length), (_) => worker()),
  );
  if (stop == null) {
    await all;
  } else {
    await Future.any<void>([all.then((_) {}), stop.future]);
  }
  if (!isCurrent()) return changed;
  if (samples.isEmpty) return (success: false, skipReason: 'noValidSamples');
  var stale = false;
  try {
    stats.saved = await cacheStore.commit(
      revision: revision,
      mode: mode,
      results: samples,
      verify: () async {
        stale = !await verify();
        return !stale;
      },
      isCurrent: isCurrent,
    );
  } catch (_) {
    stats.saved = false;
  }
  if (stale || !isCurrent()) return changed;
  if (stats.saved != true) {
    return (success: false, skipReason: 'cacheWriteFailed');
  }
  return (success: stats.successful > 0, skipReason: null);
}
