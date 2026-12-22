import 'dart:async';

import 'package:fl_clash/core/lib.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/common/runtime_profile_identity.dart';
import 'package:fl_clash/services/providers/profile_switch.dart';
import 'package:fl_clash/services/providers/provider_readiness_service.dart';
import 'package:fl_clash/models/core.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:riverpod/riverpod.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:fl_clash/services/mihomo_config/runtime_config_commit.dart';
import 'package:fl_clash/services/providers/provider_refresh_batch.dart';
import 'package:flutter_test/flutter_test.dart';

class _PageActions extends ProxiesAction {
  @override
  Future<bool> hydrateProxyGroupsSnapshot({
    int? profileId,
    bool allowStaleOnFingerprintMismatch = false,
  }) async => false;
}

class _ConnectedCore extends CoreAction {
  @override
  Future<bool> ensureCoreReady() async => true;
}

class _RejectedSetup extends SetupAction {
  int attempts = 0;
  @override
  void build() {}

  @override
  Future<SetupConfigOutcome?> fullSetup() async {
    attempts++;
    return SetupConfigOutcome.failed;
  }
}

void main() {
  test(
    'page readiness joins selection even before its frame, including failure',
    () async {
      final setup = _RejectedSetup();
      final container = ProviderContainer(
        overrides: [
          currentProfileIdProvider.overrideWithBuild((_, _) => 1),
          proxiesActionProvider.overrideWith(_PageActions.new),
          coreActionProvider.overrideWith(_ConnectedCore.new),
          setupActionProvider.overrideWith(() => setup),
        ],
      );
      addTearDown(container.dispose);
      final proxies = container.read(proxiesActionProvider.notifier);
      container.read(proxyGroupsSnapshotProvider.notifier).fresh();
      final frame = Completer<void>();
      final selection = proxies.switchSelectedProfile(frame.future);
      final page = proxies.ensureCurrentProfileReady(forceApply: true);
      final other = proxies.ensureCurrentProfileReady();
      expect(page, same(other));
      expect(setup.attempts, 0);
      frame.complete();
      await selection;
      expect((await page).status, ProviderReadinessStatus.failed);
      expect(setup.attempts, 1);
      expect(container.read(proxyGroupsSnapshotProvider).hydrated, isFalse);
    },
  );

  const target = RuntimeProfileIdentity(profileId: 1, epoch: 1);
  const ready = ProviderReadinessResult(
    status: ProviderReadinessStatus.ready,
    profileId: 1,
  );

  test('a selection owns setup and readiness until both finish', () async {
    final switches = ProfileSwitchCoordinator();
    for (final outcome in [...SetupConfigOutcome.values, null]) {
      var setups = 0;
      final started = Completer<void>();
      final release = Completer<void>();
      final prepares = <bool>[];
      Future<ProviderReadinessResult> select() => switches.select(
        target,
        current: () => true,
        initialize: () async => true,
        setup: () async {
          setups++;
          started.complete();
          await release.future;
          return outcome;
        },
        prepare: (force) async {
          prepares.add(force);
          return ready;
        },
      );
      final selection = select();
      expect(switches.pending(target), same(selection));
      await started.future;
      expect(select(), same(selection));
      release.complete();
      final result = await selection;
      expect(setups, 1);
      expect(switches.pending(target), isNull);
      expect(result.status, switch (outcome) {
        SetupConfigOutcome.failed => ProviderReadinessStatus.failed,
        SetupConfigOutcome.superseded => ProviderReadinessStatus.profileChanged,
        _ => ProviderReadinessStatus.ready,
      });
      expect(
        prepares,
        outcome?.isFailure == true || outcome == SetupConfigOutcome.superseded
            ? isEmpty
            : equals([outcome == null]),
      );
    }
  });

  test(
    'A to B to A does not adopt stale setup or release the new selection',
    () async {
      final switches = ProfileSwitchCoordinator();
      final frames = List.generate(3, (_) => Completer<bool>());
      final activated = <int>[];
      const identities = [
        target,
        RuntimeProfileIdentity(profileId: 2, epoch: 2),
        RuntimeProfileIdentity(profileId: 1, epoch: 3),
      ];
      var index = 0;
      Future<ProviderReadinessResult> change(int i) {
        index = i;
        return switches.select(
          identities[i],
          current: () => index == i,
          initialize: () => frames[i].future,
          setup: () async {
            activated.add(i);
            return SetupConfigOutcome.applied;
          },
          prepare: (_) async => ready,
        );
      }

      final first = change(0);
      final middle = change(1);
      final last = change(2);
      frames[0].complete(true);
      frames[1].complete(true);
      expect((await first).status, ProviderReadinessStatus.profileChanged);
      expect((await middle).status, ProviderReadinessStatus.profileChanged);
      expect(switches.pending(identities.last), same(last));
      frames.last.complete(true);
      expect(await last, ready);
      expect(activated, [2]);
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

  for (final occupied in [1, 4]) {
    test('new batch uses free slots as $occupied stale writes drain', () async {
      final batch = ProviderRefreshBatch();
      var generation = 1;
      final old = List.generate(occupied, (_) => Completer<String>());
      final next = Completer<String>();
      var calls = 0;
      var active = 0;
      var peak = 0;
      Future<List<Object>?> run(int id) => batch.run(
        providers: cards.take(id == 1 ? occupied : 5),
        current: () => generation == id,
        unconfirmed: 'unknown',
        refresh: (card) async {
          if (++active > peak) peak = active;
          if (id == 2) calls++;
          final result =
              await (id == 1 ? old[cards.indexOf(card)] : next).future;
          active--;
          return result;
        },
      );

      final first = run(1);
      generation++;
      final second = run(2);
      expect(calls, 4 - occupied);
      old.first.complete('');
      await Future<void>.delayed(Duration.zero);
      expect(calls, 5 - occupied);
      for (final release in old.skip(1)) {
        release.complete('');
      }
      expect(await first, isNull);
      expect(await run(2), isNull);
      next.complete('');
      expect(await second, isEmpty);
      expect(calls, 5);
      expect(peak, 4);
    });
  }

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
