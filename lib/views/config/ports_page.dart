import 'package:fl_clash/common/yaml.dart' as codec;
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:flutter/material.dart';

import 'authentication_mask.dart';
import 'config_field_tile.dart';
import 'config_scope_page.dart';
import 'override_labels.dart';
import 'ports_editors.dart';

const _shared = {'mixed-port', 'port', 'socks-port', 'allow-lan', 'external-controller'};
const _keys = {..._shared, 'authentication'};

String _yaml(EffectiveConfig effective, bool all) => codec.yaml.encode({
  for (final key in _shared) key: effective.field<dynamic>([key]).value,
  if (!all)
    'authentication': effective.field<List<String>>(['authentication']).value.map(maskedAccount).toList(),
});

class PortsPage extends StatelessWidget {
  const PortsPage({super.key});

  @override
  Widget build(BuildContext context) {
    String t(String zh, String en) => settingsText(context, zh, en);
    return ConfigScopePage(
      title: t('端口与局域网', 'Ports & LAN'),
      keys: _keys,
      clearMessage: (all) => all
          ? t('仅清空所有订阅共用的端口与局域网覆写？', 'Clear only the shared port and LAN overrides?')
          : t('仅清空当前订阅的端口与局域网覆写？', 'Clear only this profile’s port and LAN overrides?'),
      yaml: _yaml,
      builder: _sections,
    );
  }

  List<Widget> _sections(BuildContext context, ConfigScope data) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final editors = PortsEditors(context, data);
    final config = data.config;
    final mixed = config.field<int>(['mixed-port']);
    final mixedTitle = t(overrideLabels['mixed-port']!, 'Mixed proxy port');
    final lan = config.field<bool>(['allow-lan']);
    final controller = config.field<String>(['external-controller']);
    final original = controller.sourceValue;
    final accounts = data.all ? null : config.field<List<String>>(['authentication']);
    String lanSubtitle() {
      if (!lan.value) return 'allow-lan';
      if (accounts == null) {
        return t(
          'allow-lan · 未设密码的订阅允许同局域网设备直接连接',
          'allow-lan · LAN devices can connect directly to profiles without a password',
        );
      }
      if (accounts.value.any((item) => item.contains(':'))) return 'allow-lan';
      return t(
        'allow-lan · 未设置认证账号，同局域网设备可直接连接',
        'allow-lan · Devices on your LAN can connect without a password',
      );
    }

    Widget separatePorts() {
      final http = config.field<int>(['port']);
      final socks = config.field<int>(['socks-port']);
      final title = t('独立 HTTP / SOCKS 端口', 'Separate HTTP / SOCKS ports');
      final active = [
        if (http.value != 0) 'HTTP ${http.value}',
        if (socks.value != 0) 'SOCKS ${socks.value}',
      ];
      final reset = data.modified.contains('port') || data.modified.contains('socks-port')
          ? () => data.save({'port': null, 'socks-port': null})
          : null;
      return ConfigSelectTile(
        title: title,
        subtitle: 'port · socks-port',
        value: active.isEmpty ? t('未启用', 'Off') : active.join('\n'),
        source: socks.source == FieldSource.profileOverride || !http.overridden ? socks.source : http.source,
        onReset: reset,
        onTap: () => editors.separate(title, http.value, socks.value, reset),
      );
    }

    Widget authentication(EffectiveField<List<String>> accounts) {
      final title = t(overrideLabels['authentication']!, 'LAN accounts');
      final count = accounts.value.length;
      return ConfigSelectTile(
        title: title,
        subtitle: t(
          'authentication · 同一 Wi-Fi 下其他设备连接代理时使用的账号和密码',
          'authentication · Sign-in details for devices sharing your proxy over Wi-Fi',
        ),
        preview: accounts.value.map((item) => maskedAccount(item).split(':').first).join(' · '),
        value: count == 0
            ? t('未设置', 'Not set')
            : t('$count 个账号', count == 1 ? '1 account' : '$count accounts'),
        source: accounts.source,
        onReset: data.reset('authentication'),
        onTap: () => editors.accounts(title, accounts.value),
      );
    }

    return [
      ConfigSection(t('代理端口', 'Proxy ports'), [
        ConfigSelectTile(
          title: mixedTitle,
          subtitle: ['mixed-port', ?mixed.constraint].join(' · '),
          value: mixed.configuredValue == 0
              ? '${t('自动', 'Auto')} (${mixed.value})'
              : '${mixed.configuredValue}',
          source: mixed.source,
          onReset: data.reset('mixed-port'),
          onTap: () => editors.mixed(mixedTitle, mixed.configuredValue),
        ),
        separatePorts(),
      ]),
      ConfigSection(t('局域网共享与控制', 'LAN sharing & control'), [
        ConfigSwitchTile(
          title: t(overrideLabels['allow-lan']!, 'Allow LAN connections'),
          subtitle: lanSubtitle(),
          source: lan.source,
          value: lan.value,
          onReset: data.reset('allow-lan'),
          onChanged: (value) => data.save({'allow-lan': value}),
        ),
        if (accounts != null) authentication(accounts),
        ConfigSwitchTile(
          title: t(overrideLabels['external-controller']!, 'Local control port'),
          subtitle: [
            'external-controller',
            controller.constraint ?? t('仅监听本机 127.0.0.1', 'Local only, 127.0.0.1'),
          ].join(' · '),
          source: controller.source,
          value: isControllerAddress(controller.value),
          onReset: data.reset('external-controller'),
          onChanged: (value) {
            final address = original != null && isControllerAddress(original) ? original : '127.0.0.1:9090';
            data.save({'external-controller': value ? address : ''});
          },
        ),
      ]),
    ];
  }
}
