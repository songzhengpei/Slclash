import 'package:fl_clash/common/network_diagnostics_models.dart';
import 'package:fl_clash/common/network_diagnostics_store.dart';
import 'package:fl_clash/views/dashboard/widgets/overview_probe_display.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Status = NetworkDiagnosticLatencyStatus;
void main() {
  test('late route callbacks and retained timeout values cannot reappear', () {
    final display = OverviewProbeDisplay();
    final store = NetworkDiagnosticsStore();
    final oldPath = display.path;
    const name = 'GitHub';
    void commit(int? ms) {
      store.commitLatency(
        target: name,
        generation: store.generation,
        latencyMs: ms,
        measuredAt: DateTime(2026),
      );
      display.update(display.path, store.states);
    }

    void refresh() {
      store.beginRefresh(routeChange: true);
      display.update(display.path, store.states);
    }

    refresh();
    commit(99);
    store.commitRoute(
      target: name,
      generation: store.generation,
      countryCode: 'JP',
      countrySource: NetworkDiagnosticCountrySource.coreTracker,
      countryConfidence: NetworkDiagnosticConfidence.high,
      measuredAt: DateTime(2026),
    );
    store.finishTarget(
      target: name,
      generation: store.generation,
      routeChange: true,
      gotRoute: true,
    );
    display.update(display.path, store.states);
    refresh();
    expect(display.results[name]!.latencyMs, 99);
    expect(display.results[name]!.countryCode, 'JP');
    display.invalidate();
    expect(display.results[name]!.latencyStatus, _Status.refreshing);
    expect(display.results[name]!.refreshing, isTrue);
    expect(display.results[name]!.latencyMs, 99);
    expect(display.results[name]!.countryCode, 'JP');
    store.commitLatency(
      target: name,
      generation: store.generation,
      latencyMs: 777,
      measuredAt: DateTime(2026),
    );
    display.update(oldPath, store.states);
    expect(display.results[name]!.latencyMs, 99);
    expect(display.results[name]!.countryCode, 'JP');
    refresh();
    expect(display.results[name]!.latencyMs, 99);
    expect(display.results[name]!.countryCode, 'JP');
    commit(1234);
    expect(display.results[name]!.latencyMs, 1234);
    expect(display.results[name]!.countryCode, 'JP');
    store.finishTarget(
      target: name,
      generation: store.generation,
      routeChange: true,
      gotRoute: false,
    );
    display.update(display.path, store.states);
    expect(display.results[name]!.refreshing, isFalse);
    expect(display.results[name]!.latencyMs, 1234);
    expect(display.results[name]!.countryCode, isNull);
    refresh();
    commit(null);
    expect(display.results[name]!.latencyStatus, _Status.timeout);
    refresh();
    expect(store.states[name]!.latencyMs, 1234);
    expect(display.results[name]!.latencyMs, isNull);
  });
}
