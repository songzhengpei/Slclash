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
    final next =
        (ref.read(effectiveModeProvider).index + 1) % Mode.values.length;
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
        ref.read(appSettingProvider).onlyStatisticsProxy !=
            onlyStatisticsProxy) {
      return;
    }
    ref.read(trafficsProvider.notifier).addTraffic(snapshot.traffic);
    ref
        .read(overviewTotalScopeProvider.notifier)
        .publish(snapshot.totalTraffic, onlyProxy: onlyStatisticsProxy);
  }

  Future<void> autoCheckUpdate() async {
    if (!request.supportsUpdates ||
        !ref.read(appSettingProvider).autoCheckUpdate) {
      return;
    }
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
      final context = globalState.navigatorKey.currentContext;
      if (context == null || !context.mounted) return;
      String t(String zh, String en) => settingsText(context, zh, en);
      if (!request.supportsUpdates || data == null || data.apk == null) {
        if (!isUser) return;
        final message = !request.supportsUpdates
            ? t(
                '仅正式版和 Beta 版支持应用内升级。',
                'In-app updates require a release or Beta build.',
              )
            : switch (status) {
                UpdateStatus.current =>
                  currentAppLocalizations.checkUpdateError,
                UpdateStatus.manual => t(
                  '未获取到可验证的安装包，请稍后重新检查。',
                  'No verified package is available. Check again later.',
                ),
                _ => currentAppLocalizations.networkException,
              };
        await globalState.showCommonDialog<void>(
          child: _UpdateStatusDialog(
            title: currentAppLocalizations.checkUpdate,
            message: message,
            icon: status == UpdateStatus.current
                ? SurgeIcons.verified
                : SurgeIcons.newRelease,
          ),
        );
        return;
      }
      final choices = [data, ?data.alternative];
      final choice = await globalState.showCommonDialog<int>(
        child: _UpdateAvailableDialog(
          choices: choices,
          cancelText: isUser
              ? currentAppLocalizations.cancel
              : currentAppLocalizations.noLongerRemind,
        ),
      );
      if (choice != null && choice >= 0) {
        if (!context.mounted) return;
        final ready =
            await app?.prepareUpdateInstall().catchError((_) => false) ?? false;
        if (!ready) {
          globalState.showNotifier(
            currentAppLocalizations.allowUnknownAppInstall,
          );
          return;
        }
        final apk = choices[choice].apk!;
        while (context.mounted) {
          final outcome = await _downloadAndInstallUpdate(apk);
          if (!context.mounted) return;
          switch (outcome) {
            case UpdateInstallOutcome.launched:
            case UpdateInstallOutcome.cancelled:
              return;
            case UpdateInstallOutcome.permissionRequired:
              globalState.showNotifier(
                currentAppLocalizations.allowUnknownAppInstall,
              );
              return;
            case UpdateInstallOutcome.failed:
              final retry = await globalState.showMessage(
                title: currentAppLocalizations.downloadUpdate,
                message: TextSpan(
                  text: t(
                    '下载或校验失败。请检查网络后重试。',
                    'Download or verification failed. Check your connection and retry.',
                  ),
                ),
                confirmText: t('重试', 'Retry'),
              );
              if (retry != true) return;
            case UpdateInstallOutcome.rejected:
              globalState.showNotifier(
                t(
                  '安装包校验未通过，已停止更新。',
                  'Package verification failed. Update stopped.',
                ),
              );
              return;
            case UpdateInstallOutcome.unavailable:
            case UpdateInstallOutcome.busy:
              globalState.showNotifier(
                t(
                  '暂时无法确认安装状态，请检查系统安装界面。',
                  'Installation status is unknown. Check the system installer.',
                ),
              );
              return;
          }
        }
      } else if (!isUser && choice == -1) {
        ref
            .read(appSettingProvider.notifier)
            .update((state) => state.copyWith(autoCheckUpdate: false));
      }
    } finally {
      _showingUpdate = false;
    }
  }

  Future<UpdateInstallOutcome> _downloadAndInstallUpdate(
    AndroidUpdateApk apk,
  ) async {
    final context = globalState.navigatorKey.currentContext;
    if (context == null || !context.mounted) {
      return UpdateInstallOutcome.unavailable;
    }
    final progress = ValueNotifier<double?>(0);
    final cancel = CancelToken();
    ModalRoute<void>? progressRoute;
    var finished = false;
    final dialog = globalState
        .showCommonDialog<void>(
          context: context,
          dismissible: false,
          child: Builder(
            builder: (context) {
              progressRoute = ModalRoute.of<void>(context);
              return _UpdateDownloadProgressDialog(progress: progress);
            },
          ),
        )
        .whenComplete(() {
          if (!finished) cancel.cancel();
        });
    UpdateInstallOutcome outcome;
    try {
      outcome = await request.updates.install(
        apk: apk,
        cache: await appPath.cacheDir.future.timeout(
          const Duration(seconds: 10),
        ),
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
    return outcome;
  }
}
