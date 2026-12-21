import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart'
    show Provider, FutureProvider;
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/structural_config_diff.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/config.g.dart';

@riverpod
class AppSetting extends _$AppSetting with AutoDisposeNotifierMixin {
  @override
  AppSettingProps build() {
    return const AppSettingProps();
  }
}

@Riverpod(keepAlive: true)
class WindowSetting extends _$WindowSetting with AutoDisposeNotifierMixin {
  @override
  WindowProps build() {
    return const WindowProps();
  }

  void hello() {}
}

@riverpod
class VpnSetting extends _$VpnSetting with AutoDisposeNotifierMixin {
  @override
  VpnProps build() {
    return const VpnProps();
  }
}

@riverpod
class NetworkSetting extends _$NetworkSetting with AutoDisposeNotifierMixin {
  @override
  NetworkProps build() {
    return const NetworkProps();
  }
}

@riverpod
class ThemeSetting extends _$ThemeSetting with AutoDisposeNotifierMixin {
  @override
  ThemeProps build() {
    return defaultThemeProps;
  }
}

@riverpod
class CurrentProfileId extends _$CurrentProfileId
    with AutoDisposeNotifierMixin {
  @override
  int? build() {
    return null;
  }
}

@riverpod
class DavSetting extends _$DavSetting with AutoDisposeNotifierMixin {
  @override
  DAVProps? build() {
    return null;
  }
}

@riverpod
class OverrideDns extends _$OverrideDns with AutoDisposeNotifierMixin {
  void setForProfile(bool enabled) {
    if (ref.read(currentProfileIdProvider) == null) return;
    ref.read(runtimeOverridesProvider.notifier).changeDns({
      'override': enabled,
    });
  }

  @override
  bool build() {
    return false;
  }
}

@riverpod
class HotKeyActions extends _$HotKeyActions with AutoDisposeNotifierMixin {
  @override
  List<HotKeyAction> build() {
    return [];
  }
}

@riverpod
class ProxiesStyleSetting extends _$ProxiesStyleSetting
    with AutoDisposeNotifierMixin {
  @override
  ProxiesStyleProps build() {
    return const ProxiesStyleProps();
  }
}

@Riverpod(keepAlive: true)
class RuntimeOverrides extends _$RuntimeOverrides
    with AutoDisposeNotifierMixin {
  @override
  Map<String, dynamic> build() => const {};

  int _saveGeneration = 0;
  Future<bool>? _writing;
  Document? _confirmed;
  int _writtenGeneration = 0;
  int _outstanding = 0;

  // A published optimistic change may still be rejected by preferences.
  // No runtime apply may consume it until its own write is acknowledged.
  Future<bool> persisted(Document snapshot) async {
    final pending = _writing;
    if (pending == null) return deepConfigEquals(value, snapshot);
    return await pending && ref.mounted && deepConfigEquals(snapshot, value);
  }

  Future<void> persist(Document store, Future<void> Function() save) async {
    if (_outstanding++ == 0) _confirmed = value;
    final generation = ++_saveGeneration;
    final receipt = Completer<bool>();
    _writing = receipt.future;
    try {
      value = store;
      await save();
      if (generation > _writtenGeneration) {
        _writtenGeneration = generation;
        final baseline = _confirmed;
        _confirmed = store;
        if (generation < _saveGeneration && _writing == null &&
            ref.mounted && identical(value, baseline)) {
          value = store;
        }
      }
      receipt.complete(generation == _saveGeneration);
    } catch (_) {
      if (ref.mounted &&
          generation == _saveGeneration &&
          deepConfigEquals(value, store)) {
        value = _confirmed!;
      }
      receipt.complete(false);
      rethrow;
    } finally {
      if (generation == _saveGeneration) _writing = null;
      if (--_outstanding == 0) _confirmed = null;
    }
  }

  void changeDns(Document changes) {
    final scope = ref.read(activeScopeProvider);
    if (scope == null) return;
    final key = dnsTemplateKey(scope);
    value = {
      ...value,
      key: {...editsIn(value, key), ...changes},
    };
  }
}

@Riverpod(name: 'patchClashConfigProvider')
class _PatchClashConfig extends _$PatchClashConfig
    with AutoDisposeNotifierMixin {
  @override
  PatchClashConfig build() {
    return const PatchClashConfig();
  }

  @override
  void update(PatchClashConfig Function(PatchClashConfig) builder) {
    final scoped = ref.read(activeScopeProvider);
    final current = _project(
      value.copyWith(
        dns: dnsTemplate(ref.read(runtimeOverridesProvider), scoped, value.dns),
      ),
      ref.read(currentProfileIdProvider),
      _matchingRecord(settingsRuntimeRecord.value, scoped),
      ref.read(runtimeOverridesProvider),
    );
    final next = builder(current);
    if (next == current) return;
    // The Android VPN and the explicit DNS template retain their own controls.
    if (current.tun != next.tun) value = value.copyWith(tun: next.tun);
    if (current.dns != next.dns &&
        scoped != null &&
        ref.read(currentProfileIdProvider) != null) {
      ref.read(runtimeOverridesProvider.notifier).changeDns({
        'preset': jsonDecode(jsonEncode(next.dns)),
      });
    }
    Document fields(PatchClashConfig patch) =>
        {
            ...jsonDecode(jsonEncode(patch)) as Document,
            'hosts': {
              for (final host in patch.hosts.entries)
                host.key: host.value.splitByMultipleSeparators,
            },
          }
          ..remove('dns')
          ..remove('tun');
    final delta = makeEdits(fields(current), fields(next));
    if (delta.isEmpty) return;
    // An unset scope is never permission to change other profiles.
    if (scoped == null || ref.read(currentProfileIdProvider) == null) return;
    final store = ref.read(runtimeOverridesProvider);
    ref.read(runtimeOverridesProvider.notifier).value = putEdits(
      store,
      scoped,
      {...editsIn(store, scoped), ...delta},
    );
  }
}

final runtimeRecordProvider = Provider<SettingsRuntimeRecord?>((ref) {
  void refresh() => ref.invalidateSelf();
  settingsRuntimeRecord.addListener(refresh);
  ref.onDispose(() => settingsRuntimeRecord.removeListener(refresh));
  return settingsRuntimeRecord.value;
});

// Keep preferences independent from the materialization, so an acknowledgement
// cannot feed another settings transaction.
final _scopeLookupProvider = FutureProvider.autoDispose.family<String?, int>((
  ref,
  id,
) async {
  try {
    return profileScope(
      id,
      await captureProfileOwner(await appPath.homeDirPath, id),
    );
  } catch (_) {
    return null;
  }
});

SettingsRuntimeRecord? _matchingRecord(
  SettingsRuntimeRecord? record,
  String? scope,
) => scope != null && record?.document?.input.scope == scope ? record : null;

final activeScopeProvider = Provider<String?>((ref) {
  final id = ref.watch(currentProfileIdProvider);
  if (id == null) return null;
  final revision = profileOwnerRevisions.value[id] ?? 0;
  void sourceChanged() {
    if ((profileOwnerRevisions.value[id] ?? 0) == revision) return;
    ref.invalidate(_scopeLookupProvider(id));
    ref.invalidateSelf();
  }

  profileOwnerRevisions.addListener(sourceChanged);
  ref.onDispose(() => profileOwnerRevisions.removeListener(sourceChanged));
  final record = ref.watch(runtimeRecordProvider);
  if (revision == 0 &&
      record?.config.currentProfileId == id &&
      record?.profileOwner != null) {
    return profileScope(id, record!.profileOwner!);
  }
  return ref.watch(_scopeLookupProvider(id)).asData?.value;
});

final scopedOverrideDnsProvider = Provider<bool>(
  (ref) => useDnsTemplate(
    ref.watch(runtimeOverridesProvider),
    ref.watch(activeScopeProvider),
    ref.watch(overrideDnsProvider),
  ),
);

final effectivePatchProvider = Provider<PatchClashConfig>((ref) {
  final raw = ref.watch(patchClashConfigProvider);
  final id = ref.watch(currentProfileIdProvider);
  final record = ref.watch(runtimeRecordProvider);
  final store = ref.watch(runtimeOverridesProvider);
  final scope = ref.watch(activeScopeProvider);
  final matched = _matchingRecord(record, scope);
  // Legacy consumers can read an explicitly fixed override before a
  // submission exists. Editors and HTTP use their own verified sources.
  if (matched == null && scope != null && id != null) {
    final key = jsonEncode(['mixed-port']);
    final edit = store[scope]?[key] ?? store[globalScope]?[key];
    if (edit case {'set': final int port} when port > 0 && port <= 65535) {
      return raw.copyWith(
        mixedPort: port,
        dns: dnsTemplate(store, scope, raw.dns),
      );
    }
  }
  return _project(
    raw.copyWith(dns: dnsTemplate(store, scope, raw.dns)),
    id,
    matched,
    store,
  );
});

PatchClashConfig _project(
  PatchClashConfig raw,
  int? id,
  SettingsRuntimeRecord? record,
  Document store,
) {
  if (record?.config.currentProfileId != id || record?.document == null) {
    return raw;
  }
  final doc = record!.document!;
  try {
    final active = deepConfigEquals(store, doc.input.store)
        ? doc.submitted
        : doc.resolve(store);
    return projectPatch(active, raw);
  } catch (_) {
    return record.effective.patchClashConfig;
  }
}

@Riverpod(name: 'configProvider')
Config _config(Ref ref) {
  final appSettingProps = ref.watch(appSettingProvider);
  final windowProps = ref.watch(windowSettingProvider);
  final vpnProps = ref.watch(vpnSettingProvider);
  final networkProps = ref.watch(networkSettingProvider);
  final themeProps = ref.watch(themeSettingProvider);
  final currentProfileId = ref.watch(currentProfileIdProvider);
  final davProps = ref.watch(davSettingProvider);
  final overrideDns = ref.watch(overrideDnsProvider);
  final hotKeyActions = ref.watch(hotKeyActionsProvider);
  final proxiesStyleProps = ref.watch(proxiesStyleSettingProvider);
  final patchClashConfig = ref.watch(patchClashConfigProvider);
  return Config(
    runtimeOverrides: ref.watch(runtimeOverridesProvider),
    appSettingProps: appSettingProps,
    windowProps: windowProps,
    vpnProps: vpnProps,
    networkProps: networkProps,
    themeProps: themeProps,
    currentProfileId: currentProfileId,
    davProps: davProps,
    overrideDns: overrideDns,
    hotKeyActions: hotKeyActions,
    proxiesStyleProps: proxiesStyleProps,
    patchClashConfig: patchClashConfig,
  );
}

List<Override> buildConfigOverrides(Config config) {
  return [
    runtimeOverridesProvider.overrideWithBuild(
      (_, _) => config.runtimeOverrides,
    ),
    appSettingProvider.overrideWithBuild((_, _) => config.appSettingProps),
    windowSettingProvider.overrideWithBuild((_, _) => config.windowProps),
    vpnSettingProvider.overrideWithBuild((_, _) => config.vpnProps),
    networkSettingProvider.overrideWithBuild((_, _) => config.networkProps),
    themeSettingProvider.overrideWithBuild((_, _) => config.themeProps),
    currentProfileIdProvider.overrideWithBuild(
      (_, _) => config.currentProfileId,
    ),
    davSettingProvider.overrideWithBuild((_, _) => config.davProps),
    overrideDnsProvider.overrideWithBuild((_, _) => config.overrideDns),
    hotKeyActionsProvider.overrideWithBuild((_, _) => config.hotKeyActions),
    proxiesStyleSettingProvider.overrideWithBuild(
      (_, _) => config.proxiesStyleProps,
    ),
    patchClashConfigProvider.overrideWithBuild(
      (_, _) => config.patchClashConfig,
    ),
  ];
}
