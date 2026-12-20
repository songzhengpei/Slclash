import 'dart:async';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:fl_clash/services/diagnostics/report.dart';
import 'package:flutter_test/flutter_test.dart';
import 'command_outcome_test.dart' show FakeCoreHandler;

class _Waiting extends FakeCoreHandler {
  @override
  Completer<bool> completer = Completer<bool>();
}

void main() {
  testWidgets('periodic samples never wait behind reconnect', (tester) async {
    final core = _Waiting();
    expect(await core.getTrafficSnapshot(false), '');
    expect(await core.getDashboardRuntime(), isNull);
    expect(await core.readEffectiveRuntime('test'), isNull);
    expect(core.lastMethod, isNull);
    final stale = core.getConfig('test');
    final old = core.completer;
    core.completer = Completer<bool>();
    old.complete(true);
    await stale;
    expect(core.lastMethod, isNull);
  });
  test('wait cause classifications are bounded and can overlap', () {
    final wait = CoreWaitContext();
    expect(wait.classify(ActionMethod.getConfig, 10050), [
      DiagnosticEvent.coreWaitRead,
    ]);
    CoreWaitContext.foreground(false);
    CoreWaitContext.foreground(true);
    expect(
      wait.classify(ActionMethod.setupConfig, 300001),
      containsAll([
        DiagnosticEvent.coreWaitChange,
        DiagnosticEvent.coreWaitBackground,
        DiagnosticEvent.coreWaitDelayed,
      ]),
    );
  });
  test('daily memory bands remain separate for main and service', () {
    const day = Duration.millisecondsPerDay;
    final report = DiagnosticReport(
      DiagnosticSnapshot(
        enabled: true,
        version: '2.2.8',
        build: 1,
        sinceMs: 0,
        nowMs: 4 * day,
        lost: 0,
        rows: [
          for (int i = 1; i < 3; i++)
            DiagnosticRow(
              event: DiagnosticEvent.remoteMemory,
              hourMs: i * day,
              count: 1,
              firstMs: i * day,
              lastMs: i * day,
              maxMs: -1,
              peakMb: i * 128,
            ),
        ],
      ),
      hours: 168,
      zh: true,
    );
    expect(report.toText(), contains('≤128 MiB'));
    expect(report.toText(), contains('≤256 MiB'));
  });
}
