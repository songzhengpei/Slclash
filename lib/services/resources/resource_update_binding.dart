import 'dart:async';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/preferences.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'resource_update_plan.dart';

typedef GeoDataUpdater =
    Future<String?> Function(
      UpdateGeoDataParams params,
      bool Function() isCurrent, {
      String? url,
    });

String resolveEffectiveGeoXUrl({
  required String key,
  required GeoXUrl patchGeoXUrl,
  EffectiveConfig? effectiveConfig,
}) {
  final defaultUrl = (defaultGeoXUrl.toJson()[key] as String?)?.trim() ?? '';
  final patchUrl = (patchGeoXUrl.toJson()[key] as String?)?.trim() ?? '';
  final resolvedGeoX = effectiveConfig?.resolved['geox-url'];
  if (resolvedGeoX is Map) {
    final effectiveValue = resolvedGeoX[key];
    if (effectiveValue is String) {
      final trimmed = effectiveValue.trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
  }
  if (patchUrl.isNotEmpty) return patchUrl;
  return defaultUrl;
}

String? readEffectiveSourceGeoUrl(EffectiveConfig? effectiveConfig, String key) {
  if (effectiveConfig == null) return null;
  try {
    final raw = effectiveConfig.field<Object?>(['geox-url', key]).sourceValue;
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
  } catch (_) {}
  return null;
}

Future<String?> _resolveCurrentGeoUrl(String key) async {
  final defaultUrl = (defaultGeoXUrl.toJson()[key] as String?)?.trim() ?? '';
  ProviderContainer container;
  try {
    container = globalState.container;
  } catch (_) {
    return defaultUrl.isEmpty ? null : defaultUrl;
  }
  GeoXUrl patchGeoXUrl;
  try {
    patchGeoXUrl = container.read(patchClashConfigProvider).geoXUrl;
  } catch (_) {
    return defaultUrl.isEmpty ? null : defaultUrl;
  }
  EffectiveConfig? effective;
  try {
    final profile = container.read(currentProfileProvider);
    if (profile != null) {
      if (profile.scriptId != null) {
        if (container.exists(effectiveConfigProvider)) {
          final state = container.read(effectiveConfigProvider);
          if (!state.isLoading) {
            effective = state.asData?.value;
          }
        }
      } else {
        final sub = container.listen(effectiveConfigProvider, (_, _) {});
        try {
          effective = await container
              .read(effectiveConfigProvider.future)
              .timeout(const Duration(seconds: 2));
        } finally {
          sub.close();
        }
      }
    }
  } catch (_) {
    // Fall back to patchGeoXUrl / defaultGeoXUrl when preview is unavailable.
  }
  final resolved = resolveEffectiveGeoXUrl(
    key: key,
    patchGeoXUrl: patchGeoXUrl,
    effectiveConfig: effective,
  );
  return resolved.isEmpty ? null : resolved;
}

// Keep admission, progress and mode shared when a route is replaced mid-update.
final resourceUpdates = ResourceUpdateBinding();

class ResourceUpdateBinding {
  ResourceUpdateBinding({
    ResourceUpdatePlan? plan,
    Future<String?> Function(UpdateGeoDataParams, bool Function())? update,
    GeoDataUpdater? updateWithUrl,
    FutureOr<String?> Function(String key)? resolveUrl,
  }) : assert(update == null || updateWithUrl == null),
       _plan =
           plan ??
           ResourceUpdatePlan(
             read: (key) async {
               final store =
                   await preferences.sharedPreferencesCompleter.future;
               if (store == null) {
                 throw StateError('Resource settings unavailable');
               }
               return store.getString(key);
             },
             write: preferences.setString,
           ),
       _update = _adaptUpdater(update, updateWithUrl),
       _resolveUrl = resolveUrl ?? _resolveCurrentGeoUrl;

  static GeoDataUpdater _adaptUpdater(
    Future<String?> Function(UpdateGeoDataParams, bool Function())? update,
    GeoDataUpdater? updateWithUrl,
  ) {
    if (updateWithUrl != null) return updateWithUrl;
    if (update is GeoDataUpdater) return update;
    if (update != null) {
      return (params, current, {url}) => update(params, current);
    }
    return (params, current, {url}) =>
        coreController.updateGeoDataIfCurrent(params, current, url: url);
  }

  static const _requests = {
    'geoip': UpdateGeoDataParams(geoType: 'GEOIP', geoName: GEOIP),
    'geosite': UpdateGeoDataParams(geoType: 'GEOSITE', geoName: GEOSITE),
    'mmdb': UpdateGeoDataParams(geoType: 'MMDB', geoName: MMDB),
    'asn': UpdateGeoDataParams(geoType: 'ASN', geoName: ASN),
  };

  final ResourceUpdatePlan _plan;
  final GeoDataUpdater _update;
  final FutureOr<String?> Function(String key) _resolveUrl;
  final _mode = ValueNotifier('everySevenDays');
  final _updating = ValueNotifier<Set<String>>(const {});
  var _revision = 0;

  ValueListenable<String> get mode => _mode;
  Future<Map<String, dynamic>> inspectState() => _plan.inspectState();
  ValueListenable<Set<String>> get updating => _updating;

  Future<void> setMode(String name) async {
    final revision = ++_revision;
    try {
      if (name == 'off') _mode.value = name;
      await _plan.setMode(name);
    } finally {
      final saved = await _plan.loadMode();
      if (_revision == revision) _mode.value = saved;
    }
  }

  Future<void> refreshMode() async {
    final revision = _revision;
    final saved = await _plan.loadMode();
    if (revision != _revision) return;
    _mode.value = saved;
  }

  Future<ResourceAutomaticCheckResult> checkAutomatic(
    bool Function() active,
  ) async {
    final revision = _revision;
    await refreshMode();
    if (revision != _revision || _mode.value == 'off' || !active()) {
      return const ResourceAutomaticCheckResult(
        completed: false,
        hasDue: false,
      );
    }
    return _plan.runAutomatic(
      keys: _requests.keys,
      active: active,
      update: _dispatch,
    );
  }

  Future<void> manual(bool Function() active, {String? key}) {
    if (key != null && !_requests.containsKey(key)) {
      throw ArgumentError('Unknown resource');
    }
    return _plan.run(
      keys: key == null ? _requests.keys : [key],
      automatic: false,
      active: active,
      update: _dispatch,
    );
  }

  Future<String?> _dispatch(String key, bool Function() isCurrent) async {
    _updating.value = {..._updating.value, key};
    try {
      final resolvedUrl = await _resolveUrl(key);
      if (!isCurrent()) return null;
      return await _update(_requests[key]!, isCurrent, url: resolvedUrl);
    } finally {
      _updating.value = {..._updating.value}..remove(key);
    }
  }
}
