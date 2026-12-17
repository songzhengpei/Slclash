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
  bool get hasSession => _session != null;
  int _sessionGeneration = 0;
  int get sessionGeneration => _sessionGeneration;

  void syncSession(DateTime? startTime, Object? sessionId) {
    final session = startTime == null ? null : (startTime, sessionId);
    if (session == _session) return;
    _session = session;
    _sessionGeneration++;
    resetSamples();
  }

  // Changing the counter scope also invalidates in-flight traffic, but it
  // must not restart the independent connection / memory sampler.
  void resetSamples() {
    _generation++;
    // A new session invalidates other dashboard readings even before the
    // first traffic sample. Use a distinct list so listeners always hear it.
    value = List<Traffic>.unmodifiable(const []);
  }

  void append(int generation, Traffic sample) {
    if (_session == null || generation != _generation) return;
    value = List.unmodifiable([
      ...value.skip(value.length == capacity ? 1 : 0),
      sample,
    ]);
  }
}
