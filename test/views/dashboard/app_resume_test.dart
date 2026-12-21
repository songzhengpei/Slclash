import 'dart:async';

import 'package:fl_clash/core/interface.dart' show CoreWaitContext;
import 'package:fl_clash/manager/app_manager.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _DelayedSetup extends SetupAction {
  final reads = <Completer<void>>[];
  var retries = 0;

  @override
  void build() {}

  @override
  Future<void> reconcileNativeSession() {
    final read = Completer<void>();
    reads.add(read);
    return read.future;
  }

  @override
  void tryCheckIp() => retries++;
}

class _SmartPause extends SmartAutoStopManager {
  int attempts = 0;

  @override
  bool build() => false;

  @override
  Future<void> reevaluateNow() async => attempts++;
}

class _Updates extends ProfilesAction {
  int attempts = 0;

  @override
  Future<void> autoUpdateProfiles() async => attempts++;
}

void main() {
  testWidgets(
    'a delayed resume cannot refresh after leaving or supersede a newer resume',
    (tester) async {
      final setup = _DelayedSetup();
      final updates = _Updates();
      final policy = _SmartPause();
      final container = ProviderContainer(
        overrides: [
          initProvider.overrideWithValue(true),
          setupActionProvider.overrideWith(() => setup),
          profilesActionProvider.overrideWith(() => updates),
          smartAutoStopManagerProvider.overrideWith(() => policy),
          groupsProvider.overrideWithValue(const [
            Group(name: 'group', type: GroupType.Selector),
          ]),
          healthObservationSchedulerProvider.overrideWithBuild(
            (_, _) => const HealthObservationSchedulerState(),
          ),
        ],
      );
      globalState.container = container;
      addTearDown(container.dispose);
      addTearDown(() => CoreWaitContext.foreground(true));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const AppStateManager(child: SizedBox()),
        ),
      );
      final observer =
          tester.state(find.byType(AppStateManager)) as WidgetsBindingObserver;
      void dispatch(AppLifecycleState state) =>
          observer.didChangeAppLifecycleState(state);
      dispatch(AppLifecycleState.inactive);
      dispatch(AppLifecycleState.resumed);
      expect(container.read(appForegroundProvider), isFalse);
      dispatch(AppLifecycleState.hidden);
      dispatch(AppLifecycleState.resumed);
      expect(setup.reads, hasLength(2));
      setup.reads.first.complete();
      await tester.pump();
      expect(container.read(appForegroundProvider), isFalse);
      expect(updates.attempts, 0);
      expect(policy.attempts, 0);
      expect(setup.retries, 0);
      setup.reads.last.complete();
      await tester.idle();
      expect(container.read(appForegroundProvider), isTrue);
      expect(policy.attempts, 1);
      expect(updates.attempts, 1);
      dispatch(AppLifecycleState.inactive);
      await tester.pump();
      expect(setup.retries, 0);
      dispatch(AppLifecycleState.resumed);
      setup.reads.last.complete();
      await tester.idle();
      await tester.pump();
      expect(setup.retries, 1);
      expect(updates.attempts, 1);
      dispatch(AppLifecycleState.inactive);
      dispatch(AppLifecycleState.resumed);
      await tester.pumpWidget(const SizedBox());
      setup.reads.last.complete();
      await tester.idle();
      await tester.pump();
      expect(setup.retries, 1);
      expect(container.read(appForegroundProvider), isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}
