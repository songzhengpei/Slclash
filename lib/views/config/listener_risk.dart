import 'dart:io';

import 'package:fl_clash/services/mihomo_config/decoder_key.dart';

/// Deliberately exclude the literal address, name and credential material.
String listenerRisk(Map item, String Function(String, String) t) =>
    listenerRiskParts(item, t).join(' · ');

List<String> listenerRiskParts(Map item, String Function(String, String) t) {
  final host = listenerOption(item, 'listen');
  final scope = switch (host) {
    '' || null => t('未指定地址，可能对外开放', 'No address. May expose the port'),
    '0.0.0.0' || '::' || '[::]' || '*' => t('通配地址', 'Wildcard'),
    '[::1]' => t('仅本机', 'Local only'),
    final String value
        when InternetAddress.tryParse(value)?.isLoopback == true =>
      t('仅本机', 'Local only'),
    _ => t('指定地址，范围待查', 'Custom address. Check scope'),
  };
  final users = listenerOption(item, 'users');
  final accountListener = const {
    'http',
    'socks',
    'mixed',
  }.contains(item['type']);
  final auth = switch (users) {
    null when accountListener => t('沿用全局认证设置', 'Uses global auth settings'),
    List() when users.isEmpty && accountListener => t(
      '已关闭账号认证',
      'Account authentication off',
    ),
    List() when users.isNotEmpty => t('已配置用户', 'Users configured'),
    Map() when users.isNotEmpty => t('已配置用户', 'Users configured'),
    _ => t('认证未核实', 'Authentication unverified'),
  };
  return [scope, auth];
}
