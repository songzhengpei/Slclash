part of '../action.dart';

@Riverpod(keepAlive: true)
class BackupAction extends _$BackupAction {
  @override
  void build() {}

  // Restore releases the file gates before updating currentProfileIdProvider.
  // Do not pair a newly restored source set with the old selected ID.
  int _restores = 0;

  Future<String> backup() async {
    final operation = BetaDiagnostics.begin(DiagnosticOperation.backup);
    final watch = Stopwatch()..start();
    var event = DiagnosticEvent.backupFailed;
    try {
      final path = await _createArchive();
      if (path.isNotEmpty) event = DiagnosticEvent.backupCreated;
      return path;
    } finally {
      operation.finish(event, durationMs: watch.elapsedMilliseconds);
    }
  }

  Future<String> _createArchive() async {
    final bytes = await buildCommittedBackup(
      db: database,
      profilesDirectory: await appPath.profilesPath,
      workerArchivePath: await appPath.workerUnifiedArchivePath,
      readCurrentId: () {
        if (_restores != 0) throw StateError('Backup restore in progress');
        return ref.read(currentProfileIdProvider);
      },
      captureFileProviders: () {
        final proxies = ref.read(proxiesActionProvider.notifier);
        final identity = proxies.captureRuntimeProfileIdentity();
        final record = settingsRuntimeRecord.value;
        final owner = record?.profileOwner;
        if (identity == null ||
            owner == null ||
            record?.config.currentProfileId != identity.profileId) {
          return null;
        }
        return (
          profileId: identity.profileId,
          owner: owner,
          current: () =>
              identical(record, settingsRuntimeRecord.value) &&
              proxies.isRuntimeIdentityActive(identity),
          providers: () => coreController.getExternalProviders(
            requireResponse: true,
          ),
        );
      },
      normalizeProviderContent: (bytes) async {
        final ready = await ensureRestoreValidationCoreReady(
          isConnected: coreController.isCompleted,
          connectCore: ref.read(coreActionProvider.notifier).connectCore,
          isCoreInitialized: () async => coreController.isInit,
          initializeCore: () =>
              coreController.init(ref.read(versionProvider)),
        );
        if (!ready) {
          throw StateError(currentAppLocalizations.proxyCoreCannotReadProvider);
        }
        return coreController.normalizeProviderContent(bytes);
      },
    );
    final target = File(await appPath.tempFilePath);
    await target.writeAsBytes(bytes, flush: true);
    return target.path;
  }

  Future<BackupRestoreOutcome> restore({
    required PreparedRestore prepared,
    required RestoreStrategy strategy,
    DiagnosticScope? scope,
  }) async {
    ++_restores;
    final operation = (scope ?? BetaDiagnostics.scope()).begin(DiagnosticOperation.restore);
    final watch = Stopwatch()..start();
    var event = DiagnosticEvent.restoreFailed;
    try {
      final result = await _restore(prepared, strategy);
      if (result.committed) {
        event = result.activationSucceeded
            ? DiagnosticEvent.restoreSuccess
            : DiagnosticEvent.restorePartial;
      }
      return result;
    } finally {
      --_restores;
      operation.finish(event, durationMs: watch.elapsedMilliseconds);
    }
  }

  Future<BackupRestoreOutcome> _restore(
    PreparedRestore prepared,
    RestoreStrategy restoreStrategy,
  ) async {
    final restoreWatch = Stopwatch()..start();
    commonPrint.log(
      'backup-restore:start strategy=${restoreStrategy.name} profileCount=${prepared.subscriptions}',
    );
    final coreWatch = Stopwatch()..start();
    final coreReady = await ensureRestoreValidationCoreReady(
      isConnected: coreController.isCompleted,
      connectCore: ref.read(coreActionProvider.notifier).connectCore,
      isCoreInitialized: () async => coreController.isInit,
      initializeCore: () => coreController.init(ref.read(versionProvider)),
    );
    commonPrint.log(
      'backup-restore:core-ready elapsedMs=${coreWatch.elapsedMilliseconds} ready=$coreReady',
    );
    if (!coreReady) {
      throw StateError(currentAppLocalizations.proxyCoreCannotValidateBackup);
    }
    final result =
        await UnifiedBackupService(
          database: database,
          paths: RestorePaths(
            profilesDirectory: await appPath.profilesPath,
            scriptsDirectory: await appPath.scriptsDirPath,
            workerUnifiedArchivePath: await appPath.workerUnifiedArchivePath,
          ),
          validateProfileYaml: (profileId, bytes) async {
            final temporary = File(await appPath.tempFilePath);
            try {
              await temporary.writeAsBytes(bytes, flush: true);
              final message = await coreController.validateConfig(
                temporary.path,
              );
              if (message.isNotEmpty) throw message;
            } finally {
              await temporary.safeDelete();
            }
          },
          prepareRestore: () async {
            final channel = service;
            if (channel == null) throw StateError('Native service unavailable');
            await channel.prepareRestore();
          },
          readConfig: preferences.getRestoreConfig,
          compareAndSetConfig: preferences.compareAndSetRestoreConfig,
          writeConfig: preferences.saveConfig,
          onProgress: (stage, profileCount) {
            commonPrint.log(
              'backup-restore:$stage elapsedMs=${restoreWatch.elapsedMilliseconds} '
              'profileCount=${profileCount ?? '-'}',
            );
          },
        ).restorePrepared(
          prepared,
          override: restoreStrategy == RestoreStrategy.override,
        );
    final restoredProfiles = await database.profilesDao.query().get();
    commonPrint.log(
      'backup-restore:state-reloaded elapsedMs=${restoreWatch.elapsedMilliseconds} '
      'profileCount=${restoredProfiles.length} currentProfileId=${result.currentProfileId}',
    );
    settingsRuntimeRecord.value = null;
    stoppedRuntimeDocument.value = null;
    ref.read(profilesProvider.notifier).resetFromRestore(restoredProfiles);
    ref.read(providersProvider.notifier).clear();
    ref.read(groupsProvider.notifier).value = const [];
    ref.read(groupsOwnerProfileIdProvider.notifier).set(null);
    ref.read(proxyGroupsSnapshotProvider.notifier).none();
    ref.read(delayDataSourceProvider.notifier).value = const {};
    ref
        .read(proxiesActionProvider.notifier)
        .beginRuntimeProfileTransition(result.currentProfileId);
    ref.read(currentProfileIdProvider.notifier).value = result.currentProfileId;
    if (result.config case final restoredConfig?) {
      ref.read(appSettingProvider.notifier).value =
          restoredConfig.appSettingProps;
      ref.read(windowSettingProvider.notifier).value =
          restoredConfig.windowProps;
      ref.read(vpnSettingProvider.notifier).value = restoredConfig.vpnProps;
      ref.read(networkSettingProvider.notifier).value =
          restoredConfig.networkProps;
      ref.read(themeSettingProvider.notifier).value = restoredConfig.themeProps;
      ref.read(davSettingProvider.notifier).value = restoredConfig.davProps;
      ref.read(configOverridesProvider.notifier).value =
          restoredConfig.configOverrides;
      ref.read(hotKeyActionsProvider.notifier).value =
          restoredConfig.hotKeyActions;
      ref.read(proxiesStyleSettingProvider.notifier).value =
          restoredConfig.proxiesStyleProps;
      ref.read(patchClashConfigProvider.notifier).value =
          restoredConfig.patchClashConfig;
    } else if (await preferences.getRestoreConfig() case final persisted?) {
      if (persisted.configOverrides != ref.read(configOverridesProvider)) {
        ref.read(configOverridesProvider.notifier).value =
            persisted.configOverrides;
      }
    }
    ref.invalidate(overrideScopeProvider);
    final readiness = await ref
        .read(proxiesActionProvider.notifier)
        .ensureCurrentProfileReady(forceApply: true);
    final succeeded =
        readiness.status == ProviderReadinessStatus.ready ||
        readiness.status == ProviderReadinessStatus.noProviders;
    commonPrint.log(
      'backup-restore:completed elapsedMs=${restoreWatch.elapsedMilliseconds} '
      'committed=true activation=${readiness.status.name} '
      'providerCount=${readiness.providerCount} groupCount=${readiness.groupCount}',
      logLevel: succeeded ? LogLevel.info : LogLevel.warning,
    );
    return BackupRestoreOutcome(
      committed: true,
      activationSucceeded: succeeded,
      activationError: succeeded
          ? null
          : readiness.error?.toString() ??
                'Provider and proxy groups are not ready yet',
      providerReadinessStatus: readiness.status,
    );
  }
}
