import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:shared_preferences/shared_preferences.dart';

import 'constant.dart';

Future<void> requireConfigSave(Future<bool> result) async {
  if (!await result) {
    throw StateError('Settings persistence was not acknowledged');
  }
}

class Preferences {
  static Preferences? _instance;
  Completer<SharedPreferences?> _sharedPreferencesCompleter = Completer();
  bool _initFailed = false;
  final Future<SharedPreferences?> Function()? _loaderOverride;

  Completer<SharedPreferences?> get sharedPreferencesCompleter =>
      _sharedPreferencesCompleter;

  set sharedPreferencesCompleter(Completer<SharedPreferences?> value) {
    _sharedPreferencesCompleter = value;
    _initFailed = false;
  }

  Future<SharedPreferences?> _loadPreferences() async {
    if (_initFailed) {
      _initFailed = false;
      _sharedPreferencesCompleter = Completer<SharedPreferences?>();
      _init();
    }
    return _sharedPreferencesCompleter.future;
  }

  Future<bool> get isInit async => await _loadPreferences() != null;

  Preferences._internal() : _loaderOverride = null {
    _init();
  }

  @visibleForTesting
  Preferences.test(Future<SharedPreferences?> Function() loader)
    : _loaderOverride = loader {
    _init();
  }

  void _init() {
    final completer = _sharedPreferencesCompleter;
    final loader = _loaderOverride ?? SharedPreferences.getInstance;
    Future<SharedPreferences?>.sync(loader).then(
      (value) {
        if (!completer.isCompleted) {
          completer.complete(value);
        }
      },
      onError: (_, _) {
        _initFailed = identical(_sharedPreferencesCompleter, completer);
        if (!completer.isCompleted) {
          completer.complete(null);
        }
      },
    );
  }

  factory Preferences() {
    _instance ??= Preferences._internal();
    return _instance!;
  }

  Future<int> getVersion() async {
    final preferences = await _loadPreferences();
    return preferences?.getInt('version') ?? 0;
  }

  Future<void> setVersion(int version) async {
    final preferences = await _loadPreferences();
    await preferences?.setInt('version', version);
  }

  Future<void> saveShareState(SharedState shareState) async {
    final preferences = await _loadPreferences();
    await preferences?.setString('sharedState', json.encode(shareState));
  }

  Future<Map<String, Object?>?> getConfigMap() async {
    try {
      final preferences = await _loadPreferences();
      final configString = preferences?.getString(configKey);
      if (configString == null) return null;
      final Map<String, Object?>? configMap = json.decode(configString);
      return configMap;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, Object?>?> getClashConfigMap() async {
    try {
      final preferences = await _loadPreferences();
      final clashConfigString = preferences?.getString(clashConfigKey);
      if (clashConfigString == null) return null;
      return json.decode(clashConfigString);
    } catch (_) {
      return null;
    }
  }

  Future<void> clearClashConfig() async {
    try {
      final preferences = await _loadPreferences();
      await preferences?.remove(clashConfigKey);
      return;
    } catch (_) {
      return;
    }
  }

  Future<Config?> getConfig() async {
    final configMap = await getConfigMap();
    if (configMap == null) {
      return null;
    }
    try {
      return Config.fromJson(configMap);
    } catch (_) {
      return null;
    }
  }

  // Restore needs to distinguish a first install from an unreadable backup
  // of the local settings. Do not silently treat a decode error as absence.
  Future<Config?> getRestoreConfig() async {
    final preferences = await _loadPreferences();
    if (preferences == null) throw StateError('Preferences unavailable');
    return _readRestoreConfig(preferences);
  }

  Config? _readRestoreConfig(SharedPreferences preferences) {
    final raw = preferences.getString(configKey);
    if (raw == null) return null;
    return Config.fromJson(json.decode(raw) as Map<String, dynamic>);
  }

  // SharedPreferences changes its cache synchronously. Keep comparison and
  // mutation in one turn so intervening settings edits win over rollback.
  Future<bool?> compareAndSetRestoreConfig(
    Config? expected,
    Config? next,
  ) async {
    final preferences = await _loadPreferences();
    if (preferences == null) throw StateError('Preferences unavailable');
    if (_readRestoreConfig(preferences) != expected) return null;
    return next == null
        ? preferences.remove(configKey)
        : preferences.setString(configKey, json.encode(next));
  }

  Future<bool> saveConfig(Config config) async {
    final preferences = await _loadPreferences();
    return preferences?.setString(configKey, json.encode(config)) ?? false;
  }

  Future<String?> getString(String key) async {
    final preferences = await _loadPreferences();
    return preferences?.getString(key);
  }

  Future<bool> setString(String key, String value) async {
    final preferences = await _loadPreferences();
    return preferences?.setString(key, value) ?? false;
  }

  Future<int?> getInt(String key) async {
    final preferences = await _loadPreferences();
    return preferences?.getInt(key);
  }

  Future<bool> setInt(String key, int value) async {
    final preferences = await _loadPreferences();
    return preferences?.setInt(key, value) ?? false;
  }

  Future<void> clearPreferences() async {
    final sharedPreferencesIns = await _loadPreferences();
    await sharedPreferencesIns?.clear();
  }
}

final preferences = Preferences();
