import 'dart:async';

import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:fl_clash/services/mihomo_config/runtime_config_commit.dart';

enum ProviderReadinessStatus {
  ready,
  noProviders,
  timeout,
  coreUnavailable,
  profileChanged,
  failed,
}

class ProviderReadinessResult {
  const ProviderReadinessResult({
    required this.status,
    required this.profileId,
    this.providerCount = 0,
    this.groupCount = 0,
    this.error,
  });

  final ProviderReadinessStatus status;
  final int? profileId;
  final int providerCount;
  final int groupCount;
  final Object? error;
}

class ProviderReadinessTimeout implements Exception {
  const ProviderReadinessTimeout();

  @override
  String toString() => currentAppLocalizations.providerNotReady;
}

class ProviderReadinessCoreUnavailable implements Exception {
  const ProviderReadinessCoreUnavailable();

  @override
  String toString() => currentAppLocalizations.proxyCoreUnavailable;
}

typedef ProviderReadinessLog =
    void Function(
      String stage,
      // No terminal result yet on start, sync or activation progress.
      ProviderReadinessResult? result,
      Duration elapsed,
    );

/// The single bounded, profile-guarded orchestration for loading providers and
/// displayable proxy groups. UI/provider-specific state writes belong in
/// [commitReady] and therefore occur only after the final profile guard.
class ProviderReadinessService<P, G> {
  ProviderReadinessService({this.log});

  final ProviderReadinessLog? log;
  final Map<(int, int, bool, bool), Future<ProviderReadinessResult>> _runningTasks = {};

  Future<ProviderReadinessResult> ensureCurrentProfileReady({
    DiagnosticTicket? diagnostic,
    required int? targetProfileId,
    required int? Function() currentProfileId,
    required Future<({bool external, bool proxy})> Function()
    readProviderDefinitions,
    required Future<bool> Function() ensureCoreReady,
    required Future<SetupConfigOutcome> Function() applyProfileForDisplay,
    required Future<List<P>> Function() syncProviders,
    required bool Function(P provider) isProxyProvider,
    required Future<List<G>> Function() readGroups,
    required bool Function(List<G> groups) groupsAreValid,
    required Future<void> Function(List<P> providers, List<G> groups)
    commitReady,
    int epoch = 0,
    bool alreadyApplied = false,
    bool forceApply = false,
    Duration timeout = const Duration(seconds: 10),
  }) {
    if (targetProfileId == null) {
      diagnostic?.cancel();
      return Future.value(
        const ProviderReadinessResult(
          status: ProviderReadinessStatus.noProviders,
          profileId: null,
        ),
      );
    }
    final taskKey = (targetProfileId, epoch, forceApply, alreadyApplied);
    final running = _runningTasks[taskKey];
    if (running != null) {
      diagnostic?.cancel();
      return running;
    }
    final future = _run(
      operation:
          diagnostic ?? BetaDiagnostics.begin(DiagnosticOperation.provider),
      targetProfileId: targetProfileId,
      currentProfileId: currentProfileId,
      readProviderDefinitions: readProviderDefinitions,
      ensureCoreReady: ensureCoreReady,
      applyProfileForDisplay: applyProfileForDisplay,
      syncProviders: syncProviders,
      isProxyProvider: isProxyProvider,
      readGroups: readGroups,
      groupsAreValid: groupsAreValid,
      commitReady: commitReady,
      alreadyApplied: alreadyApplied,
      forceApply: forceApply,
      timeout: timeout,
    );
    _runningTasks[taskKey] = future;
    future.whenComplete(() {
      if (_runningTasks[taskKey] == future) {
        _runningTasks.remove(taskKey);
      }
    });
    return future;
  }

  Future<ProviderReadinessResult> _run({
    required DiagnosticTicket operation,
    required int targetProfileId,
    required int? Function() currentProfileId,
    required Future<({bool external, bool proxy})> Function()
    readProviderDefinitions,
    required Future<bool> Function() ensureCoreReady,
    required Future<SetupConfigOutcome> Function() applyProfileForDisplay,
    required Future<List<P>> Function() syncProviders,
    required bool Function(P provider) isProxyProvider,
    required Future<List<G>> Function() readGroups,
    required bool Function(List<G> groups) groupsAreValid,
    required Future<void> Function(List<P> providers, List<G> groups)
    commitReady,
    required bool alreadyApplied,
    required bool forceApply,
    required Duration timeout,
  }) async {
    final watch = Stopwatch()..start();
    Object? lastError;
    var providerCount = 0;
    var groupCount = 0;

    ProviderReadinessResult result(ProviderReadinessStatus status) {
      final event = switch (status) {
        ProviderReadinessStatus.ready => DiagnosticEvent.providerReady,
        ProviderReadinessStatus.failed => DiagnosticEvent.providerFailed,
        ProviderReadinessStatus.timeout => DiagnosticEvent.providerTimeout,
        ProviderReadinessStatus.coreUnavailable =>
          DiagnosticEvent.providerUnavailable,
        ProviderReadinessStatus.profileChanged =>
          DiagnosticEvent.providerCancelled,
        ProviderReadinessStatus.noProviders => null,
      };
      if (event != null) {
        operation.finish(event, durationMs: watch.elapsedMilliseconds);
      } else {
        operation.cancel();
      }
      return ProviderReadinessResult(
        status: status,
        profileId: targetProfileId,
        providerCount: providerCount,
        groupCount: groupCount,
        error: lastError,
      );
    }

    bool changed() => currentProfileId() != targetProfileId;
    ProviderReadinessResult changedResult() {
      final value = result(ProviderReadinessStatus.profileChanged);
      log?.call('provider-readiness:profile-changed', value, watch.elapsed);
      return value;
    }

    Future<ProviderReadinessResult?> applyProfile(String stage) async {
      if (changed()) return changedResult();
      final outcome = await applyProfileForDisplay();
      if (outcome == SetupConfigOutcome.superseded || changed()) {
        return changedResult();
      }
      if (outcome == SetupConfigOutcome.failed) {
        lastError = StateError('Profile activation failed');
        final value = result(ProviderReadinessStatus.failed);
        log?.call('provider-readiness:activation-failed', value, watch.elapsed);
        return value;
      }
      log?.call(stage, null, watch.elapsed);
      return null;
    }

    try {
      log?.call('provider-readiness:start', null, watch.elapsed);
      var coreReady = false;
      if (forceApply) {
        if (changed()) return changedResult();
        if (!await ensureCoreReady()) {
          lastError = const ProviderReadinessCoreUnavailable();
          final value = result(ProviderReadinessStatus.coreUnavailable);
          log?.call(
            'provider-readiness:core-unavailable',
            value,
            watch.elapsed,
          );
          return value;
        }
        coreReady = true;
        if (changed()) return changedResult();
        final activation = await applyProfile(
          'provider-readiness:profile-applied',
        );
        if (activation != null) return activation;
      }

      final definitions = await readProviderDefinitions();
      if (changed()) return changedResult();
      if (!definitions.external) {
        final value = result(ProviderReadinessStatus.noProviders);
        log?.call('provider-readiness:no-providers', value, watch.elapsed);
        return value;
      }
      if (!coreReady && !await ensureCoreReady()) {
        lastError = const ProviderReadinessCoreUnavailable();
        final value = result(ProviderReadinessStatus.coreUnavailable);
        log?.call('provider-readiness:core-unavailable', value, watch.elapsed);
        return value;
      }
      if (changed()) return changedResult();
      log?.call('provider-readiness:core-ready', null, watch.elapsed);

      var appliedForMissingProviders = forceApply || alreadyApplied;
      var appliedAfterEmptyGroups = forceApply || alreadyApplied;
      var interval = const Duration(milliseconds: 250);
      while (watch.elapsed < timeout) {
        if (changed()) return changedResult();
        List<P> providers = const [];
        try {
          providers = await syncProviders();
          providerCount = providers.length;
          if (changed()) return changedResult();
          final proxyProviders = providers.where(isProxyProvider).length;
          log?.call('provider-readiness:providers-synced', null, watch.elapsed);
          if (definitions.proxy &&
              proxyProviders == 0 &&
              !appliedForMissingProviders) {
            if (changed()) return changedResult();
            final activation = await applyProfile(
              'provider-readiness:profile-applied-for-missing-providers',
            );
            if (activation != null) return activation;
            appliedForMissingProviders = true;
            appliedAfterEmptyGroups = true;
            continue;
          }
          if (!definitions.proxy || proxyProviders > 0) {
            final groups = await readGroups();
            groupCount = groups.length;
            if (changed()) return changedResult();
            if (groupsAreValid(groups)) {
              await commitReady(providers, groups);
              if (changed()) return changedResult();
              final value = result(ProviderReadinessStatus.ready);
              log?.call(
                'provider-readiness:groups-ready',
                value,
                watch.elapsed,
              );
              return value;
            }
            if (!appliedAfterEmptyGroups) {
              final activation = await applyProfile(
                'provider-readiness:profile-applied-for-empty-groups',
              );
              if (activation != null) return activation;
              appliedAfterEmptyGroups = true;
              continue;
            }
          }
        } catch (error) {
          lastError = error;
        }
        final remaining = timeout - watch.elapsed;
        if (remaining <= Duration.zero) break;
        await Future<void>.delayed(interval < remaining ? interval : remaining);
        final nextMs = (interval.inMilliseconds * 1.5).round().clamp(250, 1000);
        interval = Duration(milliseconds: nextMs);
      }
      lastError ??= const ProviderReadinessTimeout();
      final value = result(ProviderReadinessStatus.timeout);
      log?.call('provider-readiness:timeout', value, watch.elapsed);
      return value;
    } catch (error) {
      lastError = error;
      final value = result(ProviderReadinessStatus.failed);
      log?.call('provider-readiness:failed', value, watch.elapsed);
      return value;
    }
  }
}
