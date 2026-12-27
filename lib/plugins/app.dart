import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class App {
  static App? _instance;
  late MethodChannel methodChannel;
  Function()? onExit;

  App._internal() {
    methodChannel = const MethodChannel('$methodChannelPrefix/app');
    methodChannel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'exit':
          if (onExit != null) {
            await onExit!();
          }
        default:
          throw MissingPluginException();
      }
    });
  }

  factory App() {
    _instance ??= App._internal();
    return _instance!;
  }

  (ThemeMode, bool, int, int)? _lastLaunchTheme;

  Future<void> syncLaunchTheme(
    ThemeMode mode,
    bool pureBlack,
    Color light,
    Color dark,
  ) async {
    final theme = (mode, pureBlack, light.toARGB32(), dark.toARGB32());
    if (_lastLaunchTheme == theme) return;
    _lastLaunchTheme = theme;
    try {
      await methodChannel.invokeMethod<void>('syncLaunchTheme', {
        'mode': mode.name,
        'pureBlack': pureBlack,
        'light': theme.$3,
        'dark': theme.$4,
      });
    } on MissingPluginException {
      if (_lastLaunchTheme == theme) _lastLaunchTheme = null;
    } on PlatformException {
      if (_lastLaunchTheme == theme) _lastLaunchTheme = null;
    }
  }

  Future<String> getLauncherIcon() async =>
      (await methodChannel.invokeMethod<String>('getLauncherIcon'))!;

  Future<String> setLauncherIcon(String id) async =>
      (await methodChannel.invokeMethod<String>('setLauncherIcon', id))!;

  Future<bool?> moveTaskToBack() async {
    return methodChannel.invokeMethod<bool>('moveTaskToBack');
  }

  Future<bool> wasUpdated() async {
    if (!Platform.isAndroid) return false;
    return await methodChannel.invokeMethod<bool>('wasUpdated') ?? false;
  }

  Future<List<Package>> getPackages() async {
    final packagesString = await methodChannel.invokeMethod<String>(
      'getPackages',
    );
    final List<dynamic> packagesRaw =
        (await packagesString?.commonToJSON<List<dynamic>>()) ?? [];
    return packagesRaw.map((e) => Package.fromJson(e)).toSet().toList();
  }

  Future<List<String>> getChinaPackageNames() async {
    final packageNamesString = await methodChannel.invokeMethod<String>(
      'getChinaPackageNames',
    );
    final List<dynamic> packageNamesRaw =
        await packageNamesString?.commonToJSON<List<dynamic>>() ?? [];
    return packageNamesRaw.map((e) => e.toString()).toList();
  }

  Future<bool?> requestNotificationsPermission() async {
    return methodChannel.invokeMethod<bool>('requestNotificationsPermission');
  }

  Future<bool> openFile(String path) async {
    return await methodChannel.invokeMethod<bool>('openFile', {'path': path}) ??
        false;
  }

  Future<bool> prepareUpdateInstall() async =>
      await methodChannel.invokeMethod<bool>('prepareUpdateInstall') ?? false;

  Future<UpdateInstallOutcome> installApk(
    String path,
    AndroidUpdateApk apk,
  ) async {
    final outcome = await methodChannel.invokeMethod<String>('installApk', {
      'path': path,
      'sha256': apk.sha256,
      'versionName': apk.versionName,
      if (apk.versionCode != null) 'versionCode': apk.versionCode,
    });
    return switch (outcome) {
      'launched' => UpdateInstallOutcome.launched,
      'permissionRequired' => UpdateInstallOutcome.permissionRequired,
      'rejected' => UpdateInstallOutcome.rejected,
      _ => UpdateInstallOutcome.unavailable,
    };
  }

  Future<ImageProvider?> getPackageIcon(String packageName) async {
    final path = await methodChannel.invokeMethod<String>('getPackageIcon', {
      'packageName': packageName,
    });
    if (path == null) {
      return null;
    }
    return FileImage(File(path));
  }

  Future<bool?> tip(String? message) async {
    return methodChannel.invokeMethod<bool>('tip', {'message': '$message'});
  }

  Future<bool?> initShortcuts() async {
    return methodChannel.invokeMethod<bool>(
      'initShortcuts',
      currentAppLocalizations.toggle,
    );
  }

  Future<bool?> updateExcludeFromRecents(bool value) async {
    return methodChannel.invokeMethod<bool>('updateExcludeFromRecents', {
      'value': value,
    });
  }

  Future<bool?> updateKeepVpnOnTaskRemoved(bool value) async {
    return methodChannel.invokeMethod<bool>('updateKeepVpnOnTaskRemoved', {
      'value': value,
    });
  }

  Future<bool?> openAppSettings() async {
    if (!Platform.isAndroid) return false;
    return methodChannel.invokeMethod<bool>('openAppSettings');
  }

  Future<bool> isScreenOn() async {
    if (!Platform.isAndroid) return true;
    return await methodChannel.invokeMethod<bool>('isScreenOn') ?? true;
  }

  Future<bool> isPowerSaveMode() async {
    if (!Platform.isAndroid) return false;
    return await methodChannel.invokeMethod<bool>('isPowerSaveMode') ?? false;
  }

  Future<bool> isActiveNetworkMetered() async {
    if (!Platform.isAndroid) return false;
    return await methodChannel.invokeMethod<bool>('isActiveNetworkMetered') ??
        true;
  }

  Future<bool> isActiveNetworkCellular() async {
    if (!Platform.isAndroid) return false;
    return await methodChannel.invokeMethod<bool>('isActiveNetworkCellular') ??
        true;
  }
}

final app = system.isAndroid ? App() : null;
