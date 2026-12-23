part of '../action.dart';

bool shouldFullSetupOnInit({required bool isRunning, required bool autoRun}) {
  return isRunning || autoRun;
}

bool shouldClearTaskRemovalStop({
  required bool isStart,
  required bool isInit,
}) {
  return isStart && !isInit;
}

bool sessionRequiresFullSetup(String? sessionState) {
  return sessionState == 'RUNNING' || sessionState == 'STARTING';
}

bool shouldSkipConnectMinDelay(String? sessionState) {
  return sessionState == 'RUNNING';
}

bool shouldDeferInitCoreGroups(String? sessionState) {
  return sessionState == 'RUNNING';
}

@visibleForTesting
bool shouldInitCoreForceApply({
  required bool wasInitialized,
  required bool deferGroupSetup,
  required bool callerOwnsProfileActivation,
  required bool hasCurrentProfile,
  required bool groupsNeedRefresh,
}) {
  if (deferGroupSetup || callerOwnsProfileActivation || !hasCurrentProfile) {
    return false;
  }
  return !wasInitialized || groupsNeedRefresh;
}

bool shouldRestoreSmartPaused(
  String? sessionState, {
  bool smartPaused = false,
}) {
  return sessionState == 'PAUSED' || smartPaused;
}

/// PAUSED reopen must bind/init Flutter Core without starting VPN or applyProfile.
bool shouldAttachCoreWithoutVpnSetup(String? sessionState) {
  return sessionState == 'PAUSED';
}

/// Binder death from Android ServiceConnection / ServiceDelegate, not a VPN error.
@visibleForTesting
bool isRemoteServiceDisconnectMessage(String message) {
  final text = message.trim();
  if (text.isEmpty) return true;
  return text == 'Service disconnected' ||
      text == 'Service binding ended unexpectedly' ||
      text == 'Binder empty' ||
      text.startsWith('Binder is not of type ') ||
      text.startsWith('Failed to link to death');
}

/// This APK already has a session the user would notice disappearing.
@visibleForTesting
bool hasProtectableVpnSession({
  required bool vpnUiRunning,
  required bool smartPaused,
  String? nativeSession,
}) {
  if (vpnUiRunning || smartPaused) return true;
  return switch (nativeSession) {
    'RUNNING' || 'PAUSED' || 'STARTING' || 'STOPPING' => true,
    _ => false,
  };
}

/// Idle preload may bind `:remote` without a VPN. Losing that binder is noise.
@visibleForTesting
bool shouldNotifyRemoteServiceLoss({
  required String message,
  required bool hasSession,
}) {
  if (message.trim().isEmpty) return false;
  if (hasSession) return true;
  return !isRemoteServiceDisconnectMessage(message);
}

bool shouldHandleCoreCrash({
  required bool coreConnected,
  required bool hasProtectableSession,
}) {
  return coreConnected || hasProtectableSession;
}

bool shouldNotifyCoreCrash({
  required bool hasProtectableSession,
  required bool appResumed,
  required String message,
}) {
  return hasProtectableSession &&
      appResumed &&
      message.trim().isNotEmpty;
}

/// After native smartResume, startListener only when Core is already attached.
bool shouldStartListenerAfterSmartResume({
  required bool suspend,
  required bool coreReady,
}) {
  return !suspend && coreReady;
}

enum NativeSessionUiState { running, paused, stopped, pending }

@visibleForTesting
bool setupOutcomeConfirmsRuntimeActivation(SetupConfigOutcome outcome) {
  return outcome == SetupConfigOutcome.applied ||
      outcome == SetupConfigOutcome.unchanged;
}

NativeSessionUiState nativeSessionUiStateFor(String? sessionState) {
  return switch (sessionState) {
    'RUNNING' => NativeSessionUiState.running,
    'PAUSED' => NativeSessionUiState.paused,
    'STOPPED' => NativeSessionUiState.stopped,
    _ => NativeSessionUiState.pending,
  };
}

void convergeFullStopProviders({
  required void Function() clearManualOverride,
  required void Function() clearSmartStopped,
}) {
  clearManualOverride();
  clearSmartStopped();
}

/// User-tap start uses the same applyProfile → TUN order as init.
/// Differences: silence loading, stop VPN if apply/start fails, and do not seed runTime at 0.
({bool silence, bool stopOnFailure, bool seedRunTimeAtZero}) vpnStartPolicy({
  required bool isInit,
}) {
  return (silence: !isInit, stopOnFailure: !isInit, seedRunTimeAtZero: isInit);
}

bool shouldReconnectCoreOnResume({
  required bool isAndroid,
  required bool isRunning,
  required bool hasGroups,
}) {
  return isAndroid && (isRunning || !hasGroups);
}
