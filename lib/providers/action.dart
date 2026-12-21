import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart' show CancelToken;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:fl_clash/services/lifecycle_intent.dart';
import 'package:fl_clash/services/dashboard_archive.dart';
import 'package:fl_clash/services/selection_commit.dart';
import 'package:fl_clash/services/overview_traffic_history.dart';
import 'package:fl_clash/services/overview_traffic_timing.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:fl_clash/services/settings/settings_commit.dart';
import 'package:fl_clash/services/backup/restore_service.dart';
import 'package:fl_clash/services/backup/unified_backup_service.dart';
import 'package:fl_clash/services/mihomo_config/source_config.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/structural_config_diff.dart';
import 'package:fl_clash/services/mihomo_config/runtime_config_commit.dart';
import 'package:fl_clash/services/profile_operation.dart';
import 'package:fl_clash/services/profile_source_mutation.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:fl_clash/services/providers/provider_readiness_service.dart';
import 'package:fl_clash/services/providers/provider_side_load.dart';
import 'package:fl_clash/services/unified_backup_export/source_snapshot.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/update_failure.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:yaml/yaml.dart';

part 'generated/action.g.dart';

/// Real-time traffic speed for speed text display.
/// Updated every 1s. Separate from [trafficsProvider] (chart data, 2-3s).
final currentSpeedNotifier = ValueNotifier<Traffic>(const Traffic());

final dashboardTrafficReaderProvider = Provider<Future<TrafficSnapshot?> Function(bool)>(
  (_) => coreController.getDashboardTrafficSnapshot,
);

/// Totals can outlive a pause or scope change. Keep their actual counter
/// scope until a valid replacement arrives, even when both counts match.
final overviewTotalScopeProvider = NotifierProvider<OverviewTotalScope, bool?>(
  OverviewTotalScope.new,
);

class OverviewTotalScope extends Notifier<bool?> {
  @override
  bool? build() => null;

  void publish(Traffic total, {required bool? onlyProxy}) {
    if (ref.read(totalTrafficProvider) != total) {
      ref.read(totalTrafficProvider.notifier).value = total;
    }
    state = onlyProxy;
  }
}

// Weak, identity-based tokens. Replacing an object breaks the diagnostic
// sequence rather than joining different sources with matching labels.
final _sourceTokens = Expando<Object>();
Object? _sourceToken(Object source) {
  if (!BetaDiagnostics.available) return null;
  return _sourceTokens[source] ??= Object();
}

/// A provider's existing groups may still be ready after a failed refresh.
/// Keep this command's receipt independent of readiness and UI refresh.
DiagnosticEvent? providerWriteOutcome(
  String? message, {
  required bool importing,
  required String stale,
}) {
  if (message == null || message == stale) return null;
  if (message == CoreCommandOutcome.unconfirmed || message == providerFileUnconfirmed) {
    return importing
        ? DiagnosticEvent.providerImportUnknown
        : DiagnosticEvent.providerRefreshUnknown;
  }
  if (message.isEmpty) {
    return importing
        ? DiagnosticEvent.providerImported
        : DiagnosticEvent.providerRefreshed;
  }
  return importing
      ? DiagnosticEvent.providerImportFailed
      : DiagnosticEvent.providerRefreshFailed;
}

@visibleForTesting
DiagnosticEvent appliedConfigDiagnostic({
  required bool recovered,
  required bool degraded,
}) {
  // A replay may itself have fallen back to a temporary empty configuration.
  if (degraded) return DiagnosticEvent.configDegraded;
  return recovered
      ? DiagnosticEvent.configFallback
      : DiagnosticEvent.configApplied;
}

@visibleForTesting
Future<void> runAutoProfileRefreshLoop({
  required Iterable<Profile> capturedProfiles,
  required Future<void> Function(Profile profile) refresh,
  required void Function(Object error) onError,
}) async {
  for (final profile in capturedProfiles) {
    if (!profile.autoUpdate) continue;
    final isNotNeedUpdate = profile.lastUpdateDate
        ?.add(profile.autoUpdateDuration)
        .isBeforeNow;
    if (isNotNeedUpdate == false || profile.type == ProfileType.file) {
      continue;
    }
    try {
      await refresh(profile);
    } catch (error) {
      onError(error);
    }
  }
}

@visibleForTesting
Future<void> runAuthoritativeProfileDelete({
  required Future<void> Function() commitDatabaseDelete,
  required void Function() applyCommittedProjection,
  required FutureOr<void> Function() updateDesiredProfile,
  required Future<void> Function() cleanupResources,
}) async {
  await commitDatabaseDelete();
  applyCommittedProjection();
  await updateDesiredProfile();
  await cleanupResources();
}

@visibleForTesting
Future<void> convergeDesiredProfileAfterDelete({
  required int deletedProfileId,
  required int? currentProfileId,
  required List<Profile> remainingProfiles,
  required void Function(int? profileId) setCurrentProfileId,
  required Future<void> Function() stopLastProfile,
}) async {
  if (currentProfileId != deletedProfileId) return;
  if (remainingProfiles.isNotEmpty) {
    setCurrentProfileId(remainingProfiles.first.id);
    return;
  }
  setCurrentProfileId(null);
  await stopLastProfile();
}

final class ProfileResourceCleanupException implements Exception {
  const ProfileResourceCleanupException(this.message);

  final String message;

  @override
  String toString() => message;
}

final class RuntimeConfigPostUpdateContext {
  const RuntimeConfigPostUpdateContext({
    required this.lease,
    required this.targetProfile,
  });

  final RuntimeConfigCommitLease lease;
  final Profile? targetProfile;

  int? get targetProfileId => targetProfile?.id;
}

// Settings can replace providers without changing the active profile. Check
// the same read again after loading groups, before publishing either result.
@visibleForTesting
final class ProviderCardReads {
  int _latest = 0;

  int get latest => _latest;
  int begin() => ++_latest;

  void requireLatest(int request) {
    if (request != _latest) throw StateError('Provider read superseded');
  }
}

@visibleForTesting
Future<bool> fetchAndPublishRuntimeProjection<T>({
  required int targetProfileId,
  required int? Function() currentProfileId,
  required Future<T> Function() fetch,
  required void Function(T value) publish,
}) async {
  if (currentProfileId() != targetProfileId) return false;
  final value = await fetch();
  if (currentProfileId() != targetProfileId) return false;
  publish(value);
  return true;
}

@visibleForTesting
Future<bool> warmUpRuntimeDelaysForProfile({
  required int targetProfileId,
  required int? Function() currentProfileId,
  required Future<void> Function(void Function(Delay delay) onDelay) warmUp,
  required void Function(Delay delay) publish,
}) async {
  if (currentProfileId() != targetProfileId) return false;
  await warmUp((delay) {
    if (currentProfileId() == targetProfileId) {
      publish(delay);
    }
  });
  return currentProfileId() == targetProfileId;
}

@visibleForTesting
void scheduleRuntimeProjectionRefresh({
  required Debouncer scheduler,
  required Object tag,
  required int? expectedProfileId,
  required int? Function() currentProfileId,
  required void Function() refresh,
  Duration? duration,
}) {
  scheduler.call(tag, () {
    if (expectedProfileId != null && currentProfileId() != expectedProfileId) {
      return;
    }
    refresh();
  }, duration: duration);
}

class BackupRestoreOutcome {
  const BackupRestoreOutcome({
    required this.committed,
    required this.activationSucceeded,
    this.activationError,
    this.providerReadinessStatus,
  });

  final bool committed;
  final bool activationSucceeded;
  final String? activationError;
  final ProviderReadinessStatus? providerReadinessStatus;
}

Future<BackupRestoreOutcome> activateCommittedRestore({
  required Future<bool> Function() applyProfile,
  required Future<void> Function() updateGroups,
}) async {
  try {
    if (!await applyProfile()) {
      return const BackupRestoreOutcome(
        committed: true,
        activationSucceeded: false,
        activationError: 'The proxy core rejected the restored profile',
      );
    }
    await updateGroups();
    return const BackupRestoreOutcome(
      committed: true,
      activationSucceeded: true,
    );
  } catch (_) {
    return const BackupRestoreOutcome(
      committed: true,
      activationSucceeded: false,
      activationError: 'The proxy core could not reload the restored profile',
    );
  }
}

/// Source import needs a usable core, but must not start a VPN session.
Future<T> runProfileSourceWithReadyCore<T>({
  required Future<bool> Function() ensureReady,
  required Future<T> Function() operation,
}) async {
  if (!await ensureReady()) {
    throw StateError('Proxy core initialization failed. Please retry.');
  }
  return operation();
}

Future<bool> ensureRestoreValidationCoreReady({
  required bool isConnected,
  required Future<bool> Function() connectCore,
  required Future<bool> Function() isCoreInitialized,
  required Future<bool> Function() initializeCore,
}) async {
  if (!isConnected && !await connectCore()) return false;
  if (await isCoreInitialized()) return true;
  return initializeCore();
}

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

bool hasExternalProviderDefinitions(ClashConfig config) {
  return config.proxyProviders.isNotEmpty || config.ruleProviders.isNotEmpty;
}

({bool external, bool proxy}) parseProfileProviderDefinitions(String source) {
  final document = loadYaml(source);
  if (document is! YamlMap) return (external: false, proxy: false);

  bool hasEntries(String key) {
    final value = document[key];
    return value is Map && value.isNotEmpty;
  }

  final proxy = hasEntries('proxy-providers');
  final rule = hasEntries('rule-providers');
  return (external: proxy || rule, proxy: proxy);
}

String _profileBytesFingerprint(Uint8List bytes) => sha256.convert(bytes).toString();

Future<({bool external, bool proxy})> readProfileProviderDefinitions(
  int profileId,
) async {
  final profilePath = await appPath.getProfilePath(profileId.toString());
  final source = await File(profilePath).readAsString();
  return compute(parseProfileProviderDefinitions, source);
}

@Riverpod(keepAlive: true)
class CommonAction extends _$CommonAction {
  @override
  void build() {}

  void updateStart() {
    ref
        .read(setupActionProvider.notifier)
        .updateStatus(!ref.read(isStartProvider));
  }

  void updateSpeedStatistics() {
    ref
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(showTrayTitle: !state.showTrayTitle));
  }

  void updateMode() {
    ref.read(patchClashConfigProvider.notifier).update((state) {
      final index = Mode.values.indexWhere((item) => item == state.mode);
      if (index == -1) return state;
      final nextIndex = index + 1 > Mode.values.length - 1 ? 0 : index + 1;
      return state.copyWith(mode: Mode.values[nextIndex]);
    });
  }

  void updateRunTime() {
    final startTime = ref.read(setupActionProvider.notifier).startTime;
    if (startTime != null) {
      final startTimeStamp = startTime.millisecondsSinceEpoch;
      final nowTimeStamp = DateTime.now().millisecondsSinceEpoch;
      ref.read(runTimeProvider.notifier).value = nowTimeStamp - startTimeStamp;
    } else {
      ref.read(runTimeProvider.notifier).value = null;
    }
  }

  Future<void> updateTraffic() async {
    final generation = overviewTrafficHistory.generation;
    final onlyStatisticsProxy = ref.read(
      appSettingProvider.select((state) => state.onlyStatisticsProxy),
    );
    final snapshot = await ref.read(dashboardTrafficReaderProvider)(
      onlyStatisticsProxy,
    );
    if (snapshot == null ||
        !ref.mounted ||
        generation != overviewTrafficHistory.generation ||
        ref.read(appSettingProvider).onlyStatisticsProxy != onlyStatisticsProxy) {
      return;
    }
    ref.read(trafficsProvider.notifier).addTraffic(snapshot.traffic);
    ref.read(overviewTotalScopeProvider.notifier).publish(
      snapshot.totalTraffic,
      onlyProxy: onlyStatisticsProxy,
    );
  }

  Future<void> autoCheckUpdate() async {
    if (!request.updates.enabled || !ref.read(appSettingProvider).autoCheckUpdate) return;
    final res = await request.checkForUpdate();
    if (!ref.mounted || !ref.read(appSettingProvider).autoCheckUpdate) return;
    await checkUpdateResultHandle(data: res);
  }

  bool _showingUpdate = false;

  Future<void> checkUpdateResultHandle({
    UpdateCheck? data,
    bool isUser = false,
    bool switchChannel = false,
  }) async {
    if (_showingUpdate || (switchChannel && !isUser) ||
        (data?.apk != null && data!.apk!.crossChannel != switchChannel)) {
      return;
    }
    _showingUpdate = true;
    try {
      var status = data?.status ?? UpdateStatus.failed;
      final zh = _useChineseNotices;
      if (!request.updates.enabled) {
        if (isUser) await launchUrl(Uri.parse(officialReleasesPage));
        return;
      }
      while (status == UpdateStatus.manual || status == UpdateStatus.failed) {
        if (!isUser) return;
        final beta = request.updates.beta != switchChannel;
        final retry = await confirmUpdateCheckRetry(
          title: currentAppLocalizations.checkUpdate,
          beta: beta,
          zh: zh,
          status: status,
        );
        if (retry == false) {
          await launchUrl(Uri.parse(beta ? 'https://github.com/$repository/releases' : officialReleasesPage));
        }
        if (retry != true) return;
        data = await request.checkForUpdate(switchChannel: switchChannel);
        if (!ref.mounted) return;
        status = data.status;
      }
      if (data == null || status != UpdateStatus.available) {
        if (isUser) {
          await globalState.showCommonDialog<void>(
            child: UpdateStatusDialog(current: status == UpdateStatus.current),
          );
        }
        return;
      }
      final res = await globalState.showCommonDialog<bool>(
        child: UpdateAvailableDialog(
          tagName: data.tag,
          submits: utils.parseReleaseBody(data.body),
          hasApk: data.apk != null,
          isUser: isUser,
          switchTo: switchChannel
              ? (request.updates.beta ? UpdateChannel.stable : UpdateChannel.beta)
              : null,
        ),
      );
      if (res == true) {
        final apk = data.apk;
        if (apk == null) {
          await launchUrl(Uri.parse(officialReleasesPage));
          return;
        }
        await _downloadAndInstallUpdate(apk);
      } else if (!isUser && res == false) {
        ref
            .read(appSettingProvider.notifier)
            .update((state) => state.copyWith(autoCheckUpdate: false));
      }
    } finally {
      _showingUpdate = false;
    }
  }

  Future<void> _downloadAndInstallUpdate(AndroidUpdateApk apk) async {
    final context = globalState.navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    final progress = ValueNotifier<double?>(0);
    final installing = ValueNotifier<bool>(false);
    final cancel = CancelToken();
    ModalRoute<void>? progressRoute;
    var finished = false;
    final dialog = globalState.showCommonDialog<void>(
      context: context,
      dismissible: false,
      child: Builder(
        builder: (context) {
          progressRoute = ModalRoute.of<void>(context);
          return ValueListenableBuilder<bool>(
            valueListenable: installing,
            builder: (_, handedOff, _) => PopScope(
              canPop: !handedOff,
              child: UpdateDownloadProgressDialog(
                progress: progress,
                installing: handedOff,
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      if (!finished) cancel.cancel();
    });
    UpdateInstallOutcome outcome;
    try {
      outcome = await request.updates.install(
        apk: apk,
        cache: await appPath.cacheDir.future.timeout(const Duration(seconds: 10)),
        cancel: cancel,
        onReceiveProgress: (received, total) {
          if (cancel.isCancelled || finished) return;
          progress.value = total > 0 ? (received / total).clamp(0, 1) : null;
        },
        launch: (path, candidate) async {
          if (progressRoute == null) await WidgetsBinding.instance.endOfFrame;
          if (!context.mounted || cancel.isCancelled ||
              progressRoute?.isCurrent != true) {
            return UpdateInstallOutcome.cancelled;
          }
          installing.value = true;
          progress.value = 1;
          return await app?.installApk(path, candidate) ??
              UpdateInstallOutcome.unavailable;
        },
      );
    } catch (_) {
      outcome = UpdateInstallOutcome.unavailable;
    } finally {
      finished = true;
      if (progressRoute == null) await WidgetsBinding.instance.endOfFrame;
      final route = progressRoute;
      if (route != null && route.isActive) {
        route.navigator?.removeRoute(route);
      }
      await dialog;
      progress.dispose();
      installing.dispose();
    }
    commonPrint.log('update-install:${outcome.name}', logLevel: LogLevel.info);
    if (context.mounted && await confirmUpdateRetry(outcome) && context.mounted) {
      await _downloadAndInstallUpdate(apk);
    }
  }
}

Future<bool> confirmUpdateRetry(UpdateInstallOutcome outcome) async {
  final zh = _useChineseNotices;
  final message = switch (outcome) {
    UpdateInstallOutcome.launched ||
    UpdateInstallOutcome.cancelled ||
    UpdateInstallOutcome.busy => null,
    UpdateInstallOutcome.permissionRequired =>
      zh
          ? '请在系统设置中允许 SlClash 安装应用，授权后重新下载。'
          : 'Allow SlClash to install apps in Android settings, then download again.',
    UpdateInstallOutcome.rejected =>
      zh
          ? '安装包校验未通过，已阻止安装。'
          : 'Package verification failed. Installation blocked.',
    UpdateInstallOutcome.unavailable =>
      zh
          ? '请先查看系统是否已打开安装程序。'
          : 'Installer status unknown. Check system prompts first.',
    UpdateInstallOutcome.failed =>
      zh
          ? '下载或文件校验失败，请检查网络后重试。'
          : 'Download or file verification failed. Check the connection and try again.',
  };
  if (message == null) return false;
  return await globalState.showMessage(
        title: currentAppLocalizations.downloadUpdate,
        message: TextSpan(text: message),
        confirmText: zh ? '重新下载' : 'Download again',
      ) ==
      true;
}

bool get _useChineseNotices {
  final context = globalState.navigatorKey.currentContext;
  return context != null &&
      Localizations.maybeLocaleOf(context)?.languageCode == 'zh';
}

class UpdateDownloadProgressDialog extends StatelessWidget {
  const UpdateDownloadProgressDialog({
    super.key,
    required this.progress,
    required this.installing,
  });

  final ValueNotifier<double?> progress;
  final bool installing;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return CommonDialog(
      title: context.appLocalizations.downloadUpdate,
      child: ValueListenableBuilder<double?>(
        valueListenable: progress,
        builder: (_, value, _) {
          final percent = value == null ? null : (value * 100).floor();
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                constraints: const BoxConstraints(minHeight: 64),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: surge.fill,
                  borderRadius: BorderRadius.circular(surge.radii.card),
                  border: Border.all(color: surge.separator, width: 0.5),
                ),
                child: Row(
                  children: [
                    SizedBox.square(
                      dimension: 36,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          CircularProgressIndicator(
                            value: value,
                            strokeWidth: 3,
                            color: surge.primary,
                            backgroundColor: surge.separator,
                          ),
                          SlIcon(
                            SurgeIcons.download,
                            size: 18,
                            color: surge.primary,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        installing
                            ? (Localizations.localeOf(context).languageCode ==
                                      'zh'
                                  ? '正在打开安装程序'
                                  : 'Opening installer')
                            : percent == null
                            ? context.appLocalizations.downloadingApk
                            : context.appLocalizations.downloadingApkProgress(
                                percent,
                              ),
                        style: context.typography.rowTitle.copyWith(
                          color: surge.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  minHeight: 8,
                  value: value,
                  color: surge.primary,
                  backgroundColor: surge.fill,
                ),
              ),
              const SizedBox(height: 10),
              if (!installing)
                Text(
                  Localizations.localeOf(context).languageCode == 'zh'
                      ? '校验通过后，由你在系统中确认安装。'
                      : 'After verification, confirm installation in Android.',
                  style: context.typography.supporting.copyWith(
                    color: surge.textSecondary,
                  ),
                ),
              if (!installing)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(context.appLocalizations.cancel),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class UpdateAvailableDialog extends StatelessWidget {
  const UpdateAvailableDialog({
    super.key,
    required this.tagName,
    required this.submits,
    required this.isUser,
    required this.hasApk,
    required this.switchTo,
    this.renewal = useR50,
  });

  final String tagName;
  final List<String> submits;
  final bool isUser;
  final bool hasApk;
  final UpdateChannel? switchTo;
  final bool renewal;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final labels = context.appLocalizations;
    final channel = switch (switchTo) {
      UpdateChannel.beta => zh ? ' Beta 版' : 'Beta',
      UpdateChannel.stable => zh ? '正式版' : 'Stable',
      null => null,
    };
    final compact =
        MediaQuery.sizeOf(context).height < 460 ||
        MediaQuery.textScalerOf(context).scale(1) > 1.55;
    final action = !hasApk
        ? (zh ? '查看发布页' : 'View releases')
        : channel == null
        ? labels.download
        : zh
        ? '下载$channel'
        : 'Download $channel';
    final cancel = isUser
        ? labels.cancel
        : (zh ? '关闭自动检查' : 'Turn off auto-check');
    final controls = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (channel != null && hasApk) ...[
          Text(
            zh
                ? '安装后将改为自动检查$channel。'
                : 'After installation, automatic checks will use $channel.',
            key: const ValueKey('update-channel-notice'),
            style: context.typography.body.copyWith(color: surge.textPrimary),
          ),
          const SizedBox(height: 12),
        ],
        OverflowBar(
          alignment: MainAxisAlignment.end,
          spacing: 10,
          overflowSpacing: 4,
          overflowAlignment: OverflowBarAlignment.end,
          children: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(cancel, textAlign: TextAlign.center),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(action, textAlign: TextAlign.center),
            ),
          ],
        ),
      ],
    );
    return CommonDialog(
      renewal: renewal,
      title: labels.discoverNewVersion,
      overrideScroll: !compact,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240),
              child: SingleChildScrollView(
                key: const ValueKey('update-changes'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      tagName.takeFirstValid([labels.newVersion]),
                      style: context.typography.cardTitle.copyWith(
                        color: surge.textPrimary,
                      ),
                    ),
                    for (final text in submits) ...[
                      const SizedBox(height: 10),
                      _UpdateChangeItem(text: text),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          controls,
        ],
      ),
    );
  }
}

class UpdateStatusDialog extends StatelessWidget {
  const UpdateStatusDialog({
    super.key,
    required this.current,
    this.renewal = useR50,
  });
  final bool current;
  final bool renewal;

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final surge = SurgeTheme.of(context);
    return CommonDialog(
      renewal: renewal,
      title: context.appLocalizations.checkUpdate,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SlIcon(
                current ? SurgeIcons.verified : SurgeIcons.info,
                color: surge.primary,
                size: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  current
                      ? (zh ? '已是最新版本。' : 'You’re up to date.')
                      : (zh
                            ? '目标版本不能覆盖安装，已保留当前版本。'
                            : 'This release cannot replace your installed version. Your current version is unchanged.'),
                  style: context.typography.body.copyWith(
                    color: surge.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(zh ? '关闭' : 'Close'),
            ),
          ),
        ],
      ),
    );
  }
}

class _UpdateChangeItem extends StatelessWidget {
  const _UpdateChangeItem({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 7),
          child: Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(
              color: surge.primary,
              shape: BoxShape.circle,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: context.typography.supporting.copyWith(
              color: surge.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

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

  Timer? _updateTimer;
  DateTime? startTime;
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
      if (prev != next) {
        if (overviewChartEnabled && prev == PageLabel.dashboard) {
          unawaited(dashboardRecorder.flush());
        }
        _restartUiStatsTimerIfNeeded();
      }
    });
    ref.listen(appForegroundProvider, (prev, next) {
      if (overviewChartEnabled && !next) unawaited(dashboardRecorder.flush());
      if (prev != next) reconcileUiStatsTimerIfNeeded();
    });
    ref.listen(isStartProvider, (prev, next) {
      if (prev != next) reconcileUiStatsTimerIfNeeded();
    });
    ref.listen(isSmartStoppedProvider, (prev, next) {
      if (prev != next) reconcileUiStatsTimerIfNeeded();
    });
    ref.onDispose(() {
      _updateTimer?.cancel();
      _updateTimer = null;
      if (overviewChartEnabled) {
        _uiStatsRequest = null;
        overviewTrafficHistory.syncSession(null, null);
      }
    });
  }

  bool get _isDashboardActive {
    return ref.read(currentPageLabelProvider) == PageLabel.dashboard;
  }

  static bool _shouldRun(DateTime now, DateTime? lastAt, Duration interval) {
    return lastAt == null || now.difference(lastAt) >= interval;
  }

  SetupParams get _setupParams {
    final selectedMap = ref.read(currentProfileProvider)?.selectedMap ?? const <String, String>{};
    final testUrl = ref.read(
      appSettingProvider.select((state) => state.testUrl),
    );
    return SetupParams(selectedMap: selectedMap, testUrl: testUrl);
  }

  Future<bool> fullSetup() async {
    if (!ref.read(initProvider)) return false;
    ref.read(delayDataSourceProvider.notifier).value = {};
    final applied = await applyProfile(force: true);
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
    // Visibility gate: only non-dashboard pages → skip everything except runtime at 5s
    if (!_isDashboardActive) {
      final now = DateTime.now();
      if (_shouldRun(now, _lastRuntimeUpdateAt, _runtimeUpdateInterval)) {
        ref.read(commonActionProvider.notifier).updateRunTime();
        _lastRuntimeUpdateAt = now;
      }
      return;
    }
    if (_uiStatsRequest != null) return;
    final request = _uiStatsRequest = Object();
    final statsIntent = _lifecycle.generation;
    final statsStartTime = startTime;
    final chartGeneration = overviewChartEnabled
        ? overviewTrafficHistory.generation
        : 0;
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
          (overviewChartEnabled &&
              (!_isDashboardActive ||
                  chartGeneration != overviewTrafficHistory.generation))) {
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
      if (overviewChartEnabled && _isDashboardActive) {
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
      if (overviewChartEnabled || scheduled) {
        final currentTotal = ref.read(totalTrafficProvider);
        final publish =
            !overviewChartEnabled ||
            _overviewTiming.shouldPublish(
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
      }

    } catch (e) {
      commonPrint.log('update ui stats failed: $e', logLevel: LogLevel.warning);
    } finally {
      if (_uiStatsRequest == request) _uiStatsRequest = null;
    }
  }

  void _startUiStatsTimer() {
    _updateTimer?.cancel();
    _updateTimer = Timer.periodic(_tickInterval, (_) {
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
    if (overviewChartEnabled) {
      final generation = overviewTrafficHistory.generation;
      overviewTrafficHistory.syncSession(
        ref.read(isSmartStoppedProvider) ? null : startTime,
        _nativeSession['sessionId'],
      );
      if (generation != overviewTrafficHistory.generation) {
        _resetOverviewTiming();
      }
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
    if (overviewChartEnabled) _resetOverviewTiming();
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
        if (overviewChartEnabled &&
            (observedState == 'STOPPED' || observedState == 'PAUSED')) {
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

  /// Reconcile Flutter's visible state from the authoritative native session
  /// without issuing another VPN lifecycle command.
  Future<void> reconcileNativeSession() async {
    if (!system.isAndroid) return;
    final wasActive = startTime != null || ref.read(isSmartStoppedProvider) ||
        ref.read(runTimeProvider) != null;
    if (!await _updateStartTime()) return;
    switch (nativeSessionUiStateFor(_sessionState)) {
      case NativeSessionUiState.running:
        ref.read(isSmartStoppedProvider.notifier).set(false);
        if (startTime != null) {
          ref.read(commonActionProvider.notifier).updateRunTime();
        }
        break;
      case NativeSessionUiState.paused:
        startTime = null;
        ref.read(runTimeProvider.notifier).value = null;
        ref.read(isSmartStoppedProvider.notifier).set(true);
        break;
      case NativeSessionUiState.stopped:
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
        if (wasActive) ref.read(checkIpNumProvider.notifier).add();
        break;
      case NativeSessionUiState.pending:
        break;
    }
    reconcileUiStatsTimerIfNeeded();
  }

  Future<bool> handleStop() async {
    final stopped = await coreController.stopListener();
    StartupTrace.mark(
      'vpn_listener_stop',
      extras: {'success': stopped, 'source': 'setup_action'},
    );
    if (system.isAndroid) {
      await reconcileNativeSession();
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
      await ref.read(coreActionProvider.notifier).connectCore(minDelay: Duration.zero);
      await reconcileNativeSession();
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

  Future<void> updateConfigDebounce() async {
    debouncer.call(FunctionTag.updateConfig, () async {
      await globalState.safeRun(() async {
        final updateParams = ref.read(updateParamsProvider);
        final res = await _requestAdmin(updateParams.tun.enable);
        if (res.isError) return;
        final realTunEnable = ref.read(realTunEnableProvider);
        final message = await coreController.updateConfig(
          updateParams.copyWith.tun(enable: realTunEnable),
        );
        if (message.isNotEmpty) throw message;
      });
    });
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
      );
    }, args: [silence, force]);
  }

  void changeMode(Mode mode) {
    ref
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(mode: mode));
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
    );
    return !outcome.isFailure;
  }

  Future<SetupConfigOutcome> _applyProfileOutcome({
    void Function(Profile?, DiagnosticEvent)? onSourceApplied,
    bool allowProfileFallback = false,
    bool silence = false,
    bool force = false,
    FutureOr<void> Function()? preloadInvoke,
  }) async {
    final proxiesAction = ref.read(proxiesActionProvider.notifier);
    final runtimeIdentity = proxiesAction.captureRuntimeProfileIdentity();
    final outcome = await _setupConfig(
      onSourceApplied: onSourceApplied,
      force: force,
      silence: silence,
      allowProfileFallback: allowProfileFallback,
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
    late RuntimeDocument resolved;
    final materialized = await getProfile(
      onDocument: (doc) => resolved = doc,
      owner: profileOwner,
      setupState: setupState,
      patchConfig: candidate.patchClashConfig.copyWith.tun(enable: false),
      settingsSnapshot: candidate,
    );
    final effective = candidate.copyWith(
      patchClashConfig: projectPatch(resolved.submitted, candidate.patchClashConfig),
    );
    final last = settingsRuntimeRecord.value;
    if (last != null &&
        !deepConfigEquals(last.config.runtimeOverrides, candidate.runtimeOverrides) &&
        resolved.input.script &&
        (last.document?.input.scope != resolved.input.scope ||
            last.document?.input.version != resolved.input.version ||
            !deepConfigEquals(last.document?.input.scriptResult, resolved.input.scriptResult))) {
      throw const SettingsApplyFailure('script result changed');
    }
    var partial = false;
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
            kind: previous != null &&
                    !deepConfigEquals(vpnInstanceKey(previous.effective), vpnInstanceKey(effective))
                ? SettingsApplyKind.vpn
                : kind == SettingsApplyKind.reload && previous != null &&
                        previous.config.runtimeOverrides != candidate.runtimeOverrides
                    ? SettingsApplyKind.hot
                    : kind,
            candidate: effective,
            materialized: materialized.a,
            configFile: configFile,
            setupData: jsonEncode(_setupParams),
            syncData: (config) => jsonEncode(
              ref.read(sharedStateProvider).copyWith(
                vpnOptions: settingsVpnOptions(config),
              ),
            ),
            active: () => active() && ref.read(isStartProvider),
            invalidateDigest: () => globalState.lastConfigMd5 = null,
            invalidateBaseline: () {
              partial = true;
              settingsRuntimeRecord.value = null;
            },
            replacedProviders: () => providersReplaced = true,
            acknowledge: (config, yaml, revision) {
              globalState.lastConfigMd5 = yaml.toMd5();
              settingsRuntimeRecord.value = SettingsRuntimeRecord(
                identical(config, effective) ? candidate : config,
                yaml,
                document: identical(config, effective) ? resolved : previous?.document,
                configRevision: revision,
                profileOwner: profileOwner,
                savedEditRevision: identical(config, effective)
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
    if (partial) throw const SettingsPartiallyApplied();
  }

  Future<void> applyProfileForDisplay({bool silence = true}) async {
    await _applyProfileForDisplayOutcome(silence: silence);
  }

  Future<SetupConfigOutcome> applyProfileForReadiness({bool silence = true}) {
    return _applyProfileForDisplayOutcome(silence: silence);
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
    void Function(bool enabled)? onDnsSource,
    void Function(RuntimeDocument document)? onDocument,
    String? owner,
    bool preview = false,
  }) async {
    final profileId = setupState.profileId;
    if (profileId == null) return const VM2('', '');
    final defaultUA = globalState.packageInfo.ua;
    final Document store = settingsSnapshot == null
        ? ref.read(runtimeOverridesProvider)
        : settingsSnapshot.runtimeOverrides;
    final identity = owner ?? await captureProfileOwner(await appPath.homeDirPath, profileId);
    if (!preview && !await ref.read(runtimeOverridesProvider.notifier).persisted(store)) {
      final confirmed = settingsRuntimeRecord.value;
      if (confirmed == null || confirmed.config.currentProfileId != profileId ||
          confirmed.profileOwner != identity ||
          !deepConfigEquals(confirmed.config.runtimeOverrides, store)) {
        throw const SettingsApplyCancelled();
      }
    }
    MihomoSnapshotParts? parts;
    String? version;
    final networkVM2 = settingsSnapshot != null
        ? VM2(settingsSnapshot.networkProps.appendSystemDns, settingsSnapshot.networkProps.routeMode)
        : ref.read(
      networkSettingProvider.select(
        (state) => VM2(state.appendSystemDns, state.routeMode),
      ),
    );
    final scope = profileScope(profileId,identity);
    final overrideDns = useDnsTemplate(store,scope,settingsSnapshot == null
        ? ref.read(overrideDnsProvider) : settingsSnapshot.overrideDns);
    final appendSystemDns = networkVM2.a;
    final routeMode = networkVM2.b;
    String? scriptContent;
    final List<Rule> addedRules = [];
    final List<ProxyGroup> proxyGroups = [];
    final List<Rule> rules = [];
    if (setupState.overwriteType == OverwriteType.script) {
      scriptContent = await setupState.script?.content;
    } else if (setupState.overwriteType == OverwriteType.standard) {
      addedRules.addAll(setupState.addedRules);
    } else {
      proxyGroups.addAll(setupState.proxyGroups);
      rules.addAll(setupState.rules);
    }
    final realPatchConfig = patchConfig.copyWith(
      dns: dnsTemplate(store,scope,patchConfig.dns),
      tun: patchConfig.tun.getRealTun(routeMode),
    );
    final usesScript = setupState.overwriteType == OverwriteType.script;
    final Map<String, dynamic> rawConfig;
    // Read the committed snapshot once. Pass exactly those bytes through a
    // bounded memory transfer, outside the source transaction.
    final normalizeSnapshot = coreController.normalizeSnapshot;

    // A staged rename is visible while SQLite COMMIT is still fallible.
    // Read bytes only after that source transaction (or its undo) completes.
    Future<Uint8List> loadCommittedSnapshot() =>
        profileSourceMutationOwner.readCommitted(profileId, () async {
          await requireSettledProfileSource(await appPath.homeDirPath, profileId);
          final profilePath = await appPath.getProfilePath(
            profileId.toString(),
          );
          final bytes = await File(profilePath).readAsBytes();
          version = sourceVersion(bytes, scriptContent);
          return bytes;
        });
    Future<MihomoConfigMap> loadCommittedNormalized() =>
        profileSourceMutationOwner.readCommitted(profileId, () async {
          await requireSettledProfileSource(await appPath.homeDirPath, profileId);
          return coreController.getConfig(profileId);
        });

    if (usesScript && preview) {
      // Preview is read-only. Reuse only a result from these exact source
      // bytes and script, then re-apply today's app settings and edits.
      final previous = settingsRuntimeRecord.value?.document?.input;
      if (previous == null) throw const UnverifiedScript();
      await loadCommittedSnapshot();
      rawConfig = previous.reuseScript(scope, version!);
      parts = previous.parts;
    } else if (usesScript) {
      rawConfig = await resolveScriptSnapshotRuntimeBase(
        onParts: (value) => parts = value,
        loadSnapshot: loadCommittedSnapshot,
        normalizeSnapshot: normalizeSnapshot,
        fallbackNormalized: () async {
          final configMap = await loadCommittedNormalized();
          return scriptContent?.isNotEmpty == true
              ? await handleEvaluate(scriptContent!, configMap)
              : configMap;
        },
        evaluateScript: (scriptInput) async => scriptContent?.isNotEmpty == true
            ? await handleEvaluate(scriptContent!, scriptInput)
            : scriptInput,
        onPreservationFailure: (error, _) {
          commonPrint.log(
            'script source preservation failed for profileId=$profileId: '
            'falling back to normalized-only script config',
            logLevel: LogLevel.warning,
          );
        },
        onScriptApplyFailure: (error, _) {
          commonPrint.log(
            'script preservation apply failed for profileId=$profileId: '
            'using first script evaluation result',
            logLevel: LogLevel.warning,
          );
        },
      );
    } else {
      // Any failure falls back to the normalized-only path without mixing
      // snapshots.
      rawConfig = await resolveSnapshotRuntimeBase(
        onParts: (value) => parts = value,
        loadSnapshot: loadCommittedSnapshot,
        normalizeSnapshot: normalizeSnapshot,
        fallbackNormalized: loadCommittedNormalized,
        onPreservationFailure: (error, _) {
          commonPrint.log(
            'source snapshot preservation failed for profileId=$profileId: '
            'falling back to normalized-only config',
            logLevel: LogLevel.warning,
          );
        },
      );
    }
    onDnsSource?.call(rawConfig['dns']?['enable'] == true);
    final directory = await appPath.profilesPath;
    final res = await makeRealProfileTask(
      MakeRealProfileState(
        rules: rules,
        proxyGroups: proxyGroups,
        profilesPath: directory,
        profileId: profileId,
        rawConfig: rawConfig,
        realPatchConfig: realPatchConfig,
        overrideDns: overrideDns,
        appendSystemDns: appendSystemDns,
        addedRules: addedRules,
        defaultUA: defaultUA,
      ),
      input: RuntimeInput(parts, store, scope, script: usesScript,
        version: version, scriptResult: usesScript ? rawConfig : null,
        template: overrideDns),
      onDocument: onDocument,
    );
    // Other script profiles may have been deliberately skipped during review.
    // Check the actual result offline on activation, before publishing any file.
    if (!preview && usesScript && globalFor(store, scope).isNotEmpty) {
      final issue = await coreController.validateConfigWithData(res.a, preflight: true);
      if (issue.isNotEmpty) throw const SettingsApplyFailure('script preflight');
    }
    return res;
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
    late DiagnosticEvent appliedEvent;
    var appliedSource = frozenTargetProfile;
    void recordOutcome(SetupConfigOutcome outcome) {
      // A nested continuation shares the outer operation. Skips and
      // superseded requests did not apply a new configuration.
      if (operation == null) return;
      if (outcome == SetupConfigOutcome.failed) {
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
            enable: patchConfigOverride?.tun.enable ?? settingsSnapshot.patchClashConfig.tun.enable,
          );
      late final bool realTunEnable;
      if (requestAdmin) {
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
      RuntimeDocument? document;
      final vm2 = await getProfile(
        owner: profileOwner,
        onDocument: (doc) => document = doc,
        setupState: setupState,
        patchConfig: realPatchConfig,
        settingsSnapshot: settingsSnapshot,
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
                owner: profileOwner,
                onDocument: (doc) => document = doc,
                setupState: setupState,
                patchConfig: settingsSnapshot.patchClashConfig.copyWith.tun(
                  enable: realTunEnable,
                ),
                settingsSnapshot: settingsSnapshot,
              );
              yamlString = updated.a;
              yamlMd5 = updated.b;
            }
            final failure = profileSetupFailure(setupState.profileId, yamlString);
            if (failure != null) {
              outcome = failure;
              return;
            }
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
                document: document,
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
              final setupData = jsonEncode(_setupParams);
              // A running Android HTTP proxy captures the port at VPN creation.
              // Profile refreshes and switches that move that port require the
              // same guarded VPN handover as an explicit port edit.
              final active = document == null ? null : settingsSnapshot.copyWith(
                patchClashConfig: projectPatch(document!.submitted, settingsSnapshot.patchClashConfig),
              );
              if (active != null && preloadInvoke == null &&
                  remote.state == 'RUNNING' && proxyPortChanged(remote.vpn, active)) {
                final same = current?.profileOwner == profileOwner &&
                    current?.config.currentProfileId == profileId;
                await commitRunningSettings(
                  channel: channel,
                  initial: remote,
                  previous: same ? current : null,
                  profileOwner: profileOwner,
                  kind: SettingsApplyKind.vpn,
                  candidate: active,
                  materialized: yamlString,
                  configFile: File(configFilePath),
                  setupData: setupData,
                  syncData: (config) => jsonEncode(ref.read(sharedStateProvider).copyWith(
                    vpnOptions: settingsVpnOptions(config),
                  )),
                  active: () => isCurrentLifecycle(lifecycle) && ref.read(isStartProvider),
                  invalidateDigest: () => globalState.lastConfigMd5 = null,
                  invalidateBaseline: () => settingsRuntimeRecord.value = null,
                  replacedProviders: () {},
                  acknowledge: (config, yaml, revision) {
                    if (identical(config, active)) confirmedRevision = revision;
                  },
                );
                if (confirmedRevision == null) {
                  outcome = SetupConfigOutcome.failed;
                  return;
                }
                message = '';
              } else {
                var result = await writeRuntimeYaml(
                  channel: channel,
                  profileId: profileId,
                  profileOwner: profileOwner,
                  setupData: setupData,
                  expected: remote,
                  operation: 'profileSetup',
                  data: setupData,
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
                degraded = result.degraded;
                if (message.isEmpty) {
                  final applied = result.fence;
                  if (result.stage != 'applied' ||
                      applied == null ||
                      applied.configRevision.isEmpty ||
                      applied.configRevision == remote.configRevision) {
                    throw StateError('Profile application was not acknowledged');
                  }
                  if (!recovered && !degraded && active != null && preloadInvoke != null) {
                    globalState.lastVpnState = ref.read(vpnStateProvider);
                    final shared = ref.read(sharedStateProvider).copyWith(
                      vpnOptions: settingsVpnOptions(active),
                    );
                    await preferences.saveShareState(shared);
                    await channel.syncState(shared);
                  }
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
              }
            } else {
              await File(configFilePath).safeWriteAsString(yamlString);
              message = await coreController.setupConfig(
                setupState: setupState,
                params: _setupParams,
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
            globalState.lastConfigMd5 = uncertain ? null : yamlMd5;
            settingsRuntimeRecord.value = uncertain
                ? null
                : SettingsRuntimeRecord(
                    settingsSnapshot,
                    yamlString,
                    document: document,
                    configRevision: confirmedRevision,
                    profileOwner: profileOwner,
                    savedEditRevision: savedRevision,
                  );
            ref.read(checkIpNumProvider.notifier).add();
            NetworkDiagnosticsRevision.bump(reason: 'profile_apply');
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

  Future<BackupRestoreOutcome> restore(PreparedRestore prepared, RestoreStrategy strategy, {DiagnosticScope? scope}) async {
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
      ref.read(runtimeOverridesProvider.notifier).value = restoredConfig.runtimeOverrides;
      ref.read(overrideDnsProvider.notifier).value = restoredConfig.overrideDns;
      ref.read(hotKeyActionsProvider.notifier).value =
          restoredConfig.hotKeyActions;
      ref.read(proxiesStyleSettingProvider.notifier).value =
          restoredConfig.proxiesStyleProps;
      ref.read(patchClashConfigProvider.notifier).value =
          restoredConfig.patchClashConfig;
    }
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

@Riverpod(keepAlive: true)
class CoreAction extends _$CoreAction {
  Future<bool>? _connectCoreFuture;
  Future<bool>? _ensureCoreReadyFuture;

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
              .ensureCurrentProfileReady(forceApply: true),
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
              .ensureCurrentProfileReady(forceApply: true),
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
        globalState.showNotifier(
          _useChineseNotices ? '内核连接失败，请重试' : 'Could not connect to the core. Try again.',
        );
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
    if (coreController.isCompleted) return false;
    return restartCore(start);
  }

  void handleCoreDisconnected() {
    ref.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
  }
}

@Riverpod(keepAlive: true)
class SystemAction extends _$SystemAction {
  @override
  void build() {}

  Future<List<Package>> getPackages() async {
    if (ref.read(isMobileViewProvider)) {
      await Future.delayed(commonDuration);
    }
    if (ref.read(packagesProvider).isEmpty) {
      ref.read(packagesProvider.notifier).value =
          await app?.getPackages() ?? [];
    }
    return ref.read(packagesProvider);
  }

  Future<void> handleExit([bool needSave = false]) async {
    StartupTrace.mark(
      'application_shutdown_requested',
      extras: {
        'owner': 'system_action',
        'stop_proxy': proxy != null,
        'destroy_core': true,
      },
    );
    Future.delayed(const Duration(seconds: 3), () {
      system.exit();
    });
    try {
      await Future.wait([
        if (needSave) ref.read(storeActionProvider.notifier)._persistConfig(),
        if (proxy != null) proxy!.stopProxy(),
      ]);
      await coreController.destroy();
      StartupTrace.mark(
        'application_shutdown_complete',
        extras: {'owner': 'system_action'},
      );
      commonPrint.log('exit');
    } finally {
      system.exit();
    }
  }

  Future<void> handleBackOrExit() async {
    if (ref.read(backBlockProvider)) return;
    if (ref.read(appSettingProvider).minimizeOnExit) {
      await system.back();
    } else {
      await handleExit();
    }
  }

  void updateTun() {
    ref
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith.tun(enable: !state.tun.enable));
  }

  void updateSystemProxy() {
    ref
        .read(networkSettingProvider.notifier)
        .update((state) => state.copyWith(systemProxy: !state.systemProxy));
  }

  void updateAutoLaunch() {
    ref
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(autoLaunch: !state.autoLaunch));
  }

  Future<void> updateLocalIp() async {
    ref.read(localIpProvider.notifier).value = null;
    await Future.delayed(commonDuration);
    ref.read(localIpProvider.notifier).value = await utils.getLocalIpAddress();
  }
}

@Riverpod(keepAlive: true)
class StoreAction extends _$StoreAction {
  @override
  void build() {}

  Future<void> shakingStore() async {
    final profileIds = ref.read(
      profilesProvider.select((state) => state.map((item) => item.id)),
    );
    final scriptIds = await ref.read(
      scriptsProvider.future.select(
        (state) async => (await state).map((item) => item.id),
      ),
    );
    final pathsToDelete = await shakingProfileTask(VM2(profileIds, scriptIds));
    if (pathsToDelete.isNotEmpty) {
      final deleteFutures = pathsToDelete.map((path) async {
        try {
          final res = await coreController.deleteFile(path);
          if (res.isNotEmpty) throw res;
        } catch (e) {
          rethrow;
        }
      });
      await Future.wait(deleteFutures);
    }
  }

  Future<void> _persistConfig() async {
    try {
      await requireConfigSave(preferences.saveConfig(ref.read(configProvider)));
    } catch (_) {
      StartupTrace.mark('settings_persist_failed');
      commonPrint.log(
        'Settings persistence failed',
        logLevel: LogLevel.warning,
      );
    }
  }

  void savePreferencesDebounce() {
    debouncer.call(FunctionTag.savePreferences, _persistConfig);
  }

  Future handleClear() async {
    _resetConfigState();
    await preferences.clearPreferences();
    commonPrint.log('clear preferences');
    await database.close();
    await _clearDirectoryContents(Directory(await appPath.homeDirPath));
    await _clearDirectoryContents(await appPath.cacheDir.future);
    await preferences.clearPreferences();
    ref.read(systemActionProvider.notifier).handleExit(false);
  }

  void _resetConfigState() {
    ref.read(appSettingProvider.notifier).value = defaultAppSettingProps;
    ref.read(windowSettingProvider.notifier).value = defaultWindowProps;
    ref.read(vpnSettingProvider.notifier).value = defaultVpnProps;
    ref.read(networkSettingProvider.notifier).value = defaultNetworkProps;
    ref.read(themeSettingProvider.notifier).value = defaultThemeProps;
    ref
        .read(proxiesActionProvider.notifier)
        .beginRuntimeProfileTransition(null);
    ref.read(currentProfileIdProvider.notifier).value = null;
    ref.read(davSettingProvider.notifier).value = null;
    ref.read(runtimeOverridesProvider.notifier).value = const {};
    ref.read(overrideDnsProvider.notifier).value = false;
    ref.read(hotKeyActionsProvider.notifier).value = [];
    ref.read(proxiesStyleSettingProvider.notifier).value =
        defaultProxiesStyleProps;
    ref.read(patchClashConfigProvider.notifier).value = defaultClashConfig;
  }

  Future<void> _clearDirectoryContents(Directory directory) async {
    if (!await directory.exists()) {
      return;
    }
    await for (final entity in directory.list()) {
      await entity.safeDelete(recursive: true);
    }
  }
}

@Riverpod(keepAlive: true)
class ThemeAction extends _$ThemeAction {
  @override
  void build() {}

  void updateBrightness() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(systemBrightnessProvider.notifier).value =
          WidgetsBinding.instance.platformDispatcher.platformBrightness;
    });
  }

  void updateViewSize(Size size) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(viewSizeProvider.notifier).value = size;
    });
  }
}

@Riverpod(keepAlive: true)
class ProxiesAction extends _$ProxiesAction {
  final Map<RuntimeProfileIdentity, Future<void>> _runningUpdateGroups = {};
  final Set<RuntimeProfileIdentity> _dirtyUpdateGroups = {};
  final _attempts = <String, SelectionAttempt>{};
  final PendingProxySelections _pendingSelections = PendingProxySelections();
  final RuntimeProviderProjectionSingleflight<ExternalProvider>
  _providerProjection = RuntimeProviderProjectionSingleflight();
  final Map<RuntimeProfileIdentity, Future<void>> _runningPreheats = {};
  final Set<String> _runtimeLoadingProviderKeys = {};
  int _runtimeEpoch = 0;
  int? _runtimeProfileId;
  RuntimeProfileIdentity? _activeRuntimeIdentity;

  late final ProviderReadinessService<ExternalProvider, Group>
  _providerReadiness = ProviderReadinessService(
    log: (stage, result, elapsed) {
      commonPrint.log(
        '$stage elapsedMs=${elapsed.inMilliseconds} '
        'status=${result?.status.name ?? 'pending'}',
        logLevel:
            result?.status == ProviderReadinessStatus.failed ||
                result?.status == ProviderReadinessStatus.timeout ||
                result?.status == ProviderReadinessStatus.coreUnavailable
            ? LogLevel.warning
            : LogLevel.info,
      );
    },
  );

  @override
  void build() {
    _runtimeProfileId = ref.read(currentProfileIdProvider);
    ref.listen(currentProfileIdProvider, (previous, next) {
      if (previous == next) return;
      _advanceRuntimeProfile(next);
    });
  }

  void _advanceRuntimeProfile(int? profileId, {bool sourceChanged = false}) {
    if (_runtimeProfileId == profileId && !sourceChanged) return;
    if (sourceChanged) {
      ref.read(groupsOwnerProfileIdProvider.notifier).set(null);
      ref.invalidate(computedSelectedCacheProvider);
    }
    _pendingSelections.clear();
    _attempts.clear();
    ref.read(selectionPreviewProvider.notifier).clear();
    ref.read(runtimeSelectionsProvider.notifier).replace(null);
    ref.read(unmirroredSelectionsProvider.notifier).clear();
    _runtimeProfileId = profileId;
    _runtimeEpoch++;
    _activeRuntimeIdentity = null;
    _dirtyUpdateGroups.clear();
    ref.read(delayDataSourceProvider.notifier).clear();
    for (final key in _runtimeLoadingProviderKeys) {
      ref.read(isUpdatingProvider(key).notifier).value = false;
    }
    _runtimeLoadingProviderKeys.clear();
  }

  void beginRuntimeProfileTransition(int? profileId) {
    if (ref.read(currentProfileIdProvider) == profileId) return;
    _advanceRuntimeProfile(profileId);
  }

  RuntimeProfileIdentity? captureRuntimeProfileIdentity() {
    final profileId = ref.read(currentProfileIdProvider);
    if (_runtimeProfileId != profileId) {
      _advanceRuntimeProfile(profileId);
    }
    if (profileId == null) return null;
    return RuntimeProfileIdentity(profileId: profileId, epoch: _runtimeEpoch);
  }

  bool isRuntimeIdentityCurrent(RuntimeProfileIdentity identity) {
    return isRuntimeProfileIdentityCurrent(
      identity: identity,
      currentProfileId: ref.read(currentProfileIdProvider),
      currentEpoch: _runtimeEpoch,
    );
  }

  bool isRuntimeIdentityActive(RuntimeProfileIdentity identity) {
    return isRuntimeProfileIdentityActive(
      identity: identity,
      activeIdentity: _activeRuntimeIdentity,
      currentProfileId: ref.read(currentProfileIdProvider),
      currentEpoch: _runtimeEpoch,
    );
  }

  Future<bool> activateRuntimeIdentity(
    RuntimeProfileIdentity identity, {
    bool degraded = false,
  }) async {
    if (!isRuntimeIdentityCurrent(identity)) return false;
    _activeRuntimeIdentity = identity;
    ref.read(runtimeSelectionsProvider.notifier).replace(degraded ? const {} : null);
    ref.read(unmirroredSelectionsProvider.notifier).clear();
    // Expire orphaned previews even if the new snapshot is unavailable.
    for (final group in ref.read(selectionPreviewProvider).keys) {
      if (!_attempts.containsKey(group)) {
        ref.read(selectionPreviewProvider.notifier).clear(group);
      }
    }
    // Both callers hold the config lease. Reconcile before replaying taps
    // queued while this profile was still activating.
    await _restoreSelections(identity);
    if (!isRuntimeIdentityActive(identity)) return false;
    final pending = _pendingSelections.takeForActivation(identity);
    for (final selection in pending) {
      if (!isRuntimeIdentityActive(identity)) return false;
      try {
        await _dispatchSelection(selection, insideLease: true);
      } catch (error) {
        commonPrint.log(
          'runtime-selection:activation-replay-failed '
          'profileId=${identity.profileId} group=${selection.groupName} '
          'error=$error',
          logLevel: LogLevel.warning,
        );
      }
    }
    return isRuntimeIdentityActive(identity);
  }

  Future<String?> _ownerFor(int profileId) async {
    try {
      final file = profileOwnerFile(await appPath.homeDirPath, profileId);
      return await profileSourceMutationOwner.readCommitted(profileId, () async {
        await requireSettledProfileSource(await appPath.homeDirPath, profileId);
        return await file.exists() ? await file.readAsString() : null;
      });
    } catch (_) {
      return null;
    }
  }

  Future<void> _mirrorSelections(
    RuntimeProfileIdentity identity,
    String owner,
    Map<String, String> choices,
  ) async {
    if (choices.isEmpty) return;
    await commitConfirmedSelections(
      db: database,
      home: await appPath.homeDirPath,
      profileId: identity.profileId,
      owner: owner,
      choices: choices,
      publish: (selected) => ref.read(profilesProvider.notifier)
          .applyCommittedSelection(identity.profileId, selected),
    );
  }

  Future<void> _restoreSelections(RuntimeProfileIdentity identity) async {
    final channel = service;
    if (channel == null) return;
    try {
      final owner = await _ownerFor(identity.profileId);
      final expected = await channel.freshSettingsFence();
      if (owner == null || expected == null || !isRuntimeIdentityActive(identity)) return;
      final confirmed = await readConfirmedSelections(
        channel: channel,
        profileId: identity.profileId,
        owner: owner,
        expected: expected,
        runtimeConfirmed: (choices) {
          if (isRuntimeIdentityActive(identity)) {
            ref.read(runtimeSelectionsProvider.notifier).replace(choices);
          }
        },
      );
      if (confirmed == null || !isRuntimeIdentityActive(identity)) return;
      try {
        await _mirrorSelections(identity, owner, confirmed);
      } catch (_) {
        if (isRuntimeIdentityActive(identity)) {
          confirmed.forEach(ref.read(unmirroredSelectionsProvider.notifier).show);
        }
        rethrow;
      }
    } catch (_) {
      commonPrint.log('Selection mirror unavailable', logLevel: LogLevel.warning);
    }
  }

  Future<ProviderReadinessResult> ensureCurrentProfileReady({
    bool forceApply = false,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final profileId = ref.read(currentProfileIdProvider);
    final identity = captureRuntimeProfileIdentity();
    var cardRead = _providerReads.latest;
    ref.read(proxyGroupsSnapshotProvider.notifier).refreshing();
    final operation = BetaDiagnostics.begin(DiagnosticOperation.provider);
    if (profileId != null && !coreController.isCompleted) {
      late final bool connected;
      late final bool changed;
      try {
        connected = await ref.read(coreActionProvider.notifier).connectCore();
        changed = ref.read(currentProfileIdProvider) != profileId;
      } catch (_) {
        operation.finish(DiagnosticEvent.providerUnavailable);
        rethrow;
      }
      if (changed) {
        operation.finish(DiagnosticEvent.providerCancelled);
        return ProviderReadinessResult(
          status: ProviderReadinessStatus.profileChanged,
          profileId: profileId,
        );
      }
      if (!connected) {
        operation.finish(DiagnosticEvent.providerUnavailable);
        const error = ProviderReadinessCoreUnavailable();
        ref.read(proxyGroupsSnapshotProvider.notifier).failed(error);
        commonPrint.log(
          'provider-readiness:core-unavailable-before-config',
          logLevel: LogLevel.warning,
        );
        return ProviderReadinessResult(
          status: ProviderReadinessStatus.coreUnavailable,
          profileId: profileId,
          error: error,
        );
      }
    }
    final result = await _providerReadiness.ensureCurrentProfileReady(
      diagnostic: operation,
      targetProfileId: profileId,
      currentProfileId: () => identity != null &&
              isRuntimeIdentityCurrent(identity)
          ? identity.profileId
          : null,
      readProviderDefinitions: () async {
        if (profileId == null) return (external: false, proxy: false);
        return readProfileProviderDefinitions(profileId);
      },
      ensureCoreReady: _ensureCoreReadyForDisplay,
      applyProfileForDisplay: () =>
          ref.read(setupActionProvider.notifier).applyProfileForReadiness(),
      syncProviders: () async {
        if (identity == null || !isRuntimeIdentityActive(identity)) {
          throw StateError('Runtime profile is not active');
        }
        cardRead = _providerReads.begin();
        final providers = await coreController.getExternalProviders(
          requireResponse: true,
        );
        _providerReads.requireLatest(cardRead);
        if (!isRuntimeIdentityActive(identity)) {
          throw StateError('Runtime profile activation changed');
        }
        return providers;
      },
      isProxyProvider: (provider) => provider.type.toLowerCase() == 'proxy',
      readGroups: () => _readRuntimeGroups(identity),
      groupsAreValid: _isSnapshotWritableGroups,
      commitReady: (providers, groups) {
        // The readiness service retries a superseded pair within its timeout.
        _providerReads.requireLatest(cardRead);
        return _commitReady(identity, providers, groups);
      },
      forceApply:
          forceApply || identity == null || !isRuntimeIdentityActive(identity),
      timeout: timeout,
    );
    if (ref.read(currentProfileIdProvider) != profileId) return result;
    switch (result.status) {
      case ProviderReadinessStatus.ready:
        break;
      case ProviderReadinessStatus.noProviders:
        if (cardRead != _providerReads.latest) break;
        _providerReads.begin();
        ref.read(providersProvider.notifier).clear();
        await updateGroups();
        break;
      case ProviderReadinessStatus.timeout:
        ref
            .read(proxyGroupsSnapshotProvider.notifier)
            .failed(const ProviderReadinessTimeout());
        break;
      case ProviderReadinessStatus.coreUnavailable:
        ref
            .read(proxyGroupsSnapshotProvider.notifier)
            .failed(const ProviderReadinessCoreUnavailable());
        break;
      case ProviderReadinessStatus.failed:
        ref
            .read(proxyGroupsSnapshotProvider.notifier)
            .failed(result.error ?? StateError('Provider readiness failed'));
        break;
      case ProviderReadinessStatus.profileChanged:
        break;
    }
    return result;
  }

  Future<bool> _ensureCoreReadyForDisplay() async {
    return ref.read(coreActionProvider.notifier).ensureCoreReady();
  }

  Future<List<Group>> _readRuntimeGroups(
    RuntimeProfileIdentity? identity,
  ) async {
    if (identity == null || !isRuntimeIdentityActive(identity)) {
      throw StateError('Runtime profile is not active');
    }
    final sortType = ref.read(
      proxiesStyleSettingProvider.select((state) => state.sortType),
    );
    final delayMap = ref.read(delayDataSourceProvider);
    final testUrl = ref.read(
      appSettingProvider.select((state) => state.testUrl),
    );
    final selectedMap = ref.read(runtimeSelectionsProvider) ??
        ref.read(currentProfileProvider)?.selectedMap ?? const <String, String>{};
    final groups = await coreController.getProxiesGroups(
      selectedMap: selectedMap,
      sortType: sortType,
      delayMap: delayMap,
      defaultTestUrl: testUrl,
    );
    if (!isRuntimeIdentityActive(identity)) {
      throw StateError('Runtime profile activation changed');
    }
    return groups;
  }

  Future<void> _commitReady(
    RuntimeProfileIdentity? identity,
    List<ExternalProvider> providers,
    List<Group> groups,
  ) async {
    if (identity == null ||
        !isRuntimeIdentityActive(identity) ||
        !_isSnapshotWritableGroups(groups)) {
      return;
    }
    final profileId = identity.profileId;
    ref.read(providersProvider.notifier).value = providers;
    ref.read(groupsProvider.notifier).value = groups;
    ref.read(groupsOwnerProfileIdProvider.notifier).set(profileId);
    ref.read(lastGroupsRefreshAtProvider.notifier).update();
    ref.read(proxyGroupsSnapshotProvider.notifier).fresh();
    final profile = _findProfileById(profileId);
    if (profile != null && ref.read(runtimeSelectionsProvider) == null) {
      await _putProxyGroupsSnapshot(profile: profile, groups: groups);
    }
    if (isRuntimeIdentityActive(identity)) {
      _syncComputedSelectedMap(groups);
      schedulePostActivationPreheat(identity);
    }
  }

  bool _groupsEqual(List<Group> a, List<Group> b) => groupsListsEqual(a, b);

  void captureSelectionBaseline(
    RuntimeProfileIdentity identity,
    String groupName,
  ) {
    // The profile itself is now the durable baseline. Start a new preview
    // only when the tap still belongs to the displayed profile.
    if (isRuntimeIdentityCurrent(identity)) {
      ref.read(selectionPreviewProvider.notifier).clear(groupName);
    }
  }

  void _syncComputedSelectedMap(List<Group> groups) {
    if (ref.read(runtimeSelectionsProvider) != null) return;
    final base = ref.read(currentProfileProvider)?.computedSelectedMap ?? {};
    final map = ref
        .read(computedSelectedCacheProvider.notifier)
        .syncFromGroups(groups, base: base);
    ref
        .read(profilesActionProvider.notifier)
        .updateCurrentComputedSelectedMap(map);
  }

  void updateGroupsDebounce({Duration? duration, int? expectedProfileId}) {
    final identity = captureRuntimeProfileIdentity();
    if (identity == null ||
        (expectedProfileId != null &&
            expectedProfileId != identity.profileId)) {
      return;
    }
    scheduleRuntimeProjectionRefresh(
      scheduler: debouncer,
      tag: FunctionTag.updateGroups,
      expectedProfileId: identity.profileId,
      currentProfileId: () => isRuntimeIdentityActive(identity)
          ? identity.profileId
          : null,
      refresh: updateGroups,
      duration: duration,
    );
  }

  void changeProxyDebounce(
    RuntimeProfileIdentity identity,
    String groupName,
    String proxyName, {
    int gen = 0,
  }) {
    _scheduleSelectionDebounce(
      identity: identity,
      groupName: groupName,
      proxyName: proxyName,
      unfix: false,
      gen: gen,
    );
  }

  void unfixProxyDebounce(
    RuntimeProfileIdentity identity,
    String groupName, {
    int gen = 0,
  }) {
    _scheduleSelectionDebounce(
      identity: identity,
      groupName: groupName,
      proxyName: '',
      unfix: true,
      gen: gen,
    );
  }

  void _scheduleSelectionDebounce({
    required RuntimeProfileIdentity identity,
    required String groupName,
    required String proxyName,
    required bool unfix,
    int gen = 0,
  }) {
    final selection = (
      identity: identity,
      groupName: groupName,
      proxyName: proxyName,
      unfix: unfix,
      gen: gen,
    );
    if (!isRuntimeIdentityCurrent(identity)) return;
    final attempt = SelectionAttempt(
      profileId: identity.profileId,
      group: groupName,
      choice: proxyName,
      owner: _ownerFor(identity.profileId),
      fence: isRuntimeIdentityActive(identity) ? service?.freshSettingsFence() : null,
    );
    _attempts[groupName] = attempt;
    _pendingSelections.remember(selection);
    debouncer.call(
      proxySelectionDebounceTag(groupName, identity),
      (PendingProxySelection selection) async {
        if (!identical(_attempts[groupName], attempt)) return;
        if (!isRuntimeIdentityActive(identity)) return;
        final latest = _pendingSelections.takeForDispatch(selection);
        if (latest == null) return;
        await _dispatchSelection(latest);
      },
      args: [selection],
    );
  }

  Future<void> _dispatchSelection(
    PendingProxySelection selection, {
    bool insideLease = false,
  }) async {
    final identity = selection.identity;
    final group = selection.groupName;
    final attempt = _attempts[group];
    if (attempt == null || !isRuntimeIdentityActive(identity)) return;
    final operation = BetaDiagnostics.begin(DiagnosticOperation.selection);
    final watch = Stopwatch()..start();
    bool current() => isRuntimeIdentityActive(identity);
    bool latest() => identical(_attempts[group], attempt);
    final channel = service;
    SelectionOutcome outcome = (state: SelectionState.expired, message: '');
    Future<void> apply() async {
      if (!current() || !latest() || channel == null) return;
      ProxyTrace.noteSelectDispatch(
        gen: selection.gen,
        group: group,
        proxy: attempt.choice,
      );
      outcome = await submitSelection(
        attempt: attempt,
        channel: channel,
        current: current,
        latest: latest,
        confirmed: (owner, choice) async {
          await _mirrorSelections(identity, owner, {group: choice});
          if (current()) {
            ref.read(unmirroredSelectionsProvider.notifier).clear(group);
          }
        },
        runtimeConfirmed: (choice) => ref
            .read(runtimeSelectionsProvider.notifier)
            .show(group, choice),
        unmirrored: (choice) {
          operation.record(DiagnosticEvent.selectionMirrorFailed);
          ref.read(unmirroredSelectionsProvider.notifier).show(group, choice);
          commonPrint.log('Selection mirror unavailable', logLevel: LogLevel.warning);
        },
      );
    }

    try {
      if (insideLease) {
        await apply();
      } else {
        final gate = ref.read(setupActionProvider.notifier)._runtimeConfigCommitOwner;
        await gate.commit(
          generation: gate.currentGeneration,
          transaction: (_) => apply(),
        );
      }
    } catch (_) {
      outcome = (state: SelectionState.unconfirmed, message: '');
    }
    late final bool finished;
    try {
      finished = ref.read(selectionPreviewProvider.notifier).finish(
        group,
        current: current(),
        latest: latest(),
      );
    } catch (_) {
      operation.finish(DiagnosticEvent.selectionUnconfirmed);
      rethrow;
    }
    if (!finished) {
      operation.cancel();
      return;
    }
    _attempts.remove(group);
    final event = switch (outcome.state) {
      SelectionState.selected => DiagnosticEvent.selectionApplied,
      SelectionState.rejected => DiagnosticEvent.selectionFailed,
      SelectionState.unconfirmed => DiagnosticEvent.selectionUnconfirmed,
      SelectionState.expired => null,
    };
    if (event != null) {
      operation.finish(event, durationMs: watch.elapsedMilliseconds);
    } else {
      operation.cancel();
    }
    final selected = outcome.state == SelectionState.selected;
    final result = selected ? '' : outcome.message.isEmpty
        ? CoreCommandOutcome.unconfirmed
        : outcome.message;
    ProxyTrace.noteSelectCoreAck(gen: selection.gen, group: group, result: result);
    updateGroupsDebounce(expectedProfileId: identity.profileId);
    if (!selected) {
      if (outcome.state != SelectionState.expired) {
        globalState.showNotifier(
          _useChineseNotices ? '未能确认节点已切换，请刷新后重试' : 'Could not confirm the proxy switch. Refresh and retry.',
        );
      }
      return;
    }
    if (ref.read(appSettingProvider).closeConnections) {
      await coreController.closeConnections();
    } else {
      await coreController.resetConnections();
    }
    if (!current()) return;
    ref.read(checkIpNumProvider.notifier).add();
    NetworkDiagnosticsRevision.bump(reason: 'selection_success');
  }

  Future<String?> _computeProfileFingerprint(Profile? profile) async {
    if (profile == null) return null;

    // 读取 profile config 文件 SHA-256 作为主依据
    String profileFileSha256 = '';
    try {
      final path = await appPath.getProfilePath(profile.id.toString());
      final file = File(path);
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        profileFileSha256 = await compute(_profileBytesFingerprint, bytes);
      }
    } catch (e) {
      commonPrint.log('compute profile file sha256 failed: $e');
    }

    // selectedMap 稳定排序后计算 SHA-256
    final selectedEntries = profile.selectedMap.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final selectedMapStableJson = jsonEncode(Map.fromEntries(selectedEntries));
    final selectedMapSha256 = sha256
        .convert(utf8.encode(selectedMapStableJson))
        .toString();

    final parts = <Object?>[
      'snapshot_v$kProxyGroupsSnapshotVersion',
      profile.id,
      profileFileSha256,
      profile.overwriteType.index,
      profile.scriptId ?? 0,
      profile.lastUpdateDate?.millisecondsSinceEpoch ?? 0,
      selectedMapSha256,
    ];

    return sha256.convert(utf8.encode(parts.join('|'))).toString();
  }

  Profile? _findProfileById(int profileId) {
    for (final profile in ref.read(profilesProvider)) {
      if (profile.id == profileId) return profile;
    }
    return null;
  }

  Future<bool> hydrateProxyGroupsSnapshot({
    int? profileId,
    bool allowStaleOnFingerprintMismatch = false,
  }) async {
    final targetProfileId = profileId ?? ref.read(currentProfileIdProvider);
    if (targetProfileId == null) {
      ref.read(proxyGroupsSnapshotProvider.notifier).none();
      return false;
    }

    try {
      final snapshot = await database.proxyGroupsSnapshotsDao.getSnapshot(
        targetProfileId,
      );

      if (snapshot == null || snapshot.groups.isEmpty) {
        if (profileId == null) {
          ref.read(proxyGroupsSnapshotProvider.notifier).none();
        }
        return false;
      }

      // Snapshot hydration publishes global projection state, so an explicit
      // target must still be the profile currently selected by the UI.
      if (ref.read(currentProfileProvider)?.id != targetProfileId) {
        return false;
      }

      // version compatibility check
      if (snapshot.snapshotVersion > kProxyGroupsSnapshotVersion) {
        commonPrint.log('snapshot version incompatible, discarding');
        ref.read(proxyGroupsSnapshotProvider.notifier).none();
        return false;
      }

      // fingerprint 校验：不匹配则丢弃 snapshot
      final profile = _findProfileById(targetProfileId);
      if (profile == null) {
        ref.read(proxyGroupsSnapshotProvider.notifier).none();
        return false;
      }
      final currentFingerprint = await _computeProfileFingerprint(profile);
      if (ref.read(currentProfileIdProvider) != targetProfileId) {
        return false;
      }
      if (snapshot.profileFingerprint == null ||
          snapshot.profileFingerprint != currentFingerprint) {
        commonPrint.log(
          'snapshot fingerprint mismatch: profileId=$targetProfileId, '
          'allowStale=$allowStaleOnFingerprintMismatch',
          logLevel: allowStaleOnFingerprintMismatch
              ? LogLevel.warning
              : LogLevel.info,
        );
        if (!allowStaleOnFingerprintMismatch) {
          return false;
        }
      }

      ref.read(groupsProvider.notifier).value = snapshot.groups;
      ref.read(groupsOwnerProfileIdProvider.notifier).set(targetProfileId);
      ref
          .read(proxyGroupsSnapshotProvider.notifier)
          .stale(updatedAt: snapshot.updatedAt);
      return true;
    } catch (e) {
      commonPrint.log('hydrateProxyGroupsSnapshot failed: $e');
      if (ref.read(currentProfileIdProvider) == targetProfileId) {
        ref.read(proxyGroupsSnapshotProvider.notifier).none();
      }
      return false;
    }
  }

  bool _isSnapshotWritableGroups(List<Group> groups) {
    return groups.isNotEmpty && groups.every((g) => g.all.isNotEmpty);
  }

  Future<bool> _putProxyGroupsSnapshot({
    required Profile profile,
    required List<Group> groups,
  }) async {
    if (!_isSnapshotWritableGroups(groups)) return false;
    final fingerprint = await _computeProfileFingerprint(profile);
    if (fingerprint == null) return false;
    final latestProfile = _findProfileById(profile.id);
    if (latestProfile == null) return false;
    final latestFingerprint = await _computeProfileFingerprint(latestProfile);
    if (latestFingerprint != fingerprint) return false;
    return database.putProfileSnapshotIfExists(
      profileId: profile.id,
      groups: groups,
      profileFingerprint: fingerprint,
    );
  }

  Future<void> updateGroups({RuntimeConfigPostUpdateContext? commitContext}) {
    final profile =
        commitContext?.targetProfile ?? ref.read(currentProfileProvider);
    if (profile == null) {
      commonPrint.log('update-groups:skipped reason=no-profile');
      return Future.value();
    }
    final profileId = profile.id;
    final identity = captureRuntimeProfileIdentity();
    if (identity == null ||
        identity.profileId != profileId ||
        !isRuntimeIdentityActive(identity)) {
      commonPrint.log(
        'update-groups:skipped reason=runtime-not-active profileId=$profileId',
      );
      return Future.value();
    }
    if (commitContext != null) {
      // This refresh is part of an active config commit. It must use its own
      // continuation-aware fallback rather than await a possibly unrelated
      // in-flight refresh that may itself be waiting for config ownership.
      return _updateGroups(
        profile,
        identity: identity,
        commitContext: commitContext,
      );
    }
    final running = _runningUpdateGroups[identity];
    if (running != null) {
      _dirtyUpdateGroups.add(identity);
      commonPrint.log('update-groups:reuse profileId=$profileId');
      return running;
    }
    final future = runTrailingRuntimeRefreshLoop(
      isActive: () => isRuntimeIdentityActive(identity),
      takeDirty: () => _dirtyUpdateGroups.remove(identity),
      refresh: () => _updateGroups(profile, identity: identity),
      onTrailing: () {
        StartupTrace.mark(
          'proxy_groups_trailing_refresh',
          extras: {'profileId': identity.profileId, 'epoch': identity.epoch},
        );
      },
    );
    _runningUpdateGroups[identity] = future;
    future.whenComplete(() {
      if (identical(_runningUpdateGroups[identity], future)) {
        _runningUpdateGroups.remove(identity);
        _dirtyUpdateGroups.remove(identity);
      }
    });
    return future;
  }

  Future<void> _updateGroups(
    Profile targetProfile, {
    required RuntimeProfileIdentity identity,
    RuntimeConfigPostUpdateContext? commitContext,
  }) async {
    final profileId = targetProfile.id;
    final selectedMap = Map<String, String>.from(
      ref.read(runtimeSelectionsProvider) ?? targetProfile.selectedMap,
    );
    bool targetIsCurrent() => isRuntimeIdentityActive(identity);
    final watch = Stopwatch()..start();

    try {
      if (!targetIsCurrent()) return;
      ref.read(proxyGroupsSnapshotProvider.notifier).refreshing();

      commonPrint.log('update-groups:start profileId=$profileId');
      final coreReady = await _ensureCoreReadyForDisplay();
      if (!targetIsCurrent()) return;
      if (!coreReady) {
        final ownerProfileId = ref.read(groupsOwnerProfileIdProvider);
        final oldGroups = ref.read(groupsProvider);
        final hasSameProfileOldGroups =
            ownerProfileId == profileId && oldGroups.isNotEmpty;

        if (hasSameProfileOldGroups) {
          StartupTrace.mark(
            'proxy_groups_core_unavailable',
            extras: {'path': 'same_profile_old', 'profileId': profileId},
          );
          ref
              .read(proxyGroupsSnapshotProvider.notifier)
              .failed('connectCore failed');
          return;
        }

        final hydrated = await hydrateProxyGroupsSnapshot(
          profileId: profileId,
          allowStaleOnFingerprintMismatch: true,
        );
        if (!targetIsCurrent()) return;

        if (hydrated) {
          StartupTrace.mark(
            'proxy_groups_core_unavailable',
            extras: {'path': 'stale_snapshot', 'profileId': profileId},
          );
          commonPrint.log(
            'updateGroups connectCore failed, fallback to stale snapshot: profileId=$profileId',
            logLevel: LogLevel.warning,
          );
          ref
              .read(proxyGroupsSnapshotProvider.notifier)
              .failed('connectCore failed');
          return;
        }

        commonPrint.log(
          'updateGroups preserve empty fallback: profileId=$profileId, '
          'reason=connectCore failed, ownerProfileId=$ownerProfileId, '
          'oldGroups=${oldGroups.length}',
          logLevel: LogLevel.warning,
        );
        StartupTrace.mark(
          'proxy_groups_core_unavailable',
          extras: {'path': 'empty', 'profileId': profileId},
        );

        ref
            .read(proxyGroupsSnapshotProvider.notifier)
            .failed('connectCore failed');
        return;
      }
      Future<List<Group>> loadGroups() {
        return retry(
          task: () async {
            final sortType = ref.read(
              proxiesStyleSettingProvider.select((state) => state.sortType),
            );
            final delayMap = ref.read(delayDataSourceProvider);
            final testUrl = ref.read(
              appSettingProvider.select((state) => state.testUrl),
            );
            return coreController.getProxiesGroups(
              selectedMap: selectedMap,
              sortType: sortType,
              delayMap: delayMap,
              defaultTestUrl: testUrl,
            );
          },
          retryIf: (res) => res.isEmpty || res.any((g) => g.all.isEmpty),
        );
      }

      var groups = await loadGroups();
      if (!targetIsCurrent()) return;
      if (!_isSnapshotWritableGroups(groups)) {
        final displayOutcome = await ref
            .read(setupActionProvider.notifier)
            ._applyProfileForDisplayOutcome(inheritedContext: commitContext);
        if (displayOutcome == SetupConfigOutcome.superseded) return;
        if (!targetIsCurrent()) return;
        groups = await loadGroups();
        if (!targetIsCurrent()) return;
      }

      if (!_isSnapshotWritableGroups(groups)) {
        final ownerProfileId = ref.read(groupsOwnerProfileIdProvider);
        final oldGroups = ref.read(groupsProvider);

        if (ownerProfileId == profileId && oldGroups.isNotEmpty) {
          commonPrint.log(
            'updateGroups groups empty, preserve same-profile old groups: '
            'profileId=$profileId, oldGroups=${oldGroups.length}',
            logLevel: LogLevel.warning,
          );
          ref.read(proxyGroupsSnapshotProvider.notifier).failed('groups empty');
          return;
        }

        final hydrated = await hydrateProxyGroupsSnapshot(
          profileId: profileId,
          allowStaleOnFingerprintMismatch: true,
        );
        if (!targetIsCurrent()) return;

        if (hydrated) {
          commonPrint.log(
            'updateGroups groups empty, fallback to stale snapshot: '
            'profileId=$profileId',
            logLevel: LogLevel.warning,
          );
          ref.read(proxyGroupsSnapshotProvider.notifier).failed('groups empty');
          return;
        }

        commonPrint.log(
          'updateGroups groups empty, no old groups or snapshot fallback: '
          'profileId=$profileId, ownerProfileId=$ownerProfileId, '
          'oldGroups=${oldGroups.length}',
          logLevel: LogLevel.error,
        );

        ref.read(proxyGroupsSnapshotProvider.notifier).failed('groups empty');
        return;
      }

      // profileId guard: user may have switched profile during async refresh
      if (!targetIsCurrent()) {
        StartupTrace.mark(
          'proxy_groups_owner_guard',
          extras: {
            'requested': profileId,
            'current': ref.read(currentProfileProvider)?.id,
          },
        );
        return;
      }

      // Equality check: skip UI rebuild + snapshot save if groups unchanged
      final oldGroups = ref.read(groupsProvider);
      if (_groupsEqual(oldGroups, groups)) {
        ref.read(lastGroupsRefreshAtProvider.notifier).update();
        ref.read(groupsOwnerProfileIdProvider.notifier).set(profileId);
        ref.read(proxyGroupsSnapshotProvider.notifier).fresh();
        _syncComputedSelectedMap(groups);
        ProxyTrace.noteGroupsConsistent(groups);
        return;
      }

      ref.read(groupsProvider.notifier).value = groups;
      ref.read(groupsOwnerProfileIdProvider.notifier).set(profileId);
      ref.read(proxyGroupsSnapshotProvider.notifier).fresh();
      ref.read(lastGroupsRefreshAtProvider.notifier).update();

      // A degraded document must not replace the complete profile's cache.
      if (ref.read(runtimeSelectionsProvider) == null) {
        await _putProxyGroupsSnapshot(profile: targetProfile, groups: groups);
      }

      if (!targetIsCurrent()) return;
      _syncComputedSelectedMap(groups);
      ProxyTrace.noteGroupsConsistent(groups);
    } catch (e) {
      if (!targetIsCurrent()) return;
      commonPrint.log(
        'update-groups:error profileId=$profileId '
        'elapsedMs=${watch.elapsedMilliseconds} error=$e',
        logLevel: LogLevel.error,
      );

      final ownerProfileId = ref.read(groupsOwnerProfileIdProvider);
      final oldGroups = ref.read(groupsProvider);
      final hasSameProfileOldGroups =
          ownerProfileId == profileId && oldGroups.isNotEmpty;

      if (hasSameProfileOldGroups) {
        ref.read(proxyGroupsSnapshotProvider.notifier).failed(e);
        return;
      }

      final hydrated = await hydrateProxyGroupsSnapshot(
        profileId: profileId,
        allowStaleOnFingerprintMismatch: true,
      );
      if (!targetIsCurrent()) return;

      if (hydrated) {
        commonPrint.log(
          'updateGroups error fallback to stale snapshot: profileId=$profileId, error=$e',
          logLevel: LogLevel.warning,
        );
        ref.read(proxyGroupsSnapshotProvider.notifier).failed(e);
        return;
      }

      commonPrint.log(
        'updateGroups failed without fallback: profileId=$profileId, '
        'ownerProfileId=$ownerProfileId, oldGroups=${oldGroups.length}, error=$e',
        logLevel: LogLevel.error,
      );

      ref.read(proxyGroupsSnapshotProvider.notifier).failed(e);
    } finally {
      final ownerProfileId = ref.read(groupsOwnerProfileIdProvider);
      final groupCount = ownerProfileId == profileId
          ? ref.read(groupsProvider).length
          : 0;
      commonPrint.log(
        'update-groups:completed profileId=$profileId '
        'elapsedMs=${watch.elapsedMilliseconds} groupCount=$groupCount '
        'currentProfileId=${ref.read(currentProfileIdProvider)}',
      );
    }
  }

  final _prefetchingProfileIds = <int>{};

  Future<void> prefetchSnapshotForProfile(Profile profile) async {
    if (!_prefetchingProfileIds.add(profile.id)) return;
    try {
      final fingerprint = await _computeProfileFingerprint(profile);
      if (fingerprint == null) return;

      final sortType = ref.read(
        proxiesStyleSettingProvider.select((state) => state.sortType),
      );
      final delayMap = ref.read(delayDataSourceProvider);
      final testUrl = ref.read(
        appSettingProvider.select((state) => state.testUrl),
      );

      final profilePath = await appPath.getProfilePath(profile.id.toString());

      final groups = await coreController.materializeProfileSnapshotGroups(
        profilePath: profilePath,
        selectedMap: profile.selectedMap,
        sortType: sortType,
        delayMap: delayMap,
        defaultTestUrl: testUrl,
      );

      if (!_isSnapshotWritableGroups(groups)) return;

      final latestProfile = _findProfileById(profile.id);
      if (latestProfile == null) return;

      final latestFingerprint = await _computeProfileFingerprint(latestProfile);
      if (fingerprint != latestFingerprint) {
        commonPrint.log(
          'prefetchSnapshotForProfile skipped: fingerprint changed '
          'profileId=${profile.id}',
        );
        return;
      }

      final persisted = await _putProxyGroupsSnapshot(
        profile: latestProfile,
        groups: groups,
      );
      if (!persisted) return;

      commonPrint.log(
        'prefetchSnapshotForProfile success: '
        'profileId=${profile.id}, groups=${groups.length}',
      );
    } catch (e) {
      commonPrint.log('prefetchSnapshotForProfile failed: $e');
    } finally {
      _prefetchingProfileIds.remove(profile.id);
    }
  }

  DateTime? _lastPreheatGroupsRefreshAt;

  void schedulePostActivationPreheat(RuntimeProfileIdentity identity) {
    if (!isRuntimeIdentityActive(identity) ||
        _runningPreheats.containsKey(identity)) {
      return;
    }
    final future = Future<void>(() => _preheatComputedGroups(identity));
    _runningPreheats[identity] = future;
    future.whenComplete(() {
      if (identical(_runningPreheats[identity], future)) {
        _runningPreheats.remove(identity);
      }
    });
  }

  Future<void> _preheatComputedGroups(
    RuntimeProfileIdentity identity,
  ) async {
    if (!isRuntimeIdentityActive(identity)) return;
    StartupTrace.mark(
      'proxy_preheat_started',
      extras: {'profileId': identity.profileId, 'epoch': identity.epoch},
    );
    final groups = ref.read(groupsProvider);
    if (groups.isEmpty) {
      StartupTrace.mark(
        'proxy_preheat_finished',
        extras: {
          'profileId': identity.profileId,
          'epoch': identity.epoch,
          'empty': true,
        },
      );
      return;
    }
    final testUrl = ref.read(
      appSettingProvider.select((state) => state.testUrl),
    );
    try {
      await warmUpComputedGroupDelays(
        groups: groups,
        defaultTestUrl: testUrl,
        delayLoader: coreController.getDelay,
        onDelay: (delay) => setDelayForRuntimeIdentity(identity, delay),
        shouldContinue: () => isRuntimeIdentityActive(identity),
      );
      if (!isRuntimeIdentityActive(identity)) {
        StartupTrace.mark(
          'proxy_preheat_cancelled',
          extras: {'profileId': identity.profileId, 'epoch': identity.epoch},
        );
        return;
      }
      StartupTrace.mark(
        'proxy_preheat_finished',
        extras: {'profileId': identity.profileId, 'epoch': identity.epoch},
      );
      // Throttle: skip if last refresh was < 5s ago
      final now = DateTime.now();
      if (_lastPreheatGroupsRefreshAt != null &&
          now.difference(_lastPreheatGroupsRefreshAt!) <
              const Duration(seconds: 5)) {
        return;
      }
      _lastPreheatGroupsRefreshAt = now;
      updateGroupsDebounce(expectedProfileId: identity.profileId);
    } catch (e) {
      commonPrint.log('preheatComputedGroups error: $e');
    }
  }

  void updateCurrentGroupName(String groupName) {
    final profile = ref.read(currentProfileProvider);
    if (profile == null || profile.currentGroupName == groupName) return;
    ref
        .read(profilesProvider.notifier)
        .put(profile.copyWith(currentGroupName: groupName));
  }

  void updateCurrentUnfoldSet(Set<String> value) {
    final currentProfile = ref.read(currentProfileProvider);
    if (currentProfile == null) return;
    ref
        .read(profilesProvider.notifier)
        .put(currentProfile.copyWith(unfoldSet: value));
  }

  void setDelay(Delay delay) {
    ref.read(delayDataSourceProvider.notifier).setDelay(delay);
  }

  bool setDelayForRuntimeIdentity(
    RuntimeProfileIdentity identity,
    Delay delay,
  ) {
    if (!isRuntimeIdentityActive(identity)) return false;
    setDelay(delay);
    return true;
  }

  final _providerReads = ProviderCardReads();

  // A settings reload can replace all providers without changing profile ID.
  // Never retry a rejected write against a freshly fetched card.
  Future<bool> _reloadProviderCards(RuntimeProfileIdentity identity) async {
    if (!isRuntimeIdentityActive(identity)) return false;
    final request = _providerReads.begin();
    try {
      return await fetchAndPublishRuntimeProjection(
        targetProfileId: identity.profileId,
        currentProfileId: () =>
            request == _providerReads.latest && isRuntimeIdentityActive(identity)
            ? identity.profileId
            : null,
        fetch: () => coreController.getExternalProviders(requireResponse: true),
        publish: (cards) {
          ref.read(providersProvider.notifier).value = cards;
        },
      );
    } catch (_) {
      // A failed projection must not roll back a confirmed configuration.
      commonPrint.log('Provider list unavailable', logLevel: LogLevel.warning);
      return false;
    }
  }

  Future<ExternalProvider?> refreshExternalProviderProjection(
    RuntimeProfileIdentity identity,
    String providerName,
  ) {
    final cardRead = _providerReads.latest;
    return _providerProjection.refresh(
      identity: identity,
      providerName: providerName,
      isActive: (target) =>
          cardRead == _providerReads.latest && isRuntimeIdentityActive(target),
      fetch: () => coreController.getExternalProvider(providerName),
      publish: (provider) {
        if (provider == null ||
            !ref.read(providersProvider).any(
              (p) =>
                  p.name == provider.name &&
                  p.type == provider.type &&
                  p.generation == provider.generation,
            )) {
          return;
        }
        ref.read(providersProvider.notifier).setProvider(provider);
      },
    );
  }

  Future<String?> updateProvider(
    ExternalProvider provider, {
    RuntimeProfileIdentity? identity,
    bool showLoading = false,
  }) async {
    final targetIdentity = identity ?? captureRuntimeProfileIdentity();
    if (targetIdentity == null || !isRuntimeIdentityActive(targetIdentity)) {
      return null;
    }
    final loadingKey = provider.updatingKey;
    final token = provider.generation?.isNotEmpty == true ? _sourceToken(provider) : null;
    final operation = BetaDiagnostics.begin(
      DiagnosticOperation.providerRefresh,
      contextKey: token == null ? null : (targetIdentity.epoch, token),
    );
    final watch = Stopwatch()..start();
    DiagnosticEvent? result = DiagnosticEvent.providerRefreshUnknown;
    try {
      if (showLoading) {
        _runtimeLoadingProviderKeys.add(loadingKey);
        ref.read(isUpdatingProvider(loadingKey).notifier).value = true;
      }
      final update = await runRuntimeMutationIfCurrent(
        identity: targetIdentity,
        isCurrent: isRuntimeIdentityActive,
        mutation: () => coreController.updateExternalProvider(provider),
      );
      if (!update.current) {
        result = null;
        return null;
      }
      final message = update.value!;
      result = providerWriteOutcome(
        message,
        importing: false,
        stale: CoreController.staleProviderMessage,
      );
      if (message == CoreController.staleProviderMessage) {
        await _reloadProviderCards(targetIdentity);
      }
      if (message.isNotEmpty) return message;
      await refreshExternalProviderProjection(targetIdentity, provider.name);
      if (!isRuntimeIdentityActive(targetIdentity)) return null;
      return '';
    } finally {
      if (result == null) {
        operation.cancel();
      } else {
        operation.finish(result, durationMs: watch.elapsedMilliseconds);
      }
      if (showLoading && isRuntimeIdentityActive(targetIdentity)) {
        _runtimeLoadingProviderKeys.remove(loadingKey);
        ref.read(isUpdatingProvider(loadingKey).notifier).value = false;
      }
    }
  }

  Future<String?> sideLoadProvider({
    required RuntimeProfileIdentity identity,
    required ExternalProvider provider,
    required List<int> bytes,
  }) async {
    if (!isRuntimeIdentityActive(identity)) return null;
    final operation = BetaDiagnostics.begin(DiagnosticOperation.providerImport);
    final watch = Stopwatch()..start();
    DiagnosticEvent? result = DiagnosticEvent.providerImportUnknown;
    try {
      final receipt = await importProviderText(
        path: provider.path,
        bytes: bytes,
        isCurrent: () => isRuntimeIdentityActive(identity),
        submit: (data) async {
          final message = await coreController.sideLoadExternalProvider(
            provider: provider,
            data: data,
          );
          if (message == CoreController.staleProviderMessage) {
            await _reloadProviderCards(identity);
          }
          return message;
        },
        refresh: () => refreshExternalProviderProjection(identity, provider.name),
      );
      result = providerWriteOutcome(
        receipt,
        importing: true,
        stale: CoreController.staleProviderMessage,
      );
      return receipt;
    } finally {
      if (result == null) {
        operation.cancel();
      } else {
        operation.finish(result, durationMs: watch.elapsedMilliseconds);
      }
    }
  }
}

class _ProfileTrace {
  _ProfileTrace(this.origin, {Profile? source})
      : _operation = BetaDiagnostics.begin(
          DiagnosticOperation.profile,
          contextKey: source == null ? null : _sourceToken(source),
        );

  final DiagnosticTicket _operation;
  final DiagnosticEvent origin;
  final _watch = Stopwatch()..start();
  DiagnosticEvent failure = DiagnosticEvent.profileDownloadFailed;

  Future<String> Function(String) validate(Future<String> Function(String) check) {
    return (path) async {
      failure = DiagnosticEvent.profileValidationFailed;
      final message = await check(path);
      if (message.isEmpty) failure = DiagnosticEvent.profileWriteFailed;
      return message;
    };
  }

  void finish(DiagnosticEvent result) {
    _operation.record(origin);
    if (result == DiagnosticEvent.profileFailed) _operation.record(failure);
    _operation.finish(result, durationMs: _watch.elapsedMilliseconds);
  }
}

@Riverpod(keepAlive: true)
class ProfilesAction extends _$ProfilesAction {
  // Preparing the core is independent of starting/resuming the VPN.
  Future<T> _withSourceCore<T>(Future<T> Function() operation) =>
      runProfileSourceWithReadyCore(
        ensureReady: ref.read(coreActionProvider.notifier).ensureCoreReady,
        operation: operation,
      );

  Future<String> _validateSource(String path) =>
      _withSourceCore(() => coreController.validateConfig(path));
  @override
  void build() {}

  void updateSelectedMapEntryForProfile(
    int profileId,
    String groupName,
    String proxyName,
  ) {
    if (ref.read(currentProfileIdProvider) == profileId) {
      ref.read(selectionPreviewProvider.notifier).show(groupName, proxyName);
    }
  }

  void updateCurrentComputedSelectedMap(
    Map<String, String> computedSelectedMap,
  ) {
    final currentProfile = ref.read(currentProfileProvider);
    if (currentProfile == null) return;
    final next = Map<String, String>.from(computedSelectedMap);
    final current = currentProfile.computedSelectedMap;
    final sameLength = current.length == next.length;
    final sameContent =
        sameLength && current.entries.every((e) => next[e.key] == e.value);
    if (sameContent) return;
    ref
        .read(profilesProvider.notifier)
        .put(currentProfile.copyWith(computedSelectedMap: next));
  }

  Future<void> deleteProfile(int id) async {
    await profileSourceMutationOwner.invalidateAndCommit(id, () async {
      await runAuthoritativeProfileDelete(
        commitDatabaseDelete: () async {
          await deleteProfileAndOwner(database, await appPath.homeDirPath, id);
        },
        applyCommittedProjection: () {
          ref.read(profilesProvider.notifier).applyCommittedDelete(id);
        },
        updateDesiredProfile: () async {
          await convergeDesiredProfileAfterDelete(
            deletedProfileId: id,
            currentProfileId: ref.read(currentProfileIdProvider),
            remainingProfiles: ref.read(profilesProvider),
            setCurrentProfileId: (profileId) {
              ref
                  .read(proxiesActionProvider.notifier)
                  .beginRuntimeProfileTransition(profileId);
              ref.read(currentProfileIdProvider.notifier).value = profileId;
            },
            stopLastProfile: () =>
                ref.read(setupActionProvider.notifier).updateStatus(false),
          );
        },
        cleanupResources: () => clearEffect(id),
      );
    });
  }

  Future<void> autoUpdateProfiles() async {
    await runAutoProfileRefreshLoop(
      capturedProfiles: ref.read(profilesProvider),
      refresh: (profile) async {
        await updateProfile(profile, publishInput: false, automatic: true);
      },
      onError: (_) {
        commonPrint.log(
          'Automatic profile refresh failed',
          logLevel: LogLevel.warning,
        );
      },
    );
  }

  void putProfile(Profile profile) {
    final existing = ref.read(profilesProvider).getProfile(profile.id);
    final updated = applyProfileForm(existing, profile);
    if (updated == null) return;
    ref.read(profilesProvider.notifier).put(updated);
    _selectFirst(updated);
  }

  void _selectFirst(Profile profile) {
    if (ref.read(currentProfileIdProvider) != null) return;
    ref
        .read(proxiesActionProvider.notifier)
        .beginRuntimeProfileTransition(profile.id);
    ref.read(currentProfileIdProvider.notifier).value = profile.id;
  }

  void _publishSource(Profile original, Profile committed) {
    if (original.url != committed.url &&
        ref.read(currentProfileIdProvider) == committed.id) {
      // Invalidate outstanding selections and computed-group reads before
      // publishing a different source under the same numeric profile ID.
      ref.read(proxiesActionProvider.notifier)
          ._advanceRuntimeProfile(committed.id, sourceChanged: true);
    }
    ref.read(profilesProvider.notifier).applyCommittedSource(committed);
  }

  Future<void> updateProfiles() async {
    for (final profile in ref.read(profilesProvider)) {
      if (profile.type == ProfileType.file) continue;
      await updateProfile(profile, publishInput: false);
    }
  }

  Future<ProfileSourceMutationOutcome> updateProfile(
    Profile profile, {
    bool showLoading = false,
    required bool publishInput,
    bool applyAfterCommit = true,
    bool automatic = false,
  }) async {
    final token = profileSourceMutationOwner.begin(profile.id);
    final original = ref.read(profilesProvider).getProfile(profile.id);
    if (original == null || (!publishInput && original.url != profile.url)) {
      return ProfileSourceMutationOutcome.superseded;
    }
    final trace = _ProfileTrace(
      publishInput ? DiagnosticEvent.profileEdit :
          automatic ? DiagnosticEvent.profileAutomatic : DiagnosticEvent.profileManual,
      source: publishInput ? null : original,
    );
    final scope = BetaDiagnostics.scope();
    var event = DiagnosticEvent.profileCancelled;
    try {
      if (showLoading) {
        ref.read(isUpdatingProvider(profile.updatingKey).notifier).value = true;
      }
      late final ProfileSourceResponse response;
      try {
        response = await profile.downloadSource();
      } catch (_) {
        if (!profileSourceMutationOwner.isCurrent(token)) {
          return ProfileSourceMutationOutcome.superseded;
        }
        rethrow;
      }
      trace.failure = DiagnosticEvent.profileWriteFailed;
      final profilePath = await appPath.getProfilePath(profile.id.toString());
      late final StagedProfileFile staged;
      try {
        staged = await stageProfileFile(
          targetPath: profilePath,
          bytes: response.bytes,
          validate: trace.validate(_validateSource),
        );
      } catch (_) {
        if (!profileSourceMutationOwner.isCurrent(token)) {
          return ProfileSourceMutationOutcome.superseded;
        }
        rethrow;
      }
      Profile? committedProfile;
      var outcome = ProfileSourceMutationOutcome.superseded;
      try {
        outcome = await profileSourceMutationOwner.commit(token, () async {
          final latest = ref.read(profilesProvider).getProfile(profile.id);
          if (!isProfileSourceIdentityCurrent(
            latest,
            profileId: profile.id,
            sourceUrl: original.url,
          )) {
            throw const ProfileSourceMutationSuperseded();
          }
          committedProfile = await commitProfileSource(
            db: database,
            target: File(profilePath),
            staged: staged,
            bytes: response.bytes,
            input: profile,
            original: original,
            edit: publishInput,
            response: response,
          );
          _publishSource(original, committedProfile!);
        });
      } on ProfileSourceMutationSuperseded {
        outcome = ProfileSourceMutationOutcome.superseded;
      } finally {
        await staged.dispose();
      }
      if (outcome == ProfileSourceMutationOutcome.committed) {
        event = DiagnosticEvent.profileUpdated;
      }
      final newProfile = committedProfile;
      if (outcome == ProfileSourceMutationOutcome.superseded ||
          newProfile == null ||
          !applyAfterCommit) {
        return outcome;
      }
      // Only the current profile needs a full ApplyConfig. Unused subscriptions
      // stay as YAML until the user switches; prefetching them here kept a
      // second parsed tree alive in :remote after every sync.
      if (newProfile.id == ref.read(currentProfileIdProvider)) {
        ref
            .read(setupActionProvider.notifier)
            .applyProfileDebounce(
              silence: true,
              onSourceApplied: (source, result) {
                // Superseded, skipped and non-current subscriptions do not
                // prove that this download was applied.
                if (!identical(source, newProfile)) return;
                scope.record(result == DiagnosticEvent.configApplied
                    ? DiagnosticEvent.profileApplied
                    : DiagnosticEvent.profileApplyFailed);
              },
            );
      }
      return outcome;
    } catch (_) {
      event = profileSourceMutationOwner.isCurrent(token)
          ? DiagnosticEvent.profileFailed
          : DiagnosticEvent.profileCancelled;
      rethrow;
    } finally {
      trace.finish(event);
      ref.read(isUpdatingProvider(profile.updatingKey).notifier).value = false;
    }
  }

  Future<ProfileSourceMutationOutcome> replaceProfileSource(
    Profile profile,
    Uint8List bytes,
  ) async {
    final token = profileSourceMutationOwner.begin(profile.id);
    final original = ref.read(profilesProvider).getProfile(profile.id);
    if (original == null) return ProfileSourceMutationOutcome.superseded;
    final trace = _ProfileTrace(DiagnosticEvent.profileEdit);
    trace.failure = DiagnosticEvent.profileWriteFailed;
    var result = DiagnosticEvent.profileFailed;
    try {
      final outcome = await _replaceSource(profile, bytes, token, original, trace);
      result = outcome == ProfileSourceMutationOutcome.committed
          ? DiagnosticEvent.profileUpdated : DiagnosticEvent.profileCancelled;
      return outcome;
    } finally {
      trace.finish(result);
    }
  }

  Future<ProfileSourceMutationOutcome> _replaceSource(
    Profile profile, Uint8List bytes, ProfileSourceMutationToken token,
    Profile original, _ProfileTrace trace,
  ) async {
    final profilePath = await appPath.getProfilePath(profile.id.toString());
    late final StagedProfileFile staged;
    try {
      staged = await stageProfileFile(
        targetPath: profilePath,
        bytes: bytes,
        validate: trace.validate(_validateSource),
      );
    } catch (_) {
      if (!profileSourceMutationOwner.isCurrent(token)) {
        return ProfileSourceMutationOutcome.superseded;
      }
      rethrow;
    }
    try {
      return await profileSourceMutationOwner.commit(token, () async {
        final latest = ref.read(profilesProvider).getProfile(profile.id);
        if (latest == null || latest.url != original.url) {
          throw const ProfileSourceMutationSuperseded();
        }
        final committed = await commitProfileSource(
          db: database,
          target: File(profilePath),
          staged: staged,
          bytes: bytes,
          input: profile,
          original: original,
          edit: true,
        );
        _publishSource(original, committed);
      });
    } on ProfileSourceMutationSuperseded {
      return ProfileSourceMutationOutcome.superseded;
    } finally {
      await staged.dispose();
    }
  }

  Future<Profile> _addSource(Profile profile, {Uint8List? fileData}) async {
    final token = profileSourceMutationOwner.begin(profile.id);
    final trace = _ProfileTrace(fileData == null
        ? DiagnosticEvent.profileUrlImport : DiagnosticEvent.profileFileImport);
    var result = DiagnosticEvent.profileFailed;
    try {
      final added = await _commitAdded(profile, token, trace, fileData);
      result = DiagnosticEvent.profileUpdated;
      return added;
    } on ProfileSourceMutationSuperseded {
      result = DiagnosticEvent.profileCancelled;
      rethrow;
    } finally {
      trace.finish(result);
    }
  }

  Future<Profile> _commitAdded(
    Profile profile, ProfileSourceMutationToken token, _ProfileTrace trace,
    Uint8List? fileData,
  ) async {
    final response = fileData == null ? await profile.downloadSource() : null;
    trace.failure = DiagnosticEvent.profileWriteFailed;
    final bytes = fileData ?? response!.bytes;
    final path = await appPath.getProfilePath(profile.id.toString());
    final staged = await stageProfileFile(
      targetPath: path,
      bytes: bytes,
      validate: trace.validate(_validateSource),
    );
    try {
      late final Profile added;
      final outcome = await profileSourceMutationOwner.commit(token, () async {
        added = await commitProfileSource(
          db: database,
          target: File(path),
          staged: staged,
          bytes: bytes,
          input: profile,
          original: null,
          edit: true,
          response: response,
        );
        ref.read(profilesProvider.notifier).applyCommittedSource(added);
      });
      if (outcome != ProfileSourceMutationOutcome.committed) {
        throw const ProfileSourceMutationSuperseded();
      }
      return added;
    } finally {
      await staged.dispose();
    }
  }

  Future<void> addProfileFormFile() async {
    final platformFile = await globalState.safeRun(
      () => ProfileFailure.pick.guard(picker.pickerFile),
    );
    final bytes = platformFile?.bytes;
    if (bytes == null) return;
    globalState.navigatorKey.currentState?.popUntil((route) => route.isFirst);
    ref.read(currentPageLabelProvider.notifier).toProfiles();
    final profile = await globalState.loadingRun(
      tag: LoadingTag.profiles,
      () async {
        return ProfileFailure.add.guard(
          () => _addSource(
            Profile.normal(label: platformFile?.name),
            fileData: bytes,
          ),
        );
      },
      title: currentAppLocalizations.addProfile,
    );
    if (profile != null) {
      _selectFirst(profile);
    }
  }

  Future<void> addProfileFormURL(
    String url, {
    String? label,
    bool autoUpdate = true,
    Duration autoUpdateDuration = defaultUpdateDuration,
  }) async {
    if (globalState.navigatorKey.currentState?.canPop() ?? false) {
      globalState.navigatorKey.currentState?.popUntil((route) => route.isFirst);
    }
    ref.read(currentPageLabelProvider.notifier).value = PageLabel.profiles;
    final profile = await globalState.loadingRun(
      tag: LoadingTag.profiles,
      () async {
        final normalizedLabel = label?.trim();
        final profile =
            Profile.normal(
              url: url,
              label: normalizedLabel?.isNotEmpty == true
                  ? normalizedLabel
                  : null,
            ).copyWith(
              autoUpdate: autoUpdate,
              autoUpdateDuration: autoUpdateDuration,
            );
        return ProfileFailure.add.guard(() => _addSource(profile));
      },
      title: currentAppLocalizations.addProfile,
    );
    if (profile != null) {
      _selectFirst(profile);
    }
  }

  void setProfileAndAutoApply(Profile profile) {
    ref.read(profilesProvider.notifier).put(profile);
    if (profile.id == ref.read(currentProfileIdProvider)) {
      ref.read(setupActionProvider.notifier).applyProfileDebounce();
    }
  }

  Future<void> addProfileFormQrCode() async {
    final url = await globalState.safeRun(
      () => ProfileFailure.qr.guard(picker.pickerConfigQRCode),
    );
    if (url == null) return;
    await addProfileFormURL(url);
  }

  void reorder(List<Profile> profiles) {
    ref.read(profilesProvider.notifier).reorder(profiles);
  }

  Future<void> clearEffect(int profileId) async {
    // The source transaction has already retired the YAML and its owner.
    final providersDirPath = await appPath.getProvidersDirPath(
      profileId.toString(),
    );
    final message = await coreController.deleteFile(providersDirPath);
    if (message.isNotEmpty) {
      throw ProfileResourceCleanupException(message);
    }
  }
}
