import 'dart:async';
import 'dart:math';

import 'package:fl_clash/common/constant.dart' show packageName;
import 'package:fl_clash/state.dart' show globalState;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

// Shared vocabulary for the app and the Android diagnostic store.
enum DiagnosticEvent {
  ipSuccess,
  ipPartial,
  ipFailed,
  ipCancelled,
  ipTimeout,
  ipSource1,
  ipSource2,
  ipSource3,
  ipSource4,
  ipSource5,
  ipSource6,
  ipSourceTimeout,
  ipSourceNetwork,
  ipSourceInvalid,
  ipSourceUnknown,
  coreNotReady,
  providerReady,
  providerFailed,
  providerTimeout,
  providerUnavailable,
  providerCancelled,
  selectionApplied,
  selectionFailed,
  selectionUnconfirmed,
  profileUpdated,
  profileFailed,
  profileCancelled,
  configApplied,
  configFailed,
  configFallback,
  configDegraded,
  backupCreated,
  backupFailed,
  restoreSuccess,
  restoreFailed,
  restorePartial,
  resourceSuccess,
  resourceFailed,
  probeFinished,
  probeFailed,
  probeCancelled,
  vpnStarted,
  vpnStartFailed,
  vpnStopped,
  vpnStopFailed,
  vpnRevoked,
  vpnPermissionDenied,
  vpnRecovered,
  vpnRecoveryFailed,
  vpnRecoveryRetry,
  smartPaused,
  smartResumed,
  smartTransitionFailed,
  handoverCleaned,
  handoverFailed,
  coreListenerFailed,
  exitCrash,
  exitAnr,
  exitLowMemory,
  exitRequested,
  exitUnknown,
  mainStarted,
  remoteStarted,
  vpnRevokePending,
  operationInterrupted,
  operationPending,
  mainMemory,
  remoteMemory,
  vpnRecoveryCancelledByStop,
  vpnUnexpectedRestart,
}

enum DiagnosticOperation {
  ip,
  profile,
  selection,
  config,
  backup,
  restore,
  provider,
  resource,
  probe,
  core,
}

/// Captures the opt-in interval without starting an operation or sending I/O.
class DiagnosticScope {
  const DiagnosticScope._(this._generation);

  final int _generation;

  DiagnosticTicket begin(DiagnosticOperation operation) =>
      _generation == BetaDiagnostics._generation
      ? BetaDiagnostics.begin(operation)
      : DiagnosticTicket._(-1, null);
}

/// Scoped to one opt-in interval. Never retain a raw payload or subscriber id.
class DiagnosticTicket {
  DiagnosticTicket._(this._generation, this._start);

  final int _generation;
  final Map<String, Object>? _start;
  bool _closed = false;

  bool get _current => !_closed && _generation == BetaDiagnostics._generation;

  void recordSource(int sourceIndex) {
    if (_current) BetaDiagnostics.recordSource(sourceIndex);
  }

  void record(DiagnosticEvent event, {int? durationMs}) {
    if (_current) BetaDiagnostics.record(event, durationMs: durationMs);
  }

  void finish(DiagnosticEvent event, {int? durationMs}) {
    if (!_current) return;
    record(event, durationMs: durationMs);
    cancel();
  }

  void cancel() {
    if (!_current) return;
    _closed = true;
    final start = _start;
    if (start == null) return;
    BetaDiagnostics._reserved--;
    BetaDiagnostics._dispatch('end', start);
  }
}

class DiagnosticRow {
  const DiagnosticRow({
    required this.event,
    required this.hourMs,
    required this.count,
    required this.firstMs,
    required this.lastMs,
    required this.maxMs,
    this.peakMb = -1,
  });

  final DiagnosticEvent event;
  final int hourMs;
  final int count;
  final int firstMs;
  final int lastMs;
  final int maxMs;
  final int peakMb;
}

class DiagnosticSnapshot {
  const DiagnosticSnapshot({
    required this.enabled,
    required this.version,
    required this.build,
    required this.sinceMs,
    required this.nowMs,
    required this.lost,
    required this.rows,
    this.exitHistoryAvailable = false,
  });

  final bool enabled;
  final String version;
  final int build;
  final int sinceMs;
  final int nowMs;
  final int lost;
  final List<DiagnosticRow> rows;
  final bool exitHistoryAvailable;
}

abstract final class BetaDiagnostics {
  static const _channel = MethodChannel('slclash/beta_diagnostics');
  static const _deadline = Duration(seconds: 5);
  static int _pending = 0;
  static int _reserved = 0;
  static int _nextTicket = Random().nextInt(1 << 30) << 31;
  static int _lost = 0;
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
      _generation++;
      _reserved = 0;
      _lost = 0;
      _enabled = null;
      return true;
    }());
  }

  @visibleForTesting
  static bool matchesPackage(String Function() readPackage) {
    try {
      return readPackage() == packageName;
    } catch (_) {
      // PackageInfo is initialized during startup. Retry on the next event.
      return false;
    }
  }

  static bool get available {
    var result =
        kReleaseMode &&
        const String.fromEnvironment('APP_ENV') == 'beta' &&
        matchesPackage(() => globalState.packageInfo.packageName);
    assert(() {
      result = _override ?? result;
      return true;
    }());
    return result;
  }

  static DiagnosticScope scope() =>
      DiagnosticScope._(_enabled == false ? -1 : _generation);

  static DiagnosticTicket begin(DiagnosticOperation operation) {
    if (_enabled == false) return DiagnosticTicket._(-1, null);
    if (!available || operation == DiagnosticOperation.core) {
      return DiagnosticTicket._(_generation, null);
    }
    // One reserve per accepted start guarantees room for its closing message.
    // Keep at least half the slots available for outcomes even on lost tickets.
    if (_pending + _reserved > 30 || _reserved >= 16) {
      _lost++;
      return DiagnosticTicket._(_generation, null);
    }
    final start = <String, Object>{
      'operation': operation.name,
      'ticket': ++_nextTicket,
    };
    _reserved++;
    _dispatch('begin', start);
    return DiagnosticTicket._(_generation, start);
  }

  static void recordSource(int sourceIndex) {
    if (sourceIndex < 0 || sourceIndex >= 6) return;
    record(
      DiagnosticEvent.values[DiagnosticEvent.ipSource1.index + sourceIndex],
    );
  }

  static void record(DiagnosticEvent event, {int? durationMs}) {
    if (event.index >= DiagnosticEvent.vpnStarted.index) return;
    final ms = durationMs == null || durationMs < 0
        ? null
        : durationMs.clamp(0, 0x7fffffff);
    assert(() {
      observerForTesting?.call(event, ms);
      return true;
    }());
    if (!available || _enabled == false) return;
    if (_pending + _reserved >= 32) {
      _lost++;
      return;
    }
    _dispatch('record', {'event': event.name, 'durationMs': ?ms});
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
      if (generation == _generation && consent == false && _enabled == null) {
        _enabled = false;
        _generation++;
        _reserved = 0;
        _lost = 0;
      }
    } catch (_) {
      if (generation == _generation) _lost++;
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
    if (!available) throw StateError('Beta diagnostics unavailable');
    final changing = method != 'read';
    if (changing) {
      _generation++;
      _reserved = 0;
      _enabled = false;
    }
    final generation = _generation;
    final raw = await _channel
        .invokeMethod<Object?>(method, value)
        .timeout(_deadline);
    if (generation != _generation) throw StateError('Outdated result');
    final result = _decode(raw, changing ? 0 : _lost);
    if (changing || !result.enabled) _lost = 0;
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
      rows.add(
        DiagnosticRow(
          event: event,
          hourMs: time,
          count: count,
          firstMs: first,
          lastMs: last,
          maxMs: max,
          peakMb: peak,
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
