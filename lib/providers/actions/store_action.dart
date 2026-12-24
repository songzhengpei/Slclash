part of '../action.dart';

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
    ref.read(hotKeyActionsProvider.notifier).value = [];
    ref.read(proxiesStyleSettingProvider.notifier).value =
        defaultProxiesStyleProps;
    ref.read(configOverridesProvider.notifier).value = const ConfigOverrides.empty();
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
