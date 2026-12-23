import 'dart:async';
import 'dart:math';

import 'package:fl_clash/common/constant.dart' show packageName;
import 'package:fl_clash/state.dart' show globalState;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

part 'diagnostic_types.dart';

abstract final class BetaDiagnostics {
  static const _channel = MethodChannel('slclash/beta_diagnostics');
  static const _deadline = Duration(seconds: 5);
  static int _pending = 0;
  static int _reserved = 0;
  static int _nextTicket = Random().nextInt(1 << 30) << 31;
  static int _lost = 0;
  static int _unconfirmed = 0;
  static final _series = <DiagnosticOperation, _Series>{};
  static final _bursts = <DiagnosticEvent, Stopwatch>{};

  static void _clearInterval() {
    _generation++;
    _reserved = 0;
    _series.clear();
    _bursts.clear();
    _lost = 0;
    _unconfirmed = 0;
  }

  static void _discontinuity({bool uncertain = false}) {
    if (uncertain) {
      _unconfirmed++;
    } else {
      _lost++;
    }
    for (final series in _series.values) {
      series.reset();
    }
  }

  static int _generation = 0;
  // The native store owns consent across process restarts. A null value lets
  // it reject events until we have received our first explicit on/off state.
  static bool? _enabled;

  @visibleForTesting
  static void Function(DiagnosticEvent, int?)? observerForTesting;
  static bool? _override;

  @visibleForTesting
  static set overrideAvailableForTesting(bool? value) {
    assert(() {
      _override = value;
      _clearInterval();
      _enabled = null;
      return true;
    }());
  }

  @visibleForTesting
  static bool matchesPackage(
    String Function() readPackage, {
    required bool profile,
    required bool release,
    required String environment,
  }) {
    if (profile == release || (release && environment != 'beta')) return false;
    try {
      return readPackage() == (profile ? '$packageName.profile' : packageName);
    } catch (_) {
      // PackageInfo is initialized during startup. Retry on the next event.
      return false;
    }
  }

  static bool get available {
    var result = matchesPackage(
      () => globalState.packageInfo.packageName,
      profile: kProfileMode,
      release: kReleaseMode,
      environment: const String.fromEnvironment('APP_ENV'),
    );
    assert(() {
      result = _override ?? result;
      return true;
    }());
    return result;
  }

  static DiagnosticScope scope() =>
      DiagnosticScope._(_enabled == false ? -1 : _generation);

  static DiagnosticTicket begin(
    DiagnosticOperation operation, {
    Object? contextKey,
  }) {
    if (_enabled == false) return DiagnosticTicket._(-1, null);
    if (!available || operation == DiagnosticOperation.core) {
      return DiagnosticTicket._(_generation, null);
    }
    // One reserve per accepted start guarantees room for its closing message.
    // Keep at least half the slots available for outcomes even on lost tickets.
    if (_pending + _reserved > 30 || _reserved >= 16) {
      _discontinuity();
      return DiagnosticTicket._(_generation, null);
    }
    final start = <String, Object>{
      'operation': operation.name,
      'ticket': ++_nextTicket,
    };
    _Series? series;
    if (_enabled == true &&
        (operation == DiagnosticOperation.profile ||
            operation == DiagnosticOperation.providerRefresh)) {
      series = _series.putIfAbsent(
        operation,
        () => _Series(operation == DiagnosticOperation.profile),
      );
      series.begin(contextKey);
    }
    _reserved++;
    _dispatch('begin', start);
    return DiagnosticTicket._(_generation, start, series);
  }

  static void recordSource(int sourceIndex) {
    if (sourceIndex < 0 || sourceIndex >= 6) return;
    record(
      DiagnosticEvent.values[DiagnosticEvent.ipSource1.index + sourceIndex],
    );
  }

  static int? _observe(DiagnosticEvent event, int? durationMs) {
    final ms = durationMs == null || durationMs < 0
        ? null
        : durationMs.clamp(0, 0x7fffffff);
    assert(() {
      observerForTesting?.call(event, ms);
      return true;
    }());
    return ms;
  }

  static const _bulk = {
    DiagnosticEvent.providerStreak,
    DiagnosticEvent.profileStreak,
    DiagnosticEvent.probeHealthAttempted,
    DiagnosticEvent.probeHealthValid,
    DiagnosticEvent.probeHealthPassed,
    DiagnosticEvent.probeGptAttempted,
    DiagnosticEvent.probeGptValid,
    DiagnosticEvent.probeGptPassed,
    DiagnosticEvent.probeYoutubeAttempted,
    DiagnosticEvent.probeYoutubeValid,
    DiagnosticEvent.probeYoutubePassed,
  };

  static void record(DiagnosticEvent event, {int? durationMs, int count = 1}) {
    if (event.index >= DiagnosticEvent.vpnStarted.index ||
        count < 1 ||
        count > 1000000 ||
        (count != 1 && !_bulk.contains(event))) {
      return;
    }
    final ms = _observe(event, durationMs);
    if (!available || _enabled == false) return;
    if (_pending + _reserved >= 32) {
      _discontinuity();
      return;
    }
    _dispatch('record', {
      'event': event.name,
      'durationMs': ?ms,
      if (count != 1) 'count': count,
    });
  }

  static void _dispatch(String method, Map<String, Object> data) {
    _pending++;
    unawaited(_send(method, data, _generation));
  }

  static Future<void> _send(
    String method,
    Map<String, Object> data,
    int generation,
  ) async {
    try {
      // Keep the slot until the actual call finishes, even after timeout.
      final consent = await _channel
          .invokeMethod<bool>(method, data)
          .whenComplete(() => _pending--)
          .timeout(_deadline);
      // Null means the native queue is still initializing. Do not mistake it
      // for an opt-out, or let stale acknowledgements override a new choice.
      if (generation != _generation) return;
      if (consent == null) {
        _discontinuity(uncertain: true);
      } else if (_enabled == null) {
        _enabled = consent;
        if (!consent) _clearInterval();
      }
    } catch (_) {
      if (generation == _generation) _discontinuity(uncertain: true);
    }
  }

  static Future<DiagnosticSnapshot> read() => _control('read');
  static Future<DiagnosticSnapshot> clear() => _control('clear');
  static Future<DiagnosticSnapshot> setEnabled(bool enabled) =>
      _control('setEnabled', enabled);

  static Future<DiagnosticSnapshot> _control(
    String method, [
    bool? value,
  ]) async {
    if (!available) throw StateError('Diagnostics unavailable');
    final changing = method != 'read';
    if (changing) {
      _clearInterval();
      _enabled = false;
    }
    final generation = _generation;
    final raw = await _channel
        .invokeMethod<Object?>(method, value)
        .timeout(_deadline);
    if (generation != _generation) throw StateError('Outdated result');
    final result = _decode(raw, changing ? 0 : _lost);
    if (!result.enabled) _clearInterval();
    _enabled = result.enabled;
    return result;
  }

  static DiagnosticSnapshot _decode(Object? raw, int lost) {
    const invalid = FormatException('Invalid diagnostics response');
    if (raw is! Map) throw invalid;
    final version = raw['version'];
    final build = raw['build'];
    final enabled = raw['enabled'];
    final now = raw['nowMs'];
    final since = raw['sinceMs'];
    final dropped = raw['lost'];
    final values = raw['rows'];
    final history = raw['exitHistoryAvailable'] ?? false;
    if (version is! String ||
        !RegExp(r'^\d{1,5}\.\d{1,5}\.\d{1,5}$').hasMatch(version) ||
        build is! int ||
        build < 1 ||
        build > 0x7fffffff ||
        enabled is! bool ||
        history is! bool ||
        now is! int ||
        now < 1 ||
        now > 253402300799999 ||
        since is! int ||
        since < 0 ||
        since > now ||
        dropped is! int ||
        dropped < 0 ||
        values is! List ||
        values.length > 169 * DiagnosticEvent.values.length ||
        (!enabled && (since != 0 || values.isNotEmpty || dropped != 0))) {
      throw invalid;
    }
    const hour = Duration.millisecondsPerHour;
    const minute = Duration.millisecondsPerMinute;
    final oldest = now - 168 * hour;
    final rows = <DiagnosticRow>[];
    final seen = <(int, DiagnosticEvent)>{};
    final events = DiagnosticEvent.values.asNameMap();
    for (final item in values) {
      if (item is! Map) throw invalid;
      final event = events[item['event']];
      final time = item['hourMs'];
      final first = item['firstMs'];
      final last = item['lastMs'];
      final count = item['count'];
      final max = item['maxMs'];
      final peak = item['peakMb'] ?? -1;
      final memory =
          event == DiagnosticEvent.mainMemory ||
          event == DiagnosticEvent.remoteMemory;
      if (event == null ||
          time is! int ||
          time % hour != 0 ||
          time < oldest ||
          first is! int ||
          first % minute != 0 ||
          first < time ||
          first < since - since % minute ||
          last is! int ||
          last % minute != 0 ||
          last < first ||
          last >= time + hour ||
          last > now ||
          count is! int ||
          count < 1 ||
          count > 0x7fffffff ||
          max is! int ||
          !durationBins.contains(max) ||
          peak is! int ||
          (memory ? max != -1 || !_memoryBins.contains(peak) : peak != -1) ||
          !seen.add((time, event))) {
        throw invalid;
      }
      final tasks = <DiagnosticOperation, DiagnosticTask>{};
      final detail = item['tasks'];
      if (detail != null) {
        if ((event != DiagnosticEvent.operationPending &&
                event != DiagnosticEvent.operationInterrupted) ||
            detail is! Map ||
            detail.length > DiagnosticOperation.values.length - 1) {
          throw invalid;
        }
        final operations = DiagnosticOperation.values.asNameMap();
        var sum = 0;
        for (final entry in detail.entries) {
          final operation = operations[entry.key];
          final data = entry.value;
          if (operation == null ||
              operation == DiagnosticOperation.core ||
              data is! Map) {
            throw invalid;
          }
          final n = data['count'];
          final wait = data['maxMs'];
          if (n is! int ||
              n < 1 ||
              n > count ||
              wait is! int ||
              !durationBins.contains(wait) ||
              (event == DiagnosticEvent.operationInterrupted && wait != -1)) {
            throw invalid;
          }
          sum += n;
          tasks[operation] = (count: n, maxMs: wait);
        }
        if (sum > count) throw invalid;
      }
      rows.add(
        DiagnosticRow(
          event: event,
          hourMs: time,
          count: count,
          firstMs: first,
          lastMs: last,
          maxMs: max,
          peakMb: peak,
          tasks: Map.unmodifiable(tasks),
        ),
      );
    }
    return DiagnosticSnapshot(
      enabled: enabled,
      version: version,
      build: build,
      nowMs: now,
      sinceMs: since,
      lost: enabled ? dropped + lost : 0,
      rows: List.unmodifiable(rows),
      exitHistoryAvailable: history,
      unconfirmed: enabled ? _unconfirmed : 0,
    );
  }

  static const _memoryBins = {
    64,
    128,
    192,
    256,
    384,
    512,
    768,
    1024,
    0x7fffffff,
  };
  static const durationBins = [
    -1,
    50,
    100,
    250,
    500,
    1000,
    2000,
    5000,
    10000,
    30000,
    60000,
    300000,
    0x7fffffff,
  ];
}
