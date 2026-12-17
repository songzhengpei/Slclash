import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/providers/health_observation_target.dart';
import 'package:fl_clash/services/providers/media_probe_batch.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/health_observation.g.dart';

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
    'cacheReadFailed' => intervalMinutes,
    'noSelectedProfile' => 3,
    'noProxies' || 'observationPaused' => 5,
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
  if (eligibleProxyCount <= 0 || powerSaveMode) return 0;
  if (!screenOn || cellular || networkPowerLimited) {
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
  diagnostics: run?.diagnostics,
  stop: run?._stop,
  onProgress: run?.progress,
);

/// App-level health observation scheduler.
///
/// Runs independently of widget lifecycle, page visibility, and VPN state.
/// Uses a one-shot timer scheduled to the next eligible observation time.
/// The default observation interval is one hour.
///
/// **nextEligibleAt policy (fix: not advanced before execution)**
/// - Successful observation: advance by full [intervalMinutes].
/// - Core / profile / group temporarily unavailable: short retry (1–5 min).
/// - Already running: short retry (1 min).
///
/// **Health result persistence**
/// Results from app-level observations are written to [MediaCheckCache]
/// via [MediaCheckCacheStore], the same store used by the page-level UI.
/// This ensures historical-stable-node calculations reflect both sources.
@Riverpod(keepAlive: true)
class HealthObservationScheduler extends _$HealthObservationScheduler {
  static const _idleDelay = Duration(seconds: 30);
  static const _idleRetryDelay = Duration(seconds: 30);
  static const _setupTimeout = Duration(seconds: 15);
  static const _observeSettingsKey = 'media-check-observe-settings-v1';

  static List<int> get observeIntervalOptions =>
      MediaCheckObserveSettings.intervalOptions;

  @protected
  DateTime get currentTime => DateTime.now();

  HealthObservationRun? _run;
  int _intervalRevision = 0;
  late Future<void> _settingsReady;

  Timer? _timer;
  DateTime? _appStartedAt;
  DateTime? _lastLifecycleChangeAt;
  bool _engineReady = false;
  int _connectionEpoch = 0;
  int _enableRevision = 0;

  final _cacheStore = MediaCheckCacheStore();

  @override
  HealthObservationSchedulerState build() {
    _appStartedAt ??= currentTime;
    _lastLifecycleChangeAt ??= currentTime;

    ref.onDispose(() {
      _timer?.cancel();
      _timer = null;
      _endRun();
    });

    _settingsReady = _loadSettings();

    // ── Reactive triggers ──────────────────────────────────────────────

    // 1. Smart-auto-stop changes should not block observation; if overdue,
    // request a near-term run so the cache reflects the current network.
    ref.listen(isSmartStoppedProvider, (prev, next) {
      if (prev != next && isOverdue) {
        requestSoon();
      }
    });

    // 2. App returns to foreground + observation is overdue → request soon.
    ref.listen(appForegroundProvider, (prev, next) {
      if (prev == false && next == true && isOverdue) {
        requestSoon();
      }
    });

    // 3. Core reconnects (network recovery / VPN restored) + overdue → request soon.
    ref.listen(coreStatusProvider, (prev, next) {
      if (prev != next) _connectionEpoch++;
      if (prev != CoreStatus.connected &&
          next == CoreStatus.connected &&
          isOverdue) {
        requestSoon();
      }
    });

    return const HealthObservationSchedulerState();
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void _scheduleNext({Duration? retryDelay}) {
    _cancelTimer();
    if (!_engineReady || state.isObserving) {
      return;
    }
    final delay = healthObservationOneShotDelay(
      enabled: state.enabled,
      now: currentTime,
      nextEligibleAt: state.nextEligibleAt,
      retryDelay: retryDelay,
    );
    if (delay == null) return;
    _timer = Timer(delay, _onTick);
  }

  /// Reload scheduler settings from preferences (enabled, intervalMinutes).
  Future<void> _loadSettings() async {
    final revision = _enableRevision;
    final intervalRevision = _intervalRevision;
    try {
      final raw = await preferences
          .getString(_observeSettingsKey)
          .timeout(_setupTimeout);
      if (!ref.mounted) return;
      if (raw == null || raw.isEmpty) {
        _scheduleNext();
        return;
      }
      final settings = MediaCheckObserveSettings.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
      if (state.enabled != settings.enabled ||
          state.intervalMinutes != settings.intervalMinutes) {
        state = state.copyWith(
          enabled: revision == _enableRevision ? settings.enabled : null,
          intervalMinutes: intervalRevision == _intervalRevision
              ? settings.intervalMinutes
              : null,
        );
      }
      _scheduleNext();
    } catch (_) {
      // Ignore parse errors — keep current settings
      if (ref.mounted) _scheduleNext();
    }
  }

  /// Called by the one-shot timer when the scheduler should check whether an
  /// observation can run.
  void _onTick() {
    _timer = null;
    StartupTrace.mark(
      'health_observation_due',
      extras: {
        'enabled': state.enabled,
        'foreground': ref.read(appForegroundProvider),
        'interval_minutes': state.intervalMinutes,
      },
    );
    if (!_engineReady) return;

    final s = state;
    if (!s.enabled) return;
    if (s.isObserving) return;
    if (s.nextEligibleAt?.isAfter(currentTime) == true) {
      _scheduleNext();
      return;
    }
    if (!_isIdle()) {
      _scheduleNext(retryDelay: _idleRetryDelay);
      return;
    }

    _triggerObservation();
  }

  /// Checks idle conditions (any is sufficient):
  /// 1. App in background for >=30s
  /// 2. App in foreground with no user interaction for >=30s
  /// 3. App started >=30s ago with no interaction yet
  bool _isIdle() {
    final now = currentTime;
    final isForeground = ref.read(appForegroundProvider);
    final lastInteraction = ref.read(lastUserInteractionAtProvider);

    // Condition 1: background for >=30s
    if (!isForeground) {
      if (_lastLifecycleChangeAt != null &&
          now.difference(_lastLifecycleChangeAt!) >= _idleDelay) {
        return true;
      }
    }

    // Condition 2: foreground with no interaction for >=30s
    if (isForeground && lastInteraction != null) {
      if (now.difference(lastInteraction) >= _idleDelay) {
        return true;
      }
    }

    // Condition 3: app started >=30s ago with no interaction yet
    if (lastInteraction == null &&
        _appStartedAt != null &&
        now.difference(_appStartedAt!) >= _idleDelay) {
      return true;
    }

    return false;
  }

  /// Initiate an observation run.
  ///
  /// Sets isObserving immediately to prevent concurrent runs, but does NOT
  /// advance nextEligibleAt here — that decision is deferred to
  /// [_completeObservation] so that skips receive a short retry instead of
  /// the full interval.
  void _triggerObservation() {
    StartupTrace.mark(
      'health_observation_begin',
      extras: {
        'foreground': ref.read(appForegroundProvider),
        'interval_minutes': state.intervalMinutes,
      },
    );
    late final HealthObservationRun run;
    run = HealthObservationRun._(() {
      if (_ownsAttempt(run)) {
        _completeObservation(skipReason: 'watchdogReset', stats: run.stats);
      }
    });
    _run = run;
    run.progress();
    state = state.copyWith(
      lastAttemptAt: currentTime,
      isObserving: true,
      triggerGeneration: state.triggerGeneration + 1,
      totalObservations: state.totalObservations + 1,
      clearSkipReason: true,
    );

    if (_ownsAttempt(run)) unawaited(_performObservationGuarded(run));
  }

  void _endRun() {
    final run = _run;
    _run = null;
    run?._finish();
  }

  Future<void> _performObservationGuarded(HealthObservationRun run) async {
    try {
      final outcome = await observe(run);
      if (!_ownsAttempt(run)) return;
      if (outcome.skipReason == 'selectionUnavailable') {
        run.diagnostics.preparationFailed();
      }
      _completeObservation(
        success: outcome.success,
        skipReason: outcome.skipReason,
        stats: run.stats,
      );
    } catch (e, s) {
      if (!_ownsAttempt(run)) return;
      run.diagnostics.preparationFailed();
      commonPrint.log(
        'health observation fatal: $e\n$s',
        logLevel: LogLevel.warning,
      );
      _completeObservation(skipReason: 'fatalError');
    }
  }

  bool _ownsAttempt(HealthObservationRun run) =>
      !run.cancelled &&
      ref.mounted &&
      identical(_run, run) &&
      state.enabled &&
      state.isObserving;

  /// Execute the health observation batch.
  ///
  /// 1. Resolves target profile (from persisted selection or current active).
  /// 2. Freezes the applied leaf instances in the core, including providers.
  /// 3. Tests every non-cooled proxy via coreController.mediaCheck() in
  ///    healthOnly mode.
  /// 4. Parses each result and writes to [MediaCheckCache] via
  ///    [MediaCheckCacheStore] so historical-stable-node data stays current.
  ///
  /// Environment unavailability is recorded as a skip with a short retry —
  /// it does NOT pollute node health scores and does NOT push the next
  /// observation far into the future.
  @protected
  Future<MediaProbeOutcome> observe(HealthObservationRun run) async {
    MediaProbeOutcome skip(String reason) =>
        (success: false, skipReason: reason);
    // ── Pre-checks ──────────────────────────────────────────────────────
    final coreStatus = ref.read(coreStatusProvider);
    if (coreStatus != CoreStatus.connected) {
      return skip('coreUnavailable');
    }

    // ── Resolve target profile ──────────────────────────────────────────
    final power = await _readPowerState().timeout(_setupTimeout);
    if (!_ownsAttempt(run) || power.powerSaveMode) {
      return skip('observationPaused');
    }
    run.progress();
    final selection = ref.read(mediaCheckSelectedProfileIdProvider.notifier);
    final loaded = await selection.ensureLoaded().timeout(_setupTimeout);
    if (!_ownsAttempt(run)) return skip('observationPaused');
    run.progress();
    if (!loaded) {
      return skip('selectionUnavailable');
    }
    final targetProfile = ref.read(currentProfileProvider);
    if (targetProfile == null) {
      return skip('noSelectedProfile');
    }

    // Use the already acknowledged activation. Observation must not apply a
    // profile, start a VPN or wake a disconnected service to obtain a target.
    final proxies = ref.read(proxiesActionProvider.notifier);
    final identity = proxies.captureRuntimeProfileIdentity();
    final isCurrent = captureHealthObservationGuard(() {
      if (!_ownsAttempt(run) ||
          ref.read(coreStatusProvider) != CoreStatus.connected ||
          identity == null ||
          !identical(proxies, ref.read(proxiesActionProvider.notifier)) ||
          !proxies.isRuntimeIdentityActive(identity) ||
          !identical(
            selection,
            ref.read(mediaCheckSelectedProfileIdProvider.notifier),
          )) {
        return null;
      }
      final configuration = settingsRuntimeRecord.value;
      final profile = ref.read(currentProfileProvider);
      if (profile == null || configuration == null) return null;
      final preferred = ref.read(mediaCheckSelectedProfileIdProvider);
      final selected = preferred == null || preferred == profile.id
          ? preferred
          : _findProfileById(preferred)?.id;
      return (
        profileId: profile.id,
        selectedProfileId: selected,
        selectionRevision: selection.revision,
        activeProfileId: identity.profileId,
        configuredProfileId: configuration.config.currentProfileId,
        configuration: configuration,
        connectionEpoch: _connectionEpoch,
        lifecycle: ref.read(setupActionProvider.notifier).lifecycleGeneration,
        sourceUrl: profile.url,
        updatedAt: profile.lastUpdateDate,
      );
    });
    if (isCurrent == null) {
      return skip('profileNotActive');
    }

    // Enumeration and dispatch share a single core-issued snapshot, including
    // provider leaves. Re-parsing the source would ignore script changes.
    final revision = _cacheStore.revision;
    final source = await MediaProfileSource.runtime(
      targetProfile.id,
      settingsRuntimeRecord.value?.profileOwner,
    ).timeout(_setupTimeout);
    if (source == null || !isCurrent()) return skip('profileNotActive');
    final batch = await MediaProbeBatch.open(
      source: source,
      core: coreController,
      runtimeYaml: settingsRuntimeRecord.value?.yaml,
      isCurrent: isCurrent,
    ).timeout(_setupTimeout);
    if (batch == null) {
      if (isCurrent() && _ownsAttempt(run)) run.diagnostics.preparationFailed();
      return skip('targetUnavailable');
    }
    run.attach(batch);
    return runHealthObservationBatch(
      source: source,
      profileId: targetProfile.id,
      profileLabel: targetProfile.realLabel,
      proxyNames: batch.names,
      cacheStore: _cacheStore,
      readWorkerCount: (count) => _readWorkerCount(count, run),
      isCurrent: () => batch.current,
      check: (name) => batch.check(name, 'health'),
      verify: batch.verify,
      revision: revision,
      stats: run.stats,
      run: run,
    );
  }

  Future<int> _readWorkerCount(int count, HealthObservationRun run) async {
    final powerState = await _readPowerState();
    if (!_ownsAttempt(run) || powerState.powerSaveMode) return 0;
    run.progress();
    final connectivityPlusCellular = healthObservationIsCellular(
      ref.read(connectivityResultsProvider),
    );
    final appPlugin = app;
    final isMeteredByNative = appPlugin != null
        ? await appPlugin.isActiveNetworkMetered()
        : false;
    if (!_ownsAttempt(run)) return 0;
    final isCellularByNative = appPlugin != null
        ? await appPlugin.isActiveNetworkCellular()
        : false;
    final networkPowerLimited =
        connectivityPlusCellular || isMeteredByNative || isCellularByNative;

    if (!_ownsAttempt(run)) return 0;
    final workerCount = healthObservationWorkerCount(
      eligibleProxyCount: count,
      appForeground: ref.read(appForegroundProvider),
      cellular: connectivityPlusCellular,
      screenOn: powerState.screenOn,
      powerSaveMode: powerState.powerSaveMode,
      networkPowerLimited: networkPowerLimited,
    );
    StartupTrace.mark(
      'health_observation_workload',
      extras: {
        'eligible_proxy_count': count,
        'worker_count': workerCount,
        'foreground': ref.read(appForegroundProvider),
        'screen_on': powerState.screenOn,
        'power_save': powerState.powerSaveMode,
        'cellular': connectivityPlusCellular,
        'network_power_limited': networkPowerLimited,
      },
    );

    return workerCount;
  }

  Future<({bool screenOn, bool powerSaveMode})> _readPowerState() async {
    final appPlugin = app;
    if (appPlugin == null) {
      return (screenOn: true, powerSaveMode: false);
    }
    try {
      return (
        screenOn: await appPlugin.isScreenOn(),
        powerSaveMode: await appPlugin.isPowerSaveMode(),
      );
    } catch (_) {
      return (screenOn: false, powerSaveMode: true);
    }
  }

  /// Find a [Profile] by [id] from the profiles provider.
  Profile? _findProfileById(int id) {
    final profiles = ref.read(profilesProvider);
    for (final p in profiles) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Finalize the observation attempt.
  ///
  /// **nextEligibleAt policy (the key fix):**
  /// - Success: advance by full [intervalMinutes].
  /// - Skip with known reason: short retry based on reason type.
  /// - Ran but all proxies failed: short retry (network may be down).
  void _completeObservation({
    bool success = false,
    String? skipReason,
    MediaProbeStats? stats,
  }) {
    _endRun();
    final now = currentTime;
    StartupTrace.mark(
      skipReason == null ? 'health_observation_end' : 'health_observation_skip',
      extras: {
        'success': success,
        'reason': skipReason ?? 'none',
        'total': state.totalObservations,
        if (stats != null) ...{
          'attempted': stats.attempted,
          'valid': stats.valid,
          'reachable': stats.successful,
          'unavailable': stats.unavailable,
          'saved': stats.saved ?? false,
        },
      },
    );

    final next = nextHealthObservationAt(
      now: now,
      success: success,
      skipReason: skipReason,
      intervalMinutes: state.intervalMinutes,
    );
    if (skipReason != null) {
      state = state.copyWith(
        isObserving: false,
        lastSkippedReason: skipReason,
        skippedObservations: state.skippedObservations + 1,
        nextEligibleAt: next,
      );
    } else if (success) {
      state = state.copyWith(
        isObserving: false,
        lastCompletedAt: now,
        successfulObservations: state.successfulObservations + 1,
        nextEligibleAt: next,
        clearSkipReason: true,
      );
    } else {
      // Observation ran but all proxy checks failed.
      // Retry sooner — the network or core may be temporarily degraded.
      state = state.copyWith(isObserving: false, nextEligibleAt: next);
    }
    _scheduleNext();
  }

  // ── Public API ────────────────────────────────────────────────────────

  /// Must be called once the app has fully initialized.
  void markEngineReady() {
    _engineReady = true;
    _scheduleNext();
  }

  /// Update the enabled flag.
  void setEnabled(bool value) {
    _enableRevision++;
    if (!value) _endRun();
    state = state.copyWith(enabled: value, isObserving: value ? null : false);
    _scheduleNext();
    _persistSettings();
  }

  /// Update the observation interval (minutes).
  void setIntervalMinutes(int minutes) {
    _intervalRevision++;
    state = state.copyWith(
      intervalMinutes: MediaCheckObserveSettings.normalizeInterval(minutes),
    );
    _scheduleNext();
    _persistSettings();
  }

  /// Called by AppStateManager on lifecycle change to track background time.
  void onLifecycleChanged(DateTime timestamp) {
    _lastLifecycleChangeAt = timestamp;
  }

  Future<void> _persistSettings() async {
    await _settingsReady;
    if (!ref.mounted) return;
    try {
      final saved = await preferences
          .setString(
            _observeSettingsKey,
            json.encode({
              'enabled': state.enabled,
              'interval-minutes': state.intervalMinutes,
            }),
          )
          .timeout(_setupTimeout);
      if (saved) return;
    } catch (_) {
      // A missing acknowledgement does not undo a local stop.
    }
    commonPrint.log(
      'health observation settings unconfirmed',
      logLevel: LogLevel.warning,
    );
  }

  /// Make the next observation eligible immediately.
  ///
  /// Use this when:
  /// - Smart auto stop resumes (VPN restored).
  /// - App returns to foreground and observation is overdue.
  /// - Network changes and observation is overdue.
  void requestSoon() {
    state = state.copyWith(nextEligibleAt: currentTime);
    _scheduleNext();
  }

  /// Make the next observation eligible immediately (stronger signal).
  /// Sets nextEligibleAt to null so isDue returns true unconditionally.
  void markDue() {
    state = state.copyWith(clearNextEligibleAt: true);
    _scheduleNext();
  }

  /// Whether the scheduler's last successful observation is overdue
  /// (elapsed > intervalMinutes since lastCompletedAt).
  bool get isOverdue {
    final last = state.lastCompletedAt;
    if (last == null) return true;
    final elapsed = currentTime.difference(last);
    return elapsed.inMinutes >= state.intervalMinutes;
  }

  /// Get current state snapshot for display.
  HealthObservationSchedulerState get currentState => state;
}
