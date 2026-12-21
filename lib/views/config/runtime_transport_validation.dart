part of 'runtime_field_spec.dart';

// Mirror adapter/outbound/{vmess,vless,trojan,anytls}.go. Only known fields
// can activate a security mode. The decoder may preserve extension keys.
const _tcpSecurity = ['shadow-tls-opts', 'restls-opts', 'jls-opts'];
const _downloadPath = 'xhttp-opts.download-settings';

ProtocolIssue? _validateTransport(Document data) {
  final type = data['type'];
  if (!const {'vmess', 'vless', 'trojan', 'anytls'}.contains(type)) {
    return null;
  }
  final xhttp = type == 'vless' && data['network'] == 'xhttp';
  final issue = _validateTransportSecurity(data, xhttp: xhttp);
  if (issue != null || !xhttp) return issue;

  final opts = data['xhttp-opts'];
  if (opts == null) return null;
  if (opts is! Map) {
    return (field: 'xhttp-opts', problem: ProtocolProblem.invalid);
  }
  final mode = opts['mode'] ?? '';
  if (!const {
    '',
    'auto',
    'stream-one',
    'stream-up',
    'packet-up',
  }.contains(mode)) {
    return (field: 'xhttp-opts.mode', problem: ProtocolProblem.invalid);
  }
  for (final key in ['sc-max-each-post-bytes', 'sc-min-posts-interval-ms']) {
    if (!_xhttpRange(opts[key], positiveMax: true)) {
      return (field: 'xhttp-opts.$key', problem: ProtocolProblem.invalid);
    }
  }
  final reuse = opts['reuse-settings'];
  final reuseIssue = _validateXhttpReuse('xhttp-opts', reuse);
  if (reuseIssue != null) return reuseIssue;
  final download = opts['download-settings'];
  if (download == null) return null;
  if (download is! Map) {
    return (field: _downloadPath, problem: ProtocolProblem.invalid);
  }
  // EffectiveMode chooses stream-up for auto + REALITY + a download block.
  // Even an empty download map is a non-nil pointer for explicit stream-one.
  if (mode == 'stream-one') {
    return (
      field: 'xhttp-opts.mode / $_downloadPath',
      problem: ProtocolProblem.conflict,
    );
  }
  final port = download['port'];
  if (port != null) {
    final n = _transportInt(port);
    if (n == null || n < 1 || n > 65535) {
      return (field: '$_downloadPath.port', problem: ProtocolProblem.invalid);
    }
  }
  final security = _validateTransportSecurity(
    data,
    xhttp: true,
    download: download,
  );
  // transport/xhttp.NewClient only creates the download manager inside the
  // upload reuse branch. A missing override inherits the validated settings.
  if (security != null || reuse == null) return security;
  return _validateXhttpReuse(_downloadPath, download['reuse-settings']);
}

bool _xhttpRange(dynamic value, {bool positiveMax = false}) {
  if (value == null || value.toString().trim().isEmpty) return true;
  final parts = value.toString().split('-');
  if (parts.length > 2) return false;
  final min = int.tryParse(parts.first.trim(), radix: 10);
  final max = int.tryParse(parts.last.trim(), radix: 10);
  return min != null &&
      max != null &&
      min >= 0 &&
      max >= min &&
      (!positiveMax || max > 0);
}

ProtocolIssue? _validateXhttpReuse(String path, dynamic reuse) {
  if (reuse == null) return null;
  if (reuse is! Map) {
    return (field: '$path.reuse-settings', problem: ProtocolProblem.invalid);
  }
  for (final key in const [
    'max-concurrency',
    'max-connections',
    'c-max-reuse-times',
    'h-max-request-times',
    'h-max-reusable-secs',
  ]) {
    if (!_xhttpRange(reuse[key])) {
      return (
        field: '$path.reuse-settings.$key',
        problem: ProtocolProblem.invalid,
      );
    }
  }
  return null;
}

// The kernel compares strings to "", not their trimmed forms. In particular,
// never normalize passwords in order to decide whether a mode was requested.
bool _transportPresent(dynamic value) =>
    value is String ? value.isNotEmpty : _filled(value);

int? _transportInt(dynamic value) {
  if (value == null) return 0;
  if (value is num && value.isFinite) return value.toInt();
  // Weak integer fields in common/structure accept Go base-0 literals.
  if (value is! String ||
      value.isEmpty ||
      value.endsWith('_') ||
      value.startsWith('_') ||
      value.contains('__')) {
    return null;
  }
  final s = value
      .toLowerCase()
      .replaceFirst(RegExp(r'^\+'), '')
      .replaceAll('_', '');
  if (s.startsWith('0b')) return int.tryParse(s.substring(2), radix: 2);
  if (s.startsWith('0o')) return int.tryParse(s.substring(2), radix: 8);
  if (s.startsWith('0') && !s.startsWith('0x')) {
    return int.tryParse(s, radix: 8);
  }
  return int.tryParse(s);
}

bool _transportActive(String name, Map options) => switch (name) {
  'shadow-tls-opts' =>
    _transportPresent(options['password']) ||
        _transportInt(options['version']) != 0,
  'restls-opts' =>
    _transportPresent(options['password']) ||
        _transportPresent(options['version-hint']) ||
        _transportPresent(options['restls-script']),
  'jls-opts' =>
    _transportPresent(options['username']) ||
        _transportPresent(options['password']),
  'reality-opts' => _transportPresent(options['public-key']),
  'tlsmirror-opts' => _transportPresent(options['primary-key']),
  _ => false,
};

ProtocolIssue? _validateTransportSecurity(
  Document data, {
  required bool xhttp,
  Map? download,
}) {
  final type = data['type'];
  final prefix = download == null ? '' : '$_downloadPath.';
  // Each download pointer separately replaces the whole parent option.
  // A present {}, false, or [] must not fall back to the upload value.
  dynamic effective(String key) => download?[key] ?? data[key];
  // ECH is independent of the mutually exclusive modes. With no static
  // config, ech.go installs a DNS resolver instead of expecting a payload.
  final ech = effective('ech-opts');
  if (ech is Map && _enabled(ech['enable'])) {
    final config = (ech['config'] ?? '').toString().replaceAll(
      RegExp(r'[\r\n]'),
      '',
    );
    if (config.isNotEmpty &&
        (config.length % 4 != 0 ||
            !RegExp(r'^[A-Za-z0-9+/]+={0,2}$').hasMatch(config))) {
      return (
        field: '${prefix}ech-opts.config',
        problem: ProtocolProblem.invalid,
      );
    }
  }
  final active = <String, Map>{};
  for (final key in [
    ..._tcpSecurity,
    if (type != 'anytls') 'reality-opts',
    if (type == 'vmess') 'tlsmirror-opts',
  ]) {
    final options = effective(key);
    if (options == null) continue;
    if (options is! Map) {
      return (field: '$prefix$key', problem: ProtocolProblem.invalid);
    }
    if (_transportActive(key, options)) active[key] = options;
  }
  if (active.length > 1) {
    return (
      field: active.keys.map((key) => '$prefix$key').join(' / '),
      problem: ProtocolProblem.conflict,
    );
  }

  final alpn = effective('alpn');
  final http3 = xhttp && alpn is List && alpn.length == 1 && alpn.first == 'h3';
  if ((type == 'vmess' || type == 'vless') &&
      (active.isNotEmpty || http3) &&
      !_enabled(effective('tls'))) {
    return (
      field: '$prefix${active.isEmpty ? 'alpn' : active.keys.single}',
      problem: ProtocolProblem.tls,
    );
  }
  if (active.isEmpty) return null;
  final key = active.keys.single;
  final options = active[key]!;
  if (http3) {
    return (
      field: '${prefix}alpn / $prefix$key',
      problem: ProtocolProblem.conflict,
    );
  }
  if (type == 'vmess' &&
      const {'kcp', 'mkcp'}.contains(data['network']) &&
      _tcpSecurity.contains(key)) {
    return (field: 'network / $key', problem: ProtocolProblem.conflict);
  }
  switch (key) {
    case 'shadow-tls-opts':
      // With a password, version 0 defaults to 2. Version alone is permitted.
      if (!const {0, 1, 2, 3}.contains(_transportInt(options['version']))) {
        return (field: '$prefix$key.version', problem: ProtocolProblem.invalid);
      }
    case 'restls-opts':
      final hint = options['version-hint'];
      if (!_transportPresent(hint)) {
        return (
          field: '$prefix$key.version-hint',
          problem: ProtocolProblem.missing,
        );
      }
      if (!const {'tls12', 'tls13'}.contains(hint.toString().toLowerCase())) {
        return (
          field: '$prefix$key.version-hint',
          problem: ProtocolProblem.invalid,
        );
      }
    case 'jls-opts':
      for (final field in ['username', 'password']) {
        if (!_transportPresent(options[field])) {
          return (
            field: '$prefix$key.$field',
            problem: ProtocolProblem.missing,
          );
        }
      }
    case 'reality-opts':
      // RawURLEncoding of a 32-byte public key, and zero to eight hex bytes.
      final encoded = options['public-key'].toString().replaceAll(
        RegExp(r'[\r\n]'),
        '',
      );
      if (!RegExp(r'^[a-zA-Z0-9_-]{43}$').hasMatch(encoded)) {
        return (
          field: '$prefix$key.public-key',
          problem: ProtocolProblem.invalid,
        );
      }
      final id = options['short-id']?.toString() ?? '';
      if (!RegExp(r'^(?:[\da-fA-F]{2}){0,8}$').hasMatch(id)) {
        return (
          field: '$prefix$key.short-id',
          problem: ProtocolProblem.invalid,
        );
      }
  }
  return null;
}
