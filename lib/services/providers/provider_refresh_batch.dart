import 'dart:async';
import 'dart:collection';

import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/models/core.dart';

/// Suppress duplicate taps only while the previous target is still valid.
/// In-flight writes keep their slots until the underlying calls finish.
class ProviderRefreshBatch {
  static const _limit = 4;
  int _available = _limit;
  final _waiting = Queue<Completer<void>>();
  bool Function()? _active;

  void _release() {
    if (_waiting.isEmpty) {
      _available++;
    } else {
      _waiting.removeFirst().complete();
    }
  }

  Future<List<UpdatingMessage>?> run({
    required Iterable<ExternalProvider> providers,
    required bool Function() current,
    required Future<String?> Function(ExternalProvider) refresh,
    required String unconfirmed,
  }) async {
    if (!current() || _active?.call() == true) return null;
    bool live() => identical(_active, live) && current();
    _active = live;
    try {
      final cards = providers.where((p) => p.vehicleType == 'HTTP').toList();
      final errors = List<String?>.filled(cards.length, null);
      var next = 0;
      Future<void> worker() async {
        while (next < cards.length && live()) {
          final index = next++;
          if (_available == 0) {
            final slot = Completer<void>();
            _waiting.add(slot);
            await slot.future;
          } else {
            _available--;
          }
          try {
            if (!live()) return;
            errors[index] = await refresh(cards[index]);
          } catch (_) {
            // A transport exception does not establish the write outcome.
            errors[index] = unconfirmed;
          } finally {
            _release();
          }
        }
      }

      await Future.wait(List.generate(_limit, (_) => worker()));
      if (!live()) return null;
      return [
        for (var i = 0; i < cards.length; i++)
          if (errors[i]?.isNotEmpty == true)
            UpdatingMessage(label: cards[i].name, message: errors[i]!),
      ];
    } finally {
      if (identical(_active, live)) _active = null;
    }
  }
}
