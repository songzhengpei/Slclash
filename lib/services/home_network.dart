import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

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
    this.currentScope,
    this.account,
    this.revision,
    this.paused = false,
    this.routes = const [],
    this.derp = '',
    this.self,
    this.peers = const [],
  });
  final HomeNetworkConfig config;
  final Map<String, String> profiles;
  final String status;
  final String? currentScope, account, revision;
  final bool paused;
  final List<String> routes;
  final String derp;
  final HomeSelfInfo? self;
  final List<HomePeerInfo> peers;
  final bool hasIdentity, running, ruleMode;

  HomeNetworkConfig? get automaticSelection {
    if (!config.enabled ||
        !config.allowSubnets ||
        !config.autoTargets ||
        config.targets.isNotEmpty ||
        !running ||
        !ruleMode ||
        paused ||
        (account ?? status) != 'connected') {
      return null;
    }
    final selected = routes
        .where((s) => s.contains('/') && validHomeTarget(s) && homeSubnet(s))
        .toSet()
        .take(64)
        .toList();
    if (selected.isEmpty) return null;
    return config.copyWith(targets: selected, autoTargets: false);
  }
}

class HomeNetworkException implements Exception {
  const HomeNetworkException(this.code);
  final String code;
}

abstract interface class HomeNetworkService {
  Future<HomeNetworkSnapshot> read();
  Future<HomeWifi> currentWifi({required bool requestPermission});
  Future<void> save(HomeNetworkConfig config, {String? expectedRevision});
  Future<void> login(HomeNetworkConfig config, bool Function() visible);
  Future<HomePingResult> ping(String ip);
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
Future<String> _command(
  String op,
  String revision, {
  Map<String, dynamic>? extra,
}) async {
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
              ...?extra,
              'op': op,
              'revision': revision,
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

// Only a foreground tap can initiate this flow. Snapshots, automatic resume,
// and background reconnects cannot launch a browser.
Future<void> openHomeLogin(
  bool Function() active,
  Future<String> Function(String) command,
  Future<bool> Function(Uri) open, {
  Duration delay = const Duration(milliseconds: 400),
}) async {
  final trusted = RegExp(
    r'^https://login\.tailscale\.com/a/[A-Za-z0-9_-]{1,512}$',
  );
  final elapsed = Stopwatch()..start();
  const limit = Duration(seconds: 16);
  var renewed = false;
  for (var attempt = 0; attempt < 30 && active(); attempt++) {
    final op = attempt >= 6 && !renewed ? 'renew' : 'login';
    renewed |= op == 'renew';
    final remaining = limit - elapsed.elapsed;
    if (remaining <= Duration.zero) break;
    final value = await command(
      op,
    ).timeout(remaining, onTimeout: () => 'waiting');
    if (!active()) return;
    if (value == 'connected' || value == 'approval') return;
    if (value == 'inactive') throw const HomeNetworkException('scopes');
    if (trusted.hasMatch(value)) {
      try {
        if (await open(Uri.parse(value))) return;
      } catch (_) {
        // Never forward a platform exception containing the approval URL.
      }
      throw const HomeNetworkException('browser');
    }
    if (!{'login', 'connecting', 'waiting', 'unavailable'}.contains(value)) {
      throw const HomeNetworkException('login');
    }
    await Future<void>.delayed(delay);
  }
  if (active()) throw const HomeNetworkException('timeout');
}

class _DeviceHome implements HomeNetworkService {
  @override
  Future<HomeWifi> currentWifi({required bool requestPermission}) async {
    try {
      final data = await app?.methodChannel.invokeMapMethod<String, dynamic>(
        'homeWifi',
        requestPermission,
      );
      return homeWifiFromJson(data) ??
          (throw const HomeNetworkException('wifi'));
    } on PlatformException catch (error) {
      throw HomeNetworkException(error.code);
    }
  }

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
    final selection = current == null
        ? const <String>[]
        : profiles.keys
              .where((scope) => scope.startsWith('$current:'))
              .toList();
    final currentScope = selection.isEmpty ? null : selection.first;
    final config = HomeNetworkConfig.forDevice(saved, profiles.keys);
    final paused = ref.read(isSmartStoppedProvider);
    final running = ref.read(isStartProvider) && !paused;
    final ruleMode = ref.read(effectiveModeProvider) == Mode.rule;
    final hasIdentity = await File(
      p.join(homeSettingsFile(home).parent.path, 'identity'),
    ).exists();
    var status = !config.enabled
        ? 'off'
        : !selection.any(config.scopes.contains)
        ? 'inactive'
        : paused
        ? 'paused'
        : !running
        ? 'waiting'
        : !ruleMode
        ? 'mode'
        : await _command('snapshot', saved!['revision'] as String);
    String? account;
    var routes = <String>[];
    var derp = '';
    HomeSelfInfo? self;
    var peers = <HomePeerInfo>[];
    if (status.startsWith('{')) {
      try {
        final data = jsonDecode(status);
        if (data is Map) {
          status = data['status'] is String
              ? data['status'] as String
              : 'unavailable';
          account = data['account'] is String
              ? data['account'] as String
              : null;
          routes = (data['routes'] is List ? data['routes'] as List : const [])
              .whereType<String>()
              .where((s) => validHomeTarget(s) && homeSubnet(s))
              .toList();
          derp = data['derp'] is String ? (data['derp'] as String).trim() : '';
          self = HomeSelfInfo.fromJson(data['self']);
          if (data['peers'] is List) {
            peers = (data['peers'] as List)
                .map(HomePeerInfo.fromJson)
                .whereType<HomePeerInfo>()
                .toList();
          }
        } else {
          status = 'unavailable';
        }
      } catch (_) {
        status = 'unavailable';
      }
    }
    return HomeNetworkSnapshot(
      currentScope: currentScope,
      revision: saved?['revision'] as String?,
      paused: paused,
      routes: routes,
      derp: derp,
      self: self,
      peers: List.unmodifiable(peers),
      account: account,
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
  Future<void> save(HomeNetworkConfig config, {String? expectedRevision}) =>
      _guard(() => _save(config, expectedRevision: expectedRevision));

  @override
  Future<void> login(HomeNetworkConfig config, bool Function() visible) =>
      _guard(() async {
        final profile = ref.read(currentProfileIdProvider);
        if (!config.enabled) await _save(config.copyWith(enabled: true));
        final saved = await readHomeSettings(await appPath.homeDirPath);
        if (saved == null || saved['enabled'] != true) {
          throw const HomeNetworkException('apply');
        }
        final revision = saved['revision'] as String;
        bool active() {
          if (!visible()) return false;
          if (ref.read(currentProfileIdProvider) != profile) {
            throw const HomeNetworkException('scopes');
          }
          if (ref.read(isSmartStoppedProvider)) {
            throw const HomeNetworkException('paused');
          }
          if (!ref.read(isStartProvider)) {
            throw const HomeNetworkException('running');
          }
          if (ref.read(effectiveModeProvider) != Mode.rule) {
            throw const HomeNetworkException('mode');
          }
          return true;
        }

        await openHomeLogin(active, (op) => _command(op, revision), (
          uri,
        ) async {
          final latest = await readHomeSettings(await appPath.homeDirPath);
          if (latest?['revision'] != revision || !active()) return false;
          return launchUrl(uri, mode: LaunchMode.externalApplication);
        });
      });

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

  Future<void> _save(
    HomeNetworkConfig input, {
    String? expectedRevision,
  }) async {
    final validation = homeNetworkValidation(input);
    if (validation != null) throw HomeNetworkException(validation);
    final home = await appPath.homeDirPath;
    final file = homeSettingsFile(home);
    final old = await readHomeSettings(home);
    if (expectedRevision != null && old?['revision'] != expectedRevision) {
      throw const HomeNetworkException('apply');
    }
    final current = ref.read(currentProfileIdProvider);
    final profiles = await _profiles(home);
    final scopes = <String>[];
    final resolved = <String, String>{};
    for (final value in input.allProfiles ? profiles.keys : input.scopes) {
      if (!profiles.containsKey(value)) continue;
      final id = int.parse(value.split(':').first);
      if (input.allProfiles && id != current) {
        scopes.add(value);
        resolved[value] = value;
        continue;
      }
      final owner = await captureProfileOwner(home, id);
      final scope = profileScopeKey(id, owner);
      if (value.endsWith(':') || value == scope) {
        scopes.add(scope);
        resolved[value] = scope;
      }
    }
    final dialerProxies = <String, String>{};
    for (final entry in input.dialerProxies.entries) {
      final rawKey = entry.key.trim();
      final proxy = entry.value.trim();
      if (rawKey.isEmpty || proxy.isEmpty) continue;
      if (resolved.containsKey(rawKey)) {
        dialerProxies[resolved[rawKey]!] = proxy;
        continue;
      }
      if (!profiles.containsKey(rawKey)) continue;
      if (rawKey.endsWith(':')) {
        final id = int.parse(rawKey.split(':').first);
        final owner = await captureProfileOwner(home, id);
        dialerProxies[profileScopeKey(id, owner)] = proxy;
      } else {
        dialerProxies[rawKey] = proxy;
      }
    }
    final next = input.copyWith(scopes: scopes, dialerProxies: dialerProxies);
    if (next.enabled && scopes.isEmpty) {
      throw const HomeNetworkException('scopes');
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
  Future<HomePingResult> ping(String ip) async {
    final target = ip.trim();
    if (!isTailscaleIp(target)) {
      return const HomePingResult.failure('invalid');
    }
    if (!Platform.isAndroid) {
      return const HomePingResult.failure('inactive');
    }
    final home = await appPath.homeDirPath;
    final saved = await readHomeSettings(home);
    final revision = saved?['revision'];
    final paused = ref.read(isSmartStoppedProvider);
    final running = ref.read(isStartProvider) && !paused;
    final ruleMode = ref.read(effectiveModeProvider) == Mode.rule;
    if (saved == null ||
        saved['enabled'] != true ||
        revision is! String ||
        revision.isEmpty ||
        !running ||
        !ruleMode) {
      return const HomePingResult.failure('inactive');
    }
    final raw = await _command('ping', revision, extra: {'ip': target});
    return parseHomePingResult(raw);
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
    await _save(state.config.copyWith(enabled: false));
    final saved = await readHomeSettings(await appPath.homeDirPath);
    if (await _command('forget', saved!['revision'] as String) != 'off') {
      throw const HomeNetworkException('apply');
    }
  });
}
