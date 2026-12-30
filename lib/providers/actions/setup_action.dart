part of '../action.dart';

bool shouldRunUiStatsTimer({
  required bool appForeground,
  required bool sessionRunning,
  required bool smartPaused,
}) => appForeground && sessionRunning && !smartPaused;

enum UiStatsTimerEffect { none, start, stop }

UiStatsTimerEffect uiStatsTimerEffect({
  required bool shouldRun,
  required bool isTimerActive,
}) {
  if (shouldRun == isTimerActive) return UiStatsTimerEffect.none;
  return shouldRun ? UiStatsTimerEffect.start : UiStatsTimerEffect.stop;
}

@Riverpod(keepAlive: true)
class SetupAction extends _$SetupAction {
  final RuntimeConfigCommitOwner _runtimeConfigCommitOwner =
      RuntimeConfigCommitOwner();
  static const _tickInterval = Duration(seconds: 1);
  static const _chartUpdateInterval = Duration(seconds: 2);
  static const _totalTrafficUpdateInterval = Duration(seconds: 5);
  static const _runtimeUpdateInterval = Duration(seconds: 5);
  static const _maxPendingReconcileAttempts = 8;

  Timer? _updateTimer;
  Timer? _pendingReconcileTimer;
  int _pendingReconcileGeneration = 0;
  int _activeStartRequests = 0;
  int? _pendingStoppedSyncProfileId;
  DateTime? startTime;

  int? get pendingStoppedSyncProfileId => _pendingStoppedSyncProfileId;

  void clearStoppedSyncPending() {
    _pendingStoppedSyncProfileId = null;
  }
  Object? _uiStatsRequest;
  final _overviewTiming = OverviewTrafficTiming();
  bool get animateOverviewTotal => _overviewTiming.animateTotal;
  DateTime? _lastChartUpdateAt;
  DateTime? _lastTotalTrafficUpdateAt;
  DateTime? _lastRuntimeUpdateAt;

  bool get isStart => startTime != null && startTime!.isBeforeNow;

  bool get hasProtectableVpnSessionNow => hasProtectableVpnSession(
    vpnUiRunning: ref.read(isStartProvider),
    smartPaused: ref.read(isSmartStoppedProvider),
    nativeSession: _sessionState,
  );

  @override
  void build() {
    ref.listen(
      appSettingProvider.select((settings) => settings.onlyStatisticsProxy),
      (previous, next) {
        if (previous == next) return;
        overviewTrafficHistory.resetSamples();
        currentSpeedNotifier.value = const Traffic();
        ref.read(trafficsProvider.notifier).clear();
        _lastChartUpdateAt = null;
        _resetOverviewTiming();
      },
    );
    ref.listen(currentPageLabelProvider, (prev, next) {
      if ((prev == PageLabel.dashboard) != (next == PageLabel.dashboard)) {
        if (prev == PageLabel.dashboard) {
          // An in-flight read must not publish after a quick round-trip.
          _uiStatsRequest = null;
          unawaited(dashboardRecorder.flush());
        }
        _restartUiStatsTimerIfNeeded();
      }
    });
    ref.listen(appForegroundProvider, (prev, next) {
      if (!next) unawaited(dashboardRecorder.flush());
      if (prev != next) reconcileUiStatsTimerIfNeeded();
    });
    ref.listen(isStartProvider, (prev, next) {
      if (prev != next) reconcileUiStatsTimerIfNeeded();
    });
    ref.listen(isSmartStoppedProvider, (prev, next) {
      if (prev != next) reconcileUiStatsTimerIfNeeded();
    });
    ref.onDispose(() {
      _cancelPendingReconcile();
      _updateTimer?.cancel();
      _updateTimer = null;
      _uiStatsRequest = null;
      overviewTrafficHistory.syncSession(null, null);
    });
  }

  bool get _isDashboardActive {
    return ref.read(currentPageLabelProvider) == PageLabel.dashboard;
  }

  static bool _shouldRun(DateTime now, DateTime? lastAt, Duration interval) {
    return lastAt == null || now.difference(lastAt) >= interval;
  }

  SetupParams _setupParamsFor(Profile? profile) {
    final selectedMap = profile?.selectedMap ?? const <String, String>{};
    final testUrl = ref.read(
      appSettingProvider.select((state) => state.testUrl),
    );
    return SetupParams(selectedMap: selectedMap, testUrl: testUrl);
  }

  SetupParams get _setupParams =>
      _setupParamsFor(ref.read(currentProfileProvider));

  Future<SetupConfigOutcome?> fullSetup() async {
    if (!ref.read(initProvider)) return null;
    ref.read(delayDataSourceProvider.notifier).value = {};
    final applied = await _applyProfileOutcome(force: true);
    if (applied == SetupConfigOutcome.superseded) return applied;
    ref.read(logsProvider.notifier).value = FixedList(500);
    ref.read(requestsProvider.notifier).value = FixedList(500);
    return applied;
  }

  Future<bool> _handleStart(int? stopEpoch) async {
    if (!ref.read(suspendProvider)) {
      final started = system.isAndroid
          ? await service?.start(expectedStopEpoch: stopEpoch) ?? false
          : await coreController.startListener();
      StartupTrace.mark(
        'vpn_listener_start',
        extras: {'success': started, 'source': 'setup_action'},
      );
      StartupTrace.mark('startListener');
      if (!started) {
        if (system.isAndroid) return false;
        startTime = null;
        ref.read(runTimeProvider.notifier).value = null;
        ref.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
        ref.read(realTunEnableProvider.notifier).value = false;
        return false;
      }
    }
    return true;
  }

  /// Full chain: fetch snapshot, update speed (1s), chart (2s), total (5s), runtime (5s).
  Future<void> _updateUiStats() async {
    // Off the dashboard the timer itself runs at the runtime cadence.
    if (!_isDashboardActive) {
      ref.read(commonActionProvider.notifier).updateRunTime();
      _lastRuntimeUpdateAt = DateTime.now();
      return;
    }
    if (_uiStatsRequest != null) return;
    final request = _uiStatsRequest = Object();
    final statsIntent = _lifecycle.generation;
    final statsStartTime = startTime;
    final chartGeneration = overviewTrafficHistory.generation;
    try {
      final now = DateTime.now();

      // Fetch snapshot once per tick (FFI call)
      final onlyStatisticsProxy = ref.read(
        appSettingProvider.select((state) => state.onlyStatisticsProxy),
      );
      final snapshot = await ref.read(dashboardTrafficReaderProvider)(
        onlyStatisticsProxy,
      );
      if (!ref.mounted ||
          _uiStatsRequest != request ||
          !_lifecycle.isCurrent(statsIntent) ||
          startTime != statsStartTime ||
          !_shouldUiStatsTimerRun ||
          !_isDashboardActive ||
          chartGeneration != overviewTrafficHistory.generation) {
        return;
      }
      // Runtime is independent of traffic availability.
      if (_shouldRun(now, _lastRuntimeUpdateAt, _runtimeUpdateInterval)) {
        ref.read(commonActionProvider.notifier).updateRunTime();
        _lastRuntimeUpdateAt = now;
      }
      if (snapshot == null) return;
      StartupTrace.mark(
        'ui_stats_traffic_snapshot',
        extras: {'page': ref.read(currentPageLabelProvider).name},
      );

      // 1. Speed text: every tick (1s) — lightweight ValueNotifier, no Provider rebuild
      currentSpeedNotifier.value = snapshot.traffic;
      if (_isDashboardActive) {
        overviewTrafficHistory.append(chartGeneration, snapshot.traffic);
        if (statsStartTime != null && _sessionState == 'RUNNING') {
          unawaited(dashboardRecorder.observe(
            onlyProxy: onlyStatisticsProxy,
            start: statsStartTime,
            now: now,
            up: snapshot.totalTraffic.up.toInt(),
            down: snapshot.totalTraffic.down.toInt(),
          ));
        }
      }

      // 2. Chart points: throttle to 2s
      if (_shouldRun(now, _lastChartUpdateAt, _chartUpdateInterval)) {
        ref.read(trafficsProvider.notifier).addTraffic(snapshot.traffic);
        _lastChartUpdateAt = now;
      }

      // 3. An early first reading does not shift the scheduled 5s cadence.
      final scheduled = _shouldRun(
        now,
        _lastTotalTrafficUpdateAt,
        _totalTrafficUpdateInterval,
      );
      final currentTotal = ref.read(totalTrafficProvider);
      final publish = _overviewTiming.shouldPublish(
        scheduled: scheduled,
        current: currentTotal,
        next: snapshot.totalTraffic,
      );
      if (publish) {
        ref.read(overviewTotalScopeProvider.notifier).publish(
          snapshot.totalTraffic,
          onlyProxy: onlyStatisticsProxy,
        );
      }
      if (publish && scheduled) _lastTotalTrafficUpdateAt = now;

    } catch (e) {
      commonPrint.log('update ui stats failed: $e', logLevel: LogLevel.warning);
    } finally {
      if (_uiStatsRequest == request) _uiStatsRequest = null;
    }
  }

  void _startUiStatsTimer() {
    _updateTimer?.cancel();
    final interval = _isDashboardActive ? _tickInterval : _runtimeUpdateInterval;
    _updateTimer = Timer.periodic(interval, (_) {
      StartupTrace.mark(
        'ui_stats_tick',
        extras: {'page': ref.read(currentPageLabelProvider).name},
      );
      unawaited(_updateUiStats());
    });
  }

  void _restartUiStatsTimerIfNeeded() {
    if (_updateTimer == null) return;
    if (!_shouldUiStatsTimerRun) {
      reconcileUiStatsTimerIfNeeded();
      return;
    }
    _startUiStatsTimer();
  }

  bool get _shouldUiStatsTimerRun => shouldRunUiStatsTimer(
    appForeground: ref.read(appForegroundProvider),
    sessionRunning: isStart,
    smartPaused: ref.read(isSmartStoppedProvider),
  );

  /// Converges the UI-only stats timer from foreground and session truth.
  /// Repeated calls are no-ops once the timer already matches the desired state.
  void reconcileUiStatsTimerIfNeeded() {
    final generation = overviewTrafficHistory.generation;
    overviewTrafficHistory.syncSession(
      ref.read(isSmartStoppedProvider) ? null : startTime,
      _nativeSession['sessionId'],
    );
    if (generation != overviewTrafficHistory.generation) {
      _resetOverviewTiming();
    }
    switch (uiStatsTimerEffect(
      shouldRun: _shouldUiStatsTimerRun,
      isTimerActive: _updateTimer != null,
    )) {
      case UiStatsTimerEffect.none:
        return;
      case UiStatsTimerEffect.start:
        StartupTrace.mark('ui_stats_timer_started');
        unawaited(_updateUiStats());
        _startUiStatsTimer();
      case UiStatsTimerEffect.stop:
        _cancelUiStatsTimer();
    }
  }

  void _resetOverviewTiming() {
    // A late completion from before pause/background must neither publish
    // nor block or unlock the immediate refresh on return.
    _uiStatsRequest = null;
    _lastTotalTrafficUpdateAt = null;
    _overviewTiming.reset(
      background: isStart && !ref.read(appForegroundProvider),
    );
  }

  /// Stops the UI-only timer without resetting session, traffic, or Core state.
  void _cancelUiStatsTimer() {
    if (_updateTimer != null) {
      StartupTrace.mark('ui_stats_timer_stopped');
    }
    _updateTimer?.cancel();
    _updateTimer = null;
    _resetOverviewTiming();
    _lastChartUpdateAt = null;
    _lastTotalTrafficUpdateAt = null;
    _lastRuntimeUpdateAt = null;
  }

  /// Compatibility semantic entry point. Foreground remains a mandatory gate.
  void resumeUiStatsTimerIfNeeded() {
    reconcileUiStatsTimerIfNeeded();
  }

  int _snapshotRead = 0;
  final _lifecycle = LifecycleIntent();

  int get lifecycleGeneration => _lifecycle.generation;
  bool isCurrentLifecycle(int generation) => _lifecycle.isCurrent(generation);

  Future<bool> _updateStartTime() async {
    final read = ++_snapshotRead;
    final intent = _lifecycle.generation;
    StartupTrace.mark('vpn_flutter_sync_begin', extras: {'source': 'app_init'});
    final observedStartTime = await service?.getRunTime();
    if (StartupTrace.enabled || system.isAndroid) {
      final observedSession = await service?.getSessionSnapshot() ?? const {};
      if (read != _snapshotRead || !_lifecycle.isCurrent(intent)) return false;
      final observedState = observedSession['state'];
      if (observedState is String) {
        _nativeSession = observedSession;
        resourceNativeSession.value = observedSession;
        if (observedState == 'STOPPED' || observedState == 'PAUSED') {
          unawaited(dashboardRecorder.flush(stopped: observedState == 'STOPPED'));
        }
        if (observedState == 'RUNNING') {
          final startedAt = observedSession['startedAt'];
          startTime =
              (startedAt is int && startedAt > 0
                  ? DateTime.fromMillisecondsSinceEpoch(startedAt)
                  : observedStartTime);
        } else if (observedState == 'PAUSED' || observedState == 'STOPPED') {
          startTime = null;
        }
      }
      StartupTrace.mark(
        'vpn_snapshot',
        extras: {
          'layer': 'flutter',
          'session_id': _nativeSession['sessionId'] ?? 0,
          'state': _nativeSession['state'] ?? 'UNKNOWN',
          'started_at': _nativeSession['startedAt'] ?? 0,
          'smart_paused': _nativeSession['smartPaused'] ?? false,
          'flutter_is_start': startTime != null,
        },
      );
    } else {
      startTime = observedStartTime;
    }
    StartupTrace.mark(
      'vpn_flutter_sync_end',
      extras: {
        'state': _sessionState ?? 'UNKNOWN',
        'flutter_is_start': startTime != null,
      },
    );
    return true;
  }

  Map<String, dynamic> _nativeSession = const {};

  String? get _sessionState {
    final value = _nativeSession['state'];
    return value is String ? value : null;
  }

  void _cancelPendingReconcile() {
    _pendingReconcileTimer?.cancel();
    _pendingReconcileTimer = null;
    _pendingReconcileGeneration++;
  }

  void _schedulePendingReconcile({
    required int intent,
    int attempt = 0,
    bool ensureCoreOnTerminal = false,
  }) {
    if (attempt >= _maxPendingReconcileAttempts) return;
    _pendingReconcileTimer?.cancel();
    final generation = ++_pendingReconcileGeneration;
    _pendingReconcileTimer = Timer(const Duration(milliseconds: 400), () async {
      _pendingReconcileTimer = null;
      if (!ref.mounted ||
          generation != _pendingReconcileGeneration ||
          !_lifecycle.isCurrent(intent)) {
        return;
      }
      await reconcileNativeSession(
        pendingAttempt: attempt + 1,
        ensureCoreOnTerminal: ensureCoreOnTerminal,
      );
    });
  }

  /// Reconcile Flutter's visible state from the authoritative native session
  /// without issuing another VPN lifecycle command.
  Future<void> reconcileNativeSession({
    int pendingAttempt = 0,
    bool ensureCoreOnTerminal = false,
  }) async {
    if (!system.isAndroid) return;
    final intent = _lifecycle.generation;
    if (!await _updateStartTime()) return;
    switch (nativeSessionUiStateFor(_sessionState)) {
      case NativeSessionUiState.running:
        _cancelPendingReconcile();
        ref.read(isSmartStoppedProvider.notifier).set(false);
        if (startTime != null) {
          ref.read(commonActionProvider.notifier).updateRunTime();
        }
        if (ensureCoreOnTerminal || pendingAttempt > 0) {
          unawaited(
            ref
                .read(coreActionProvider.notifier)
                .initCore()
                .catchError((Object e, StackTrace _) {
                  commonPrint.log(
                    'reconcileNativeSession: initCore failed: $e',
                    logLevel: LogLevel.warning,
                  );
                }),
          );
        }
        break;
      case NativeSessionUiState.paused:
        _cancelPendingReconcile();
        startTime = null;
        ref.read(runTimeProvider.notifier).value = null;
        ref.read(isSmartStoppedProvider.notifier).set(true);
        if (ensureCoreOnTerminal) {
          unawaited(
            ref
                .read(coreActionProvider.notifier)
                .initCore()
                .catchError((Object e, StackTrace _) {
                  commonPrint.log(
                    'reconcileNativeSession: initCore failed on paused: $e',
                    logLevel: LogLevel.warning,
                  );
                }),
          );
        }
        break;
      case NativeSessionUiState.stopped:
        _cancelPendingReconcile();
        startTime = null;
        reconcileUiStatsTimerIfNeeded();
        convergeFullStopProviders(
          clearManualOverride: () =>
              ref.read(smartAutoStopManualOverrideProvider.notifier).clear(),
          clearSmartStopped: () =>
              ref.read(isSmartStoppedProvider.notifier).set(false),
        );
        ref.read(trafficsProvider.notifier).clear();
        ref.read(overviewTotalScopeProvider.notifier).publish(
          const Traffic(),
          onlyProxy: null,
        );
        ref.read(runTimeProvider.notifier).value = null;
        ref.read(checkIpNumProvider.notifier).add();
        break;
      case NativeSessionUiState.pending:
        if (_sessionState == 'STOPPING') {
          _cancelUiStatsTimer();
        }
        if (_sessionState == 'STARTING' || _sessionState == 'STOPPING') {
          _schedulePendingReconcile(
            intent: intent,
            attempt: pendingAttempt,
            ensureCoreOnTerminal: ensureCoreOnTerminal,
          );
        }
        break;
    }
    if (_sessionState != 'STOPPING') {
      reconcileUiStatsTimerIfNeeded();
    }
  }

  Future<bool> handleStop() async {
    final stopped = await coreController.stopListener();
    StartupTrace.mark(
      'vpn_listener_stop',
      extras: {'success': stopped, 'source': 'setup_action'},
    );
    if (system.isAndroid) {
      await reconcileNativeSession();
      if (_sessionState == 'STOPPING') {
        return false;
      }
      if (_sessionState != 'STOPPED') {
        // Keep/restore the visible running state when native did not confirm
        // teardown. A failed command must not render a fake disconnection.
        resumeUiStatsTimerIfNeeded();
        return false;
      }
    } else if (!stopped) {
      return false;
    } else {
      startTime = null;
      reconcileUiStatsTimerIfNeeded();
    }
    return true;
  }

  /// Local-only stop for smart auto stop: cancel timer, stop listener,
  /// clear runTime in UI — but do NOT reset traffic or call native stopService.
  Future handleSmartStopLocal() async {
    if (system.isAndroid) {
      await reconcileNativeSession();
      return;
    }
    StartupTrace.mark('smart_stop_begin', extras: {'layer': 'flutter_local'});
    startTime = null;
    reconcileUiStatsTimerIfNeeded();
    final stopped = await coreController.stopCoreListenerOnly();
    StartupTrace.mark(
      'vpn_listener_stop',
      extras: {'success': stopped, 'source': 'smart_stop'},
    );
    ref.read(runTimeProvider.notifier).value = null;
    StartupTrace.mark(
      'smart_stop_complete',
      extras: {'layer': 'flutter_local', 'flutter_is_start': false},
    );
  }

  /// Local-only resume for smart auto stop: restore startTime, restart
  /// runtime/traffic timer, resume core listener.
  Future handleSmartResumeLocal(DateTime nativeStartTime) async {
    if (system.isAndroid) {
      await reconcileNativeSession();
      return;
    }
    StartupTrace.mark(
      'smart_resume_begin',
      extras: {
        'layer': 'flutter_local',
        'started_at': nativeStartTime.millisecondsSinceEpoch,
      },
    );
    startTime = nativeStartTime;
    ref.read(runTimeProvider.notifier).value =
        nativeStartTime.millisecondsSinceEpoch;
    reconcileUiStatsTimerIfNeeded();
    final suspend = ref.read(suspendProvider);
    var coreReady = suspend;
    if (!suspend) {
      coreReady = await ref.read(coreActionProvider.notifier).ensureCoreReady();
      if (!coreReady) {
        commonPrint.log(
          'smart-resume: core not ready, skip startListener',
          logLevel: LogLevel.warning,
        );
      }
    }
    if (shouldStartListenerAfterSmartResume(
      suspend: suspend,
      coreReady: coreReady,
    )) {
      final started = await coreController.startListener();
      StartupTrace.mark(
        'vpn_listener_start',
        extras: {'success': started, 'source': 'smart_resume'},
      );
    }
    reconcileUiStatsTimerIfNeeded();
    NetworkDiagnosticsRevision.bump(reason: 'smart_resume');
    StartupTrace.mark(
      'smart_resume_complete',
      extras: {'layer': 'flutter_local', 'flutter_is_start': true},
    );
  }

  Future<void> initStatus() async {
    final initIntent = _lifecycle.generation;
    if (!globalState.needInitStatus) {
      commonPrint.log('init status cancel');
      return;
    }
    commonPrint.log('init status');
    StartupTrace.mark('initStatus.begin');
    final initStopEpoch = system.isAndroid ? await service?.stopEpoch() : null;
    if (system.isAndroid) {
      if (initStopEpoch == null || !_lifecycle.isCurrent(initIntent)) return;
      if (!await _updateStartTime()) return;
      StartupTrace.mark('updateStartTime');
    }
    final sessionState = _sessionState;
    if (sessionState == 'STARTING' || sessionState == 'STOPPING') {
      globalState.needInitStatus = false;
      try {
        await ref
            .read(coreActionProvider.notifier)
            .connectCore(minDelay: Duration.zero);
      } catch (e) {
        commonPrint.log(
          'initStatus: connectCore failed during $sessionState: $e',
          logLevel: LogLevel.warning,
        );
      }
      await reconcileNativeSession(ensureCoreOnTerminal: true);
      return;
    }
    final shouldFullSetup = shouldFullSetupOnInit(
      isRunning: isStart || sessionRequiresFullSetup(sessionState),
      autoRun: sessionState != 'PAUSED' && ref.read(appSettingProvider).autoRun,
    );
    if (shouldFullSetup) {
      final coreAction = ref.read(coreActionProvider.notifier);
      final connected = await coreAction.connectCore(
        minDelay: shouldSkipConnectMinDelay(sessionState)
            ? Duration.zero
            : const Duration(milliseconds: 300),
      );
      StartupTrace.mark('connectCore');
      if (!connected) {
        startTime = null;
        ref.read(runTimeProvider.notifier).value = null;
        StartupTrace.mark('core_connect_failed');
        return;
      }
      await coreAction.initCore(
        deferGroupSetup: shouldDeferInitCoreGroups(sessionState),
      );
      StartupTrace.mark('initCore');
      final coreReady =
          coreController.isCompleted && await coreController.isInit;
      if (coreReady) {
        StartupTrace.mark('core_ready');
      } else {
        StartupTrace.mark('core_init_failed');
      }
      if (!_lifecycle.isCurrent(initIntent)) return;
      await updateStatus(true, isInit: true, expectedStopEpoch: initStopEpoch);
    } else {
      globalState.needInitStatus = false;
      ref.read(runTimeProvider.notifier).value = null;
      if (shouldRestoreSmartPaused(
        sessionState,
        smartPaused: _nativeSession['smartPaused'] == true,
      )) {
        ref.read(isSmartStoppedProvider.notifier).set(true);
        StartupTrace.mark('smart_paused_restored');
      }
      if (shouldAttachCoreWithoutVpnSetup(sessionState)) {
        final coreAction = ref.read(coreActionProvider.notifier);
        final connected = await coreAction.connectCore(minDelay: Duration.zero);
        if (connected) {
          final coreReady = await coreAction.ensureCoreReady();
          if (coreReady) {
            // A native PAUSED session proves that Core is attachable, but not
            // which Flutter Profile lifetime owns its current config. A
            // display-only setup is the authoritative reattachment boundary;
            // it keeps TUN paused while activating the selected Profile.
            final outcome = await _applyProfileForDisplayOutcome();
            if (outcome.mayContinueStart) {
              StartupTrace.mark('paused_core_attached');
            }
          }
        } else {
          ref.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
        }
      } else {
        ref.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
      }
      commonPrint.log('init status skip full setup');
      StartupTrace.mark('core_skipped');
    }
  }

  Future<void> updateStatus(
    bool isStart, {
    bool isInit = false,
    int? expectedStopEpoch,
  }) async {
    _cancelPendingReconcile();
    // A delayed tile Start must not supersede a newer Dart intent.
    if (expectedStopEpoch != null) {
      final previous = _lifecycle.generation;
      final current = await service?.stopEpoch();
      if (current != expectedStopEpoch || !_lifecycle.isCurrent(previous)) {
        return;
      }
    }
    final intent = isInit ? _lifecycle.generation : _lifecycle.begin();
    if (!isStart) {
      _runtimeConfigCommitOwner.beginRequest();
      // Stop bypasses the preparation queue: it must cancel a pending native
      // permission request without waiting for that request to finish.
      await handleStop();
      return;
    }
    // Fence preparation before attaching or joining the profile queue.
    final stopEpoch = expectedStopEpoch ?? await service?.stopEpoch();
    if ((system.isAndroid && stopEpoch == null) ||
        !_lifecycle.isCurrent(intent)) {
      return;
    }
    if (!isInit) await globalState.attach();
    if (!_lifecycle.isCurrent(intent)) return;
    await _lifecycle.commit(
      intent,
      () => _updateStatusOwned(
        isStart,
        isInit: isInit,
        intent: intent,
        stopEpoch: stopEpoch,
      ),
    );
  }

  Future<void> _updateStatusOwned(bool isStart, {
    required bool isInit, required int intent,
    required int? stopEpoch,
  }) async {
    StartupTrace.mark(
      'vpn_action_requested',
      extras: {
        'action': isStart ? 'start' : 'stop',
        'source': isInit ? 'app_init' : 'flutter_ui',
        'flutter_is_start': ref.read(isStartProvider),
      },
    );
    if (isStart) {
      _activeStartRequests++;
      try {
      if (!isInit) {
        if (system.isAndroid &&
            shouldClearTaskRemovalStop(isStart: isStart, isInit: isInit)) {
          await service?.clearTaskRemovalStop();
        }
        final coreAction = ref.read(coreActionProvider.notifier);
        if (!await coreAction.connectCore()) return;
        if (!await coreAction.ensureCoreReady()) return;
        if (!_lifecycle.isCurrent(intent) || !ref.read(initProvider)) return;
      } else {
        globalState.needInitStatus = false;
      }

      final policy = vpnStartPolicy(isInit: isInit);
      try {
        var started = true;
        final outcome = await _applyProfileOutcome(
          force: true,
          silence: policy.silence,
          allowProfileFallback: !isInit,
          preloadInvoke: () async {
            if (!_lifecycle.isCurrent(intent)) return;
            started = await _handleStart(stopEpoch);
          },
        );

        if (!_lifecycle.isCurrent(intent) ||
            outcome == SetupConfigOutcome.superseded) {
          return;
        }
        if (!started || !outcome.mayContinueStart) {
          if (system.isAndroid) {
            await reconcileNativeSession();
            return;
          }
          if (policy.stopOnFailure) {
            final stopped = await handleStop();
            if (!stopped) return;
          }
          startTime = null;
          ref.read(runTimeProvider.notifier).value = null;
          return;
        }

        if (system.isAndroid) {
          await reconcileNativeSession();
          return;
        }
        startTime ??= DateTime.now();
        if (policy.seedRunTimeAtZero) {
          ref.read(runTimeProvider.notifier).value = 0;
        }
        ref.read(commonActionProvider.notifier).updateRunTime();
      } catch (_) {
        if (!_lifecycle.isCurrent(intent)) return;
        if (system.isAndroid) {
          await reconcileNativeSession();
          rethrow;
        }
        if (!isInit) {
          try {
            await handleStop();
          } catch (_) {
            if (system.isAndroid) await reconcileNativeSession();
          }
          rethrow;
        }
        if (system.isAndroid) {
          await reconcileNativeSession();
          return;
        }
        startTime = null;
        ref.read(runTimeProvider.notifier).value = null;
      }
      } finally {
        _activeStartRequests--;
      }
    } else {
      // Clear smart auto stop manual override when user stops proxy.
      // This ensures the next start on a trusted network auto-stops again.
      final stopped = await handleStop();
      if (!stopped) return;
      convergeFullStopProviders(
        clearManualOverride: () =>
            ref.read(smartAutoStopManualOverrideProvider.notifier).clear(),
        clearSmartStopped: () =>
            ref.read(isSmartStoppedProvider.notifier).set(false),
      );
      if (!system.isAndroid) coreController.resetTraffic();
      ref.read(trafficsProvider.notifier).clear();
      ref.read(overviewTotalScopeProvider.notifier).publish(
        const Traffic(),
        onlyProxy: null,
      );
      ref.read(runTimeProvider.notifier).value = null;
      ref.read(checkIpNumProvider.notifier).add();
    }
  }

  void tryCheckIp() {
    final shouldRetry = ref.read(
      networkDetectionProvider.select(
        (state) =>
            state.hasChecked &&
            state.ipInfo == null &&
            state.isLoading == false,
      ),
    );
    if (!shouldRetry) return;
    ref.read(checkIpNumProvider.notifier).add();
  }

  void applyProfileDebounce({
    bool silence = false,
    bool force = false,
    void Function(Profile?, DiagnosticEvent)? onSourceApplied,
  }) {
    debouncer.call(FunctionTag.applyProfile, (silence, force) {
      _applyProfileOutcome(
        silence: silence,
        force: force,
        onSourceApplied: onSourceApplied,
        syncStoppedArchive: true,
      );
    }, args: [silence, force]);
  }

  int _modeRequest = 0;

  Future<void> changeMode(Mode mode) async {
    final request = ++_modeRequest;
    final id = ref.read(currentProfileProvider)?.id;
    String? inherited = defaultClashConfig.mode.name;
    if (id != null) {
      // With an explicit mode the dashboard may not be watching the preview.
      // Keep it alive only for this read, never use a different profile's mode.
      final hold = ref.listen(effectiveConfigProvider, (_, _) {});
      try {
        final state = hold.read();
        final config = state.isLoading
            ? await ref.read(effectiveConfigProvider.future)
            : state.asData?.value;
        final owner = config?.scopeKey;
        final field = config?.field<String>(const ['mode']);
        inherited = config == null || (owner != null && !owner.startsWith('$id:'))
            ? null
            : (field?.sourceValue ?? field?.appDefaultValue)?.toLowerCase();
      } catch (_) {
        // Keep an explicit choice when the baseline cannot be established.
        inherited = null;
      } finally {
        hold.close();
      }
      if (!ref.mounted || request != _modeRequest || ref.read(currentProfileProvider)?.id != id) return;
    }
    var edits = ref.read(configOverridesProvider);
    if (id != null && edits.profiles.keys.any((key) => key.startsWith('$id:'))) {
      try {
        final scope = ref.read(activeOverrideScopeProvider) ?? await ref.read(overrideScopeProvider.future);
        if (!ref.mounted || request != _modeRequest || ref.read(currentProfileProvider)?.id != id) return;
        edits = ref.read(configOverridesProvider);
        if (scope != null && scope.startsWith('$id:')) {
          edits = edits.withoutYamlPatchPath(scope, const ['mode']).clearField('mode', scope: scope);
        }
      } catch (_) {
        if (ref.mounted && request == _modeRequest) {
          final context = globalState.navigatorKey.currentContext;
          final localeCode = context != null && context.mounted
              ? Localizations.maybeLocaleOf(context)?.languageCode
              : null;
          final zh = (localeCode ?? ref.read(appSettingProvider).locale ?? '')
              .toLowerCase()
              .startsWith('zh');
          showSettingsMessage(
            zh
                ? '无法切换模式，请检查当前订阅的高级覆写'
                : 'Unable to switch mode. Check advanced overrides for the current profile.',
          );
        }
        return;
      }
    }
    ref.read(configOverridesProvider.notifier).value = inherited == mode.name
        ? edits.clearField('mode')
        : edits.setField('mode', mode.name);
    if (mode == Mode.global) {
      ref
          .read(proxiesActionProvider.notifier)
          .updateCurrentGroupName(GroupName.GLOBAL.name);
    }
    ref.read(checkIpNumProvider.notifier).add();
  }

  void autoApplyProfile() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      applyProfile();
    });
  }

  Future<bool> applyProfile({
    bool silence = false,
    bool force = false,
    FutureOr<void> Function()? preloadInvoke,
  }) async {
    final outcome = await _applyProfileOutcome(
      silence: silence,
      force: force,
      preloadInvoke: preloadInvoke,
      syncStoppedArchive: preloadInvoke == null,
    );
    return !outcome.isFailure;
  }

  Future<SetupConfigOutcome> _applyProfileOutcome({
    void Function(Profile?, DiagnosticEvent)? onSourceApplied,
    bool allowProfileFallback = false,
    bool silence = false,
    bool force = false,
    bool syncStoppedArchive = false,
    FutureOr<void> Function()? preloadInvoke,
  }) async {
    final proxiesAction = ref.read(proxiesActionProvider.notifier);
    final runtimeIdentity = proxiesAction.captureRuntimeProfileIdentity();
    final outcome = await _setupConfig(
      onSourceApplied: onSourceApplied,
      force: force,
      silence: silence,
      allowProfileFallback: allowProfileFallback,
      syncStoppedArchive: syncStoppedArchive,
      preloadInvoke: preloadInvoke,
      onUpdated: (context) async {
        final targetProfileId = context.targetProfileId;
        if (targetProfileId == null ||
            runtimeIdentity == null ||
            runtimeIdentity.profileId != targetProfileId ||
            !proxiesAction.isRuntimeIdentityActive(runtimeIdentity)) {
          return;
        }
        await proxiesAction.updateGroups(commitContext: context);
        if (!proxiesAction.isRuntimeIdentityActive(runtimeIdentity)) return;
        StartupTrace.mark('applyProfile.groups');
        final published = await proxiesAction._reloadProviderCards(runtimeIdentity);
        if (published) StartupTrace.mark('syncProviders');
      },
    );
    StartupTrace.mark(
      'runtime_config_commit_released',
      extras: {
        'profileId': runtimeIdentity?.profileId,
        'epoch': runtimeIdentity?.epoch,
        'outcome': outcome.name,
      },
    );
    if (runtimeIdentity != null &&
        setupOutcomeConfirmsRuntimeActivation(outcome) &&
        proxiesAction.isRuntimeIdentityActive(runtimeIdentity)) {
      proxiesAction.schedulePostActivationPreheat(runtimeIdentity);
    }
    return outcome;
  }

  /// Settings reuse the profile commit gate. A candidate and its rollback
  /// never race another profile's write to the shared runtime file.
  Future<void> applySettingsSnapshot({
    required Config candidate,
    required SettingsApplyKind kind,
    required bool Function() isLatest,
  }) async {
    final lifecycle = lifecycleGeneration;
    final profileId = candidate.currentProfileId;
    final proxies = ref.read(proxiesActionProvider.notifier);
    final identity = proxies.captureRuntimeProfileIdentity();
    if (profileId == null || identity == null || identity.profileId != profileId) {
      throw const SettingsApplyCancelled();
    }
    bool active() => proxies.isRuntimeIdentityCurrent(identity) &&
        isCurrentLifecycle(lifecycle) &&
        !ref.read(isSmartStoppedProvider);
    if (!active() || !isLatest() || !ref.read(isStartProvider)) {
      throw const SettingsApplyCancelled();
    }
    final generation = captureSettingsGeneration(
      _runtimeConfigCommitOwner,
      settingsRuntimeRecord.value,
      profileId,
      activated: proxies.isRuntimeIdentityActive(identity),
    );
    final channel = service;
    final initial = await channel?.freshSettingsFence();
    if (channel == null || initial == null || initial.state != 'RUNNING') {
      throw const SettingsApplyCancelled();
    }
    final savedRevision = settingsSavedEditRevision;
    final profileOwner = await captureProfileOwner(
      await appPath.homeDirPath,
      profileId,
    );
    final setupState = await ref.read(setupStateProvider(profileId).future);
    final routes = settingsRouteAddresses(candidate);
    for (final route in routes) {
      final error = validateRouteCidr(route);
      if (error != null) throw SettingsApplyFailure(error);
    }
    final materialized = await getProfile(
      setupState: setupState,
      patchConfig: candidate.patchClashConfig.copyWith.tun(enable: false),
      settingsSnapshot: candidate,
      runtimeDocument: true,
    );
    final validation = await coreController.validateConfigWithData(materialized.a);
    if (!active() || !isLatest() || !ref.read(isStartProvider)) {
      throw const SettingsApplyCancelled();
    }
    if (validation.isNotEmpty) throw SettingsApplyFailure(validation);
    final result = await _runtimeConfigCommitOwner.commit(
      generation: generation,
      transaction: (_) async {
        final previous = settingsRuntimeRecord.value;
        if (previous != null && previous.config.currentProfileId != profileId) {
          throw const SettingsApplyCancelled();
        }
        final configFile = File(await appPath.configFilePath);
        if (!active() || !isLatest() || !ref.read(isStartProvider)) {
          throw const SettingsApplyCancelled();
        }
        var providersReplaced = false;
        try {
          await commitRunningSettings(
            channel: channel,
            initial: initial,
            previous: previous,
            profileOwner: profileOwner,
            kind: kind,
            candidate: candidate,
            materialized: materialized.a,
            configFile: configFile,
            setupData: jsonEncode(_setupParams),
            syncData: (config) => jsonEncode(
              ref.read(sharedStateProvider).copyWith(
                vpnOptions: settingsVpnOptions(
                  config,
                  document: identical(config, candidate) ? materialized.a : previous?.yaml,
                ),
              ),
            ),
            active: () => active() && ref.read(isStartProvider),
            invalidateDigest: () => globalState.lastConfigMd5 = null,
            invalidateBaseline: () => settingsRuntimeRecord.value = null,
            replacedProviders: () => providersReplaced = true,
            acknowledge: (config, yaml, revision) {
              globalState.lastConfigMd5 = yaml.toMd5();
              settingsRuntimeRecord.value = SettingsRuntimeRecord(
                config,
                yaml,
                configRevision: revision,
                profileOwner: profileOwner,
                savedEditRevision: identical(config, candidate)
                    ? savedRevision
                    : previous?.savedEditRevision ?? 0,
              );
            },
          );
          ref.read(checkIpNumProvider.notifier).add();
          NetworkDiagnosticsRevision.bump(reason: 'settings_applied');
          if (previous == null && active()) {
            await proxies.activateRuntimeIdentity(identity);
          }
        } catch (_) {
          await reconcileNativeSession();
          rethrow;
        } finally {
          if (providersReplaced && active()) {
            final proxies = ref.read(proxiesActionProvider.notifier);
            final identity = proxies.captureRuntimeProfileIdentity();
            if (identity != null && identity.profileId == profileId) {
              await proxies._reloadProviderCards(identity);
            }
          }
        }
      },
    );
    if (result == RuntimeConfigCommitOutcome.superseded) {
      throw const SettingsApplyCancelled();
    }
  }

  Future<void> applyProfileForDisplay({bool silence = true}) async {
    await _applyProfileForDisplayOutcome(silence: silence);
  }

  Future<SetupConfigOutcome> applyProfileForReadiness({bool silence = true}) {
    return _applyProfileForDisplayOutcome(silence: silence);
  }

  Future<bool> syncStoppedProfile({required int profileId}) async {
    if (ref.read(isStartProvider) ||
        ref.read(isSmartStoppedProvider) ||
        _activeStartRequests > 0 ||
        ref.read(currentProfileIdProvider) != profileId) {
      return false;
    }
    if (!coreController.isCompleted ||
        ref.read(coreStatusProvider) != CoreStatus.connected) {
      return false;
    }
    final lifecycle = lifecycleGeneration;
    if (system.isAndroid) {
      final remote = await service?.freshSettingsFence();
      if (!ref.mounted ||
          !isCurrentLifecycle(lifecycle) ||
          remote?.state != 'STOPPED' ||
          _activeStartRequests > 0 ||
          ref.read(isStartProvider) ||
          ref.read(isSmartStoppedProvider) ||
          ref.read(currentProfileIdProvider) != profileId) {
        return false;
      }
    }
    final outcome = await _setupConfig(
      force: _pendingStoppedSyncProfileId == profileId,
      silence: true,
      requestAdmin: false,
      syncStoppedArchive: true,
      stoppedOnly: true,
    );
    return outcome == SetupConfigOutcome.applied ||
        outcome == SetupConfigOutcome.unchanged;
  }

  Future<void> refreshStoppedDocument({required int profileId}) async {
    if (ref.read(isStartProvider) ||
        ref.read(isSmartStoppedProvider) ||
        _activeStartRequests > 0 ||
        ref.read(currentProfileIdProvider) != profileId) {
      return;
    }
    _pendingStoppedSyncProfileId = profileId;
    final profile = ref.read(profilesProvider).getProfile(profileId);
    if (profile == null || !await profile.sourceExists) return;
    if (!ref.mounted ||
        ref.read(isStartProvider) ||
        ref.read(isSmartStoppedProvider) ||
        _activeStartRequests > 0 ||
        ref.read(currentProfileIdProvider) != profileId) {
      return;
    }
    final settingsSnapshot = ref.read(configProvider);
    final setupState = await ref.read(setupStateProvider(profileId).future);
    if (!ref.mounted ||
        ref.read(isStartProvider) ||
        ref.read(isSmartStoppedProvider) ||
        _activeStartRequests > 0 ||
        ref.read(currentProfileIdProvider) != profileId) {
      return;
    }
    final materialized = await getProfile(
      setupState: setupState,
      patchConfig: settingsSnapshot.patchClashConfig.copyWith.tun(enable: false),
      settingsSnapshot: settingsSnapshot,
      preview: true,
      runtimeDocument: true,
    );
    if (!ref.mounted ||
        ref.read(isStartProvider) ||
        ref.read(isSmartStoppedProvider) ||
        _activeStartRequests > 0 ||
        ref.read(currentProfileIdProvider) != profileId) {
      return;
    }
    final yamlString = materialized.a;
    if (yamlString.isEmpty) return;
    if (!coreController.isCompleted &&
        settingsRuntimeRecord.value?.config.currentProfileId == profileId) {
      settingsRuntimeRecord.value = null;
    }
    final shared = ref.read(sharedStateProvider);
    final options = settingsVpnOptions(settingsSnapshot, document: yamlString);
    final resolved = shared.copyWith(vpnOptions: options);
    stoppedRuntimeDocument.update(profileId, yamlString);
    if (system.isAndroid) {
      if (shared.vpnOptions != options) {
        await service?.syncState(resolved.needSyncSharedState);
      }
      await preferences.saveShareState(resolved);
    }
  }

  Future<SetupConfigOutcome> _applyProfileForDisplayOutcome({
    bool silence = true,
    RuntimeConfigPostUpdateContext? inheritedContext,
  }) async {
    final proxiesAction = ref.read(proxiesActionProvider.notifier);
    final runtimeIdentity = proxiesAction.captureRuntimeProfileIdentity();
    final patchConfig = ref
        .read(patchClashConfigProvider)
        .copyWith
        .tun(enable: false);
    final outcome = await _setupConfig(
      force: true,
      silence: silence,
      patchConfigOverride: patchConfig,
      requestAdmin: false,
      inheritedContext: inheritedContext,
    );
    if (inheritedContext == null) {
      StartupTrace.mark(
        'runtime_config_commit_released',
        extras: {
          'profileId': runtimeIdentity?.profileId,
          'epoch': runtimeIdentity?.epoch,
          'outcome': outcome.name,
          'displayOnly': true,
        },
      );
      if (runtimeIdentity != null &&
          setupOutcomeConfirmsRuntimeActivation(outcome) &&
          proxiesAction.isRuntimeIdentityActive(runtimeIdentity)) {
        proxiesAction.schedulePostActivationPreheat(runtimeIdentity);
      }
    }
    return outcome;
  }

  Future<VM2<String, String>> getProfile({
    required SetupState setupState,
    required PatchClashConfig patchConfig,
    Config? settingsSnapshot,
    void Function(EffectiveConfig)? onEffective,
    bool preview = false,
    bool runtimeDocument = false,
    String? unownedPreviewScope,
  }) async {
    final profileId = setupState.profileId;
    if (profileId == null) return const VM2('', '');
    final Config settings = settingsSnapshot ?? ref.read(configProvider);
    final defaultUA = globalState.packageInfo.ua;
    final routeMode = settings.networkProps.routeMode;
    final scriptContent = await setupState.script?.content;
    final usesScript = scriptContent?.trim().isNotEmpty == true;
    final isLegacyCustom = setupState.overwriteType == OverwriteType.custom;
    final List<Rule> addedRules = List<Rule>.of(setupState.addedRules);
    final List<ProxyGroup> proxyGroups = isLegacyCustom
        ? List<ProxyGroup>.of(setupState.proxyGroups)
        : const [];
    final List<Rule> rules = isLegacyCustom
        ? List<Rule>.of(setupState.rules)
        : const [];
    final realPatchConfig = patchConfig.copyWith(
      tun: patchConfig.tun.getRealTun(routeMode),
    );
    final home = await appPath.homeDirPath;
    final path = await appPath.getProfilePath(profileId.toString());
    // captureProfileOwner acquires the same gate, so never nest these reads.
    final expectedOwner = preview ? null : await captureProfileOwner(home, profileId);
    String? scope;
    // Hold the source gate across both reads. Send only the path over
    // Binder. Preview never creates a file, owner token or core session.
    final rawConfig = await profileSourceMutationOwner.readCommitted(profileId, () async {
      await requireSettledProfileSource(home, profileId);
      final owner = await readProfileOwner(home, profileId);
      if (!preview && owner != expectedOwner) {
        throw const SettingsApplyCancelled();
      }
      if (owner != null) scope = profileScopeKey(profileId, owner);
      Future<MihomoConfigMap> normalized() async {
        if (preview && !coreController.isCompleted) {
          return parseMihomoSourceConfig(await File(path).readAsString());
        }
        return coreController.getConfigAtPath(path);
      }

      Future<MihomoConfigMap> evaluate(MihomoConfigMap input) async =>
          scriptContent?.isNotEmpty == true
              ? await handleEvaluate(scriptContent!, input)
              : input;
      void report(Object error, StackTrace trace) {
        commonPrint.log(
          'source preservation failed for profileId=$profileId: ${error.runtimeType}',
          logLevel: LogLevel.warning,
        );
      }
      if (usesScript) {
        return resolveScriptSnapshotRuntimeBase(
          loadSnapshot: File(path).readAsBytes,
          normalizeSnapshot: (_) => normalized(),
          fallbackNormalized: () async => evaluate(await normalized()),
          mergeBase: profileBase,
          evaluateScript: evaluate,
          onPreservationFailure: report,
          onScriptApplyFailure: report,
        );
      }
      return resolveSnapshotRuntimeBase(
        loadSnapshot: File(path).readAsBytes,
        normalizeSnapshot: (_) => normalized(),
        fallbackNormalized: normalized,
        mergeBase: profileBase,
        onPreservationFailure: report,
      );
    });
    final directory = await appPath.profilesPath;
    final res = makeRealProfileTask(
      MakeRealProfileState(
        rules: rules,
        proxyGroups: proxyGroups,
        profilesPath: directory,
        profileId: profileId,
        rawConfig: rawConfig,
        realPatchConfig: realPatchConfig,
        appendSystemDns: settings.networkProps.appendSystemDns,
        addedRules: addedRules,
        defaultUA: defaultUA,
      ),
      overrides: settings.configOverrides,
      // A first local draft may be previewed before its owner is committed.
      scopeKey: scope ?? (preview ? unownedPreviewScope : null),
      onEffective: onEffective,
    );
    if (!runtimeDocument || !system.isAndroid) return res;
    final materialized = await res;
    final bound = bindHomeNetwork(materialized.a, scope, await readHomeSettings(home));
    return bound == materialized.a ? materialized : VM2(bound, bound.toMd5());
  }

  Future<String> getProfileWithId(int profileId) async {
    try {
      final setupState = await ref.read(setupStateProvider(profileId).future);
      final patchClashConfig = ref.read(patchClashConfigProvider);
      final res = await getProfile(
        setupState: setupState,
        patchConfig: patchClashConfig,
      );
      return res.a;
    } catch (e) {
      globalState.showNotifier(e.toString());
    }
    return '';
  }

  Future<Result<bool>> _requestAdmin(bool enableTun) async {
    final realTunEnable = ref.read(realTunEnableProvider);
    if (enableTun != realTunEnable && realTunEnable == false) {
      final code = await system.authorizeCore();
      switch (code) {
        case AuthorizeCode.success:
          await ref.read(coreActionProvider.notifier).restartCore();
          return Result.error('');
        case AuthorizeCode.none:
          break;
        case AuthorizeCode.error:
          enableTun = false;
          break;
      }
    }
    ref.read(realTunEnableProvider.notifier).value = enableTun;
    return Result.success(enableTun);
  }

  Future<SetupConfigOutcome> _setupConfig({
    void Function(Profile?, DiagnosticEvent)? onSourceApplied,
    bool allowProfileFallback = false,
    bool force = false,
    bool silence = false,
    bool syncStoppedArchive = false,
    bool stoppedOnly = false,
    FutureOr<void> Function()? preloadInvoke,
    FutureOr Function(RuntimeConfigPostUpdateContext context)? onUpdated,
    PatchClashConfig? patchConfigOverride,
    bool requestAdmin = true,
    RuntimeConfigPostUpdateContext? inheritedContext,
  }) async {
    final lifecycle = lifecycleGeneration;
    final isExternalRequest = inheritedContext == null;
    final requestGeneration =
        inheritedContext?.lease.generation ??
        _runtimeConfigCommitOwner.beginRequest();
    final frozenTargetProfile =
        inheritedContext?.targetProfile ?? ref.read(currentProfileProvider);
    final proxiesAction = ref.read(proxiesActionProvider.notifier);
    final frozenRuntimeIdentity =
        frozenTargetProfile?.id == ref.read(currentProfileIdProvider)
        ? proxiesAction.captureRuntimeProfileIdentity()
        : null;
    final operation = isExternalRequest
        ? BetaDiagnostics.begin(DiagnosticOperation.config)
        : null;
    final watch = Stopwatch()..start();
    var failureStage = DiagnosticEvent.configMaterialization;
    late DiagnosticEvent appliedEvent;
    var appliedSource = frozenTargetProfile;
    void recordOutcome(SetupConfigOutcome outcome) {
      // A nested continuation shares the outer operation. Skips and
      // superseded requests did not apply a new configuration.
      if (operation == null) return;
      if (outcome == SetupConfigOutcome.failed) {
        operation.record(failureStage);
        onSourceApplied?.call(appliedSource, DiagnosticEvent.configFailed);
        operation.finish(
          DiagnosticEvent.configFailed,
          durationMs: watch.elapsedMilliseconds,
        );
      } else if (outcome == SetupConfigOutcome.applied) {
        onSourceApplied?.call(appliedSource, appliedEvent);
        operation.finish(
          appliedEvent,
          durationMs: watch.elapsedMilliseconds,
        );
      } else {
        operation.cancel();
      }
    }

    try {
      var profile = frozenTargetProfile;
      if (profile != null &&
          profile.url.isNotEmpty &&
          !await profile.sourceExists) {
        await ref
            .read(profilesActionProvider.notifier)
            .updateProfile(
              profile,
              publishInput: false,
              applyAfterCommit: false,
              automatic: true,
            );
        profile = ref.read(profilesProvider).getProfile(profile.id);
        appliedSource = profile;
      }
      if (!coreController.isCompleted) {
        final coreReady = await ref
            .read(coreActionProvider.notifier)
            .ensureCoreReady();
        if (!coreReady) {
          failureStage = DiagnosticEvent.coreConnectFailed;
          recordOutcome(SetupConfigOutcome.failed);
          return SetupConfigOutcome.failed;
        }
      }
      commonPrint.log('setup ===> ${profile?.id}');
      final profileOwner = profile == null
          ? null
          : await captureProfileOwner(await appPath.homeDirPath, profile.id);
      final desiredSettings = ref.read(configProvider);
      final acknowledgedSettings = settingsRuntimeRecord.value;
      // Background/profile refreshes use the last successful settings while
      // the settings queue owns an uncommitted edit. Explicit starts use the
      // saved preferences. This also preserves the one-second quiet period.
      var settingsSnapshot = preloadInvoke == null &&
              ref.read(isStartProvider) && acknowledgedSettings != null
          ? acknowledgedSettings.config.copyWith(
              currentProfileId: desiredSettings.currentProfileId,
            )
          : desiredSettings;
      final PatchClashConfig patchConfig =
          settingsSnapshot.patchClashConfig.copyWith.tun(
            // Android manages TUN via VpnService FD; never leak desktop
            // tun.enable into Android's runtime config.yaml.
            enable: system.isAndroid
                ? false
                : (patchConfigOverride?.tun.enable ??
                      settingsSnapshot.patchClashConfig.tun.enable),
          );
      late final bool realTunEnable;
      if (system.isAndroid) {
        realTunEnable = false;
      } else if (requestAdmin) {
        final res = await _requestAdmin(patchConfig.tun.enable);
        if (res.isError) {
          final outcome = !isExternalRequest ||
                  _runtimeConfigCommitOwner.isLatest(requestGeneration)
              ? SetupConfigOutcome.failed
              : SetupConfigOutcome.superseded;
          recordOutcome(outcome);
          return outcome;
        }
        realTunEnable = ref.read(realTunEnableProvider);
      } else {
        realTunEnable = false;
      }
      final realPatchConfig = patchConfig.copyWith.tun(enable: realTunEnable);
      final savedRevision = settingsSavedEditRevision;
      final setupState = await ref.read(setupStateProvider(profile?.id).future);
      if (system.isAndroid) {
        globalState.lastVpnState = ref.read(vpnStateProvider);
      }
      final vm2 = await getProfile(
        setupState: setupState,
        patchConfig: realPatchConfig,
        settingsSnapshot: settingsSnapshot,
        runtimeDocument: true,
      );
      StartupTrace.mark('getProfile');
      var yamlString = vm2.a;
      var yamlMd5 = vm2.b;
      final configFilePath = await appPath.configFilePath;
      var outcome = SetupConfigOutcome.failed;
      await globalState.loadingRun(
        () async {
          Future<void> commitTransaction(
            RuntimeConfigCommitLease activeLease,
          ) async {
            Future<bool> acknowledgeRuntimeActivation(
              SetupConfigOutcome confirmedOutcome, {
              bool degraded = false,
            }) {
              if (!setupOutcomeConfirmsRuntimeActivation(confirmedOutcome)) {
                return Future.value(false);
              }
              if (frozenTargetProfile == null) {
                return Future.value(
                  ref.read(currentProfileIdProvider) == null,
                );
              }
              if (frozenRuntimeIdentity == null) return Future.value(false);
              return proxiesAction.activateRuntimeIdentity(
                frozenRuntimeIdentity,
                degraded: degraded,
              );
            }

            // A settings write may have finished while a delayed profile
            // reload was materializing outside the lease. Do not undo it.
            final current = settingsRuntimeRecord.value;
            if (preloadInvoke == null &&
                ref.read(isStartProvider) &&
                current != null &&
                !identical(current, acknowledgedSettings)) {
              settingsSnapshot = current.config.copyWith(
                currentProfileId: desiredSettings.currentProfileId,
              );
              final updated = await getProfile(
                setupState: setupState,
                patchConfig: settingsSnapshot.patchClashConfig.copyWith.tun(
                  enable: realTunEnable,
                ),
                settingsSnapshot: settingsSnapshot,
                runtimeDocument: true,
              );
              yamlString = updated.a;
              yamlMd5 = updated.b;
            }
            final failure = profileSetupFailure(setupState.profileId, yamlString);
            if (failure != null) {
              outcome = failure;
              return;
            }
            failureStage = DiagnosticEvent.configOwnership;
            final channel = service;
            final remote = await channel?.freshSettingsFence();
            if (!force &&
                preloadInvoke == null &&
                canSkipProfileSetup(
                  record: current,
                  remote: remote,
                  profileId: setupState.profileId,
                  profileOwner: profileOwner,
                  materialized: yamlString,
                  acknowledgedDigest: globalState.lastConfigMd5,
                  digest: yamlMd5,
                )) {
              if (!await acknowledgeRuntimeActivation(
                SetupConfigOutcome.unchanged,
              )) {
                outcome = SetupConfigOutcome.superseded;
                return;
              }
              settingsRuntimeRecord.value = SettingsRuntimeRecord(
                settingsSnapshot,
                yamlString,
                configRevision: remote?.configRevision,
                profileOwner: profileOwner,
                savedEditRevision: savedRevision,
              );
              outcome = SetupConfigOutcome.unchanged;
              return;
            }
            globalState.lastConfigMd5 = null;
            final String message;
            String? confirmedRevision;
            var recovered = false;
            var degraded = false;
            if (system.isAndroid) {
              final profileId = setupState.profileId;
              if (remote == null ||
                  channel == null ||
                  profileId == null ||
                  profileOwner == null ||
                  profileId != profile?.id) {
                throw StateError('Runtime configuration ownership unavailable');
              }
              if (stoppedOnly &&
                  preloadInvoke == null &&
                  remote.state != 'STOPPED') {
                outcome = SetupConfigOutcome.superseded;
                return;
              }
              final shouldSyncStopped =
                  preloadInvoke == null &&
                  remote.state == 'STOPPED' &&
                  (syncStoppedArchive ||
                      _pendingStoppedSyncProfileId == profileId);
              final setupData = jsonEncode(_setupParamsFor(profile));
              failureStage = DiagnosticEvent.configCommit;
              var result = await writeRuntimeYaml(
                channel: channel,
                profileId: profileId,
                profileOwner: profileOwner,
                setupData: setupData,
                expected: remote,
                operation: shouldSyncStopped
                    ? 'profileStoppedSync'
                    : 'profileSetup',
                // setupData carries the core parameters. A running profile
                // change also needs the effective address family before publish.
                data: jsonEncode({
                  'ipv6': runtimeIpv6(yamlString),
                  'routes': settingsVpnOptions(settingsSnapshot, document: yamlString).routeAddress,
                }),
                materialized: yamlString,
                configFile: File(configFilePath),
              );
              bool mayStart() =>
                  allowProfileFallback &&
                  isCurrentLifecycle(lifecycle) &&
                  _runtimeConfigCommitOwner.isLatest(requestGeneration) &&
                  frozenRuntimeIdentity != null &&
                  proxiesAction.isRuntimeIdentityCurrent(frozenRuntimeIdentity);
              if (result.message.isNotEmpty && preloadInvoke != null) {
                final fallback = await retryConfirmedProfile(
                  channel: channel,
                  rejected: result,
                  initial: remote,
                  profileId: profileId,
                  profileOwner: profileOwner,
                  mayStart: mayStart,
                );
                if (fallback != null) {
                  StartupTrace.mark(
                    'profile_fallback',
                    extras: {'stage': result.stage},
                  );
                  recovered = true;
                  result = fallback;
                }
              }
              message = result.message;
              failureStage = configFailureStage(result.stage);
              degraded = result.degraded;
              if (message.isEmpty) {
                final applied = result.fence;
                if (result.stage != 'applied' ||
                    applied == null ||
                    applied.configRevision.isEmpty ||
                    applied.configRevision == remote.configRevision) {
                  throw StateError('Profile application was not acknowledged');
                }
                if (!recovered && !degraded) {
                  final shared = ref.read(sharedStateProvider);
                  final options = settingsVpnOptions(settingsSnapshot, document: yamlString);
                  final resolved = shared.copyWith(vpnOptions: options);
                  if (preloadInvoke == null && remote.state == 'STOPPED') {
                    stoppedRuntimeDocument.update(profileId, yamlString);
                  }
                  if (shared.vpnOptions != options) {
                    await channel.syncState(resolved.needSyncSharedState);
                  }
                  await preferences.saveShareState(resolved);
                }
                if (preloadInvoke != null) failureStage = DiagnosticEvent.configStart;
                await preloadInvoke?.call();
                // Preloading may transition STOPPED to RUNNING. A revision
                // issued by this exact setup must survive that transition.
                var after = await channel.freshSettingsFence();
                var expectedRevision = applied.configRevision;
                if (!recovered &&
                    preloadInvoke != null &&
                    after?.state == 'STOPPED') {
                  final fallback = await retryListenerFailure(
                    channel: channel,
                    applied: applied,
                    after: after,
                    profileId: profileId,
                    profileOwner: profileOwner,
                    mayStart: mayStart,
                  );
                  if (fallback != null) {
                    recovered = true;
                    degraded = fallback.degraded;
                    expectedRevision = fallback.fence!.configRevision;
                    StartupTrace.mark(
                      'profile_fallback',
                      extras: {'stage': 'listeners'},
                    );
                    await preloadInvoke();
                    after = await channel.freshSettingsFence();
                  }
                }
                if (preloadInvoke != null && after?.state != 'RUNNING') {
                  outcome = SetupConfigOutcome.failed;
                  return;
                }
                if (after?.configRevision != expectedRevision) {
                  outcome = SetupConfigOutcome.superseded;
                  return;
                }
                confirmedRevision = expectedRevision;
              }
            } else {
              await File(configFilePath).safeWriteAsString(yamlString);
              message = await coreController.setupConfig(
                setupState: setupState,
                params: _setupParamsFor(profile),
                preloadInvoke: preloadInvoke,
              );
            }
            StartupTrace.mark('setupConfig');

            if (message.isNotEmpty) {
              commonPrint.log(
                'setupConfig failed: profileId=${setupState.profileId}, '
                'message="$message", ignoredIsEmpty=${message.endsWith('is empty')}',
                logLevel: LogLevel.warning,
              );

              if (message.endsWith('is empty')) {
                outcome = SetupConfigOutcome.failed;
                return;
              }

              throw message;
            }

            if (!await acknowledgeRuntimeActivation(
              SetupConfigOutcome.applied,
              degraded: degraded,
            )) {
              outcome = SetupConfigOutcome.superseded;
              return;
            }
            // A replay or empty-fallback can run with a different document
            // on disk. Neither is a safe baseline for future hot updates.
            final uncertain = recovered || degraded;
            if (!uncertain &&
                _pendingStoppedSyncProfileId == setupState.profileId) {
              _pendingStoppedSyncProfileId = null;
            }
            globalState.lastConfigMd5 = uncertain ? null : yamlMd5;
            settingsRuntimeRecord.value = uncertain
                ? null
                : SettingsRuntimeRecord(
                    settingsSnapshot,
                    yamlString,
                    configRevision: confirmedRevision,
                    profileOwner: profileOwner,
                    savedEditRevision: savedRevision,
                  );
            ref.read(checkIpNumProvider.notifier).add();
            NetworkDiagnosticsRevision.bump(reason: 'profile_apply');
            failureStage = DiagnosticEvent.configProjection;
            await onUpdated?.call(
              RuntimeConfigPostUpdateContext(
                lease: activeLease,
                targetProfile: profile,
              ),
            );
            appliedEvent = appliedConfigDiagnostic(
              recovered: recovered,
              degraded: degraded,
            );
            outcome = SetupConfigOutcome.applied;
            StartupTrace.mark('applyProfile');
          }

          late final RuntimeConfigCommitOutcome commitOutcome;
          if (inheritedContext != null) {
            await _runtimeConfigCommitOwner.continueCommit(
              lease: inheritedContext.lease,
              transaction: commitTransaction,
            );
            commitOutcome = RuntimeConfigCommitOutcome.committed;
          } else {
            commitOutcome = await _runtimeConfigCommitOwner.commit(
              generation: requestGeneration,
              transaction: commitTransaction,
            );
          }
          if (commitOutcome == RuntimeConfigCommitOutcome.superseded) {
            commonPrint.log(
              'setupConfig superseded before commit: '
              'profileId=${setupState.profileId}, generation=$requestGeneration',
            );
            outcome = SetupConfigOutcome.superseded;
          }
        },
        silence: true,
        tag: !silence ? LoadingTag.proxies : null,
      );
      recordOutcome(outcome);
      return outcome;
    } catch (error, stackTrace) {
      if (isExternalRequest &&
          !_runtimeConfigCommitOwner.isLatest(requestGeneration)) {
        operation?.cancel();
        commonPrint.log(
          'setupConfig superseded during materialization: '
          'generation=$requestGeneration, error=$error',
        );
        return SetupConfigOutcome.superseded;
      }
      recordOutcome(SetupConfigOutcome.failed);
      Error.throwWithStackTrace(error, stackTrace);
    }
  }
}
