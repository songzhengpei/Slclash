part of '../action.dart';

/// Real-time traffic speed for speed text display.
/// Updated every 1s. Separate from [trafficsProvider] (chart data, 2-3s).
final currentSpeedNotifier = ValueNotifier<Traffic>(const Traffic());

final dashboardTrafficReaderProvider = Provider<Future<TrafficSnapshot?> Function(bool)>(
  (_) => coreController.getDashboardTrafficSnapshot,
);

/// Totals can outlive a pause or scope change. Keep their actual counter
/// scope until a valid replacement arrives, even when both counts match.
final overviewTotalScopeProvider = NotifierProvider<OverviewTotalScope, bool?>(
  OverviewTotalScope.new,
);

class OverviewTotalScope extends Notifier<bool?> {
  @override
  bool? build() => null;

  void publish(Traffic total, {required bool? onlyProxy}) {
    if (ref.read(totalTrafficProvider) != total) {
      ref.read(totalTrafficProvider.notifier).value = total;
    }
    state = onlyProxy;
  }
}
