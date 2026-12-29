import 'package:fl_clash/common/network_diagnostics_models.dart';

/// Only publish values observed on the current path. The diagnostics store
/// intentionally retains old fields while the two probes finish independently.
class OverviewProbeDisplay {
  int _path = 0;
  int get path => _path;
  final results = <String, NetworkDiagnosticTargetState>{};

  void invalidate({bool refreshing = true}) {
    _path++;
    results.updateAll(
      (_, previous) => NetworkDiagnosticTargetState(
        target: previous.target,
        latencyStatus: refreshing
            ? NetworkDiagnosticLatencyStatus.refreshing
            : previous.latencyStatus,
        refreshing: refreshing,
        latencyMs: previous.latencyMs,
        countryCode: previous.countryCode,
      ),
    );
  }

  void update(int path, Map<String, NetworkDiagnosticTargetState> states) {
    if (path != _path) return;
    for (final entry in states.entries) {
      final current = entry.value;
      final previous = results[entry.key];
      results[entry.key] = NetworkDiagnosticTargetState(
        target: current.target,
        latencyStatus: current.latencyStatus,
        refreshing: current.refreshing,
        latencyMs: switch (current.latencyStatus) {
          NetworkDiagnosticLatencyStatus.fresh => current.latencyMs,
          NetworkDiagnosticLatencyStatus.refreshing => previous?.latencyMs,
          _ => null,
        },
        countryCode: current.refreshing
            ? previous?.countryCode
            : current.countryCode,
      );
    }
  }
}
