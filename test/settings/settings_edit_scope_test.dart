import 'dart:async';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/settings/settings_apply_queue.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';

void main() {
  const initial = Config(currentProfileId: 1, themeProps: defaultThemeProps);
  final local = initial.copyWith(
    configOverrides: initial.configOverrides.setYamlPatch('1:a', 'ipv6: true'),
  );
  final shared = initial.copyWith(
    configOverrides: initial.configOverrides.setField('allow-lan', true),
  );
  final device = initial.copyWith.vpnProps(enable: false);
  test(
    'scope comes from this runtime diff and follows the running attempt',
    () {
      fakeAsync((clock) {
        var config = initial;
        final statuses = <SettingsApplyStatus>[];
        final queue = SettingsApplyQueue(
          baseline: initial,
          read: () => config,
          canApply: () => true,
          apply: (_, _, _) async {},
          restorePreferences: (_) async {},
          onStatus: statuses.add,
        );
        var revision = 0;
        void edit(Config next, SettingsEditScope? scope) {
          statuses.clear();
          final previous = config;
          config = next;
          queue.change(previous, next);
          clock.elapse(const Duration(seconds: 1));
          expect(statuses.map((s) => s.phase), [
            SettingsApplyPhase.pending,
            SettingsApplyPhase.applying,
            SettingsApplyPhase.applied,
          ]);
          expect(statuses.map((s) => s.scope), everyElement(scope));
          expect(statuses.map((s) => s.revision), everyElement(++revision));
        }

        edit(local, SettingsEditScope.currentProfile);
        edit(
          config.copyWith(
            configOverrides: config.configOverrides.setField('allow-lan', true),
          ),
          SettingsEditScope.allProfiles,
        );
        edit(shared, SettingsEditScope.currentProfile);
        edit(
          config.copyWith.networkProps(appendSystemDns: true),
          SettingsEditScope.device,
        );
        edit(
          config.copyWith.patchClashConfig.tun(routeAddress: ['10.0.0.0/8']),
          SettingsEditScope.device,
        );
        edit(config.copyWith.vpnProps(enable: false), SettingsEditScope.device);
        expect(statuses[1].reconnect, isTrue);
        edit(local, null); // Device + shared + local
        edit(shared, null); // Local + shared
        edit(device, null); // Shared + device
        queue.dispose();
      });
    },
  );

  for (final running in [false, true]) {
    test(
      'reverting a pending edit gives feedback without work, running=$running',
      () {
        fakeAsync((clock) {
          var config = initial;
          final statuses = <SettingsApplyStatus>[];
          var attempts = 0;
          final queue = SettingsApplyQueue(
            baseline: initial,
            read: () => config,
            canApply: () => running,
            apply: (_, _, _) async {
              attempts++;
            },
            restorePreferences: (_) async {},
            onStatus: statuses.add,
          );
          config = local;
          queue.change(initial, local);
          queue.change(
            local,
            local.copyWith(
              configOverrides: local.configOverrides.setYamlPatch(
                '1:a',
                'ipv6: true',
              ),
            ),
          );
          expect(statuses.single.revision, 1);
          config = initial;
          queue.change(local, initial);
          clock.elapse(const Duration(seconds: 2));
          expect(statuses.last.revision, 2);
          expect(statuses.last.scope, SettingsEditScope.currentProfile);
          expect(
            statuses.last.phase,
            running ? SettingsApplyPhase.applied : SettingsApplyPhase.deferred,
          );
          expect(attempts, 0);
          queue.dispose();
        });
      },
    );
  }

  test(
    'a superseded cancellation cannot announce a newer edit as deferred',
    () {
      fakeAsync((clock) {
        var config = local;
        final statuses = <SettingsApplyStatus>[];
        final gate = Completer<void>();
        final queue = SettingsApplyQueue(
          baseline: initial,
          read: () => config,
          canApply: () => true,
          apply: (next, _, _) async {
            if (next == local) await gate.future;
          },
          restorePreferences: (_) async {},
          onStatus: statuses.add,
        );
        queue.change(initial, local);
        clock.elapse(const Duration(seconds: 1));
        config = local.copyWith.vpnProps(enable: false);
        queue.change(local, config);
        gate.completeError(const SettingsApplyCancelled());
        clock.elapse(const Duration(seconds: 1));
        expect(
          statuses.map((s) => s.phase),
          isNot(contains(SettingsApplyPhase.deferred)),
        );
        expect(statuses.last.phase, SettingsApplyPhase.applied);
        expect(statuses.last.scope, SettingsEditScope.device);
        expect(statuses.last.revision, 2);
        queue.dispose();
      });
    },
  );

  for (final running in [false, true]) {
    test('profile switch is silent while running=$running', () {
      fakeAsync((clock) {
        var config = initial;
        final phases = <SettingsApplyPhase>[];
        var calls = 0;
        final queue = SettingsApplyQueue(
          baseline: initial,
          read: () => config,
          canApply: () => running,
          apply: (_, _, _) async {
            calls++;
          },
          restorePreferences: (_) async {},
          onStatus: (status) => phases.add(status.phase),
        );
        config = initial.copyWith(currentProfileId: 2);
        queue.change(initial, config);
        // The existing profile owner acknowledges the immediate application.
        queue.acknowledged(config);
        clock.elapse(const Duration(seconds: 2));
        expect(phases, everyElement(SettingsApplyPhase.idle));
        expect(calls, 0);
        // Real saved edits while stopped must still report deferred.
        final previous = config;
        config = config.copyWith.patchClashConfig.dns(preferH3: true);
        queue.change(previous, config);
        expect(
          phases.last,
          running ? SettingsApplyPhase.pending : SettingsApplyPhase.deferred,
        );
        queue.dispose();
      });
    });
  }
}
