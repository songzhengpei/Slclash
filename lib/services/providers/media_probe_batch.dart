import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:fl_clash/common/media_check_data.dart';
import 'package:fl_clash/common/perf_trace.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';

/// A core-issued capability for an exact set of proxy instances. The profile
/// ID stays local for accounting. Only an offline open receives a file path.
class MediaProbeBatch {
  MediaProbeBatch._(this._core, this._id, this.names, this._owner, this.source);

  final MediaProfileSource? source;
  final CoreController _core;
  final String _id;
  final Set<String> names;
  final bool Function() _owner;
  bool _invalid = false;
  bool _closed = false;
  int _inFlight = 0;
  bool _stopped = false;

  // Unknown is distinct from a confirmed drain. Go retains a hard budget
  // even if the client loses the cancellation acknowledgement.
  bool? _drained;
  static const _controlTimeout = Duration(seconds: 4);

  bool get current => !_closed && !_invalid && _owner();

  static Future<MediaProbeBatch?> open({
    required CoreController core,
    required bool Function() isCurrent,
    String? runtimeYaml,
    int? offlineProfileId,
    MediaProfileSource? source,
  }) async {
    if ((runtimeYaml == null) == (offlineProfileId == null) ||
        runtimeYaml?.isEmpty == true ||
        (source != null &&
            ((offlineProfileId != null &&
                    source.profileId != offlineProfileId) ||
                !await source.isCurrent())) ||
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
          (source == null || await source.isCurrent()) &&
          isCurrent()) {
        return MediaProbeBatch._(core, id, names, isCurrent, source);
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
    bool canDispatch() => !_stopped && current && !(cancelled?.call() ?? false);
    if (!canDispatch() || !names.contains(name)) return '';
    _inFlight++;
    final String reply;
    try {
      reply = await _core.mediaCheck(
        name,
        batchOp: 'check',
        batchId: _id,
        mode: mode,
        healthOnly: mode == 'health',
        isCurrent: canDispatch,
      );
    } finally {
      _inFlight--;
    }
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
    // A manual stop can commit samples collected before the stop. Cancel
    // outstanding probes without dropping the lease used for this check.
    if (_inFlight > 0 && !_stopped) {
      _stopped = true;
      _drained = await _release(_core, _id, op: 'cancel');
      StartupTrace.mark(
        'media_batch_cancel',
        extras: {'drain': _drained?.toString() ?? 'unknown'},
      );
      if (!current) return false;
    }
    try {
      final raw = await _core
          .mediaCheck(
            '',
            batchOp: 'verify',
            batchId: _id,
            isCurrent: () => current,
          )
          .timeout(_controlTimeout);
      final data = jsonDecode(raw) as Map<String, dynamic>;
      if (data['batchId'] == _id &&
          data['error'] == null &&
          (source == null || await source!.isCurrent()) &&
          current) {
        return true;
      }
    } catch (_) {
      // Do not commit if the final runtime fence is unavailable.
    }
    _invalid = true;
    return false;
  }

  static Future<bool?> _release(
    CoreController core,
    String id, {
    String op = 'close',
  }) async {
    try {
      final raw = await core
          .mediaCheck('', batchOp: op, batchId: id)
          .timeout(_controlTimeout);
      final reply = jsonDecode(raw) as Map<String, dynamic>;
      if (reply['batchId'] == id && reply['error'] == null) {
        return reply['drained'] as bool?;
      }
    } catch (_) {
      // The core also bounds abandoned batches.
    }
    return null;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _drained = await _release(_core, _id);
    StartupTrace.mark(
      'media_batch_close',
      extras: {'drain': _drained?.toString() ?? 'unknown'},
    );
  }
}

// All manual modes and scheduled health checks in this isolate share slots.
// Give returned slots to queued manual work before background work. Hold a
// slot from actual dispatch to completion or timeout, never across cache I/O.
class _ProbeBudget {
  static const limit = 10;
  static int _free = limit;
  static final _manual = Queue<Completer<bool>>();
  static final _background = Queue<Completer<bool>>();

  static Completer<bool>? acquire(bool observe) {
    if (_free > 0) {
      _free--;
      return null;
    }
    final waiter = Completer<bool>();
    (observe ? _background : _manual).add(waiter);
    return waiter;
  }

  static void withdraw(Completer<bool> waiter, bool observe) {
    if ((observe ? _background : _manual).remove(waiter)) {
      waiter.complete(false);
    }
  }

  static void release() {
    final waiting = _manual.isNotEmpty ? _manual : _background;
    if (waiting.isEmpty) {
      _free++;
    } else {
      waiting.removeFirst().complete(true);
    }
  }
}

@visibleForTesting
int get queuedMediaProbeCount =>
    _ProbeBudget._manual.length + _ProbeBudget._background.length;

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
  MediaProfileSource? source,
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
  ProbeDiagnostics? diagnostics,
  bool observe = false,
  int? intervalMinutes,
  DateTime? now,
  void Function()? onProgress,
  Completer<void>? stop,
  void Function(String)? onStart,
  void Function(String, MediaCheckResult?)? onFinish,
}) => _trackProbe(
  diagnostics ?? ProbeDiagnostics(mode, automatic: observe),
  stats,
  stop,
  () async {
    const changed = (success: false, skipReason: 'profileChanged');
    if (!isCurrent() || (source != null && source.profileId != profileId)) {
      return changed;
    }
    final eligible = proxyNames.toSet();
    if (eligible.isEmpty) return (success: false, skipReason: 'noProxies');
    if (observe) {
      try {
        final cache = await cacheStore
            .readLatest(source: source)
            .timeout(const Duration(seconds: 15));
        final currentTime = now ?? DateTime.now();
        final nowMs = currentTime.millisecondsSinceEpoch;
        final freshnessMs = intervalMinutes != null && intervalMinutes > 0
            ? Duration(minutes: intervalMinutes).inMilliseconds
            : null;
        eligible.removeWhere((name) {
          final entry = cache.entries['$profileId::$name'];
          if (entry == null) return false;
          if (entry.isObservationCoolingDown(currentTime)) return true;
          if (freshnessMs != null) {
            final checkedAt = entry.modeTimes['health'];
            if (checkedAt != null &&
                checkedAt > 0 &&
                checkedAt <= nowMs &&
                nowMs - checkedAt < freshnessMs) {
              return true;
            }
          }
          return false;
        });
      } catch (_) {
        return (success: false, skipReason: 'cacheReadFailed');
      }
      if (!isCurrent()) return changed;
      if (eligible.isEmpty) {
        return (success: false, skipReason: 'allCoolingDown');
      }
    }
    final workers = await readWorkerCount(
      eligible.length,
    ).timeout(const Duration(seconds: 15));
    if (source != null && !await source.isCurrent()) return changed;
    if (!isCurrent()) return changed;
    if (workers <= 0) return (success: false, skipReason: 'observationPaused');

    final samples = <MediaCheckResult>[];
    final pending = Queue.of(eligible);
    bool active() => isCurrent() && !(stop?.isCompleted ?? false);
    Future<void> worker() async {
      // One stop subscription per worker, independent of subscription size.
      Completer<String>? interrupted;
      Completer<bool>? queued;
      stop?.future.then((_) {
        final waiter = queued;
        if (waiter != null) _ProbeBudget.withdraw(waiter, observe);
        interrupted?.complete('');
      });
      while (active() && pending.isNotEmpty) {
        final waiter = queued = _ProbeBudget.acquire(observe);
        if (waiter != null && !await waiter.future) return;
        queued = null;
        try {
          if (!active() || pending.isEmpty) return;
          final name = pending.removeFirst();
          stats.attempted++;
          onStart?.call(name);
          MediaCheckResult? result;
          try {
            final request = check(name);
            if (stop != null) interrupted = Completer<String>();
            final raw =
                await (interrupted == null
                        ? request
                        : Future.any([request, interrupted.future]))
                    .timeout(const Duration(seconds: 15));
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
            interrupted = null;
            if (active()) {
              onProgress?.call();
              onFinish?.call(name, result);
            }
          }
        } finally {
          _ProbeBudget.release();
        }
      }
    }

    final all = Future.wait(
      List.generate(
        workers.clamp(1, eligible.length.clamp(1, _ProbeBudget.limit)),
        (_) => worker(),
      ),
    );
    if (stop == null) {
      await all;
    } else {
      await Future.any<void>([all.then((_) {}), stop.future]);
    }
    if (!isCurrent()) return changed;
    if (samples.isEmpty) return (success: false, skipReason: 'noValidSamples');
    var stale = false;
    var expired = false;
    try {
      stats.saved = await cacheStore
          .commit(
            source: source,
            revision: revision,
            mode: mode,
            results: samples,
            verify: () async {
              stale = !await verify();
              return !stale;
            },
            isCurrent: () => !expired && isCurrent(),
          )
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () {
              expired = true;
              return false;
            },
          );
    } catch (_) {
      stats.saved = false;
    }
    if (stale || !isCurrent()) return changed;
    if (stats.saved != true) {
      return (success: false, skipReason: 'cacheWriteFailed');
    }
    return (success: stats.successful > 0, skipReason: null);
  },
);

/// One ticket spans preparation and dispatch. Listing a profile, cancelling
/// during preparation and observation policy skips never imply a failed test.
class ProbeDiagnostics {
  ProbeDiagnostics(this.mode, {required this.automatic})
    : _ticket = BetaDiagnostics.begin(switch (mode) {
        'health' => DiagnosticOperation.healthProbe,
        'gpt' => DiagnosticOperation.gptProbe,
        'youtube' => DiagnosticOperation.youtubeProbe,
        _ => DiagnosticOperation.probe,
      });

  final String mode;
  final bool automatic;
  final DiagnosticTicket _ticket;
  final _watch = Stopwatch()..start();

  void cancel() => _ticket.cancel();

  void preparationFailed() {
    _ticket.record(DiagnosticEvent.probePreparationFailed);
    _finish(DiagnosticEvent.probeFailed);
  }

  void _finish(DiagnosticEvent event) {
    final kind = switch (mode) {
      'health' => DiagnosticEvent.probeHealth,
      'gpt' => DiagnosticEvent.probeGpt,
      'youtube' => DiagnosticEvent.probeYoutube,
      _ => null,
    };
    if (kind != null) _ticket.record(kind);
    _ticket.record(
      automatic ? DiagnosticEvent.probeAutomatic : DiagnosticEvent.probeManual,
    );
    _ticket.finish(event, durationMs: _watch.elapsedMilliseconds);
  }

  void _samples(int attempted, int valid, int successful) {
    final counters = switch (mode) {
      'health' => (
        DiagnosticEvent.probeHealthAttempted,
        DiagnosticEvent.probeHealthValid,
        DiagnosticEvent.probeHealthPassed,
      ),
      'gpt' => (
        DiagnosticEvent.probeGptAttempted,
        DiagnosticEvent.probeGptValid,
        DiagnosticEvent.probeGptPassed,
      ),
      'youtube' => (
        DiagnosticEvent.probeYoutubeAttempted,
        DiagnosticEvent.probeYoutubeValid,
        DiagnosticEvent.probeYoutubePassed,
      ),
      _ => null,
    };
    if (counters == null) return;
    if (attempted > 0) _ticket.record(counters.$1, count: attempted);
    if (valid > 0) _ticket.record(counters.$2, count: valid);
    if (successful > 0) _ticket.record(counters.$3, count: successful);
    if (valid > 0 && successful == 0) {
      _ticket.record(DiagnosticEvent.probeNonePassed);
    }
  }
}

Future<MediaProbeOutcome> _trackProbe(
  ProbeDiagnostics diagnostics,
  MediaProbeStats stats,
  Completer<void>? stop,
  Future<MediaProbeOutcome> Function() run,
) async {
  final start = (stats.attempted, stats.valid, stats.successful);
  DiagnosticEvent? event = DiagnosticEvent.probeFailed;
  try {
    final outcome = await run();
    // Completion confirms valid samples were saved, even if no node passed.
    event = switch (outcome.skipReason) {
      'noProxies' || 'allCoolingDown' || 'observationPaused' => null,
      'profileChanged' => DiagnosticEvent.probeCancelled,
      _ when stop?.isCompleted == true => DiagnosticEvent.probeCancelled,
      null => DiagnosticEvent.probeFinished,
      _ => DiagnosticEvent.probeFailed,
    };
    if (event != null && event != DiagnosticEvent.probeCancelled) {
      final reason = switch (outcome.skipReason) {
        'noValidSamples' => DiagnosticEvent.probeNoSamples,
        'cacheReadFailed' => DiagnosticEvent.probeCacheReadFailed,
        'cacheWriteFailed' => DiagnosticEvent.probeCacheWriteFailed,
        _ => null,
      };
      if (reason != null) diagnostics._ticket.record(reason);
      diagnostics._samples(
        stats.attempted - start.$1,
        stats.valid - start.$2,
        stats.successful - start.$3,
      );
    }
    return outcome;
  } catch (_) {
    if (stop?.isCompleted == true) {
      event = DiagnosticEvent.probeCancelled;
    } else if (stats.attempted == start.$1) {
      diagnostics._ticket.record(DiagnosticEvent.probePreparationFailed);
    }
    rethrow;
  } finally {
    if (event == null) {
      diagnostics.cancel();
    } else {
      diagnostics._finish(event);
    }
  }
}
