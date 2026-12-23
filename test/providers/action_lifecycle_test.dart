import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/providers.dart' as api;
import 'package:fl_clash/services/overview_traffic_history.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Lifecycle extends ProviderObserver {
  final created = <Object, int>{};
  final disposed = <Object, int>{};

  @override
  void didAddProvider(ProviderObserverContext context, Object? value) {
    created.update(context.provider, (n) => n + 1, ifAbsent: () => 1);
  }

  @override
  void didDisposeProvider(ProviderObserverContext context) {
    disposed.update(context.provider, (n) => n + 1, ifAbsent: () => 1);
  }
}

void main() {
  test(
    'action entry and barrel share one keep-alive instance per container',
    () async {
      final actions = [
        commonActionProvider,
        setupActionProvider,
        backupActionProvider,
        coreActionProvider,
        systemActionProvider,
        storeActionProvider,
        themeActionProvider,
        proxiesActionProvider,
        profilesActionProvider,
      ];
      final exported = [
        api.commonActionProvider,
        api.setupActionProvider,
        api.backupActionProvider,
        api.coreActionProvider,
        api.systemActionProvider,
        api.storeActionProvider,
        api.themeActionProvider,
        api.proxiesActionProvider,
        api.profilesActionProvider,
      ];
      final tracker = _Lifecycle();
      final history = overviewTrafficHistory;
      addTearDown(() => history.syncSession(null, null));
      for (final cycle in [1, 2]) {
        final container = ProviderContainer(observers: [tracker]);
        try {
          for (var i = 0; i < actions.length; i++) {
            final action = actions[i];
            expect(exported[i], same(action));
            final a = container.listen(action, (_, _) {});
            final b = container.listen(exported[i], (_, _) {});
            a.close();
            b.close();
          }
          await container.pump();
          history.syncSession(DateTime(2026), cycle);
          final start = history.generation;
          container
              .read(api.appSettingProvider.notifier)
              .update(
                (settings) => settings.copyWith(
                  onlyStatisticsProxy: !settings.onlyStatisticsProxy,
                ),
              );
          expect(
            history.generation,
            start + 1,
            reason: 'exactly one active scope listener',
          );
          for (final action in actions) {
            expect(tracker.created[action], cycle, reason: action.name);
            expect(
              tracker.disposed[action] ?? 0,
              cycle - 1,
              reason: action.name,
            );
          }
        } finally {
          container.dispose();
        }
        for (final action in actions) {
          expect(tracker.disposed[action], cycle, reason: action.name);
        }
        expect(history.hasSession, isFalse);
      }
    },
  );
}
