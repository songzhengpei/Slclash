part of 'runtime_field_spec.dart';

// Outbound branches only. HTTP listener users, request header names and
// arbitrary extension keys do not inherit the proxy's credential controls.
const _trustProfiles = ['conservative', 'standard', 'aggressive'];

extension RuntimeAccountSpec on RuntimeFieldSpec {
  String? get accountType {
    if (parent != 'proxies/*' && parent != 'proxies/*/ech-opts') return null;
    final type = _owner(root, path, 'type');
    if (type is! String || !outboundAccountTypes.contains(type)) return null;
    if (parent == 'proxies/*/ech-opts') {
      return type == 'trusttunnel' &&
              runtimeSchema[parent]!.containsKey(path.last)
          ? type
          : null;
    }
    return runtimeProtocolFields[parent]![type]!.containsKey(path.last)
        ? type
        : null;
  }

  List<String>? get accountChoices => switch (path.last) {
    'congestion-controller' when accountType == 'trusttunnel' =>
      _tuicControllers,
    'bbr-profile' when accountType == 'trusttunnel' => _trustProfiles,
    _ => null,
  };

  // Search results and the generic field dialog have no group-level warning.
  String? accountNotice(String Function(String, String) t) =>
      _accountNote(t, standalone: true);

  String? _accountNote(
    String Function(String, String) t, {
    bool standalone = false,
  }) {
    final type = accountType;
    if (type == null) return null;
    final key = path.last;
    final row = valueAt(root, path.take(path.length - 1));
    if (row is! Map) return null;
    dynamic read(String name) => _decoded(row, name);
    bool present(String name) => _transportPresent(read(name));

    if (decoderKey(row, key).ambiguous) {
      return t('存在多个兼容键名，取值未核实。', 'Multiple aliases. Value unverified.');
    }
    if (standalone && optionalTlsAccounts.contains(type)) {
      if (key == 'tls') {
        return t(
          '关闭 TLS 后，发给代理的凭据可能以明文传输。',
          'Turning off TLS may expose credentials sent to the proxy.',
        );
      }
      if ((key == 'username' || key == 'password') && !_enabled(read('tls'))) {
        return t(
          '此段连接未启用 TLS，凭据可能明文传输。',
          'TLS is off for this connection. Credentials may travel in plaintext.',
        );
      }
    }
    if (type == 'ssh') {
      // NewSsh uses InsecureIgnoreHostKey until it parses a nonempty
      // list. Restricting algorithms does not pin a server key.
      return switch (key) {
        'host-key' when standalone && !_filled(read(key)) => t(
          '列表为空时不验证服务器身份，可能连到冒充的服务器。',
          'An empty list skips server identity checks. An impostor could be accepted.',
        ),
        'host-key' => t(
          '每项填一条 OpenSSH 服务器公钥。',
          'Enter one OpenSSH server public key per item.',
        ),
        'host-key-algorithms'
            when read(key) is List && (read(key) as List).isEmpty =>
          t(
            '空列表没有可协商的算法。移除此项可恢复默认值。',
            'An empty list leaves no algorithm to negotiate. Remove the field to use defaults.',
          ),
        'host-key-algorithms' when present(key) => t(
          '只限制协商算法，仍需填写服务器公钥才能验证身份。',
          'Limits negotiation. Server host keys are still required to verify identity.',
        ),
        'private-key' => t(
          '可填私钥内容或内核允许的文件路径。',
          'Use a login private key or an allowed file path.',
        ),
        'private-key-passphrase' when !present('private-key') => t(
          '未设置登录私钥，口令不生效。',
          'Unused without a login private key.',
        ),
        'private-key-passphrase' => t(
          '仅用于解锁加密的登录私钥。',
          'Only unlocks an encrypted login private key.',
        ),
        _ => null,
      };
    }
    if (type == 'http' && key == 'headers') {
      final headers = read(key);
      if (headers is Map &&
          headers.containsKey('Proxy-Authorization') &&
          present('username') &&
          present('password')) {
        return t(
          '账户生成的 Basic 认证会覆盖同名 Proxy-Authorization 头。',
          'Basic account authentication replaces the Proxy-Authorization header.',
        );
      }
      return _enabled(read('tls')) || !standalone && !_filled(headers)
          ? null
          : t(
              '未启用 TLS，请求头会以明文发送给代理。',
              'TLS is off. Headers are sent to the proxy in clear text.',
            );
    }
    if (type == 'socks5' &&
        key == 'udp' &&
        (_enabled(read('tls')) || _enabled(read('udp')))) {
      return t(
        'TLS 只保护 TCP 连接，UDP 数据报不经 TLS 加密。',
        'TLS protects TCP connections only. UDP datagrams are outside TLS.',
      );
    }
    if (type == 'gost-relay') {
      if (key == 'forward') {
        return t(
          '开启后不发送目标地址，由中继服务器决定去向。',
          'Omits the destination. The relay chooses where to forward traffic.',
        );
      }
      if (key == 'mux' && _enabled(read(key))) {
        return t(
          '使用 GOST Relay 的 smux 封装，需服务端支持。',
          'The relay must support smux framing.',
        );
      }
    }
    if (type == 'trusttunnel') {
      if (parent == 'proxies/*/ech-opts') {
        if (key != 'enable' && !_enabled(read('enable'))) {
          return t('未启用 ECH，此项不生效。', 'ECH is off. This field is inactive.');
        }
        if (key == 'query-server-name' && present('config')) {
          return t(
            '已有静态配置，不再查询 DNS。',
            'A static ECH configuration bypasses DNS lookup.',
          );
        }
        return null;
      }
      if (decoderKey(row, 'quic').ambiguous &&
          const {
            'quic',
            'alpn',
            'client-fingerprint',
            ..._accountQuicFields,
          }.contains(key)) {
        return t(
          '存在多个 QUIC 兼容键名，状态未核实。',
          'Multiple QUIC aliases. State unverified.',
        );
      }
      final quic = _enabled(read('quic'));
      switch (key) {
        case 'alpn':
          return quic
              ? t(
                  '默认 h3，自定义列表需保留 h3。',
                  'Defaults to h3. A custom list must include h3.',
                )
              : t(
                  '默认 h2，自定义列表需保留 h2。',
                  'Defaults to h2. A custom list must include h2.',
                );
        case 'quic':
          return quic
              ? t('通过 QUIC 使用 HTTP/3。', 'Uses HTTP/3 over QUIC.')
              : t('通过 TLS 使用 HTTP/2。', 'Uses HTTP/2 over TLS.');
        case 'client-fingerprint' when quic:
          return t(
            'QUIC 不使用客户端指纹，原值保留。',
            'QUIC does not use the client fingerprint. Original retained.',
          );
        case 'congestion-controller':
        case 'cwnd':
        case 'bbr-profile':
          if (!quic) {
            return t('未启用 QUIC，原值保留。', 'QUIC is off. Original retained.');
          }
          final controller = read('congestion-controller');
          final bbr2 = const {'bbr', 'bbr_meta_v2'}.contains(controller);
          if (key == 'congestion-controller' &&
              !_tuicControllers.contains(controller)) {
            return t('沿用 QUIC 的拥塞控制。', 'Uses the QUIC congestion controller.');
          }
          if (key == 'cwnd') {
            if (!bbr2 && controller != 'bbr_meta_v1') {
              return t(
                '仅 BBR 使用，原值保留。',
                'Only BBR uses this value. Original retained.',
              );
            }
            if (_transportInt(read(key)) == 0) {
              return t('默认 32。', 'Defaults to 32.');
            }
          }
          if (key == 'bbr-profile') {
            if (!bbr2) {
              return t(
                '仅 bbr 和 bbr_meta_v2 使用。',
                'Only used with bbr and bbr_meta_v2.',
              );
            }
            if (!_trustProfiles.contains(read(key))) {
              return t('默认使用 standard。', 'Defaults to standard.');
            }
          }
          return null;
        case 'max-connections':
        case 'min-streams':
        case 'max-streams':
          final limit = _transportInt(read('max-connections'));
          final defaults =
              limit == 0 &&
              _transportInt(read('min-streams')) == 0 &&
              _transportInt(read('max-streams')) == 0;
          if (defaults && key == 'max-connections') {
            return t(
              '三项均为 0 时，最多 8 条连接，每条达到 5 个流后再增开。',
              'With all three at 0, open up to 8 connections at 5 streams per connection.',
            );
          }
          if (limit != null &&
              (defaults || limit > 0) &&
              key == 'max-streams') {
            return t(
              '已限制连接数，改用最小流数。',
              'With a connection limit, the minimum stream count applies.',
            );
          }
          if (limit != null &&
              !defaults &&
              limit <= 0 &&
              key == 'min-streams') {
            return t(
              '未限制连接数，改用最大流数。',
              'Without a connection limit, the maximum stream count applies.',
            );
          }
          return null;
      }
    }
    if (!accountTlsFields.contains(key)) return null;
    if (type != 'trusttunnel') {
      if (decoderKey(row, 'tls').ambiguous) {
        return t(
          '存在多个 TLS 兼容键名，状态未核实。',
          'Multiple TLS aliases. State unverified.',
        );
      }
      if (!_enabled(read('tls'))) {
        return t('未启用 TLS，原值保留。', 'TLS is off. Original retained.');
      }
    }
    return switch (key) {
      'skip-cert-verify'
          when _enabled(read(key)) &&
              (present('fingerprint') || present('name-cert-verify')) =>
        t(
          '已跳过默认验证，仍执行自定义证书校验。',
          'Default checks are skipped. Custom certificate checks still apply.',
        ),
      'skip-cert-verify' when standalone && _enabled(read(key)) => t(
        '已跳过服务器证书验证，可能连到冒充的服务器。',
        'Server certificate checks are skipped. An impostor could be accepted.',
      ),
      'fingerprint' => t(
        '填写服务器证书的 SHA-256 指纹。',
        'Use the SHA-256 fingerprint of the server certificate.',
      ),
      'name-cert-verify' when present(key) => t(
        '仅更改证书校验名称，不改变 SNI。',
        'Overrides the verification name without changing SNI.',
      ),
      'certificate' when present(key) && !present('private-key') => t(
        '请配套设置客户端私钥。',
        'Add the matching client private key.',
      ),
      'private-key' when present(key) && !present('certificate') => t(
        '请配套设置客户端证书。',
        'Add the matching client certificate.',
      ),
      _ => null,
    };
  }
}
