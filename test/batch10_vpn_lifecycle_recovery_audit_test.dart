import 'dart:io';

import 'package:fl_clash/providers/action.dart';
import 'package:flutter_test/flutter_test.dart';

String _read(String relativePath) =>
    File(relativePath).readAsStringSync().replaceAll('\r\n', '\n');

String _slice(String source, String startMarker, String endMarker) {
  final start = source.indexOf(startMarker);
  expect(start, greaterThanOrEqualTo(0), reason: 'Missing marker: $startMarker');
  final end = source.indexOf(endMarker, start + startMarker.length);
  expect(end, greaterThan(start), reason: 'Missing end marker: $endMarker');
  return source.substring(start, end);
}

void main() {
  group('Batch 10 baseline — VPN lifecycle & session policy contracts', () {
    test('session_policy classifies RUNNING/PAUSED/STOPPED/transitional states accurately', () {
      expect(nativeSessionUiStateFor('RUNNING'), NativeSessionUiState.running);
      expect(nativeSessionUiStateFor('PAUSED'), NativeSessionUiState.paused);
      expect(nativeSessionUiStateFor('STOPPED'), NativeSessionUiState.stopped);
      expect(nativeSessionUiStateFor('STARTING'), NativeSessionUiState.pending);
      expect(nativeSessionUiStateFor('STOPPING'), NativeSessionUiState.pending);
      expect(nativeSessionUiStateFor(null), NativeSessionUiState.pending);

      expect(sessionRequiresFullSetup('RUNNING'), isTrue);
      expect(sessionRequiresFullSetup('STARTING'), isTrue);
      expect(sessionRequiresFullSetup('PAUSED'), isFalse);
      expect(sessionRequiresFullSetup('STOPPED'), isFalse);

      expect(
        hasProtectableVpnSession(
          vpnUiRunning: false,
          smartPaused: false,
          nativeSession: 'STARTING',
        ),
        isTrue,
      );
      expect(
        hasProtectableVpnSession(
          vpnUiRunning: false,
          smartPaused: false,
          nativeSession: 'STOPPED',
        ),
        isFalse,
      );
      expect(shouldAttachCoreWithoutVpnSetup('PAUSED'), isTrue);
      expect(shouldAttachCoreWithoutVpnSetup('RUNNING'), isFalse);
      expect(shouldClearTaskRemovalStop(isStart: true, isInit: false), isTrue);
      expect(shouldClearTaskRemovalStop(isStart: true, isInit: true), isFalse);
    });

    test('UI stats timer policy gates polling on foreground + running + non-paused', () {
      expect(
        shouldRunUiStatsTimer(
          appForeground: true,
          sessionRunning: true,
          smartPaused: false,
        ),
        isTrue,
      );
      expect(
        shouldRunUiStatsTimer(
          appForeground: false,
          sessionRunning: true,
          smartPaused: false,
        ),
        isFalse,
      );
      expect(
        shouldRunUiStatsTimer(
          appForeground: true,
          sessionRunning: true,
          smartPaused: true,
        ),
        isFalse,
      );
      expect(
        uiStatsTimerEffect(shouldRun: true, isTimerActive: false),
        UiStatsTimerEffect.start,
      );
      expect(
        uiStatsTimerEffect(shouldRun: false, isTimerActive: true),
        UiStatsTimerEffect.stop,
      );
      expect(
        uiStatsTimerEffect(shouldRun: true, isTimerActive: true),
        UiStatsTimerEffect.none,
      );
    });

    test('core/candidate.go validates hot scalar whitelist and restores on rollback', () {
      final candidateGo = _read('core/candidate.go');
      expect(candidateGo, contains('case "mode", "allow-lan", "log-level", "find-process-mode", "tcp-concurrent", "unified-delay", "mixed-port":'));
      expect(candidateGo, contains('restoreDocumentLocked(oldDigest, old)'));
      expect(candidateGo, contains('activeConfigSHA = ""'));

      final depsGo = _read('core/candidate_dependencies.go');
      expect(depsGo, contains('cfg.Proxies["COMPATIBLE"]'));
      expect(depsGo, contains('cyclic route target'));
    });

    test('SettingsGate, ServiceLifecycle, and VpnController enforce generation ownership contracts', () {
      final fenceKt = _read('android/service/src/main/java/com/follow/clash/service/SettingsFence.kt');
      expect(fenceKt, contains('fun ownsRuntimeRepair('));
      expect(fenceKt, contains('fun replayFence('));
      expect(fenceKt, contains('fun isolateSelectionRuntime()'));

      final lifecycleKt = _read('android/service/src/main/java/com/follow/clash/service/ServiceLifecycle.kt');
      expect(lifecycleKt, contains('class LifecycleAccess'));
      expect(lifecycleKt, contains('fun accept('));
      expect(lifecycleKt, contains('fun stopping('));
      expect(lifecycleKt, contains('fun allows('));

      final controllerKt = _read('android/service/src/main/java/com/follow/clash/service/VpnController.kt');
      expect(controllerKt, contains('fun onVpnRevoked('));
      expect(controllerKt, contains('suspend fun stopSession('));
      expect(controllerKt, contains('val isStopBlocked: Boolean'));
    });
  });

  group('Batch 10 regression guards (STAB-047 ~ STAB-051)', () {
    test('STAB-047: SettingsCoordinator bounds quickSetup with timeout/finally and core/lib.go guards quickSetup with recover()', () {
      expect(
        File('android/service/src/main/java/com/follow/clash/service/RemoteService.kt').existsSync(),
        isFalse,
      );
      expect(
        File('android/service/src/main/java/com/follow/clash/service/CheckpointRecoveryLoop.kt').existsSync(),
        isFalse,
      );

      final coordinatorKt = _read('android/service/src/main/java/com/follow/clash/service/SettingsCoordinator.kt');
      final updaterKt = _read('android/service/src/main/java/com/follow/clash/service/SettingsRuntimeUpdater.kt');
      final libGo = _read('core/lib.go');

      final qsBlock = coordinatorKt.substring(coordinatorKt.indexOf('private suspend fun quickSetupAwait('));
      expect(qsBlock, contains('withContext(NonCancellable)'));
      expect(qsBlock, contains('val ticket = settingsGate.begin()'));
      expect(qsBlock, contains('CompletableDeferred<String?>()'));
      expect(qsBlock, contains('withTimeoutOrNull(QUICK_SETUP_TIMEOUT_MS)'));
      expect(qsBlock, contains('finally {\n            settingsGate.finish(ticket)\n        }'));

      final goQsBlock = _slice(libGo, 'func quickSetup(', '//export setEventListener');
      expect(goQsBlock, contains('defer releaseObject(callback)'));
      expect(goQsBlock, contains('recover()'));

      final watchBlock = _slice(updaterKt, 'private fun watchRuntimeCallback(', 'private suspend fun undoRuntimeCommit(');
      expect(watchBlock, contains('VpnController.isolateUnconfirmedRuntime(context, receipt)'));
      expect(watchBlock, contains('reply.complete(null)'));
    });

    test('STAB-048: single-process cutover removes recovery checkpoint/watchdog and VpnSessionOps.rollbackStart cleans physical session', () {
      for (final deleted in [
        'android/service/src/main/java/com/follow/clash/service/VpnRecoveryCheckpoint.kt',
        'android/service/src/main/java/com/follow/clash/service/VpnRecoveryWatchdog.kt',
        'android/service/src/main/java/com/follow/clash/service/VpnProcessRecovery.kt',
        'android/service/src/main/java/com/follow/clash/service/TaskRemovalExitGuard.kt',
      ]) {
        expect(File(deleted).existsSync(), isFalse, reason: '$deleted should be deleted');
      }

      final opsKt = _read('android/service/src/main/java/com/follow/clash/service/VpnSessionOps.kt');
      final rbBlock = _slice(opsKt, 'suspend fun rollbackStart(', 'suspend fun stopActiveSessionLocked(');
      expect(rbBlock, contains('VpnController.stopPhysicalLocked(context)'));
      expect(rbBlock, contains('VpnController.detachActiveServiceLocked()'));
      expect(rbBlock, contains('VpnController.options = null'));
      expect(rbBlock, contains('VpnController.applySession(context, stopped)'));
    });

    test('STAB-049: services run single-process with FGS-safe onStartCommand, sticky policy, and no watchdog alarm receiver', () {
      final manifestXml = _read('android/service/src/main/AndroidManifest.xml');
      expect(manifestXml, isNot(contains('VpnRecoveryReceiver')));
      expect(manifestXml, isNot(contains('android:process=":remote"')));

      final vpnKt = _read('android/service/src/main/java/com/follow/clash/service/VpnService.kt');
      final commonKt = _read('android/service/src/main/java/com/follow/clash/service/CommonService.kt');
      for (final source in [vpnKt, commonKt]) {
        final startCmd = _slice(source, 'override fun onStartCommand(', 'override fun onTaskRemoved(');
        expect(startCmd, contains('ensureForegroundLoading()'));
        expect(startCmd, contains('decideStartCommand('));
        expect(startCmd, contains('stopSelfResult(startId)'));
        expect(startCmd, contains('START_NOT_STICKY'));
        expect(startCmd, contains('START_STICKY'));
        expect(source, isNot(contains('setExactAndAllowWhileIdle')));
      }
    });

    test('STAB-050: VpnController serializes onVpnRevoked and onTaskRemoved under runLock with lifecycle invalidation', () {
      final vpnKt = _read('android/service/src/main/java/com/follow/clash/service/VpnService.kt');
      final commonKt = _read('android/service/src/main/java/com/follow/clash/service/CommonService.kt');
      final controllerKt = _read('android/service/src/main/java/com/follow/clash/service/VpnController.kt');

      final vpnRevoke = _slice(vpnKt, 'override fun onRevoke()', 'private val connectivity by lazy');
      expect(vpnRevoke, contains('tunEstablished = false'));
      expect(vpnRevoke, contains('establishedReceipt = null'));
      expect(vpnRevoke, contains('VpnController.onVpnRevoked(this)'));

      final ctrlRevoke = _slice(controllerKt, 'fun onVpnRevoked(', 'fun onTaskRemoved(');
      expect(ctrlRevoke, contains('lifecycle.stopping()'));
      expect(ctrlRevoke, contains('runLock.withLock'));
      expect(ctrlRevoke, contains('service.stop()'));
      expect(ctrlRevoke, contains('detachActiveServiceLocked()'));
      expect(ctrlRevoke, contains('options = null'));
      expect(ctrlRevoke, contains('done.complete(Unit)'));

      final vpnTaskRem = _slice(vpnKt, 'override fun onTaskRemoved(', 'override fun onDestroy()');
      final commonTaskRem = _slice(commonKt, 'override fun onTaskRemoved(', 'override fun onDestroy()');
      expect(vpnTaskRem, contains('VpnController.onTaskRemoved(this)'));
      expect(commonTaskRem, contains('VpnController.onTaskRemoved(this)'));

      final ctrlTaskRem = _slice(controllerKt, 'fun onTaskRemoved(', 'internal suspend fun startAndAwaitPhysicalService(');
      expect(ctrlTaskRem, contains('lifecycle.invalidate()'));
      expect(ctrlTaskRem, contains('SmartPauseController.resetAllRetries()'));
      expect(ctrlTaskRem, contains('GlobalState.launch'));
      expect(ctrlTaskRem, contains('runLock.withLock'));
      expect(ctrlTaskRem, contains('VpnSessionOps.stopActiveSessionLocked(app)'));
    });

    test('STAB-051: SetupAction schedules bounded convergence on STARTING/STOPPING and keeps UI stats timer stopped during STOPPING', () {
      expect(nativeSessionUiStateFor('STARTING'), NativeSessionUiState.pending);
      expect(nativeSessionUiStateFor('STOPPING'), NativeSessionUiState.pending);

      final setupDart = _read('lib/providers/actions/setup_action.dart');

      final recBlock = _slice(setupDart, 'Future<void> reconcileNativeSession(', 'Future<bool> handleStop()');
      expect(recBlock, contains('case NativeSessionUiState.pending:'));
      expect(recBlock, contains("if (_sessionState == 'STOPPING') {\n          _cancelUiStatsTimer();"));
      expect(recBlock, contains("if (_sessionState == 'STARTING' || _sessionState == 'STOPPING') {\n          _schedulePendingReconcile("));
      expect(recBlock, contains("if (_sessionState != 'STOPPING') {\n      reconcileUiStatsTimerIfNeeded();\n    }"));

      final initBlock = _slice(setupDart, 'Future<void> initStatus()', 'Future<void> updateStatus(');
      final transBranch = _slice(initBlock, "if (sessionState == 'STARTING' || sessionState == 'STOPPING')", 'final shouldFullSetup');
      expect(transBranch, contains('connectCore('));
      expect(transBranch, contains('await reconcileNativeSession(ensureCoreOnTerminal: true);'));

      final stopBlock = _slice(setupDart, 'Future<bool> handleStop()', 'Future handleSmartStopLocal()');
      expect(stopBlock, contains("if (_sessionState == 'STOPPING') {\n        return false;\n      }"));
      expect(stopBlock, contains('resumeUiStatsTimerIfNeeded();'));
    });

    test('Issue #41 & MainThreadResult: onTaskRemoved respects excludeFromRecents/keepVpnOnTaskRemoved and plugins reply on main thread', () {
      final controllerKt = _read('android/service/src/main/java/com/follow/clash/service/VpnController.kt');
      final ctrlTaskRem = _slice(controllerKt, 'fun onTaskRemoved(', 'internal suspend fun startAndAwaitPhysicalService(');
      final guardIdx = ctrlTaskRem.indexOf('shouldStopOnTaskRemoved(exclude, keep)');
      final invalidateIdx = ctrlTaskRem.indexOf('lifecycle.invalidate()');
      final stopIdx = ctrlTaskRem.indexOf('stopActiveSessionLocked');
      expect(guardIdx, greaterThanOrEqualTo(0));
      expect(invalidateIdx, greaterThan(guardIdx));
      expect(stopIdx, greaterThan(invalidateIdx));

      final appPluginKt = _read('android/app/src/main/kotlin/com/follow/clash/plugins/AppPlugin.kt');
      final excludeBlock = _slice(appPluginKt, 'private fun updateExcludeFromRecents(', 'private fun getPackages(');
      expect(excludeBlock, contains('VpnController.setExcludeFromRecents(GlobalState.application, enabled)'));
      final keepVpnBlock = _slice(appPluginKt, '"updateKeepVpnOnTaskRemoved" ->', '"syncLaunchTheme" ->');
      expect(keepVpnBlock, contains('VpnController.setKeepVpnOnTaskRemoved(GlobalState.application, value)'));
      expect(appPluginKt, contains('val result = MainThreadResult(rawResult)'));

      final servicePluginKt = _read('android/app/src/main/kotlin/com/follow/clash/plugins/ServicePlugin.kt');
      expect(servicePluginKt, contains('val result = MainThreadResult(rawResult)'));

      final mainThreadResultKt = _read('android/app/src/main/kotlin/com/follow/clash/plugins/MainThreadResult.kt');
      expect(mainThreadResultKt, contains('Looper.getMainLooper()'));

      final notificationKt = _read('android/service/src/main/java/com/follow/clash/service/modules/NotificationModule.kt');
      final suspendKt = _read('android/service/src/main/java/com/follow/clash/service/modules/SuspendModule.kt');
      expect(notificationKt, contains('CoroutineExceptionHandler'));
      expect(suspendKt, contains('CoroutineExceptionHandler'));
    });
  });
}
