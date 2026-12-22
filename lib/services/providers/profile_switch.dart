import 'dart:async';

import 'package:fl_clash/common/runtime_profile_identity.dart';
import 'package:fl_clash/services/mihomo_config/runtime_config_commit.dart';
import 'package:fl_clash/services/providers/provider_readiness_service.dart';

/// Register the selection before the next frame. Page entry, resume and
/// restore can then await the same result instead of forcing a second setup.
class ProfileSwitchCoordinator {
  final _pending = <RuntimeProfileIdentity, Future<ProviderReadinessResult>>{};

  Future<ProviderReadinessResult>? pending(RuntimeProfileIdentity? target) =>
      _pending[target];

  Future<ProviderReadinessResult> select(
    RuntimeProfileIdentity target, {
    required bool Function() current,
    required Future<bool> Function() initialize,
    required Future<SetupConfigOutcome?> Function() setup,
    required Future<ProviderReadinessResult> Function(bool force) prepare,
  }) {
    ProviderReadinessResult result(
      ProviderReadinessStatus status, [
      Object? error,
    ]) => ProviderReadinessResult(
      status: status,
      profileId: target.profileId,
      error: error,
    );

    return _pending.putIfAbsent(
      target,
      () => Future.microtask(() async {
        try {
          if (!current()) return result(ProviderReadinessStatus.profileChanged);
          final connected = await initialize();
          if (!current()) return result(ProviderReadinessStatus.profileChanged);
          if (!connected) {
            return result(
              ProviderReadinessStatus.coreUnavailable,
              const ProviderReadinessCoreUnavailable(),
            );
          }
          final outcome = await setup();
          if (!current() || outcome == SetupConfigOutcome.superseded) {
            return result(ProviderReadinessStatus.profileChanged);
          }
          if (outcome == SetupConfigOutcome.failed) {
            return result(
              ProviderReadinessStatus.failed,
              StateError('Profile activation failed'),
            );
          }
          // Only uninitialized startup skipped setup altogether.
          final prepared = await prepare(outcome == null);
          return current()
              ? prepared
              : result(ProviderReadinessStatus.profileChanged);
        } catch (error) {
          return current()
              ? result(ProviderReadinessStatus.failed, error)
              : result(ProviderReadinessStatus.profileChanged);
        } finally {
          _pending.remove(target);
        }
      }),
    );
  }
}
