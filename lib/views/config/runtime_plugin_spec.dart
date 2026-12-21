part of 'runtime_field_spec.dart';

List<String>? pluginModes(Object? plugin) => switch (plugin) {
  'obfs' => const ['http', 'tls'],
  'kcptun' => const ['normal', 'fast', 'fast2', 'fast3', 'manual'],
  'v2ray-plugin' || 'gost-plugin' => const ['websocket'],
  _ => null,
};

List<String> pluginRequired(Object? plugin) => switch (plugin) {
  'obfs' || 'v2ray-plugin' || 'gost-plugin' => const ['mode'],
  'shadow-tls' => const ['host'],
  'restls' => const ['host', 'password', 'version-hint'],
  'jls' => const ['host', 'username', 'password'],
  _ => const [],
};

bool pluginAvailable(
  String key,
  Map opts,
  Object? plugin, {
  required bool snell,
}) {
  if (snell && key == 'mode') return true;
  if (snell && (plugin == 'tls' || plugin == 'http')) return key == 'host';
  final declared = runtimeProtocolFields['proxies/*/plugin-opts']![plugin];
  if (declared == null || !declared.containsKey(key)) return false;
  if ((plugin == 'v2ray-plugin' || plugin == 'gost-plugin') &&
      const {
        'certificate',
        'private-key',
        'fingerprint',
        'skip-cert-verify',
        'name-cert-verify',
        'ech-opts',
      }.contains(key)) {
    return _enabled(opts['tls']);
  }
  return true;
}

ProtocolIssue? validatePlugin(Document data) {
  ProtocolIssue issue(
    String key, [
    ProtocolProblem problem = ProtocolProblem.invalid,
  ]) => (field: key, problem: problem);
  final snell = data['type'] == 'snell';
  final key = snell ? 'obfs-opts' : 'plugin-opts';
  final opts = data[key];
  if (opts != null && opts is! Map) return issue(key);
  final values = opts as Map? ?? const {};
  final plugin = snell ? values['mode'] : data['plugin'];
  if (snell) {
    final version = _transportInt(data['version']);
    if (version == null || version < 0 || version > 6) return issue('version');
    if (version <= 2 && _enabled(data['udp'])) {
      return issue('version / udp', ProtocolProblem.conflict);
    }
    if (_filled(data['mode']) && version != 6) {
      return issue('version / mode', ProtocolProblem.conflict);
    }
    if (version == 6) {
      final bytes = utf8.encode(data['psk'].toString()).length;
      if (bytes < 12 || bytes > 255) return issue('psk (12–255 B)');
      if (_filled(data['mode']) &&
          !const {'default', 'unshaped', 'unsafe-raw'}.contains(data['mode'])) {
        return issue('mode');
      }
      if (plugin == 'http' || plugin == 'tls') {
        return issue('version / obfs-opts.mode', ProtocolProblem.conflict);
      }
    }
    if (_filled(plugin) &&
        !const {
          'http',
          'tls',
          'shadow-tls',
          'restls',
          'jls',
        }.contains(plugin)) {
      return issue('obfs-opts.mode');
    }
  }
  for (final field in pluginRequired(plugin)) {
    if (!_filled(values[field])) {
      return issue('$key.$field', ProtocolProblem.missing);
    }
  }
  // Unlisted kcptun modes intentionally retain the manual timing values.
  if (plugin == 'kcptun') return null;
  if (plugin == 'restls' &&
      !const {
        'tls12',
        'tls13',
      }.contains(values['version-hint'].toString().toLowerCase())) {
    return issue('$key.version-hint');
  }
  if (pluginModes(plugin) case final choices?) {
    if (!choices.contains(values['mode'])) return issue('$key.mode');
  }
  if (plugin == 'shadow-tls' &&
      values.containsKey('version') &&
      !const {1, 2, 3}.contains(_transportInt(values['version']))) {
    return issue('$key.version');
  }
  return null;
}
