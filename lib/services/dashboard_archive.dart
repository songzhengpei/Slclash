import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/preferences.dart';

typedef DashboardSession = ({DateTime start, DateTime end, int up, int down});

class DashboardArchive {
  const DashboardArchive({
    required this.onlyProxy,
    required this.usage,
    this.sampledAt,
    this.last,
  });

  final bool onlyProxy;

  /// Oldest first. Null means no attributable counter interval that day.
  final List<int?> usage;
  final DateTime? sampledAt;

  /// end is the last valid sample, never a fabricated native shutdown time.
  final DashboardSession? last;
}

String _day(DateTime time) => time.toIso8601String().split('T').first;
DateTime _offset(DateTime time, int days) =>
    DateTime(time.year, time.month, time.day + days);

class _Scope {
  _Scope();
  final days = <String, int>{};
  DashboardSession? current, last;
  int baselineUp = 0, baselineDown = 0;

  void trim(DateTime now) {
    final oldest = _day(_offset(now, -6));
    days.removeWhere((day, _) => day.compareTo(oldest) < 0);
  }

  void observe(DateTime start, DateTime now, int up, int down) {
    final old = current?.start == start ? current : null;
    final sameDay = _day(old?.end ?? start) == _day(now);
    final uploaded = old == null || up < baselineUp ? up : up - baselineUp;
    final downloaded = old == null || down < baselineDown
        ? down
        : down - baselineDown;
    current = (
      start: start,
      end: now,
      up: (old?.up ?? 0) + uploaded,
      down: (old?.down ?? 0) + downloaded,
    );
    baselineUp = up;
    baselineDown = down;
    trim(now);
    // Never attribute an overnight gap to today. Session totals still cover it.
    if (sameDay) {
      final day = _day(now);
      days[day] = (days[day] ?? 0) + uploaded + downloaded;
    }
  }

  Map<String, Object?> toJson() {
    List<int>? pack(DashboardSession? value) => value == null
        ? null
        : [
            value.start.millisecondsSinceEpoch,
            value.end.millisecondsSinceEpoch,
            value.up,
            value.down,
          ];
    return {
      'days': days,
      'current': pack(current),
      'last': pack(last),
      'up': baselineUp,
      'down': baselineDown,
    };
  }

  factory _Scope.decode(Map<String, dynamic> data) {
    DashboardSession? unpack(Object? raw) {
      if (raw == null) return null;
      if (raw
          case [final int start, final int end, final int up, final int down]
          when start > 0 &&
              end >= start &&
              end <= 8640000000000000 &&
              up >= 0 &&
              down >= 0) {
        return (
          start: DateTime.fromMillisecondsSinceEpoch(start),
          end: DateTime.fromMillisecondsSinceEpoch(end),
          up: up,
          down: down,
        );
      }
      throw const FormatException();
    }

    final value = _Scope()
      ..current = unpack(data['current'])
      ..last = unpack(data['last'])
      ..baselineUp = data['up'] as int
      ..baselineDown = data['down'] as int;
    if (value.baselineUp < 0 || value.baselineDown < 0) {
      throw const FormatException();
    }
    for (final entry in (data['days'] as Map<String, dynamic>).entries) {
      if (entry.value is int && entry.value >= 0) {
        value.days[entry.key] = entry.value as int;
      }
    }
    return value;
  }
}

/// One small on-device checkpoint, with independent baselines for proxy-only
/// and total counters. No traffic samples, destinations or node names stored.
class DashboardLedger {
  DashboardLedger();
  _Scope _proxy = _Scope(), _all = _Scope();
  DateTime? _observedStart;

  factory DashboardLedger.restore(String? raw) {
    if (raw != null) {
      try {
        final data = jsonDecode(raw) as Map<String, dynamic>;
        return DashboardLedger()
          .._proxy = _Scope.decode(data['proxy'] as Map<String, dynamic>)
          .._all = _Scope.decode(data['all'] as Map<String, dynamic>)
          .._observedStart = data['start'] == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(data['start'] as int);
      } catch (_) {
        // Corruption of this optional counter cache must never stop the VPN.
      }
    }
    return DashboardLedger();
  }

  String encode() => jsonEncode({
    'start': _observedStart?.millisecondsSinceEpoch,
    'proxy': _proxy,
    'all': _all,
  });

  bool observe({
    required bool onlyProxy,
    required DateTime start,
    required DateTime now,
    required int up,
    required int down,
  }) {
    if (up < 0 || down < 0 || start.isAfter(now)) return false;
    if (_observedStart != start) {
      // A session change without a STOPPED confirmation is not a receipt.
      _proxy.current = null;
      _all.current = null;
      _observedStart = start;
    }
    final scope = onlyProxy ? _proxy : _all;
    final first = scope.current == null;
    scope.observe(start, now, up, down);
    return first;
  }

  bool stop() {
    if (_observedStart == null) return false;
    for (final scope in [_proxy, _all]) {
      scope.last = scope.current;
      scope.current = null;
    }
    _observedStart = null;
    return true;
  }

  DashboardArchive read(bool onlyProxy, DateTime now) {
    final scope = onlyProxy ? _proxy : _all;
    return DashboardArchive(
      onlyProxy: onlyProxy,
      usage: List.generate(
        7,
        (i) => scope.days[_day(_offset(now, i - 6))],
        growable: false,
      ),
      last: scope.last,
      sampledAt: (scope.current ?? scope.last)?.end,
    );
  }
}

final dashboardRecorder = DashboardRecorder();

class DashboardRecorder {
  static const _key = 'dashboard.history.v1';
  final changes = StreamController<void>.broadcast();
  late final Future<DashboardLedger> _ledger = _load();
  Future<void> _writes = Future.value();
  DateTime? _saved;
  bool _dirty = false;

  Future<DashboardLedger> _load() async {
    try {
      return DashboardLedger.restore(await preferences.getString(_key));
    } catch (_) {
      return DashboardLedger();
    }
  }

  Future<DashboardArchive> read(bool onlyProxy) async =>
      (await _ledger).read(onlyProxy, DateTime.now());

  Future<void> observe({
    required bool onlyProxy,
    required DateTime start,
    required DateTime now,
    required int up,
    required int down,
  }) async {
    final ledger = await _ledger;
    final first = ledger.observe(
      onlyProxy: onlyProxy,
      start: start,
      now: now,
      up: up,
      down: down,
    );
    _dirty = true;
    if (first ||
        _saved == null ||
        now.difference(_saved!).abs() >= const Duration(seconds: 30)) {
      _persist(ledger);
    }
  }

  Future<void> flush({bool stopped = false}) async {
    final ledger = await _ledger;
    if (stopped && ledger.stop()) _dirty = true;
    if (_dirty) _persist(ledger);
  }

  void _persist(DashboardLedger ledger) {
    _saved = DateTime.now();
    _dirty = false;
    changes.add(null);
    final checkpoint = ledger.encode();
    _writes = _writes.then((_) async {
      try {
        if (!await preferences.setString(_key, checkpoint)) _dirty = true;
      } catch (_) {
        _dirty = true;
      }
    });
  }
}
