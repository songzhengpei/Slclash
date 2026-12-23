import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/preferences.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';

import 'resource_update_plan.dart';

// Keep admission, progress and mode shared when a route is replaced mid-update.
final resourceUpdates = ResourceUpdateBinding();

class ResourceUpdateBinding {
  ResourceUpdateBinding({
    ResourceUpdatePlan? plan,
    Future<String?> Function(UpdateGeoDataParams, bool Function())? update,
  }) : _plan =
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
       _update =
           update ??
           ((params, current) =>
               coreController.updateGeoDataIfCurrent(params, current));

  static const _requests = {
    'geoip': UpdateGeoDataParams(geoType: 'GEOIP', geoName: GEOIP),
    'geosite': UpdateGeoDataParams(geoType: 'GEOSITE', geoName: GEOSITE),
    'mmdb': UpdateGeoDataParams(geoType: 'MMDB', geoName: MMDB),
    'asn': UpdateGeoDataParams(geoType: 'ASN', geoName: ASN),
  };

  final ResourceUpdatePlan _plan;
  final Future<String?> Function(UpdateGeoDataParams, bool Function()) _update;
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

  Future<void> checkAutomatic(bool Function() active) async {
    final revision = _revision;
    await refreshMode();
    if (revision != _revision || _mode.value == 'off' || !active()) return;
    await _plan.run(
      keys: _requests.keys,
      automatic: true,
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
      return await _update(_requests[key]!, isCurrent);
    } finally {
      _updating.value = {..._updating.value}..remove(key);
    }
  }
}
