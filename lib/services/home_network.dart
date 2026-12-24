import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'home_network_config.dart';
import 'mihomo_config/config_overrides.dart';
import 'profile_source_commit.dart';

export 'home_network_config.dart';

final homeNetworkProvider = Provider<HomeNetworkService>(_DeviceHome.new);

class HomeNetworkSnapshot {
  const HomeNetworkSnapshot({
    required this.config,
    required this.profiles,
    required this.status,
    required this.hasIdentity,
    required this.running,
    required this.ruleMode,
  });
  final HomeNetworkConfig config;
  final Map<String, String> profiles;
  final String status;
  final bool hasIdentity, running, ruleMode;
}

class HomeNetworkException implements Exception {
  const HomeNetworkException(this.code);
  final String code;
}

abstract interface class HomeNetworkService {
  Future<HomeNetworkSnapshot> read();
  Future<void> save(HomeNetworkConfig config, {String authKey = ''});
  Future<void> retry();
  Future<void> forget();
}

String _id() {
  final rng = Random.secure();
  return List.generate(
    16,
    (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

// No credential enters a generated model, preferences, YAML, or an exception.
Future<String> _command(String op, String revision, {String key = ''}) async {
  final id = 'home#${_id()}';
  const method = 'homeNetwork';
  try {
    final reply = await service?.methodChannel
        .invokeMethod<String>(
          'invokeAction',
          jsonEncode({
            'timeout-ms': 8000,
            'id': id,
            'method': method,
            'data': {
              'op': op,
              'revision': revision,
              if (key.isNotEmpty) 'key': key,
            },
          }),
        )
        .timeout(const Duration(seconds: 9));
    if (reply != null) {
      final value = jsonDecode(reply);
      if (value['id'] == id &&
          value['method'] == method &&
          value['code'] == 0 &&
          value['data'] is String) {
        return value['data'] as String;
      }
    }
  } catch (_) {
    /* never propagate the request */
  }
  return 'unavailable';
}

class _DeviceHome implements HomeNetworkService {
  _DeviceHome(this.ref);
  final Ref ref;
  static bool _writing = false;

  Future<Map<String, String>> _profiles(String home) async {
    final profiles = ref.read(profilesProvider);
    final result = <String, String>{};
    for (final profile in profiles) {
      final owner = await readProfileOwner(home, profile.id);
      final scope = owner == null
          ? '${profile.id}:'
          : profileScopeKey(profile.id, owner);
      result[scope] = profile.realLabel;
    }
    return result;
  }

  @override
  Future<HomeNetworkSnapshot> read() async {
    if (!Platform.isAndroid) {
      return const HomeNetworkSnapshot(
        config: HomeNetworkConfig(),
        profiles: {},
        status: 'off',
        hasIdentity: false,
        running: false,
        ruleMode: false,
      );
    }
    final home = await appPath.homeDirPath;
    final saved = await readHomeSettings(home);
    final profiles = await _profiles(home);
    final current = ref.read(currentProfileIdProvider);
    final selection = profiles.keys
        .where((scope) => scope.startsWith('$current:'))
        .toList();
    final config = saved == null
        ? HomeNetworkConfig(scopes: selection)
        : HomeNetworkConfig.fromJson(saved);
    final paused = ref.read(isSmartStoppedProvider);
    final running = ref.read(isStartProvider) && !paused;
    final ruleMode = ref.read(effectiveModeProvider) == Mode.rule;
    final hasIdentity = await File(
      p.join(homeSettingsFile(home).parent.path, 'identity'),
    ).exists();
    final status = !config.enabled
        ? 'off'
        : !selection.any(config.scopes.contains)
        ? 'inactive'
        : paused
        ? 'paused'
        : !running
        ? 'waiting'
        : !ruleMode
        ? 'mode'
        : await _command('status', saved!['revision'] as String);
    return HomeNetworkSnapshot(
      config: config,
      profiles: profiles,
      status: status,
      hasIdentity: hasIdentity,
      running: running,
      ruleMode: ruleMode,
    );
  }

  Future<void> _write(File file, Map<String, dynamic> json) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(json), flush: true);
    await tmp.rename(file.path);
  }

  @override
  Future<void> save(HomeNetworkConfig config, {String authKey = ''}) =>
      _guard(() => _save(config, authKey.trim()));

  Future<void> _guard(Future<void> Function() body) async {
    if (_writing) throw const HomeNetworkException('busy');
    _writing = true;
    try {
      await body();
    } on HomeNetworkException {
      rethrow;
    } catch (_) {
      throw const HomeNetworkException('apply');
    } finally {
      _writing = false;
    }
  }

  Future<void> _save(HomeNetworkConfig input, String key) async {
    final validation = homeNetworkValidation(input);
    if (validation != null) throw HomeNetworkException(validation);
    final home = await appPath.homeDirPath;
    final file = homeSettingsFile(home);
    final old = await readHomeSettings(home);
    final state = await read();
    final current = ref.read(currentProfileIdProvider);
    final scopes = <String>[];
    for (final value in input.scopes) {
      if (!state.profiles.containsKey(value)) continue;
      final id = int.parse(value.split(':').first);
      final owner = await captureProfileOwner(home, id);
      final scope = profileScopeKey(id, owner);
      if (value.endsWith(':') || value == scope) scopes.add(scope);
    }
    final next = input.copyWith(scopes: scopes);
    if (next.enabled && scopes.isEmpty) {
      throw const HomeNetworkException('scopes');
    }
    if (key.isNotEmpty) {
      if (!next.enabled || !state.running || !state.ruleMode) {
        throw const HomeNetworkException('running');
      }
      if (!scopes.any((s) => s.startsWith('$current:'))) {
        throw const HomeNetworkException('scopes');
      }
      if (!RegExp(r'^tskey-auth-[a-zA-Z0-9_-]{8,512}$').hasMatch(key)) {
        throw const HomeNetworkException('key');
      }
    } else if (next.enabled && !state.hasIdentity) {
      throw const HomeNetworkException('key');
    }
    final revision = _id();
    final data = <String, dynamic>{...next.toJson(), 'revision': revision};
    final reload = next.enabled || old?['enabled'] == true;
    await _write(file, data);
    try {
      if (reload && current != null) {
        if (ref.read(currentProfileIdProvider) != current ||
            !await ref
                .read(setupActionProvider.notifier)
                .applyProfile(force: true, silence: true)) {
          throw const HomeNetworkException('apply');
        }
      }
      if (key.isNotEmpty) {
        if (ref.read(currentProfileIdProvider) != current ||
            await _command('login', revision, key: key) != 'connecting') {
          throw const HomeNetworkException('login');
        }
      }
    } catch (_) {
      if (old == null) {
        await file.delete();
      } else {
        await _write(file, old);
      }
      if (reload && current != null) {
        await ref
            .read(setupActionProvider.notifier)
            .applyProfile(force: true, silence: true);
      }
      rethrow;
    }
  }

  @override
  Future<void> retry() => _guard(() async {
    final saved = await readHomeSettings(await appPath.homeDirPath);
    if (saved == null ||
        saved['enabled'] != true ||
        await _command('retry', saved['revision'] as String) != 'connecting') {
      throw const HomeNetworkException('running');
    }
  });

  @override
  Future<void> forget() => _guard(() async {
    final state = await read();
    await _save(state.config.copyWith(enabled: false), '');
    final saved = await readHomeSettings(await appPath.homeDirPath);
    if (await _command('forget', saved!['revision'] as String) != 'off') {
      throw const HomeNetworkException('apply');
    }
  });
}
