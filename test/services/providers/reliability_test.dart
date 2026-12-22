import 'dart:async';

import 'package:fl_clash/core/lib.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/manager/core_manager.dart';
import 'package:fl_clash/models/core.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:fl_clash/services/mihomo_config/runtime_config_commit.dart';
import 'package:fl_clash/services/providers/provider_refresh_batch.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'failed and superseded switches cannot force another configuration',
    () async {
      final prepares = <bool>[];
      var failed = 0;
      for (final result in [
        SetupConfigOutcome.failed,
        SetupConfigOutcome.superseded,
        SetupConfigOutcome.applied,
        SetupConfigOutcome.unchanged,
        null,
      ]) {
        await finishProfileSwitch(
          result,
          failed: () => failed++,
          prepare: (force) async => prepares.add(force),
        );
      }
      expect(failed, 1);
      expect(prepares, [false, false, true]);
    },
  );

  test('classifications never expose untrusted messages', () {
    expect(configFailureStage('parse'), DiagnosticEvent.configParse);
    expect(
      configFailureStage('dependencies'),
      DiagnosticEvent.configDependencies,
    );
    expect(configFailureStage('listeners'), DiagnosticEvent.configListeners);
    expect(configFailureStage('secret'), DiagnosticEvent.configCommit);
    expect(
      coreMissingCategory(ActionMethod.updateExternalProvider),
      DiagnosticEvent.coreMissingProvider,
    );
    expect(
      coreMissingCategory(ActionMethod.getTrafficSnapshot),
      DiagnosticEvent.coreMissingStats,
    );
    expect(
      coreMissingCategory(ActionMethod.mediaCheck),
      DiagnosticEvent.coreMissingOther,
    );
  });

  final cards = List.generate(
    87,
    (i) => ExternalProvider(
      name: 'p$i',
      type: i.isEven ? 'Proxy' : 'Rule',
      count: 0,
      updateAt: DateTime(2026),
      vehicleType: i == 86 ? 'File' : 'HTTP',
    ),
  );

  test(
    'bounds 86 writes, skips local files, isolates errors and preserves order',
    () async {
      var active = 0;
      var peak = 0;
      final seen = <String>[];
      final result = await ProviderRefreshBatch().run(
        providers: cards,
        current: () => true,
        unconfirmed: 'unknown',
        refresh: (p) async {
          seen.add(p.name);
          if (++active > peak) peak = active;
          await Future<void>.delayed(Duration.zero);
          active--;
          if (p.name == 'p1') throw StateError('secret');
          return p.name == 'p2' ? 'failed' : '';
        },
      );
      expect(peak, 4);
      expect(seen, cards.take(86).map((p) => p.name));
      expect(result!.map((e) => e.message), ['unknown', 'failed']);
    },
  );

  test(
    'duplicate taps ignored and queued writes cancelled after a profile change',
    () async {
      final batch = ProviderRefreshBatch();
      final release = Completer<String>();
      var current = true;
      var calls = 0;
      Future<Object?> run() => batch.run(
        providers: cards,
        current: () => current,
        unconfirmed: 'unknown',
        refresh: (_) {
          calls++;
          return release.future;
        },
      );
      final first = run();
      expect(await run(), isNull);
      current = false;
      release.complete('');
      expect(await first, isNull);
      expect(calls, 4);
      current = true;
      expect(await run(), isEmpty);
    },
  );
}
