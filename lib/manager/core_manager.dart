import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/logs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

@visibleForTesting
bool shouldCollectCoreLogs({
  required bool appForeground,
  required PageLabel currentPageLabel,
  bool logsViewActive = false,
}) {
  return appForeground &&
      (currentPageLabel == PageLabel.logs || logsViewActive);
}

@visibleForTesting
bool shouldCollectCoreRequests({
  required bool appForeground,
  required PageLabel currentPageLabel,
}) {
  return appForeground && currentPageLabel == PageLabel.requests;
}

class CoreManager extends ConsumerStatefulWidget {
  final Widget child;

  const CoreManager({super.key, required this.child});

  @override
  ConsumerState<CoreManager> createState() => _CoreContainerState();
}

class _CoreContainerState extends ConsumerState<CoreManager>
    with CoreEventListener {
  @override
  Widget build(BuildContext context) {
    return widget.child;
  }

  bool get _collectLogs => shouldCollectCoreLogs(
    appForeground: ref.read(appForegroundProvider),
    currentPageLabel: ref.read(currentPageLabelProvider),
    logsViewActive: LogsView.activeCount.value > 0,
  );

  void _syncCoreEventControls() {
    final shouldCollectRequests = shouldCollectCoreRequests(
      appForeground: ref.read(appForegroundProvider),
      currentPageLabel: ref.read(currentPageLabelProvider),
    );

    if (_collectLogs) {
      CoreEventTypeLease.acquire(CoreEventType.log, this);
    } else {
      CoreEventTypeLease.release(CoreEventType.log, this);
    }
    if (shouldCollectRequests) {
      CoreEventTypeLease.acquire(CoreEventType.request, this);
    } else {
      CoreEventTypeLease.release(CoreEventType.request, this);
    }
  }

  @override
  void initState() {
    super.initState();
    coreEventManager.addListener(this);
    LogsView.activeCount.addListener(_syncCoreEventControls);
    ref.listenManual(currentProfileIdProvider, (prev, next) {
      if (prev != next) {
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          final targetProfileId = next;
          ref.read(providersProvider.notifier).clear();
          ref.read(groupsProvider.notifier).value = const [];
          ref.read(groupsOwnerProfileIdProvider.notifier).set(null);
          await ref
              .read(proxiesActionProvider.notifier)
              .hydrateProxyGroupsSnapshot();
          if (targetProfileId == null) return;
          final coreReady = await ref
              .read(coreActionProvider.notifier)
              .ensureCoreReady();
          if (!coreReady ||
              ref.read(currentProfileIdProvider) != targetProfileId) {
            return;
          }
          final applied = await ref
              .read(setupActionProvider.notifier)
              .fullSetup();
          if (ref.read(currentProfileIdProvider) != targetProfileId) return;
          await ref
              .read(proxiesActionProvider.notifier)
              .ensureCurrentProfileReady(forceApply: !applied);
        });
      }
    });

    ref.listenManual(
      appForegroundProvider,
      (prev, next) => _syncCoreEventControls(),
    );
    ref.listenManual(
      currentPageLabelProvider,
      (prev, next) => _syncCoreEventControls(),
    );
    ref.listenManual(
      coreStatusProvider,
      (prev, next) => CoreEventTypeLease.syncLogStream(next),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _syncCoreEventControls();
      }
    });
  }

  @override
  Future<void> dispose() async {
    LogsView.activeCount.removeListener(_syncCoreEventControls);
    CoreEventTypeLease.release(CoreEventType.log, this);
    CoreEventTypeLease.release(CoreEventType.request, this);
    coreEventManager.removeListener(this);
    super.dispose();
  }

  @override
  Future<void> onDelay(Delay delay) async {
    super.onDelay(delay);
    final proxiesAction = ref.read(proxiesActionProvider.notifier);
    final identity = proxiesAction.captureRuntimeProfileIdentity();
    if (identity == null || !proxiesAction.isRuntimeIdentityActive(identity)) {
      return;
    }
    proxiesAction.setDelayForRuntimeIdentity(identity, delay);
    debouncer.call(FunctionTag.updateDelay, () async {
      if (proxiesAction.isRuntimeIdentityActive(identity)) {
        proxiesAction.updateGroupsDebounce(
          expectedProfileId: identity.profileId,
        );
      }
    }, duration: const Duration(milliseconds: 5000));
  }

  @override
  void onLog(Log log) {
    onLogs([log]);
    super.onLog(log);
  }

  @override
  void onLogs(List<Log> logs) {
    if (!_collectLogs) return;
    ref.read(logsProvider.notifier).addAll(logs);
    for (final log in logs) {
      if (log.logLevel == LogLevel.error) {
        globalState.showNotifier(log.payload);
      }
    }
  }

  @override
  void onRequest(TrackerInfo trackerInfo) async {
    onRequests([trackerInfo]);
    super.onRequest(trackerInfo);
  }

  @override
  void onRequests(List<TrackerInfo> trackerInfos) {
    if (!shouldCollectCoreRequests(
      appForeground: ref.read(appForegroundProvider),
      currentPageLabel: ref.read(currentPageLabelProvider),
    )) {
      return;
    }
    ref.read(requestsProvider.notifier).addRequests(trackerInfos);
  }

  @override
  Future<void> onLoaded(String providerName) async {
    final ref = globalState.container;
    final proxiesAction = ref.read(proxiesActionProvider.notifier);
    final identity = proxiesAction.captureRuntimeProfileIdentity();
    if (identity == null || !proxiesAction.isRuntimeIdentityActive(identity)) {
      return;
    }
    await proxiesAction.refreshExternalProviderProjection(
      identity,
      providerName,
    );
    if (!proxiesAction.isRuntimeIdentityActive(identity)) return;
    debouncer.call(FunctionTag.loadedProvider, () async {
      if (proxiesAction.isRuntimeIdentityActive(identity)) {
        proxiesAction.updateGroupsDebounce(
          expectedProfileId: identity.profileId,
        );
      }
    }, duration: const Duration(milliseconds: 1000));
    super.onLoaded(providerName);
  }

  @override
  Future<void> onCrash(String message) async {
    final hasSession = ref
        .read(setupActionProvider.notifier)
        .hasProtectableVpnSessionNow;
    final coreConnected =
        ref.read(coreStatusProvider) == CoreStatus.connected;
    if (!shouldHandleCoreCrash(
      coreConnected: coreConnected,
      hasProtectableSession: hasSession,
    )) {
      return;
    }
    ref.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    if (shouldNotifyCoreCrash(
      hasProtectableSession: hasSession,
      appResumed:
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
      message: message,
    )) {
      context.showNotifier(message);
    }
    await coreController.shutdown(false);
    super.onCrash(message);
  }
}
