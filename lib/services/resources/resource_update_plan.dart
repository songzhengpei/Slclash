import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/core/command_outcome.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';

const _modeKey = 'resource_auto_update_mode';
const _historyKey = 'resource_update_history_v1';
const _resources = {'geoip', 'geosite', 'mmdb', 'asn'};
const _intervals = {
  'off': 0,
  'daily': 1,
  'everyThreeDays': 3,
  'everySevenDays': 7,
};
const _backoffMinutes = [15, 30, 60, 120, 240, 360];
const _maxErrorDetailLength = 200;

final _urlPattern = RegExp(r'https?://[^\s"<>]+', caseSensitive: false);
final _urlTrailingPunctuation = RegExp(r'[),:;.\]]+$');
final _secretQueryPattern = RegExp(
  r'([?&][^=\s"<>]+=)([^\s&"<>#]+)',
  caseSensitive: false,
);
final _secretPairPattern = RegExp(
  r'\b(token|api[-_]?key|access[-_]?key|secret|password|passwd|auth|authorization|sig|signature)(\s*[:=]\s*)(?:bearer\s+)?([^\s,;"]+)',
  caseSensitive: false,
);
final _bearerPattern = RegExp(
  r'\b(bearer)(\s+)([^\s,;"]+)',
  caseSensitive: false,
);
final _whitespacePattern = RegExp(r'\s+');

class ResourceAutomaticCheckResult {
  const ResourceAutomaticCheckResult({
    required this.completed,
    required this.hasDue,
    this.skippedBecauseBusy = false,
    this.nextRetryAt,
    this.now,
  });

  final bool completed;
  final bool hasDue;
  final bool skippedBecauseBusy;
  final int? nextRetryAt;
  final DateTime? now;
}

/// Shared by manual actions and the session scheduler. Subscription
/// geo-update-interval is not an override for this local calendar-day plan.
class ResourceUpdatePlan {
  ResourceUpdatePlan({
    required Future<String?> Function(String) read,
    required Future<bool> Function(String, String) write,
    DateTime Function()? now,
    this.storageTimeout = const Duration(seconds: 3),
  }) : _read = read,
       _write = write,
       _now = now ?? DateTime.now;

  final Future<String?> Function(String) _read;
  final Future<bool> Function(String, String) _write;
  final DateTime Function() _now;
  final Duration storageTimeout;
  bool _flushing = false;
  int _generation = 0;
  bool _busy = false;
  bool _modeFailed = false;
  Future<void> _writes = Future.value();
  Map<String, _Record>? _unsaved;

  Future<String> loadMode() async {
    while (true) {
      final generation = _generation;
      String? mode;
      try {
        await _writes.timeout(storageTimeout);
        if (generation != _generation) continue;
        if (_modeFailed) return 'off';
        mode = await _read(_modeKey).timeout(storageTimeout);
      } catch (_) {
        if (generation != _generation) continue;
        return 'off';
      }
      if (generation != _generation) continue;
      if (mode == null) return 'everySevenDays';
      return _intervals.containsKey(mode) ? mode : 'off';
    }
  }

  /// Read the current schedule without running or rescheduling any updates.
  Future<Map<String, dynamic>> inspectState() async {
    final mode = await loadMode();
    final history = await _history();
    final now = _now();
    return {
      'mode': mode,
      'historyAvailable': history != null,
      'resources': {
        for (final key in _resources)
          key: {
            ...?history?[key]?.toJson(),
            'hasHistory': history?.containsKey(key) ?? false,
            'due': history != null && mode != 'off' &&
                (history[key] ?? _Record()).due(now, _intervals[mode]!),
          },
      },
    };
  }

  Future<void> setMode(String name) {
    if (!_intervals.containsKey(name)) throw ArgumentError.value(name);
    // Invalidate an automatic check before waiting on disk, even for off -> on.
    _generation++;
    final save = _writes.then((_) async {
      try {
        if (await _write(_modeKey, name)) {
          _modeFailed = false;
          return;
        }
      } catch (_) {
        // Report only the operation, not the underlying platform exception.
      }

      throw StateError('Resource schedule was not saved');
    });
    // Preferences may change its memory cache before acknowledging the write.
    _writes = save.catchError((Object _) {
      _modeFailed = true;
    });
    return save.timeout(storageTimeout);
  }

  // Legacy last_run could mean busy, partial failure or success. Never use it
  // as evidence that an individual resource has been refreshed.
  Future<Map<String, _Record>?> _history() async {
    if (_unsaved != null) return _unsaved;
    try {
      final raw = await _read(_historyKey).timeout(storageTimeout);
      if (raw == null) return {};
      final data = jsonDecode(raw);
      if (data is! Map) return {};
      return {
        for (final key in _resources)
          if (data[key] is Map) key: _Record.fromJson(data[key]),
      };
    } on FormatException {
      return {};
    } catch (_) {
      return null;
    }
  }

  Future<void> _persist(Map<String, _Record> history) async {
    // Keep at most one write in flight. A timeout releases only the caller.
    // Replacing the pending snapshot folds later results into one follow-up.
    _unsaved = {...history};
    if (_flushing) return;
    await _flush().timeout(storageTimeout, onTimeout: () {});
  }

  Future<void> _flush() async {
    _flushing = true;
    try {
      while (_unsaved != null) {
        final pending = _unsaved!;
        var saved = false;
        try {
          saved = await _write(_historyKey, jsonEncode(pending));
        } catch (_) {
          // Keep the actual results in memory after a failed write.
        }
        if (!identical(_unsaved, pending)) continue;
        if (saved) _unsaved = null;
        return;
      }
    } finally {
      _flushing = false;
    }
  }

  Future<void> run({
    required Iterable<String> keys,
    required bool automatic,
    required bool Function() active,
    required Future<String?> Function(String key, bool Function() isCurrent)
    update,
  }) async {
    await _run(
      keys: keys,
      automatic: automatic,
      active: active,
      update: update,
    );
  }

  Future<ResourceAutomaticCheckResult> runAutomatic({
    required Iterable<String> keys,
    required bool Function() active,
    required Future<String?> Function(String key, bool Function() isCurrent)
    update,
  }) {
    return _run(
      keys: keys,
      automatic: true,
      active: active,
      update: update,
    );
  }

  Future<ResourceAutomaticCheckResult> _run({
    required Iterable<String> keys,
    required bool automatic,
    required bool Function() active,
    required Future<String?> Function(String key, bool Function() isCurrent)
    update,
  }) async {
    if (_busy) {
      if (automatic) {
        return const ResourceAutomaticCheckResult(
          completed: false,
          hasDue: false,
          skippedBecauseBusy: true,
        );
      }
      throw StateError('Resource update in progress');
    }
    final requested = keys.toSet();
    if (!_resources.containsAll(requested)) {
      throw ArgumentError('Unknown resource');
    }
    _busy = true;
    // Freeze consent for the batch without marking queued resources pending.
    final scope = BetaDiagnostics.scope();
    final generation = _generation;
    bool allowed() => active() && (!automatic || generation == _generation);
    try {
      final days = automatic ? _intervals[await loadMode()]! : 0;
      if (!allowed() || (automatic && days == 0)) {
        return const ResourceAutomaticCheckResult(
          completed: false,
          hasDue: false,
        );
      }
      final stored = await _history();
      if (automatic && stored == null) {
        return const ResourceAutomaticCheckResult(
          completed: false,
          hasDue: false,
        );
      }
      final history = stored ?? <String, _Record>{};
      final offline = <_Record>[];
      var attempts = 0;
      var cancelled = false;
      String? firstError;
      for (final key in requested) {
        if (!allowed()) {
          cancelled = true;
          break;
        }
        final record = history[key] ?? _Record();
        final now = _now();
        if (automatic && !record.due(now, days)) continue;
        String? failure;
        String? failureDetail;
        final watch = Stopwatch()..start();
        final operation = scope.begin(DiagnosticOperation.resource);
        DiagnosticEvent? result;
        try {
          final message = await update(key, allowed);
          // Only a cancellation before dispatch returns null. A lost core
          // reply is an unconfirmed attempt and still needs a cooldown.
          if (message == null) {
            cancelled = true;
            break;
          }
          if (message.isNotEmpty) {
            failure = _category(message);
            failureDetail = message == CoreCommandOutcome.unconfirmed
                ? failure
                : _sanitizeErrorDetail(message, failure);
          }
          result = switch (failure) {
            null => DiagnosticEvent.resourceSuccess,
            'unconfirmed' => DiagnosticEvent.resourceUnconfirmed,
            _ => DiagnosticEvent.resourceFailed,
          };
        } catch (error) {
          failure = _category(error);
          failureDetail = failure;
          result = failure == 'unconfirmed'
              ? DiagnosticEvent.resourceUnconfirmed
              : DiagnosticEvent.resourceFailed;
        } finally {
          if (result == null) {
            operation.cancel();
          } else {
            operation.finish(result, durationMs: watch.elapsedMilliseconds);
          }
        }
        attempts++;
        record.finish(now, _now(), failure);
        history[key] = record;
        if (failure != null) {
          final detail = failureDetail ?? failure;
          commonPrint.log(
            'Resource update $key failed ($failure): $detail',
            logLevel: LogLevel.warning,
          );
          firstError ??= '$key: $detail';
        }
        if (failure == 'offline') offline.add(record);
        if (stored != null) await _persist(history);
      }
      // A single unreachable host (e.g. IPv6), DNS failure or timeout must
      // never suppress the other resources. Align only corroborated outages.
      if (offline.length >= 2 && offline.length == attempts) {
        final retry = offline
            .map((item) => item.retryAt)
            .reduce((a, b) => a > b ? a : b);
        for (final item in offline) {
          item.retryAt = retry;
        }
        if (stored != null) await _persist(history);
      }
      if (!automatic && firstError != null) throw StateError(firstError);
      if (!automatic) {
        return const ResourceAutomaticCheckResult(
          completed: true,
          hasDue: false,
        );
      }
      final checkNow = _now();
      final checkAt = checkNow.millisecondsSinceEpoch;
      var hasDue = false;
      int? nextRetryAt;
      for (final key in requested) {
        final record = history[key] ?? _Record();
        if (record.due(checkNow, days)) {
          hasDue = true;
        } else if (record.failures > 0 && record.retryAt > checkAt) {
          if (nextRetryAt == null || record.retryAt < nextRetryAt) {
            nextRetryAt = record.retryAt;
          }
        }
      }
      return ResourceAutomaticCheckResult(
        completed: !cancelled && allowed(),
        hasDue: hasDue,
        nextRetryAt: nextRetryAt,
        now: checkNow,
      );
    } finally {
      _busy = false;
    }
  }
}

String _sanitizeUrl(String raw) {
  final trailing = _urlTrailingPunctuation.firstMatch(raw);
  final suffix = trailing?.group(0) ?? '';
  final candidate = suffix.isEmpty
      ? raw
      : raw.substring(0, raw.length - suffix.length);
  final uri = Uri.tryParse(candidate);
  if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
    final port = uri.hasPort ? ':${uri.port}' : '';
    return '${uri.scheme}://${uri.host}$port${uri.path}$suffix';
  }
  final noFragment = candidate.split('#').first;
  final noQuery = noFragment.split('?').first;
  final stripped = noQuery.replaceFirst(RegExp(r'://[^/@]+@'), '://');
  return '$stripped$suffix';
}

String _sanitizeErrorDetail(String raw, String fallback) {
  var text = raw.replaceAllMapped(
    _urlPattern,
    (match) => _sanitizeUrl(match.group(0)!),
  );
  text = text.replaceAllMapped(
    _secretQueryPattern,
    (match) => '${match.group(1)}[redacted]',
  );
  text = text.replaceAllMapped(
    _secretPairPattern,
    (match) => '${match.group(1)}${match.group(2)}[redacted]',
  );
  text = text.replaceAllMapped(
    _bearerPattern,
    (match) => '${match.group(1)}${match.group(2)}[redacted]',
  );
  text = text.replaceAll(_whitespacePattern, ' ').trim();
  if (text.isEmpty) return fallback;
  if (text.length > _maxErrorDetailLength) {
    return '${text.substring(0, _maxErrorDetailLength - 3)}...';
  }
  return text;
}

String _category(Object error) {
  if (error == CoreCommandOutcome.unconfirmed) return 'unconfirmed';
  if (error is TimeoutException) return 'timeout';
  if (error is SocketException && error.osError?.errorCode == 101) {
    return 'offline'; // Android ENETUNREACH
  }
  if (error is String) {
    final lower = error.toLowerCase();
    if (lower.contains('network is unreachable') ||
        lower.contains('enetunreach')) {
      return 'offline';
    }
    if (lower.contains('timeout') || lower.contains('deadline exceeded')) {
      return 'timeout';
    }
    return 'core';
  }
  return 'transport';
}

class _Record {
  int attemptedAt = 0;
  int successAt = 0;
  int failures = 0;
  int retryAt = 0;
  String? failure;

  _Record();

  _Record.fromJson(Map data) {
    int number(String key) => data[key] is int ? data[key] : 0;
    attemptedAt = number('attemptedAt');
    successAt = number('successAt');
    failures = number('failures').clamp(0, _backoffMinutes.length);
    retryAt = number('retryAt');
    final reason = data['failure'];
    if (const {
      'offline',
      'timeout',
      'unconfirmed',
      'core',
      'transport',
    }.contains(reason)) {
      failure = reason as String;
    }
  }

  Map<String, Object?> toJson() => {
    'attemptedAt': attemptedAt,
    'successAt': successAt,
    'failure': failure,
    'failures': failures,
    'retryAt': retryAt,
  };

  bool due(DateTime now, int days) {
    final at = now.millisecondsSinceEpoch;
    if (attemptedAt > at) return true;
    if (failures > 0) {
      return at >= retryAt ||
          retryAt - at > Duration(minutes: _backoffMinutes.last).inMilliseconds;
    }
    if (successAt <= 0 || successAt > at) return true;
    final last = DateTime.fromMillisecondsSinceEpoch(
      successAt,
      isUtc: now.isUtc,
    );
    // Compare calendar labels, including days with a daylight-saving change.
    DateTime day(DateTime value) =>
        DateTime.utc(value.year, value.month, value.day);
    return day(now).difference(day(last)).inDays >= days;
  }

  void finish(DateTime started, DateTime ended, String? reason) {
    attemptedAt = started.millisecondsSinceEpoch;
    failure = reason;
    if (reason == null) {
      successAt = ended.millisecondsSinceEpoch;
      retryAt = failures = 0;
    } else {
      failures = (failures + 1).clamp(1, _backoffMinutes.length);
      retryAt = ended
          .add(Duration(minutes: _backoffMinutes[failures - 1]))
          .millisecondsSinceEpoch;
    }
  }
}
