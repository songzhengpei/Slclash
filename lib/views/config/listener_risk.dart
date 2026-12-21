import 'dart:io';

/// Deliberately exclude the literal address, name and credential material.
String listenerRisk(Map item, String Function(String, String) t) {
  final host = item['listen'];
  final scope = switch (host) {
    '' || null => t('未指定地址，可能对外开放', 'No address. May expose the port'),
    '0.0.0.0' || '::' || '[::]' || '*' => t('通配地址', 'Wildcard'),
    '[::1]' => t('仅回环地址', 'Loopback'),
    final String value
        when InternetAddress.tryParse(value)?.isLoopback == true =>
      t('仅回环地址', 'Loopback'),
    _ => t('指定地址，范围待查', 'Custom address. Check scope'),
  };
  final users = item['users'];
  final auth =
      users is List && users.isNotEmpty || users is Map && users.isNotEmpty;
  return [
    scope,
    auth
        ? t('已配置用户', 'Users configured')
        : t('认证未核实', 'Authentication unverified'),
  ].join(' · ');
}
