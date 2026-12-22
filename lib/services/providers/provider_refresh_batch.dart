import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/models/core.dart';

/// One refresh-all per controller. Never redirect pending work to new cards.
class ProviderRefreshBatch {
  bool _running = false;

  Future<List<UpdatingMessage>?> run({
    required Iterable<ExternalProvider> providers,
    required bool Function() current,
    required Future<String?> Function(ExternalProvider) refresh,
    required String unconfirmed,
  }) async {
    if (_running || !current()) return null;
    _running = true;
    try {
      final cards = providers.where((p) => p.vehicleType == 'HTTP').toList();
      final errors = List<String?>.filled(cards.length, null);
      var next = 0;
      Future<void> worker() async {
        while (next < cards.length && current()) {
          final index = next++;
          try {
            errors[index] = await refresh(cards[index]);
          } catch (_) {
            // A transport exception does not establish the write outcome.
            errors[index] = unconfirmed;
          }
        }
      }

      await Future.wait(List.generate(4, (_) => worker()));
      if (!current()) return null;
      return [
        for (var i = 0; i < cards.length; i++)
          if (errors[i]?.isNotEmpty == true)
            UpdatingMessage(label: cards[i].name, message: errors[i]!),
      ];
    } finally {
      _running = false;
    }
  }
}
