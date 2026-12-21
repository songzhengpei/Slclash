part of 'runtime_field_spec.dart';

// Pinned adapter/outbound/{hysteria2,mieru,tuic}, listener/{sing_hysteria2,
// tuic}, transport/tuic/common and Mieru's generated clientcfg enums.
// These are wire values. Keep the labels separate so a round trip never
// replaces an inherited or unrecognized setting with a display string.
const _hy2Obfs = ['', 'salamander', 'gecko'];
const _tuicControllers = [
  'cubic',
  'new_reno',
  'bbr_meta_v1',
  'bbr_meta_v2',
  'bbr',
];
const _mieruHandshake = [
  'HANDSHAKE_DEFAULT',
  'HANDSHAKE_STANDARD',
  'HANDSHAKE_NO_WAIT',
];
const _mieruMultiplexing = [
  'MULTIPLEXING_DEFAULT',
  'MULTIPLEXING_OFF',
  'MULTIPLEXING_LOW',
  'MULTIPLEXING_MIDDLE',
  'MULTIPLEXING_HIGH',
];

extension RuntimeDatagramSpec on RuntimeFieldSpec {
  // Only direct children of a supported branch participate. In particular,
  // do not turn SSR obfs credentials or arbitrary header names into enums.
  String? get datagramType {
    if (parent == 'tuic-server') return 'tuic';
    if (parent != 'proxies/*' && parent != 'listeners/*') return null;
    final type = _owner(root, path, 'type');
    return type is String && const {'hysteria2', 'mieru', 'tuic'}.contains(type)
        ? type
        : null;
  }

  List<String>? get _datagramOptions => switch (path.last) {
    'obfs' when datagramType == 'hysteria2' => _hy2Obfs,
    'handshake-mode' when parent == 'proxies/*' && datagramType == 'mieru' =>
      _mieruHandshake,
    'multiplexing' when parent == 'proxies/*' && datagramType == 'mieru' =>
      _mieruMultiplexing,
    'udp-relay-mode' when parent == 'proxies/*' && datagramType == 'tuic' =>
      const ['native', 'quic'],
    'congestion-controller' when datagramType == 'tuic' => _tuicControllers,
    _ => null,
  };

  bool get datagramChoice => _datagramOptions != null;
  bool get datagramObfs => path.last == 'obfs' && datagramType == 'hysteria2';

  // Keep the original spelling in the document, including in search.
  bool get tuicDisableSni =>
      parent == 'proxies/*' &&
      datagramType == 'tuic' &&
      decoderKey({path.last: true}, 'disable-sni').key != null;

  String? _datagramNote(String Function(String, String) t) {
    final type = datagramType;
    if (type == null) return null;
    final row = valueAt(root, path.take(path.length - 1));
    if (row is! Map) return null;
    final outbound = parent == 'proxies/*';
    final key = tuicDisableSni ? 'disable-sni' : path.last;
    // The real decoder reads the exact spelling first. Conflicting aliases
    // have no deterministic winner, so do not claim a particular default.
    if (parent != 'tuic-server') {
      final dependency = switch (key) {
        'sni' || 'skip-cert-verify' => 'disable-sni',
        'obfs-password' ||
        'obfs-min-packet-size' ||
        'obfs-max-packet-size' => 'obfs',
        'request-timeout' => 'token',
        'hop-interval' => 'ports',
        _ => key,
      };
      final match = decoderKey(row, dependency);
      if (match.ambiguous) {
        if (type == 'tuic' && dependency == 'disable-sni') {
          return t(
            '存在多个兼容键名，禁用 SNI 会同时跳过默认 TLS 证书验证。',
            'Multiple aliases. Disabling SNI skips default TLS certificate verification.',
          );
        }
        return t('存在多个兼容键名，取值未核实。', 'Multiple aliases. Value unverified.');
      }
      if (key != path.last && match.key != path.last) {
        return t('已优先使用标准键名。', 'The exact field name takes precedence.');
      }
    }
    dynamic read(String name) {
      if (parent == 'tuic-server') return row[name];
      final match = decoderKey(row, name);
      return match.key == null ? null : row[match.key];
    }

    if (type == 'hysteria2') {
      switch (key) {
        case 'obfs':
          return switch (read('obfs')) {
            null || '' => t('默认不混淆。', 'Obfuscation is off by default.'),
            'salamander' ||
            'gecko' => t('需填写混淆密码。', 'Requires an obfuscation password.'),
            _ => t(
              '当前内核不识别此混淆方式。',
              'Unknown obfuscation method for this core.',
            ),
          };
        case 'obfs-password':
          if (const [null, ''].contains(read('obfs'))) {
            return t(
              '未启用混淆，密码不生效。',
              'Obfuscation is off. The password is unused.',
            );
          }
        case 'obfs-min-packet-size':
        case 'obfs-max-packet-size':
          if (read('obfs') != 'gecko') {
            return t(
              '仅 Gecko 使用，原值保留。',
              'Only used by Gecko. Original retained.',
            );
          }
          return key == 'obfs-min-packet-size'
              ? t(
                  '0 或未设置时取 512 字节，不能超过上限。',
                  'Zero or unset uses 512 bytes. Must not exceed the maximum.',
                )
              : t(
                  '0 或未设置时取 1200 字节，最多 2048 字节。',
                  'Zero or unset uses 1200 bytes. Maximum 2048 bytes.',
                );
        case 'hop-interval' when outbound:
          if (!_filled(read('ports'))) {
            return t(
              '设置跳跃端口后生效，可填秒数或范围，如 10-30。',
              'Used with hopping ports. Enter seconds or a range such as 10-30.',
            );
          }
          return t(
            '可填秒数或范围，如 10-30。起点为 0 时取 30 秒，最低 5 秒。',
            'Enter seconds or a range such as 10-30. A start of 0 uses 30 s. Minimum 5 s.',
          );
        case 'handshake-timeout' when outbound:
          if ((_transportInt(read(key)) ?? 1) <= 0) {
            return t('沿用连接超时，不单独计时。', 'Uses the connection deadline.');
          }
      }
      return null;
    }
    final value = read(key);
    if (type == 'mieru') {
      return switch (key) {
        'handshake-mode'
            when outbound &&
                (value == null ||
                    value == '' ||
                    value == 'HANDSHAKE_DEFAULT') =>
          t('默认等待握手响应。', 'Waits for a handshake response by default.'),
        'multiplexing'
            when outbound &&
                (value == null ||
                    value == '' ||
                    value == 'MULTIPLEXING_DEFAULT') =>
          t('默认使用低复用级别。', 'Defaults to low multiplexing.'),
        'tcp-idle-timeout' when !outbound => t(
          '0 表示不限时，启用时至少 60 秒。',
          '0 disables the timeout. Minimum 60 s when enabled.',
        ),
        _ => null,
      };
    }
    if (outbound) {
      switch (key) {
        case 'disable-sni':
          return _enabled(value)
              ? t(
                  '已禁用 SNI，同时跳过默认 TLS 证书验证。',
                  'SNI is disabled. Default TLS certificate verification is skipped.',
                )
              : t(
                  '开启后会同时跳过默认 TLS 证书验证。',
                  'Enabling this also skips default TLS certificate verification.',
                );
        case 'skip-cert-verify' when _enabled(read('disable-sni')):
          return t(
            '已禁用 SNI，关闭此项也无法恢复默认验证。',
            'SNI is disabled. Turning this off cannot restore default verification.',
          );
        case 'sni' when _enabled(read('disable-sni')):
          return t(
            '已禁用 SNI，内核会清空服务器名称。',
            'SNI is disabled. The core clears the server name.',
          );
        case 'request-timeout':
          if (!_transportPresent(read('token'))) {
            return t(
              '仅 TUIC v4 使用，单位为毫秒。',
              'Only used by TUIC v4, in milliseconds.',
            );
          }
          if (_transportInt(value) == 0) {
            return t(
              'TUIC v4 请求默认等待 8000 毫秒。',
              'TUIC v4 requests default to 8000 ms.',
            );
          }
        case 'heartbeat-interval':
          if ((_transportInt(value) ?? 1) <= 0) {
            return t(
              '默认每 10000 毫秒保活一次。',
              'Defaults to a keep-alive every 10000 ms.',
            );
          }
        case 'udp-relay-mode':
          if (value == null || value == '') {
            return t('默认使用 native。', 'Defaults to native.');
          }
          if (value != 'quic' && value != 'native') {
            return t('此值按 native 运行。', 'This value falls back to native.');
          }
      }
    }
    // Leave the listener decoder seed and alias warnings intact. Its omitted
    // congestion controller is bbr, while tuic-server and outbound use QUIC's.
    if (key == 'congestion-controller' &&
        (parent != 'listeners/*' || row.containsKey(key)) &&
        !_tuicControllers.contains(value)) {
      return t('沿用 QUIC 的拥塞控制。', 'Uses the QUIC congestion controller.');
    }
    if (parent == 'tuic-server' && _transportInt(value) == 0) {
      if (key == 'max-idle-time') {
        return t('默认 15000 毫秒。', 'Defaults to 15000 ms.');
      }
      if (key == 'authentication-timeout') {
        return t('默认 1000 毫秒。', 'Defaults to 1000 ms.');
      }
    }
    return null;
  }
}
