import 'dart:collection';

import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';

class McpLogBuffer with CoreEventListener {
  McpLogBuffer({this.capacity = 500}) {
    if (capacity < 1) throw ArgumentError.value(capacity, 'capacity');
  }

  final int capacity;
  final _logs = ListQueue<Log>();
  bool _capturing = false;
  bool get capturing => _capturing;
  int get bufferedCount => _logs.length;
  final _count = ValueNotifier<int>(0);
  ValueListenable<int> get count => _count;

  void start() {
    if (_capturing) return;
    _capturing = true;
    coreEventManager.addListener(this);
    CoreEventTypeLease.acquire(CoreEventType.log, this);
  }

  void stop() {
    if (!_capturing) return;
    _capturing = false;
    coreEventManager.removeListener(this);
    CoreEventTypeLease.release(CoreEventType.log, this);
  }

  @override
  void onLogs(List<Log> logs) {
    if (!_capturing) return;
    for (final log in logs) {
      if (_logs.length == capacity) _logs.removeFirst();
      _logs.addLast(log);
    }
    _count.value = _logs.length;
  }

  List<Log> query({String? level, String? text, int limit = 100}) {
    final minimum = LogLevel.values.byName(level?.toLowerCase() ?? 'debug');
    final needle = text?.toLowerCase() ?? '';
    return _logs
        .toList()
        .reversed
        .where(
          (log) =>
              log.logLevel.index >= minimum.index &&
              log.payload.toLowerCase().contains(needle),
        )
        .take(limit)
        .toList(growable: false);
  }
}
