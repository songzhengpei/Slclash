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
  (DateTime, Object?)? get session => _session;
  // Accepted samples can straddle background gaps. Never infer their times
  // by counting backwards from the moment the detail sheet opens.
  List<DateTime> _times = const [];
  List<DateTime> get times => _times;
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
    _times = const [];
    // A new session invalidates other dashboard readings even before the
    // first traffic sample. Use a distinct list so listeners always hear it.
    value = List<Traffic>.unmodifiable(const []);
  }

  void append(int generation, Traffic sample) {
    if (_session == null || generation != _generation) return;
    _times = List.unmodifiable([
      ..._times.skip(_times.length == capacity ? 1 : 0),
      DateTime.now(),
    ]);
    value = List.unmodifiable([
      ...value.skip(value.length == capacity ? 1 : 0),
      sample,
    ]);
  }
}
