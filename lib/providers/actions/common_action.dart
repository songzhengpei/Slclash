part of '../action.dart';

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
    final next = (ref.read(effectiveModeProvider).index + 1) % Mode.values.length;
    ref.read(setupActionProvider.notifier).changeMode(Mode.values[next]);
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
    if (globalState.isPre || !ref.read(appSettingProvider).autoCheckUpdate) return;
    final res = await request.checkForUpdate();
    await checkUpdateResultHandle(data: res);
  }

  bool _showingUpdate = false;

  Future<void> checkUpdateResultHandle({
    UpdateCheck? data,
    bool isUser = false,
  }) async {
    if (_showingUpdate) return;
    _showingUpdate = true;
    try {
      final status = data?.status ?? UpdateStatus.failed;
      if (status == UpdateStatus.manual && !isUser) return;
      if (globalState.isPre || (status == UpdateStatus.manual && data!.tag.isEmpty)) {
        if (isUser) await launchUrl(Uri.parse(officialReleasesPage));
        return;
      }
      if (data == null ||
          status == UpdateStatus.current ||
          status == UpdateStatus.failed) {
        if (isUser) {
          await globalState.showCommonDialog<void>(
            child: _UpdateStatusDialog(
              title: currentAppLocalizations.checkUpdate,
              message: status == UpdateStatus.current
                  ? currentAppLocalizations.checkUpdateError
                  : currentAppLocalizations.networkException,
              icon: SurgeIcons.verified,
            ),
          );
        }
        return;
      }
      final res = await globalState.showCommonDialog<bool>(
        child: _UpdateAvailableDialog(
          tagName: data.tag,
          submits: utils.parseReleaseBody(data.body),
          cancelText: isUser
              ? currentAppLocalizations.cancel
              : currentAppLocalizations.noLongerRemind,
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
    final cancel = CancelToken();
    ModalRoute<void>? progressRoute;
    var finished = false;
    final dialog = globalState.showCommonDialog<void>(
      context: context,
      dismissible: false,
      child: Builder(
        builder: (context) {
          progressRoute = ModalRoute.of<void>(context);
          return _UpdateDownloadProgressDialog(progress: progress);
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
          if (!context.mounted || cancel.isCancelled) {
            return UpdateInstallOutcome.cancelled;
          }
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
    }
    commonPrint.log('update-install:${outcome.name}', logLevel: LogLevel.info);
    switch (outcome) {
      case UpdateInstallOutcome.launched:
      case UpdateInstallOutcome.cancelled:
      case UpdateInstallOutcome.busy:
        return;
      case UpdateInstallOutcome.permissionRequired:
        globalState.showNotifier(currentAppLocalizations.allowUnknownAppInstall);
      case UpdateInstallOutcome.unavailable:
        return;
      case UpdateInstallOutcome.rejected:
      case UpdateInstallOutcome.failed:
        await launchUrl(Uri.parse(officialReleasesPage));
    }
  }
}
