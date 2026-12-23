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

const _shared = {
  'mixed-port',
  'port',
  'socks-port',
  'allow-lan',
  'external-controller',
};
const _keys = {..._shared, 'authentication'};

String _yaml(EffectiveConfig effective, bool all) => codec.yaml.encode({
  for (final key in _shared) key: effective.field<dynamic>([key]).value,
  if (!all)
    'authentication': effective
        .field<List<String>>(['authentication'])
        .value
        .map(maskedAccount)
        .toList(),
});

class PortsPage extends StatelessWidget {
  const PortsPage({super.key});

  @override
  Widget build(BuildContext context) {
    String t(String zh, String en) => settingsText(context, zh, en);
    return ConfigScopePage(
      title: t('端口与局域网', 'Ports & LAN'),
      keys: _keys,
      profileAlwaysEditable: true,
      yaml: _yaml,
      builder: _sections,
    );
  }

  List<Widget> _sections(BuildContext context, ConfigScope data) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final mixedScope = data.common('mixed-port');
    final lanScope = data.common('allow-lan');
    final controlScope = data.common('external-controller');
    final mixed = mixedScope.config.field<int>(['mixed-port']);
    final lan = lanScope.config.field<bool>(['allow-lan']);
    final controller = controlScope.config.field<String>([
      'external-controller',
    ]);
    final original = controller.sourceValue;
    final accounts = data.effective.field<List<String>>(['authentication']);
    final title = t(overrideLabels['mixed-port']!, 'Mixed proxy port');
    final credentials = t(overrideLabels['authentication']!, 'LAN accounts');
    final count = accounts.value.length;

    return [
      ConfigSection(t('通用设置', 'General settings'), [
        ConfigSelectTile(
          title: title,
          subtitle: 'mixed-port',
          value: mixed.configuredValue == 0
              ? '${t('自动', 'Auto')} (${mixed.value})'
              : '${mixed.configuredValue}',
          source: mixed.source,
          readOnly: mixedScope.readOnly,
          onReset: mixedScope.reset('mixed-port'),
          onTap: () => PortsEditors(
            context,
            mixedScope,
          ).mixed(title, mixed.configuredValue),
        ),
        ConfigSwitchTile(
          title: t(overrideLabels['allow-lan']!, 'Allow LAN connections'),
          subtitle: 'allow-lan',
          source: lan.source,
          readOnly: lanScope.readOnly,
          value: lan.value,
          onReset: lanScope.reset('allow-lan'),
          onChanged: (value) => lanScope.save({'allow-lan': value}),
        ),
        // The location is shared with LAN settings. The credentials themselves
        // always belong to the selected profile, never to the shared defaults.
        if (!data.all && data.hasProfile)
          ConfigSelectTile(
            title: credentials,
            subtitle: 'authentication',
            value: count == 0
                ? null
                : t('$count 个账号', count == 1 ? '1 account' : '$count accounts'),
            source: accounts.source,
            readOnly: data.readOnly,
            onReset: data.reset('authentication'),
            onTap: () => PortsEditors(
              context,
              data,
            ).accounts(credentials, accounts.value),
          ),
        ConfigSwitchTile(
          title: t(
            overrideLabels['external-controller']!,
            'Local control port',
          ),
          subtitle: 'external-controller',
          source: controller.source,
          readOnly: controlScope.readOnly,
          value: isControllerAddress(controller.value),
          onReset: controlScope.reset('external-controller'),
          onChanged: (value) {
            final address = original != null && isControllerAddress(original)
                ? original
                : '127.0.0.1:9090';
            controlScope.save({'external-controller': value ? address : ''});
          },
        ),
      ]),
    ];
  }
}
