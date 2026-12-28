part of '../action.dart';

@Riverpod(keepAlive: true)
class CoreAction extends _$CoreAction {
  Future<bool>? _connectCoreFuture;
  Future<bool>? _ensureCoreReadyFuture;
  Future<bool>? _restartCoreFuture;

  @override
  void build() {}

  Future<void> initCore({
    bool deferGroupSetup = false,
    bool callerOwnsProfileActivation = false,
  }) async {
    final wasInitialized = await coreController.isInit;
    final ready = await ensureCoreReady();
    StartupTrace.mark('ensureCoreReady');
    if (!ready) return;
    if (deferGroupSetup) {
      return;
    }
    if (!wasInitialized) {
      final profileId = ref.read(currentProfileIdProvider);
      if (shouldInitCoreForceApply(
        wasInitialized: false,
        deferGroupSetup: false,
        callerOwnsProfileActivation: callerOwnsProfileActivation,
        hasCurrentProfile: profileId != null,
        groupsNeedRefresh: true,
      )) {
        ref.invalidate(clashConfigProvider(profileId!));
        unawaited(
          ref
              .read(proxiesActionProvider.notifier)
              .ensureCurrentProfileReady(forceApply: true)
              .catchError((Object e, StackTrace _) {
                commonPrint.log(
                  'initCore: ensureCurrentProfileReady failed: $e',
                  logLevel: LogLevel.error,
                );
                return ProviderReadinessResult(
                  status: ProviderReadinessStatus.failed,
                  profileId: profileId,
                  error: e,
                );
              }),
        );
      }
    } else {
      final profileId = ref.read(currentProfileIdProvider);
      final ownerId = ref.read(groupsOwnerProfileIdProvider);
      final groupsNeedRefresh =
          profileId != null &&
          (ownerId != profileId || ref.read(groupsProvider).isEmpty);
      if (shouldInitCoreForceApply(
        wasInitialized: true,
        deferGroupSetup: false,
        callerOwnsProfileActivation: callerOwnsProfileActivation,
        hasCurrentProfile: profileId != null,
        groupsNeedRefresh: groupsNeedRefresh,
      )) {
        ref.invalidate(clashConfigProvider(profileId!));
        unawaited(
          ref
              .read(proxiesActionProvider.notifier)
              .ensureCurrentProfileReady(forceApply: true)
              .catchError((Object e, StackTrace _) {
                commonPrint.log(
                  'initCore: ensureCurrentProfileReady failed: $e',
                  logLevel: LogLevel.error,
                );
                return ProviderReadinessResult(
                  status: ProviderReadinessStatus.failed,
                  profileId: profileId,
                  error: e,
                );
              }),
        );
      } else {
        await ref.read(proxiesActionProvider.notifier).updateGroups();
        StartupTrace.mark('initCore.groups');
      }
    }
  }

  Future<bool> connectCore({
    Duration minDelay = const Duration(milliseconds: 300),
  }) async {
    final running = _connectCoreFuture;
    if (running != null) {
      commonPrint.log('core-connect:reuse');
      return running;
    }
    final future = _connectCore(minDelay: minDelay);
    _connectCoreFuture = future;
    try {
      return await future;
    } finally {
      if (identical(_connectCoreFuture, future)) {
        _connectCoreFuture = null;
      }
    }
  }

  Future<bool> ensureCoreReady() async {
    final running = _ensureCoreReadyFuture;
    if (running != null) {
      commonPrint.log('core-ready:reuse');
      return running;
    }
    final future = _ensureCoreReady();
    _ensureCoreReadyFuture = future;
    try {
      return await future;
    } finally {
      if (identical(_ensureCoreReadyFuture, future)) {
        _ensureCoreReadyFuture = null;
      }
    }
  }

  Future<bool> _ensureCoreReady() async {
    final watch = Stopwatch()..start();
    if (!coreController.isCompleted && !await connectCore()) return false;
    if (await coreController.isInit) {
      commonPrint.log(
        'core-ready:already-initialized elapsedMs=${watch.elapsedMilliseconds}',
      );
      return true;
    }
    final initialized = await coreController.init(ref.read(versionProvider));
    commonPrint.log(
      'core-ready:initialized elapsedMs=${watch.elapsedMilliseconds} '
      'success=$initialized',
      logLevel: initialized ? LogLevel.info : LogLevel.warning,
    );
    if (!initialized) {
      ref.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    }
    return initialized;
  }

  Future<bool> _connectCore({
    Duration minDelay = const Duration(milliseconds: 300),
  }) async {
    final watch = Stopwatch()..start();
    final scope = BetaDiagnostics.scope();
    commonPrint.log('core-connect:start');
    ref.read(coreStatusProvider.notifier).value = CoreStatus.connecting;
    late final String message;
    try {
      final preload = coreController.preload().then((value) {
        message = value;
        StartupTrace.mark('preload');
        return value;
      });
      if (minDelay <= Duration.zero) {
        await preload;
      } else {
        await Future.wait([preload, Future.delayed(minDelay)]);
      }
    } catch (_) {
      scope.record(DiagnosticEvent.coreConnectFailed,
          durationMs: watch.elapsedMilliseconds);
      ref.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
      rethrow;
    }
    if (message.isNotEmpty) {
      scope.record(message == CoreCommandOutcome.unconfirmed
          ? DiagnosticEvent.coreTransportUnknown : DiagnosticEvent.coreConnectFailed,
          durationMs: watch.elapsedMilliseconds);
      ref.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
      final hasSession = ref
          .read(setupActionProvider.notifier)
          .hasProtectableVpnSessionNow;
      if (shouldNotifyRemoteServiceLoss(
        message: message,
        hasSession: hasSession,
      )) {
        globalState.showNotifier(message);
      } else {
        commonPrint.log(
          'core-connect:suppress-disconnect-notice',
          logLevel: LogLevel.warning,
        );
      }
      commonPrint.log(
        'core-connect:failed elapsedMs=${watch.elapsedMilliseconds}',
        logLevel: LogLevel.error,
      );
      return false;
    }
    ref.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    commonPrint.log(
      'core-connect:ready elapsedMs=${watch.elapsedMilliseconds}',
    );
    return true;
  }

  Future<Result<bool>> requestAdmin(bool enableTun) async {
    final realTunEnable = ref.read(realTunEnableProvider);
    if (enableTun != realTunEnable && realTunEnable == false) {
      final code = await system.authorizeCore();
      switch (code) {
        case AuthorizeCode.success:
          await restartCore();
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

  Future<bool> restartCore([bool start = false]) async {
    final running = _restartCoreFuture;
    if (running != null) {
      return running;
    }
    final future = _restartCore(start);
    _restartCoreFuture = future;
    try {
      return await future;
    } finally {
      if (identical(_restartCoreFuture, future)) {
        _restartCoreFuture = null;
      }
    }
  }

  Future<bool> _restartCore(bool start) async {
    final setupAction = ref.read(setupActionProvider.notifier);
    final intent = setupAction.lifecycleGeneration;
    final stopEpoch = system.isAndroid ? await service?.stopEpoch() : null;
    if ((system.isAndroid && stopEpoch == null) ||
        !setupAction.isCurrentLifecycle(intent)) {
      return false;
    }
    final isDisconnected =
        ref.read(coreStatusProvider) == CoreStatus.disconnected;
    ref.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    await coreController.shutdown(!isDisconnected);
    final connected = await connectCore();
    if (!connected) return false;
    final callerOwnsProfileActivation = start || ref.read(isStartProvider);
    await initCore(callerOwnsProfileActivation: callerOwnsProfileActivation);
    if (!setupAction.isCurrentLifecycle(intent)) return false;
    if (callerOwnsProfileActivation) {
      await ref
          .read(setupActionProvider.notifier)
          .updateStatus(true, isInit: true, expectedStopEpoch: stopEpoch);
    } else {
      await ref.read(setupActionProvider.notifier).applyProfile(force: true);
    }
    return true;
  }

  Future<bool> tryStartCore([bool start = false]) async {
    if (coreController.isCompleted ||
        _connectCoreFuture != null ||
        _restartCoreFuture != null) {
      return false;
    }
    return restartCore(start);
  }

  void handleCoreDisconnected() {
    ref.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
  }
}
