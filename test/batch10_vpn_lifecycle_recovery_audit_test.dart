import 'dart:io';

import 'package:fl_clash/providers/action.dart';
import 'package:flutter_test/flutter_test.dart';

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

    test('core/candidate.go validates hot scalar whitelist and restores on rollback', () async {
      final candidateGo = await File('core/candidate.go').readAsString();
      expect(candidateGo, contains('case "mode", "allow-lan", "log-level", "find-process-mode", "tcp-concurrent", "unified-delay", "mixed-port":'));
      expect(candidateGo, contains('restoreDocumentLocked(oldDigest, old)'));
      expect(candidateGo, contains('activeConfigSHA = ""'));

      final depsGo = await File('core/candidate_dependencies.go').readAsString();
      expect(depsGo, contains('cfg.Proxies["COMPATIBLE"]'));
      expect(depsGo, contains('cyclic route target'));
    });

    test('SettingsGate and RecoveryRevocation enforce generation ownership contracts', () async {
      final fenceKt = await File(
        'android/service/src/main/java/com/follow/clash/service/SettingsFence.kt',
      ).readAsString();
      expect(fenceKt, contains('fun ownsRuntimeRepair('));
      expect(fenceKt, contains('fun replayFence('));
      expect(fenceKt, contains('fun isolateSelectionRuntime()'));

      final revocationKt = await File(
        'android/service/src/main/java/com/follow/clash/service/RecoveryRevocation.kt',
      ).readAsString();
      expect(revocationKt, contains('withTimeoutOrNull(confirmationTimeoutMillis)'));
      expect(revocationKt, contains('RECOVERY_REVOCATION_PENDING'));
    });
  });

  group('Batch 10 defect reproductions (STAB-047 ~ STAB-051)', () {
    test('STAB-047: quickSetupAwait blocks State.runLock with NonCancellable unbounded suspendCoroutine and watchRuntimeCallback never frees settingsGate.busy', () async {
      final remoteKt = await File(
        'android/service/src/main/java/com/follow/clash/service/RemoteService.kt',
      ).readAsString();
      final loopKt = await File(
        'android/service/src/main/java/com/follow/clash/service/CheckpointRecoveryLoop.kt',
      ).readAsString();
      final libGo = await File('core/lib.go').readAsString();

      // 1) quickSetupAwait runs inside NonCancellable with an unbounded suspendCoroutine.
      final qsStart = remoteKt.indexOf('private suspend fun quickSetupAwait(');
      final qsEnd = remoteKt.indexOf('private suspend fun cleanupRecoveryAttemptLocked(', qsStart);
      final qsBlock = remoteKt.substring(qsStart, qsEnd);
      expect(qsBlock, contains('withContext(NonCancellable)'));
      expect(qsBlock, contains('val ticket = settingsGate.begin()'));
      expect(qsBlock, contains('suspendCoroutine<String?>'));
      expect(qsBlock, isNot(contains('withTimeout')));
      expect(qsBlock, isNot(contains('suspendCancellableCoroutine')));

      // 2) Both callers invoke quickSetupAwait while holding runLock.
      final beginRecStart = remoteKt.indexOf('private suspend fun beginRecoveryAttemptLocked(');
      final beginRecEnd = remoteKt.indexOf('private suspend fun recoverFromCheckpoint(', beginRecStart);
      expect(
        remoteKt.substring(beginRecStart, beginRecEnd),
        contains('quickSetupAwait(checkpoint.setup)'),
      );
      expect(loopKt, contains('val outcome = lock.withLock {'));

      final binderQsStart = remoteKt.indexOf('override fun quickSetup(');
      final binderQsEnd = remoteKt.indexOf('override fun updateNotificationParams(', binderQsStart);
      final binderQsBlock = remoteKt.substring(binderQsStart, binderQsEnd);
      expect(binderQsBlock, contains('runLock.withLock {'));
      expect(binderQsBlock, contains('quickSetupAwait(payload)'));

      // 3) Go quickSetup launches a bare goroutine without timeout or recover().
      final goQsStart = libGo.indexOf('func quickSetup(');
      final goQsEnd = libGo.indexOf('//export setEventListener', goQsStart);
      final goQsBlock = libGo.substring(goQsStart, goQsEnd);
      expect(goQsBlock, contains('go func() {'));
      expect(goQsBlock, isNot(contains('recover()')));
      expect(goQsBlock, isNot(contains('actionCallbackLimit')));

      // 4) watchRuntimeCallback never releases settingsGate.busy on hung Go callbacks.
      final watchStart = remoteKt.indexOf('private fun watchRuntimeCallback(');
      final watchEnd = remoteKt.indexOf('private suspend fun undoRuntimeCommit(', watchStart);
      final watchBlock = remoteKt.substring(watchStart, watchEnd);
      expect(watchBlock, contains('if (settingsGate.busy) isolateUnconfirmedRuntime(receipt)'));
      expect(watchBlock, isNot(contains('settingsGate.finish(')));
    });

    test('STAB-048: rollbackStart success path forgets to clear recovery checkpoint and cancel watchdog, causing ghost VPN resurrection after reconfigure/smartResume rollback', () async {
      final remoteKt = (await File(
        'android/service/src/main/java/com/follow/clash/service/RemoteService.kt',
      ).readAsString()).replaceAll('\r\n', '\n');

      final rbStart = remoteKt.indexOf('private suspend fun rollbackStart(');
      final rbEnd = remoteKt.indexOf('private val settingsInstance =', rbStart);
      final rbBlock = remoteKt.substring(rbStart, rbEnd);

      // Failure branch clears recovery checkpoint, but success branch skips it entirely.
      final failureBranchEnd = rbBlock.indexOf('return\n        }');
      expect(failureBranchEnd, greaterThan(0));
      final failureBranch = rbBlock.substring(0, failureBranchEnd);
      final successBranch = rbBlock.substring(failureBranchEnd);
      expect(failureBranch, contains('clearRecoveryCheckpoint("rollback_cleanup_failed")'));
      expect(successBranch, contains('applySession(stopped)'));
      expect(successBranch, isNot(contains('clearRecoveryCheckpoint')));
      expect(successBranch, isNot(contains('disableRecovery')));
      expect(successBranch, isNot(contains('VpnRecoveryWatchdog.cancel')));

      // Callers that hold a live checkpoint & armed watchdog before calling rollbackStart:
      final reconfStart = remoteKt.indexOf('private suspend fun reconfigureSettings(');
      final reconfEnd = remoteKt.indexOf('private val binder =', reconfStart);
      final reconfBlock = remoteKt.substring(reconfStart, reconfEnd);
      expect(reconfBlock, contains('rollbackStart(ServiceErrorCode.INTERNAL_ERROR, restoreError.message)'));

      final smartResumeStart = remoteKt.indexOf('override fun smartResume(');
      final smartResumeEnd = remoteKt.indexOf('override fun setSmartStopped(', smartResumeStart);
      final smartResumeBlock = remoteKt.substring(smartResumeStart, smartResumeEnd);
      expect(smartResumeBlock, contains('rollbackStart(ServiceErrorCode.SERVICE_DISCONNECTED, "RUNNING session is not operational")'));
    });

    test('STAB-049: VpnRecoveryWatchdog triggerRearmsUsed is process-volatile enabling unbounded exact-alarm loops, and TaskRemovalExitGuard misses REASON_USER_REQUESTED & is bypassed in onAlarm', () async {
      final watchdogKt = await File(
        'android/service/src/main/java/com/follow/clash/service/VpnRecoveryWatchdog.kt',
      ).readAsString();
      final manifestXml = await File(
        'android/service/src/main/AndroidManifest.xml',
      ).readAsString();
      final guardKt = await File(
        'android/service/src/main/java/com/follow/clash/service/TaskRemovalExitGuard.kt',
      ).readAsString();

      // 1) Receiver lives in :remote, so process death resets volatile triggerRearmsUsed to 0.
      expect(manifestXml, contains('android:name=".VpnRecoveryReceiver"'));
      expect(manifestXml, contains('android:process=":remote"'));
      expect(watchdogKt, contains('private var triggerRearmsUsed = 0'));
      expect(watchdogKt, isNot(contains('getSharedPreferences')));
      expect(watchdogKt, contains('setExactAndAllowWhileIdle('));

      // 2) onAlarm re-arms and starts VpnService without checking TaskRemovalExitGuard or recording failure when request() returns false.
      final alarmStart = watchdogKt.indexOf('fun onAlarm(context: Context)');
      final alarmBlock = watchdogKt.substring(alarmStart);
      expect(alarmBlock, isNot(contains('TaskRemovalExitGuard')));
      expect(alarmBlock, contains('VpnProcessRecovery.request(app, "watchdog")'));

      // 3) TaskRemovalExitGuard only checks two MIUI/HyperOS description strings and ignores ApplicationExitInfo.REASON_USER_REQUESTED.
      expect(guardKt, contains('normalized.contains("swipeupclean") || normalized.contains("onekeyclean")'));
      expect(guardKt, isNot(contains('REASON_USER_REQUESTED')));
      expect(guardKt, isNot(contains('exit.reason')));
    });

    test('STAB-050: VpnService.onRevoke detached path skips delegate/options cleanup and PhysicalCleanup retries; onTaskRemoved races unguarded and RemoteService.requestTaskRemovalStop is cancelled by onDestroy', () async {
      final vpnKt = await File(
        'android/service/src/main/java/com/follow/clash/service/VpnService.kt',
      ).readAsString();
      final remoteKt = (await File(
        'android/service/src/main/java/com/follow/clash/service/RemoteService.kt',
      ).readAsString()).replaceAll('\r\n', '\n');

      // 1) VpnService.onRevoke detached fallback only sets State.snapshot without clearing delegate/options or resuming cleanup retries.
      final revokeStart = vpnKt.indexOf('override fun onRevoke()');
      final revokeEnd = vpnKt.indexOf('private val connectivity by lazy', revokeStart);
      final revokeBlock = vpnKt.substring(revokeStart, revokeEnd);
      expect(revokeBlock, contains('if (finishRevocation != null) finishRevocation(snapshot)'));
      expect(revokeBlock, contains('else State.snapshot = snapshot'));
      expect(revokeBlock, isNot(contains('State.delegate = null')));
      expect(revokeBlock, isNot(contains('State.options = null')));
      expect(revokeBlock, isNot(contains('resumeLocked')));

      // 2) RemoteService.finishVpnRevocation also forgets to clear State.options = null.
      final finishRevStart = remoteKt.indexOf('private val finishVpnRevocation:');
      final finishRevEnd = remoteKt.indexOf('private val smartPausePolicy', finishRevStart);
      final finishRevBlock = remoteKt.substring(finishRevStart, finishRevEnd);
      expect(finishRevBlock, contains('clearDelegate()'));
      expect(finishRevBlock, isNot(contains('State.options = null')));

      // 3) VpnService.onTaskRemoved clears recovery without access.invalidate() and launches shutdown() outside State.runLock.
      final taskRemStart = vpnKt.indexOf('override fun onTaskRemoved(');
      final taskRemEnd = vpnKt.indexOf('override fun onDestroy()', taskRemStart);
      final taskRemBlock = vpnKt.substring(taskRemStart, taskRemEnd);
      expect(taskRemBlock, contains('VpnRecoveryStore(this).clear()'));
      expect(taskRemBlock, isNot(contains('invalidate()')));
      expect(taskRemBlock, contains('GlobalState.launch { shutdown("task_removed") }'));
      expect(taskRemBlock, isNot(contains('State.runLock')));

      // 4) RemoteService.requestTaskRemovalStop uses service-scoped launch instead of GlobalState.launch, so onDestroy cancels it.
      final reqTaskStart = remoteKt.indexOf('private fun requestTaskRemovalStop()');
      final reqTaskEnd = remoteKt.indexOf('private fun handleServiceDisconnected(', reqTaskStart);
      final reqTaskBlock = remoteKt.substring(reqTaskStart, reqTaskEnd);
      expect(reqTaskBlock, contains('launch {\n            runLock.withLock {'));
      expect(reqTaskBlock, isNot(contains('GlobalState.launch')));
      expect(remoteKt, contains('serviceJob.cancel()'));
    });

    test('STAB-051: SetupAction has no convergence follow-up for STARTING/STOPPING transitional states, and handleStop restarts UI stats timer when native enters STOPPING', () async {
      // Executable policy proof: both STARTING and STOPPING map to pending (no-op in reconcileNativeSession).
      expect(nativeSessionUiStateFor('STARTING'), NativeSessionUiState.pending);
      expect(nativeSessionUiStateFor('STOPPING'), NativeSessionUiState.pending);

      final setupDart = await File(
        'lib/providers/actions/setup_action.dart',
      ).readAsString();

      // 1) reconcileNativeSession treats pending as a pure no-op without scheduling any follow-up reconcile.
      final recStart = setupDart.indexOf('Future<void> reconcileNativeSession()');
      final recEnd = setupDart.indexOf('Future<bool> handleStop()', recStart);
      final recBlock = setupDart.substring(recStart, recEnd);
      expect(recBlock, contains('case NativeSessionUiState.pending:\n        break;'));

      // 2) initStatus consumes needInitStatus = false and returns after one reconcile on STARTING/STOPPING.
      final initStart = setupDart.indexOf('Future<void> initStatus()');
      final initEnd = setupDart.indexOf('Future<void> updateStatus(', initStart);
      final initBlock = setupDart.substring(initStart, initEnd);
      final transIdx = initBlock.indexOf("if (sessionState == 'STARTING' || sessionState == 'STOPPING')");
      expect(transIdx, greaterThan(0));
      final transBranch = initBlock.substring(transIdx, initBlock.indexOf('return;', transIdx) + 7);
      expect(transBranch, contains('globalState.needInitStatus = false;'));
      expect(transBranch, contains('await reconcileNativeSession();'));
      expect(transBranch, isNot(contains('initCore(')));
      expect(transBranch, isNot(contains('Timer')));

      // 3) handleStop calls resumeUiStatsTimerIfNeeded() whenever _sessionState != 'STOPPED' (including STOPPING).
      final stopStart = setupDart.indexOf('Future<bool> handleStop()');
      final stopEnd = setupDart.indexOf('Future handleSmartStopLocal()', stopStart);
      final stopBlock = setupDart.substring(stopStart, stopEnd);
      expect(stopBlock, contains("if (_sessionState != 'STOPPED')"));
      expect(stopBlock, contains('resumeUiStatsTimerIfNeeded();'));
    });
  });
}
