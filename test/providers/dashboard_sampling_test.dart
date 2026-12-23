import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/dashboard_insights.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/overview_traffic_history.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('invalid counters stay unavailable, measured zero is meaningful', () {
    DashboardInsights? decode(int n) => DashboardInsights.decode({
      'ruleHits': {'policy': n, 'direct': 0, 'reject': 0, 'other': 1},
      'composition': {'proxy': n, 'total': 0},
    }, 'ruleHits composition');
    expect(decode(-1)?.ruleHits, isNull);
    expect(decode(1)?.composition, isNull);
    expect(decode(0)?.composition, (proxy: 0, total: 0));
    expect(decode(0)?.ruleHits, (policy: 0, direct: 0, reject: 0, other: 1));
  });

  for (final state in ['RUNNING', 'PAUSED', 'STOPPED', 'replaced', 'global']) {
    test('samples only confirmed native state and document – $state', () async {
      final start = DateTime.now().subtract(const Duration(minutes: 40));
      overviewTrafficHistory.syncSession(start, 42);
      settingsRuntimeRecord.value = const SettingsRuntimeRecord(
        Config(themeProps: defaultThemeProps, currentProfileId: 1),
        'abc',
      );
      addTearDown(() {
        settingsRuntimeRecord.value = null;
        overviewTrafficHistory.syncSession(null, null);
      });
      final calls = <String>[];
      final container = ProviderContainer(
        overrides: [
          currentProfileIdProvider.overrideWithBuild((_, _) => 1),
          effectiveModeProvider.overrideWithValue(
            state == 'global' ? Mode.global : Mode.rule,
          ),
          dashboardNativeSessionProvider.overrideWithValue(
            () async => {
              'sessionId': state == 'replaced' ? 43 : 42,
              'startedAt': start.millisecondsSinceEpoch,
              'state': ['global', 'replaced'].contains(state)
                  ? 'RUNNING'
                  : state,
            },
          ),
          dashboardInsightsReaderProvider.overrideWithValue((fields) async {
            calls.add(fields);
            return const DashboardInsights(
              connections: 0,
              ruleHits: (policy: 1, direct: 2, reject: 3, other: 4),
              composition: (proxy: 6, total: 12),
            );
          }),
        ],
      );
      addTearDown(container.dispose);
      container.read(runTimeProvider.notifier).value = 1;
      expect(calls, isEmpty);
      container.listen(dashboardRuleHitsProvider, (_, _) {});
      final hits = await container.read(dashboardRuleHitsProvider.future);
      expect(hits?.policy, state == 'RUNNING' ? 1 : null);
      container.listen(dashboardTrafficCompositionProvider, (_, _) {});
      final data = await container.read(
        dashboardTrafficCompositionProvider.future,
      );
      expect(data?.proxy, ['global', 'RUNNING'].contains(state) ? 6 : null);
      for (final query in calls) {
        expect(
          query,
          endsWith(
            'sha256=ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
          ),
        );
      }
      expect(
        calls.length,
        state == 'RUNNING'
            ? 2
            : state == 'global'
            ? 1
            : 0,
      );
      if (state == 'RUNNING') {
        expect(container.read(dashboardSessionDurationProvider)?.inMinutes, 40);
      }
      container.read(appForegroundProvider.notifier).set(false);
      expect(await container.read(dashboardRuleHitsProvider.future), isNull);
    });
  }
}
