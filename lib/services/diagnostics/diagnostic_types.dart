part of 'beta_diagnostics.dart';

enum DiagnosticBuild {
  beta('Beta'),
  profile('Profile');

  const DiagnosticBuild(this.label);
  final String label;

  static const current = kProfileMode ? profile : beta;
}

// Shared vocabulary for the app and the Android diagnostic store.
enum DiagnosticEvent {
  ipSuccess,
  ipPartial,
  ipFailed,
  ipCancelled,
  ipTimeout,
  ipSource1,
  ipSource2,
  ipSource3,
  ipSource4,
  ipSource5,
  ipSource6,
  ipSourceTimeout,
  ipSourceNetwork,
  ipSourceInvalid,
  ipSourceUnknown,
  coreNotReady,
  providerReady,
  providerFailed,
  providerTimeout,
  providerUnavailable,
  providerCancelled,
  selectionApplied,
  selectionFailed,
  selectionUnconfirmed,
  profileUpdated,
  profileFailed,
  profileCancelled,
  configApplied,
  configFailed,
  configFallback,
  configDegraded,
  backupCreated,
  backupFailed,
  restoreSuccess,
  restoreFailed,
  restorePartial,
  resourceSuccess,
  resourceFailed,
  probeFinished,
  probeFailed,
  probeCancelled,
  providerRefreshed,
  providerRefreshFailed,
  providerImported,
  providerImportFailed,
  providerRefreshUnknown,
  providerImportUnknown,
  selectionMirrorFailed,
  providerStreak,
  providerRecovered,
  profileAutomatic,
  profileManual,
  profileUrlImport,
  profileFileImport,
  profileEdit,
  profileDownloadFailed,
  profileValidationFailed,
  profileWriteFailed,
  profileApplied,
  profileApplyFailed,
  profileStreak,
  profileRecovered,
  settingsApplied,
  settingsRejected,
  settingsRolledBack,
  settingsRollbackFailed,
  settingsDeferred,
  preferenceRestoreFailed,
  backupSaved,
  backupSaveFailed,
  backupSaveCancelled,
  backupSaveUnknown,
  backupUploaded,
  backupUploadFailed,
  restoreRead,
  restoreReadFailed,
  restoreDownloaded,
  restoreDownloadFailed,
  resourceUnconfirmed,
  probeHealth,
  probeGpt,
  probeYoutube,
  probeAutomatic,
  probeManual,
  probePreparationFailed,
  probeNoSamples,
  probeNonePassed,
  probeCacheReadFailed,
  probeCacheWriteFailed,
  probeHealthAttempted,
  probeHealthValid,
  probeHealthPassed,
  probeGptAttempted,
  probeGptValid,
  probeGptPassed,
  probeYoutubeAttempted,
  probeYoutubeValid,
  probeYoutubePassed,
  coreTransportUnknown,
  coreRejected,
  coreParseFailed,
  coreConnectFailed,
  coreInitFailed,
  appFrameworkError,
  appReady,
  appInitFailed,
  appPreferenceCorrupt,
  configMaterialization,
  configOwnership,
  configInput,
  configParse,
  configDependencies,
  configListeners,
  configCommit,
  configStart,
  configProjection,
  ipSourceHttp,
  ipSourceTls,
  ipSourceRateLimit,
  providerRuleFailed,
  providerProxyFailed,
  coreMissingProvider,
  coreMissingStats,
  coreMissingOther,
  ipWinner1,
  ipWinner2,
  ipWinner3,
  ipWinner4,
  ipWinner5,
  ipWinner6,
  vpnStarted,
  vpnStartFailed,
  vpnStopped,
  vpnStopFailed,
  vpnRevoked,
  vpnPermissionDenied,
  vpnRecovered,
  vpnRecoveryFailed,
  vpnRecoveryRetry,
  smartPaused,
  smartResumed,
  smartTransitionFailed,
  handoverCleaned,
  handoverFailed,
  coreListenerFailed,
  exitCrash,
  exitAnr,
  exitLowMemory,
  exitRequested,
  exitUnknown,
  mainStarted,
  remoteStarted,
  vpnRevokePending,
  operationInterrupted,
  operationPending,
  mainMemory,
  remoteMemory,
  vpnRecoveryCancelledByStop,
  vpnUnexpectedRestart,
  vpnServiceLost,
  vpnStateMismatch,
  vpnStartRejected,
  vpnCommandUnknown,
  recoveryProtectionLost,
  recoveryProtectionRestored,
  networkChanged,
  smartRetryExhausted,
  manualResumeSaveFailed,
  providerAutoSuccess,
  providerAutoFailed,
  remoteExitCrash,
  remoteExitAnr,
  remoteExitLowMemory,
  remoteExitRequested,
  remoteExitUnknown,
  remoteConfirmed,
  remoteCoverageGap,
  diagnosticWrite,
  diagnosticQueue,
  diagnosticWriteFailed,
  smartUserResume,
  smartPolicyResume,
  smartManualPause,
  smartWifiPause,
  smartAppPause,
  smartBothPause,
  smartOverrideSet,
  smartOverrideMoved,
  smartOverrideExpired,
  smartRulesChanged,
  smartOverrideLost,
  listenerPortBusy,
}

enum DiagnosticOperation {
  ip,
  profile,
  selection,
  config,
  backup,
  restore,
  provider,
  resource,
  probe,
  providerRefresh,
  providerImport,
  settings,
  backupSave,
  backupUpload,
  restoreRead,
  restoreDownload,
  healthProbe,
  gptProbe,
  youtubeProbe,
  core,
}

/// Captures the opt-in interval without starting an operation or sending I/O.
class DiagnosticScope {
  const DiagnosticScope._(this._generation);

  final int _generation;

  void record(DiagnosticEvent event, {int? durationMs}) {
    if (_generation == BetaDiagnostics._generation) {
      BetaDiagnostics.record(event, durationMs: durationMs);
    }
  }

  // Count the first signal in each 10-second burst without a timer. Preserve
  // the caller's opt-in interval even when an old request returns after clear.
  void recordIncident(DiagnosticEvent event, {DiagnosticEvent? detail}) {
    if (_generation != BetaDiagnostics._generation ||
        !BetaDiagnostics.available) {
      return;
    }
    final watch = BetaDiagnostics._bursts.putIfAbsent(event, Stopwatch.new);
    if (watch.isRunning && watch.elapsedMilliseconds < 10000) return;
    watch
      ..reset()
      ..start();
    BetaDiagnostics.record(event);
    if (detail != null) BetaDiagnostics.record(detail);
  }

  DiagnosticTicket begin(DiagnosticOperation operation) =>
      _generation == BetaDiagnostics._generation
      ? BetaDiagnostics.begin(operation)
      : DiagnosticTicket._(-1, null);
}

/// Scoped to one opt-in interval. Never retain a raw payload or subscriber id.
class DiagnosticTicket {
  DiagnosticTicket._(this._generation, this._start, [this._series]);

  final _Series? _series;

  final int _generation;
  final Map<String, Object>? _start;
  bool _closed = false;

  bool get _current => !_closed && _generation == BetaDiagnostics._generation;

  void recordSource(int sourceIndex) {
    if (_current) BetaDiagnostics.recordSource(sourceIndex);
  }

  void record(DiagnosticEvent event, {int? durationMs, int count = 1}) {
    if (_current) {
      BetaDiagnostics.record(event, durationMs: durationMs, count: count);
    }
  }

  void finish(DiagnosticEvent event, {int? durationMs}) {
    if (!_current) return;
    final start = _start;
    if (start == null) {
      _closed = true;
      BetaDiagnostics.record(event, durationMs: durationMs);
      return;
    }
    if (event.index >= DiagnosticEvent.vpnStarted.index) {
      cancel();
      return;
    }
    _closed = true;
    final ms = BetaDiagnostics._observe(event, durationMs);
    BetaDiagnostics._reserved--;
    // Send the terminal result and close its ticket in the same reserved slot.
    BetaDiagnostics._dispatch('finish', {
      ...start,
      'event': event.name,
      'durationMs': ?ms,
    });
    _series?.end(event);
  }

  void cancel() {
    if (!_current) return;
    _closed = true;
    final start = _start;
    if (start == null) return;
    BetaDiagnostics._reserved--;
    BetaDiagnostics._dispatch('end', start);
    _series?.end(null);
  }
}

// One active context per operation. Overlaps, unknown outcomes and gaps
// invalidate the chain. No context token ever crosses the platform channel.
class _Series {
  _Series(this._profile);

  final bool _profile;
  int _active = 0;
  Object? _context;
  int _failures = 0;
  final _elapsed = Stopwatch();

  void reset() {
    _context = null;
    _failures = 0;
    _elapsed.stop();
  }

  void begin(Object? context) {
    _active++;
    if (_active != 1 || context == null) {
      reset();
      return;
    }
    if (_context != context) reset();
    _context = context;
  }

  void end(DiagnosticEvent? outcome) {
    _active--;
    if (_context == null) return;
    final failure = _profile
        ? DiagnosticEvent.profileFailed
        : DiagnosticEvent.providerRefreshFailed;
    final success = _profile
        ? DiagnosticEvent.profileUpdated
        : DiagnosticEvent.providerRefreshed;
    if (outcome == failure) {
      if (_failures++ == 0) {
        _elapsed
          ..reset()
          ..start();
      }
      if (_failures >= 2) {
        BetaDiagnostics.record(
          _profile
              ? DiagnosticEvent.profileStreak
              : DiagnosticEvent.providerStreak,
          count: _failures.clamp(2, 1000000).toInt(),
        );
      }
      return;
    }
    if (_failures != 0 && outcome == success) {
      BetaDiagnostics.record(
        _profile
            ? DiagnosticEvent.profileRecovered
            : DiagnosticEvent.providerRecovered,
        durationMs: _elapsed.elapsedMilliseconds,
      );
    }
    reset();
  }
}

typedef DiagnosticTask = ({int count, int maxMs});

class DiagnosticRow {
  const DiagnosticRow({
    required this.event,
    required this.hourMs,
    required this.count,
    required this.firstMs,
    required this.lastMs,
    required this.maxMs,
    this.peakMb = -1,
    this.tasks = const {},
  });

  final DiagnosticEvent event;
  final int hourMs;
  final int count;
  final int firstMs;
  final int lastMs;
  final int maxMs;
  final int peakMb;
  final Map<DiagnosticOperation, DiagnosticTask> tasks;
}

class DiagnosticSnapshot {
  const DiagnosticSnapshot({
    required this.enabled,
    required this.version,
    required this.build,
    required this.sinceMs,
    required this.nowMs,
    required this.lost,
    required this.rows,
    this.exitHistoryAvailable = false,
    this.unconfirmed = 0,
  });

  final bool enabled;
  final String version;
  final int build;
  final int sinceMs;
  final int nowMs;
  final int lost;
  final List<DiagnosticRow> rows;
  final bool exitHistoryAvailable;
  final int unconfirmed;
}
