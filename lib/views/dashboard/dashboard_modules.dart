import 'dart:convert';

import 'package:fl_clash/common/preferences.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum DashboardModule {
  traffic('流量趋势', 'Traffic trend'),
  latency('三站延迟', 'Latency'),
  exit('网络出口', 'Network exit'),
  runtime('连接与内核', 'Connections & core'),
  peak('图内峰值', 'Peak rates'),
  subscription('订阅信息', 'Subscription info'),
  policies('策略延迟', 'Policy latency'),
  health('节点健康', 'Node health'),
  providers('代理集', 'Proxy providers'),
  rules('规则活动', 'Rule activity'),
  ranking('活跃流量排行', 'Active traffic'),
  usage('一周用量', 'Weekly usage'),
  last('上次会话', 'Last session');

  const DashboardModule(this._zh, this._en);
  final String _zh;
  final String _en;
  String label(bool zh) => zh ? _zh : _en;
}

enum DashboardPreset {
  curated('精选', 'Curated', [
    DashboardModule.traffic,
    DashboardModule.latency,
    DashboardModule.exit,
    DashboardModule.runtime,
  ]),
  monitor('监控', 'Monitor', [
    DashboardModule.traffic,
    DashboardModule.runtime,
    DashboardModule.peak,
    DashboardModule.ranking,
    DashboardModule.usage,
    DashboardModule.rules,
  ]),
  nodes('节点', 'Nodes', [
    DashboardModule.traffic,
    DashboardModule.policies,
    DashboardModule.health,
    DashboardModule.providers,
    DashboardModule.latency,
    DashboardModule.exit,
  ]);

  const DashboardPreset(this._zh, this._en, this.modules);
  final String _zh;
  final String _en;
  final List<DashboardModule> modules;
  String label(bool zh) => zh ? _zh : _en;
}

const _key = 'dashboard.modules.v3';
const _fixedChartKey = 'dashboard.modules.v2';
const _legacyKey = 'dashboard.modules.v1';
final _defaults = DashboardPreset.curated.modules;

List<DashboardModule> _decode(String raw, String key) {
  final names = jsonDecode(raw);
  if (names is! List ||
      names.length > DashboardModule.values.length ||
      names.toSet().length != names.length) {
    return _defaults;
  }
  // Preserve actual on-screen order across both historical formats.
  // V1 also fixed the exit, and even an empty v2 list showed the chart.
  if (key != _key && names.contains(DashboardModule.traffic.name)) {
    return _defaults;
  }
  if (key == _legacyKey &&
      (names.length != 2 ||
          !names.every(
            const {'peak', 'runtime', 'latency', 'subscription'}.contains,
          ))) {
    return _defaults;
  }
  return List<DashboardModule>.unmodifiable([
    if (key != _key) DashboardModule.traffic,
    for (final name in names) DashboardModule.values.byName(name as String),
    if (key == _legacyKey) DashboardModule.exit,
  ]);
}

final _initialModules = FutureProvider<List<DashboardModule>>((ref) async {
  try {
    final prefs = await preferences.sharedPreferencesCompleter.future;
    for (final key in const [_key, _fixedChartKey, _legacyKey]) {
      final raw = prefs?.getString(key);
      if (raw != null) return _decode(raw, key);
    }
    return _defaults;
  } catch (_) {
    return _defaults;
  }
});

// The latency host must not start a probe while a saved opt-out is loading.
final dashboardModulesReadyProvider = Provider(
  (ref) => ref.watch(_initialModules).hasValue,
);

final dashboardModulesProvider =
    NotifierProvider<DashboardModules, List<DashboardModule>>(
      DashboardModules.new,
    );

class DashboardModules extends Notifier<List<DashboardModule>> {
  bool _saving = false;

  @override
  List<DashboardModule> build() =>
      ref.watch(_initialModules).value ?? _defaults;

  Future<bool> save(List<DashboardModule> modules) async {
    if (_saving || modules.toSet().length != modules.length) {
      return false;
    }
    final next = List<DashboardModule>.unmodifiable(modules);
    _saving = true;
    try {
      await ref.read(_initialModules.future);
      if (!ref.mounted) return false;
      final value = jsonEncode(next.map((m) => m.name).toList());
      final prefs = await preferences.sharedPreferencesCompleter.future;
      if (prefs == null) return false;
      final previous = prefs.get(_key);
      if (previous == value && listEquals(state, next)) return true;
      try {
        await requireConfigSave(prefs.setString(_key, value));
      } catch (_) {
        // SharedPreferences mutates its cache before acknowledging storage.
        if (prefs.get(_key) == value) {
          if (previous is String) {
            await prefs.setString(_key, previous);
          } else {
            await prefs.remove(_key);
          }
        }
        return false;
      }
      if (!ref.mounted) return false;
      state = next;
      return true;
    } catch (_) {
      return false;
    } finally {
      _saving = false;
    }
  }
}
