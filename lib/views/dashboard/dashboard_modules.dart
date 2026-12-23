import 'dart:convert';

import 'package:fl_clash/common/preferences.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Each module has a single footprint in browse, edit and library views.
enum BentoSpan { half, full, tall }

enum DashboardModule {
  traffic('流量趋势', 'Traffic trend', BentoSpan.full),
  runtime('连接与内核', 'Connections & core', BentoSpan.half),
  exit('出口网络', 'Network exit', BentoSpan.half),
  latency('三站延迟', 'Latency', BentoSpan.half),
  ruleHits('规则命中', 'Rule hits', BentoSpan.half),
  today('今日用量', 'Today’s usage', BentoSpan.half),
  usage('一周用量', 'Weekly usage', BentoSpan.full),
  health('节点健康', 'Node health', BentoSpan.half),
  subscription('订阅', 'Plan', BentoSpan.half);

  const DashboardModule(this._zh, this._en, this.span);
  final String _zh;
  final String _en;
  final BentoSpan span;
  String label(bool zh) => zh ? _zh : _en;
}

/// First launch and invalid-preference fallback only. A saved empty list
/// remains empty until the user adds a widget.
const defaultDashboardModules = [
  DashboardModule.traffic,
  DashboardModule.runtime,
  DashboardModule.exit,
  DashboardModule.health,
  DashboardModule.latency,
  DashboardModule.ruleHits,
  DashboardModule.today,
];

const _key = 'dashboard.modules.v4';
const _v3Key = 'dashboard.modules.v3';
const _fixedChartKey = 'dashboard.modules.v2';
const _legacyKey = 'dashboard.modules.v1';
const _removedFromV4 = {'policies', 'last'};
const _retiredNames = {
  ..._removedFromV4,
  'rules',
  'ranking',
  'peak',
  'providers',
};
final _modulesByName = {for (final m in DashboardModule.values) m.name: m};

List<DashboardModule> _decode(String raw, String key) {
  final names = jsonDecode(raw);
  final maxLength = key == _key
      ? DashboardModule.values.length + _removedFromV4.length
      : DashboardModule.values.length + _retiredNames.length;
  if (names is! List ||
      names.length > maxLength ||
      names.any((name) => name is! String) ||
      names.toSet().length != names.length) {
    return defaultDashboardModules;
  }
  final parsed = names.cast<String>();
  if (key == _key) {
    if (!parsed.every(
      (n) => _modulesByName.containsKey(n) || _removedFromV4.contains(n),
    )) {
      return defaultDashboardModules;
    }
    return List<DashboardModule>.unmodifiable([
      for (final name in parsed) ?_modulesByName[name],
    ]);
  }
  if (!parsed.every(
    (name) => _modulesByName.containsKey(name) || _retiredNames.contains(name),
  )) {
    return defaultDashboardModules;
  }
  // Preserve actual on-screen order across historical formats while safely
  // filtering out retired modules. Never auto-add latency back on migration.
  if (key == _v3Key) {
    if (parsed.isEmpty) return const <DashboardModule>[];
    final filtered = [for (final name in parsed) ?_modulesByName[name]];
    return filtered.isEmpty
        ? defaultDashboardModules
        : List<DashboardModule>.unmodifiable(filtered);
  }
  // V1 also fixed the exit, and even an empty v2 list showed the chart.
  if (parsed.contains(DashboardModule.traffic.name)) {
    return defaultDashboardModules;
  }
  if (key == _legacyKey &&
      (parsed.length != 2 ||
          !parsed.every(
            const {'peak', 'runtime', 'latency', 'subscription'}.contains,
          ))) {
    return defaultDashboardModules;
  }
  return List<DashboardModule>.unmodifiable([
    DashboardModule.traffic,
    for (final name in parsed) ?_modulesByName[name],
    if (key == _legacyKey) DashboardModule.exit,
  ]);
}

final _initialModules = FutureProvider<List<DashboardModule>>((ref) async {
  try {
    final prefs = await preferences.sharedPreferencesCompleter.future;
    for (final key in const [_key, _v3Key, _fixedChartKey, _legacyKey]) {
      final raw = prefs?.getString(key);
      if (raw != null) return _decode(raw, key);
    }
    return defaultDashboardModules;
  } catch (_) {
    return defaultDashboardModules;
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
      ref.watch(_initialModules).value ?? defaultDashboardModules;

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
