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
    this.intervalMinutes = 10,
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

@visibleForTesting
bool healthObservationLooksStuck({
  required bool isObserving,
  required DateTime? lastAttemptAt,
  required DateTime now,
}) {
  if (!isObserving || lastAttemptAt == null) return false;
  return now.difference(lastAttemptAt) > const Duration(minutes: 10);
}

// A successful Go checkHTTPS always returns a sorted array, even when all
// three probes failed. A lookup error instead has a top-level error and
// values: null. MediaCheckResult.fromJson alone erases that distinction.
MediaCheckResult? _decodeHealthReply(String raw, String name) {
  if (raw.isEmpty || name.isEmpty) return null;
  final data = json.decode(raw) as Map<String, dynamic>;
  if (data['name'] != name ||
      data['error'] != null ||
      data['checked-at'] is! int ||
      (data['checked-at'] as int) <= 0 ||
      (data['checked-at'] as int) > 8640000000000000 ||
      data['chatgpt']?['status'] != 'skipped' ||
      data['youtube']?['status'] != 'skipped') {
    return null;
  }
  final https = data['https'] as Map<String, dynamic>;
  final values = https['values'] as List;
  if (https['total'] != 3 ||
      https['success'] != values.length ||
      values.length > 3 ||
      https['delay'] != (values.isEmpty ? -1 : values[values.length ~/ 2])) {
    return null;
  }
  var previous = 0;
  for (final value in values) {
    if (value is! int || value <= 0 || value > 65535 || value < previous) {
      return null;
    }
    previous = value;
  }
  return MediaCheckResult.fromJson(data);
}

@visibleForTesting
Future<({bool success, String? skipReason})> runHealthObservationBatch({
  required int profileId,
  required String profileLabel,
  required Iterable<String> proxyNames,
  required MediaCheckCacheStore cacheStore,
  required Future<int> Function(int count) readWorkerCount,
  required bool Function() isCurrent,
  required Future<String> Function(String name) check,
}) async {
  const changed = (success: false, skipReason: 'profileChanged');
  if (!isCurrent()) return changed;
  MediaCheckCache cache;
  try {
    cache = await cacheStore.loadForObservation();
  } catch (_) {
    return (success: false, skipReason: 'cacheReadFailed');
  }
  if (!isCurrent()) return changed;
  final eligible = proxyNames.where((name) {
    final entry = cache.entries['$profileId::$name'];
    return entry == null || !entry.isObservationCoolingDown();
  }).toList();
  if (eligible.isEmpty) return (success: false, skipReason: 'allCoolingDown');
  final workerCount = await readWorkerCount(eligible.length);
  if (!isCurrent()) return changed;
  if (workerCount <= 0) {
    return (success: false, skipReason: 'observationPaused');
  }

  var nextIndex = 0;
  var observed = 0;
  var anyReachable = false;
  Future<void> worker() async {
    while (nextIndex < eligible.length && isCurrent()) {
      final name = eligible[nextIndex++];
      MediaCheckResult? result;
      try {
        final raw = await check(name);
        if (!isCurrent()) return;
        result = _decodeHealthReply(raw, name);
      } catch (_) {
        // A transport exception or malformed response is not a node failure.
        continue;
      }
      if (result == null) continue;
      cache = cache.addHealthResult(
        key: '$profileId::$name',
        profileId: profileId,
        profileLabel: profileLabel,
        proxyName: name,
        result: result.copyWith(
          profileId: profileId,
          profileLabel: profileLabel,
        ),
      );
      observed++;
      anyReachable |= result.https.success > 0;
    }
  }

  await Future.wait(List.generate(workerCount, (_) => worker()));
  if (!isCurrent()) return changed;
  if (observed == 0) return (success: false, skipReason: 'noValidSamples');
  try {
    if (!await cacheStore.saveForObservation(cache)) {
      return (success: false, skipReason: 'cacheWriteFailed');
    }
  } catch (_) {
    return (success: false, skipReason: 'cacheWriteFailed');
  }
  if (!isCurrent()) return changed;
  return (success: anyReachable, skipReason: null);
}

/// App-level health observation scheduler.
///
/// Runs independently of widget lifecycle, page visibility, and VPN state.
/// Uses a one-shot timer scheduled to the next eligible observation time.
/// Actual observation interval is user-configured (default 10 min).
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
  static const _mediaCheckTimeout = Duration(seconds: 15);
  static const _observeSettingsKey = 'media-check-observe-settings-v1';

  // ── Retry intervals for different skip reasons ─────────────────────────
  static const _retryCoreUnavailable = Duration(minutes: 2);
  static const _retryNoProfile = Duration(minutes: 3);
  static const _retryNoProxies = Duration(minutes: 5);
  static const _retryNoNetwork = Duration(minutes: 2);

  static List<int> get observeIntervalOptions {
    return kDebugMode ? const [2, 20, 40, 60, 120] : const [20, 40, 60, 120];
  }

  Timer? _timer;
  DateTime? _appStartedAt;
  DateTime? _lastLifecycleChangeAt;
  bool _engineReady = false;
  int _connectionEpoch = 0;
  int _enableRevision = 0;

  /// Whether the scheduler appears stuck (isObserving for > 10 min).
  bool get _looksStuck {
    final lastAttempt = state.lastAttemptAt;
    if (!state.isObserving || lastAttempt == null) return false;
    return DateTime.now().difference(lastAttempt) > const Duration(minutes: 10);
  }

  final _cacheStore = MediaCheckCacheStore();

  @override
  HealthObservationSchedulerState build() {
    _appStartedAt ??= DateTime.now();
    _lastLifecycleChangeAt ??= DateTime.now();

    ref.onDispose(() {
      _timer?.cancel();
      _timer = null;
    });

    _loadSettings();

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
      now: DateTime.now(),
      nextEligibleAt: state.nextEligibleAt,
      retryDelay: retryDelay,
    );
    if (delay == null) return;
    _timer = Timer(delay, _onTick);
  }

  /// Reload scheduler settings from preferences (enabled, intervalMinutes).
  Future<void> _loadSettings() async {
    final revision = _enableRevision;
    try {
      final raw = await preferences.getString(_observeSettingsKey);
      if (!ref.mounted || revision != _enableRevision) return;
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
          enabled: settings.enabled,
          intervalMinutes: settings.intervalMinutes,
        );
      }
      _scheduleNext();
    } catch (_) {
      // Ignore parse errors — keep current settings
      if (ref.mounted && revision == _enableRevision) _scheduleNext();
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

    if (_looksStuck) {
      commonPrint.log(
        'health observation watchdog reset',
        logLevel: LogLevel.warning,
      );
      state = state.copyWith(
        isObserving: false,
        lastSkippedReason: 'watchdogReset',
      );
      _scheduleNext(retryDelay: const Duration(minutes: 2));
      return;
    }

    final s = state;
    if (!s.enabled) return;
    if (s.isObserving) return;
    if (!s.isDue) {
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
    final now = DateTime.now();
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
    state = state.copyWith(
      lastAttemptAt: DateTime.now(),
      isObserving: true,
      triggerGeneration: state.triggerGeneration + 1,
      totalObservations: state.totalObservations + 1,
      clearSkipReason: true,
    );

    _performObservationGuarded();
  }

  /// Guarded wrapper that ensures isObserving is always cleaned up.
  Future<void> _performObservationGuarded() async {
    final generation = state.triggerGeneration;
    try {
      await _performObservation(generation);
    } catch (e, s) {
      if (!_ownsAttempt(generation)) return;
      commonPrint.log(
        'health observation fatal: $e\n$s',
        logLevel: LogLevel.warning,
      );
      _completeObservation(skipReason: 'fatalError');
    }
  }

  bool _ownsAttempt(int generation) =>
      ref.mounted && state.isObserving && state.triggerGeneration == generation;

  /// Execute the health observation batch.
  ///
  /// 1. Resolves target profile (from persisted selection or current active).
  /// 2. Loads runtime ProxiesData and enumerates all real leaf proxies.
  /// 3. Tests every non-cooled proxy via coreController.mediaCheck() in
  ///    healthOnly mode.
  /// 4. Parses each result and writes to [MediaCheckCache] via
  ///    [MediaCheckCacheStore] so historical-stable-node data stays current.
  ///
  /// Environment unavailability is recorded as a skip with a short retry —
  /// it does NOT pollute node health scores and does NOT push the next
  /// observation far into the future.
  Future<void> _performObservation(int generation) async {
    // ── Pre-checks ──────────────────────────────────────────────────────
    final coreStatus = ref.read(coreStatusProvider);
    if (coreStatus != CoreStatus.connected) {
      _completeObservation(skipReason: 'coreUnavailable');
      return;
    }

    // ── Resolve target profile ──────────────────────────────────────────
    final enableRevision = _enableRevision;
    final selection = ref.read(mediaCheckSelectedProfileIdProvider.notifier);
    final loaded = await selection.ensureLoaded();
    if (!_ownsAttempt(generation)) return;
    if (!loaded) {
      _completeObservation(skipReason: 'selectionUnavailable');
      return;
    }
    final targetProfile = ref.read(currentProfileProvider);
    if (targetProfile == null) {
      _completeObservation(skipReason: 'noSelectedProfile');
      return;
    }

    // Use the already acknowledged activation. Observation must not apply a
    // profile, start a VPN or wake a disconnected service to obtain a target.
    final proxies = ref.read(proxiesActionProvider.notifier);
    final identity = proxies.captureRuntimeProfileIdentity();
    final isCurrent = captureHealthObservationGuard(() {
      if (!_ownsAttempt(generation) ||
          !state.enabled ||
          enableRevision != _enableRevision ||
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
      _completeObservation(skipReason: 'profileNotActive');
      return;
    }

    // ── Load runtime leaf proxies ───────────────────────────────────────
    List<Proxy> allProxies;
    try {
      allProxies = await coreController.getRuntimeLeafProxies();
    } catch (_) {
      if (_ownsAttempt(generation)) {
        _completeObservation(skipReason: 'coreUnavailable');
      }
      return;
    }
    if (!_ownsAttempt(generation)) return;
    if (!isCurrent()) {
      _completeObservation(skipReason: 'profileChanged');
      return;
    }

    if (allProxies.isEmpty) {
      _completeObservation(skipReason: 'noProxies');
      return;
    }

    final outcome = await runHealthObservationBatch(
      profileId: targetProfile.id,
      profileLabel: targetProfile.realLabel,
      proxyNames: allProxies.map((proxy) => proxy.name),
      cacheStore: _cacheStore,
      readWorkerCount: _readWorkerCount,
      isCurrent: isCurrent,
      check: (name) => coreController
          .mediaCheck(
            name,
            profileId: targetProfile.id,
            isCurrent: isCurrent,
            healthOnly: true,
            mode: 'health',
          )
          .timeout(_mediaCheckTimeout),
    );
    if (!_ownsAttempt(generation)) return;
    _completeObservation(
      success: outcome.success,
      skipReason: outcome.skipReason,
    );
  }

  Future<int> _readWorkerCount(int count) async {
    final powerState = await _readPowerState();
    final connectivityPlusCellular = healthObservationIsCellular(
      ref.read(connectivityResultsProvider),
    );
    final appPlugin = app;
    final isMeteredByNative = appPlugin != null
        ? await appPlugin.isActiveNetworkMetered()
        : false;
    final isCellularByNative = appPlugin != null
        ? await appPlugin.isActiveNetworkCellular()
        : false;
    final networkPowerLimited =
        connectivityPlusCellular || isMeteredByNative || isCellularByNative;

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
      return (screenOn: true, powerSaveMode: false);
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
  void _completeObservation({bool success = false, String? skipReason}) {
    final now = DateTime.now();
    StartupTrace.mark(
      skipReason == null ? 'health_observation_end' : 'health_observation_skip',
      extras: {
        'success': success,
        'reason': skipReason ?? 'none',
        'total': state.totalObservations,
      },
    );

    if (skipReason != null) {
      final retryAfter = _retryForSkipReason(skipReason);
      state = state.copyWith(
        isObserving: false,
        lastSkippedReason: skipReason,
        skippedObservations: state.skippedObservations + 1,
        nextEligibleAt: now.add(retryAfter),
      );
    } else if (success) {
      state = state.copyWith(
        isObserving: false,
        lastCompletedAt: now,
        successfulObservations: state.successfulObservations + 1,
        nextEligibleAt: now.add(Duration(minutes: state.intervalMinutes)),
        clearSkipReason: true,
      );
    } else {
      // Observation ran but all proxy checks failed.
      // Retry sooner — the network or core may be temporarily degraded.
      state = state.copyWith(
        isObserving: false,
        nextEligibleAt: now.add(_retryNoNetwork),
      );
    }
    _scheduleNext();
  }

  /// Map a skip reason to its retry duration.
  Duration _retryForSkipReason(String reason) {
    return switch (reason) {
      'coreUnavailable' => _retryCoreUnavailable,
      'noSelectedProfile' => _retryNoProfile,
      'noProxies' => _retryNoProxies,
      'allCoolingDown' ||
      'profileNotActive' ||
      'cacheWriteFailed' ||
      'cacheReadFailed' => Duration(minutes: state.intervalMinutes),
      'fatalError' => const Duration(minutes: 2),
      'observationPaused' => const Duration(minutes: 5),
      _ => _retryNoNetwork,
    };
  }

  // ── Public API ────────────────────────────────────────────────────────

  /// Must be called once the app has fully initialized.
  void markEngineReady() {
    _engineReady = true;
    _scheduleNext();
  }

  /// Update the enabled flag.
  void setEnabled(bool value) {
    if (value != state.enabled) _enableRevision++;
    state = state.copyWith(enabled: value);
    _scheduleNext();
    _persistSettings();
  }

  /// Update the observation interval (minutes).
  void setIntervalMinutes(int minutes) {
    state = state.copyWith(intervalMinutes: minutes);
    _scheduleNext();
    _persistSettings();
  }

  /// Called by AppStateManager on lifecycle change to track background time.
  void onLifecycleChanged(DateTime timestamp) {
    _lastLifecycleChangeAt = timestamp;
  }

  Future<void> _persistSettings() async {
    await preferences.setString(
      _observeSettingsKey,
      json.encode({
        'enabled': state.enabled,
        'interval-minutes': state.intervalMinutes,
      }),
    );
  }

  /// Make the next observation eligible immediately.
  ///
  /// Use this when:
  /// - Smart auto stop resumes (VPN restored).
  /// - App returns to foreground and observation is overdue.
  /// - Network changes and observation is overdue.
  void requestSoon() {
    state = state.copyWith(nextEligibleAt: DateTime.now());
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
    final elapsed = DateTime.now().difference(last);
    return elapsed.inMinutes >= state.intervalMinutes;
  }

  /// Get current state snapshot for display.
  HealthObservationSchedulerState get currentState => state;
}
