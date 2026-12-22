import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/event.dart';
import 'package:fl_clash/core/lib.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/foundation.dart';

/// Reference-counted Core event enablement. Page owners and diagnostics
/// share request and log events without disabling each other.
class CoreEventTypeLease {
  CoreEventTypeLease._();

  static final Map<CoreEventType, Set<Object>> _owners = {};
  static bool _logging = false;
  @visibleForTesting
  static bool Function()? readyForTest;
  @visibleForTesting
  static void Function(bool)? setLoggingForTest;

  // Re-evaluate even on a repeated acquire/release. CoreManager also calls
  // this path on connection changes when only the background owner remains.
  static void _sync(CoreEventType type) {
    final wanted = hasOwner(type);
    coreEventManager.setEventTypeEnabled(type, wanted);
    if (type != CoreEventType.log) return;
    final ready =
        readyForTest?.call() ?? (coreLib != null && coreController.isCompleted);
    if (!ready) {
      _logging = false;
      return;
    }
    if (wanted == _logging) return;
    _logging = wanted;
    if (setLoggingForTest case final callback?) {
      callback(wanted);
    } else if (wanted) {
      coreController.startLog();
    } else {
      coreController.stopLog();
    }
  }

  static void acquire(CoreEventType type, Object owner) {
    final set = _owners.putIfAbsent(type, () => <Object>{});
    set.add(owner);
    _sync(type);
  }

  static void release(CoreEventType type, Object owner) {
    final set = _owners[type];
    set?.remove(owner);
    _sync(type);
  }

  static bool hasOwner(CoreEventType type) {
    return _owners[type]?.isNotEmpty ?? false;
  }

  static void syncLogStream(CoreStatus status) {
    // A crash can be reported before CoreLib replaces its ready completer.
    if (status != CoreStatus.connected) {
      _logging = false;
      return;
    }
    _sync(CoreEventType.log);
  }

  @visibleForTesting
  static void resetForTest() {
    for (final type in _owners.keys) {
      coreEventManager.setEventTypeEnabled(type, false);
    }
    _owners.clear();
    _logging = false;
    readyForTest = null;
    setLoggingForTest = null;
  }
}
