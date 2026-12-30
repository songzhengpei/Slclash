part of 'health_observation.dart';

/// Immutable state snapshot for the health observation scheduler.
class HealthObservationSchedulerState {
  const HealthObservationSchedulerState({
    this.lastAttemptAt,
    this.lastCompletedAt,
    this.lastSkippedReason,
    this.isObserving = false,
    this.enabled = false,
    this.intervalMinutes = MediaCheckObserveSettings.defaultIntervalMinutes,
    this.nextEligibleAt,
    this.triggerGeneration = 0,
    this.totalObservations = 0,
    this.successfulObservations = 0,
    this.skippedObservations = 0,
  });

  /// Last time the scheduler attempted an observation (any outcome).
  final DateTime? lastAttemptAt;

  /// Last time an observation completed successfully.
  final DateTime? lastCompletedAt;

  /// Reason for the most recent skip, if any.
  final String? lastSkippedReason;

  /// Whether an observation run is currently in progress.
  final bool isObserving;

  /// Whether health observation is enabled.
  final bool enabled;

  /// Configured observation interval in minutes.
  final int intervalMinutes;

  /// Earliest time the next observation is eligible.
  final DateTime? nextEligibleAt;

  /// Incremented each time a new observation is triggered.
  final int triggerGeneration;

  /// Total observation attempts made.
  final int totalObservations;

  /// Successful observations.
  final int successfulObservations;

  /// Skipped observations (environment not available).
  final int skippedObservations;

  bool get isDue {
    if (nextEligibleAt == null) return true;
    return DateTime.now().isAfter(nextEligibleAt!);
  }

  String get intervalLabel {
    if (intervalMinutes < 60) return '${intervalMinutes}m';
    final hours = intervalMinutes ~/ 60;
    return '${hours}h';
  }

  HealthObservationSchedulerState copyWith({
    DateTime? lastAttemptAt,
    DateTime? lastCompletedAt,
    String? lastSkippedReason,
    bool? isObserving,
    bool? enabled,
    int? intervalMinutes,
    DateTime? nextEligibleAt,
    int? triggerGeneration,
    int? totalObservations,
    int? successfulObservations,
    int? skippedObservations,
    bool clearSkipReason = false,
    bool clearNextEligibleAt = false,
  }) {
    return HealthObservationSchedulerState(
      lastAttemptAt: lastAttemptAt ?? this.lastAttemptAt,
      lastCompletedAt: lastCompletedAt ?? this.lastCompletedAt,
      lastSkippedReason: clearSkipReason
          ? null
          : (lastSkippedReason ?? this.lastSkippedReason),
      isObserving: isObserving ?? this.isObserving,
      enabled: enabled ?? this.enabled,
      intervalMinutes: intervalMinutes ?? this.intervalMinutes,
      nextEligibleAt: clearNextEligibleAt
          ? null
          : (nextEligibleAt ?? this.nextEligibleAt),
      triggerGeneration: triggerGeneration ?? this.triggerGeneration,
      totalObservations: totalObservations ?? this.totalObservations,
      successfulObservations:
          successfulObservations ?? this.successfulObservations,
      skippedObservations: skippedObservations ?? this.skippedObservations,
    );
  }
}

/// Missing replies and real all-failure batches both warrant a short retry.
/// An unreadable/unwritable cache or cooling pool should not force re-probes.
@visibleForTesting
DateTime nextHealthObservationAt({
  required DateTime now,
  required bool success,
  required String? skipReason,
  required int intervalMinutes,
}) {
  final minutes = switch (skipReason) {
    null when success => intervalMinutes,
    'allCoolingDown' ||
    'profileNotActive' ||
    'cacheWriteFailed' ||
    'cacheReadFailed' ||
    'observationPaused' => intervalMinutes,
    'noSelectedProfile' => 3,
    'noProxies' => 5,
    _ => 2,
  };
  return now.add(Duration(minutes: minutes));
}

@visibleForTesting
Duration? healthObservationOneShotDelay({
  required bool enabled,
  required DateTime now,
  DateTime? nextEligibleAt,
  Duration? retryDelay,
}) {
  if (!enabled) return null;
  if (retryDelay != null) return retryDelay;
  final next = nextEligibleAt;
  if (next == null || !next.isAfter(now)) return Duration.zero;
  return next.difference(now);
}

@visibleForTesting
int healthObservationWorkerCount({
  required int eligibleProxyCount,
  required bool appForeground,
  bool cellular = false,
  bool screenOn = true,
  bool powerSaveMode = false,
  bool networkPowerLimited = false,
}) {
  if (eligibleProxyCount <= 0 || powerSaveMode || !screenOn) return 0;
  if (cellular || networkPowerLimited) {
    return math.min(5, eligibleProxyCount);
  }
  final maxWorkers = appForeground ? 10 : 5;
  return math.min(maxWorkers, eligibleProxyCount);
}

@visibleForTesting
bool healthObservationIsCellular(Iterable<ConnectivityResult> results) {
  return results.contains(ConnectivityResult.mobile);
}

/// Each run has its own timer, independent of the next-due scheduler.
/// Active batches may take arbitrarily long if probes keep finishing.
class HealthObservationRun {
  HealthObservationRun._(this._onStall);

  final void Function() _onStall;
  final _stop = Completer<void>();
  final stats = MediaProbeStats();
  final diagnostics = ProbeDiagnostics('health', automatic: true);
  Timer? _watchdog;
  MediaProbeBatch? _batch;
  bool get cancelled => _stop.isCompleted;

  void progress() {
    if (cancelled) return;
    _watchdog?.cancel();
    _watchdog = Timer(const Duration(seconds: 45), _onStall);
  }

  void attach(MediaProbeBatch batch) {
    if (cancelled) {
      unawaited(batch.close());
    } else {
      _batch = batch;
      progress();
    }
  }

  void _finish() {
    if (cancelled) return;
    _watchdog?.cancel();
    _stop.complete();
    diagnostics.cancel();
    final batch = _batch;
    _batch = null;
    if (batch != null) unawaited(batch.close());
  }
}

@visibleForTesting
Future<({bool success, String? skipReason})> runHealthObservationBatch({
  required int profileId,
  MediaProfileSource? source,
  required String profileLabel,
  required Iterable<String> proxyNames,
  required MediaCheckCacheStore cacheStore,
  required Future<int> Function(int count) readWorkerCount,
  required bool Function() isCurrent,
  required Future<String> Function(String name) check,
  Future<bool> Function()? verify,
  int? intervalMinutes,
  DateTime? now,
  MediaProbeStats? stats,
  int? revision,
  HealthObservationRun? run,
}) => runMediaProbeBatch(
  source: source,
  profileId: profileId,
  profileLabel: profileLabel,
  mode: 'health',
  proxyNames: proxyNames,
  cacheStore: cacheStore,
  readWorkerCount: readWorkerCount,
  isCurrent: isCurrent,
  check: check,
  verify: verify ?? () async => true,
  stats: stats ?? MediaProbeStats(),
  revision: revision ?? cacheStore.revision,
  observe: true,
  intervalMinutes: intervalMinutes,
  now: now,
  diagnostics: run?.diagnostics,
  stop: run?._stop,
  onProgress: run?.progress,
);
