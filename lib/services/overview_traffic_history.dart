import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/foundation.dart';

const bool overviewChartEnabled =
    uiRenewalEnabled && bool.fromEnvironment('SL_OVERVIEW_CHART');

final overviewTrafficHistory = OverviewTrafficHistory();

/// One entry per accepted foreground snapshot, including equal rates.
class OverviewTrafficHistory extends ValueNotifier<List<Traffic>> {
  OverviewTrafficHistory() : super(const []);

  static const capacity = 60;
  (DateTime, Object?)? _session;
  int _generation = 0;
  int get generation => _generation;

  void syncSession(DateTime? startTime, Object? sessionId) {
    final session = startTime == null ? null : (startTime, sessionId);
    if (session == _session) return;
    _session = session;
    _generation++;
    value = const [];
  }

  void append(int generation, Traffic sample) {
    if (_session == null || generation != _generation) return;
    value = List.unmodifiable([
      ...value.skip(value.length == capacity ? 1 : 0),
      sample,
    ]);
  }
}
