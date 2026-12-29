import 'package:fl_clash/common/preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _proxyColumnsKey = 'proxies.columns.v1';

int _normalizeProxyColumns(int? raw) => raw == 2 ? 2 : 1;

final _initialProxyColumnsProvider = FutureProvider<int>((ref) async {
  try {
    final raw = await preferences.getInt(_proxyColumnsKey);
    return _normalizeProxyColumns(raw);
  } catch (_) {
    return 1;
  }
});

final proxyColumnsProvider = NotifierProvider<ProxyColumns, int>(
  ProxyColumns.new,
);

class ProxyColumns extends Notifier<int> {
  int? _userOverride;

  @override
  int build() {
    final loaded = ref.watch(_initialProxyColumnsProvider).value;
    return _userOverride ?? loaded ?? 1;
  }

  Future<bool> setColumns(int columns) async {
    final next = _normalizeProxyColumns(columns);
    _userOverride = next;
    if (state != next) {
      state = next;
    }
    try {
      return await preferences.setInt(_proxyColumnsKey, next);
    } catch (_) {
      return false;
    }
  }
}
