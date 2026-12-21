part of 'runtime_field_spec.dart';

const _accountQuicFields = {'congestion-controller', 'cwnd', 'bbr-profile'};

bool _accountFieldAvailable(Map row, String key) {
  final type = row['type'];
  if (outboundAccountTypes.contains(type) &&
      (key == 'username' || key == 'password') &&
      !row.containsKey(key) &&
      decoderKey(row, key).key != null) {
    return false;
  }
  if (type == 'ssh' && key == 'private-key-passphrase') {
    return _transportPresent(_decoded(row, 'private-key'));
  }
  if (optionalTlsAccounts.contains(type) && accountTlsFields.contains(key)) {
    return _enabled(_decoded(row, 'tls'));
  }
  if (type == 'trusttunnel') {
    final quic = _enabled(_decoded(row, 'quic'));
    if (key == 'client-fingerprint') return !quic;
    if (_accountQuicFields.contains(key)) return quic;
  }
  return true;
}

extension RuntimeAccountDraft on RuntimeProtocolDraft {
  bool get ambiguousAuth =>
      (pattern == 'proxies/*' || pattern == 'listeners/*') &&
      ambiguousAccountKey(row, outbound: pattern == 'proxies/*') != null;

  ({String title, String hint, List<String> keys})? accountGroup(
    String Function(String, String) t,
  ) {
    final type = row['type'];
    if (pattern != 'proxies/*' || !outboundAccountTypes.contains(type)) {
      return null;
    }
    dynamic get(String key) => _decoded(row, key);
    bool present(String key) => _transportPresent(get(key));
    final user = present('username'), password = present('password');
    final headers = get('headers');
    final customAuth =
        type == 'http' &&
        headers is Map &&
        headers.keys.any(
          (k) => k.toString().toLowerCase() == 'proxy-authorization',
        );
    final tls = type == 'trusttunnel' || _enabled(get('tls'));
    final keys = <String>[
      if (type != 'ssh') decoderKey(row, 'username').key ?? 'username',
      decoderKey(row, 'password').key ?? 'password',
      if (type == 'ssh') ...[
        'private-key',
        'private-key-passphrase',
        'host-key',
        'host-key-algorithms',
      ],
      if (optionalTlsAccounts.contains(type)) 'tls',
      if (type == 'http') 'headers',
      if (type == 'trusttunnel') 'quic',
    ];
    final sent = switch (type) {
      'http' => user && password || customAuth,
      'socks5' => user,
      'gost-relay' => user || password,
      _ => false,
    };
    final method = switch (type) {
      'http' when customAuth && user && password => t(
        '账号会生成 Basic 认证头。请核对自定义认证头，避免重复。',
        'Basic authentication is generated. Check custom headers for duplicate authorization.',
      ),
      'http' when customAuth => t(
        '请求头已包含代理认证信息。',
        'Custom headers contain proxy authorization.',
      ),
      'http' when user != password => t(
        '用户名和密码未填全，不会自动发送 Basic 认证。',
        'Both fields are needed to send Basic credentials automatically.',
      ),
      'http' => t(
        '用户名和密码都填写时，自动发送 Basic 认证。',
        'Both fields enable automatic Basic authentication.',
      ),
      'socks5' when !user && password => t(
        '未填写用户名，内核不会使用此密码。',
        'Without a username the password is unused.',
      ),
      'socks5' => t(
        '填写用户名后，客户端会请求账号认证。',
        'A username requests account authentication.',
      ),
      'gost-relay' => t(
        '填任一项即发送认证信息。',
        'Either field triggers authentication.',
      ),
      'ssh' => t(
        '可同时配置私钥和密码，优先尝试私钥。',
        'The client tries a private key before a password.',
      ),
      _ => t(
        '始终使用 TLS。即使账号为空也会发送 Basic 认证头。',
        'Always uses TLS and sends a Basic header, even with empty credentials.',
      ),
    };
    final notice = ambiguousAuth
        ? t('认证设置有多种拼写，暂时无法确认。', 'Ambiguous authentication settings.')
        : [
            method,
            if (sent && !tls)
              t(
                '此段连接未启用 TLS，凭据可能明文传输。',
                'TLS is off for this connection. Credentials may travel in plaintext.',
              ),
            if (type == 'ssh' && !present('host-key'))
              t(
                '未校验服务器身份，建议填入可信主机公钥。',
                'Server identity is unchecked. Add a trusted host public key.',
              ),
            if (tls &&
                type != 'ssh' &&
                _enabled(get('skip-cert-verify')) &&
                !present('fingerprint') &&
                !present('name-cert-verify'))
              t('当前跳过服务器证书验证。', 'Server certificate verification is skipped.'),
          ].join(' ');
    return (title: t('身份验证', 'Authentication'), hint: notice, keys: keys);
  }

  ProtocolIssue? _validateAccount() {
    if (pattern != 'proxies/*' && pattern != 'listeners/*') return null;
    final issue = row['type'] == 'tuic'
        ? ambiguousAccountKey(row, outbound: pattern == 'proxies/*')
        : pattern == 'proxies/*'
        ? outboundAccountIssue(row)
        : null;
    return issue == null
        ? null
        : (field: issue, problem: ProtocolProblem.invalid);
  }
}
