import 'package:fl_clash/common/yaml.dart' as codec;
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:flutter/material.dart';

import 'authentication_mask.dart';
import 'config_field_tile.dart';
import 'config_hierarchy.dart';
import 'config_scope_page.dart';
import 'override_labels.dart';
import 'ports_editors.dart';

const _keys = {'mixed-port', 'allow-lan', 'authentication'};

String _yaml(EffectiveConfig effective, bool all) => codec.yaml.encode({
  'mixed-port': effective.field<int>(['mixed-port']).value,
  'allow-lan': effective.field<bool>(['allow-lan']).value,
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
    final mixedScope = data.globalFieldScope('mixed-port');
    final lanScope = data.globalFieldScope('allow-lan');
    final mixed = mixedScope.config.field<int>(['mixed-port']);
    final lan = lanScope.config.field<bool>(['allow-lan']);
    final accounts = data.effective.field<List<String>>(['authentication']);
    final title = t(overrideLabels['mixed-port']!, 'Mixed proxy port');
    final credentials = t(overrideLabels['authentication']!, 'LAN accounts');
    final count = accounts.value.length;
    final showAccounts =
        data.hasProfile &&
        (lan.value || count > 0 || accounts.overridden);

    return [
      ConfigSection(t('代理端口与局域网', 'Proxy port & LAN'), [
        ConfigSelectTile(
          title: title,
          value: mixed.configuredValue == 0
              ? '${t('自动', 'Auto')} (${mixed.value})'
              : '${mixed.configuredValue}',
          source: mixed.source,
          readOnly: mixedScope.readOnly,
          onReset: mixedScope.reset('mixed-port'),
          resetLabel: mixedScope.resetLabel,
          onTap: () => PortsEditors(
            context,
            mixedScope,
          ).mixed(title, mixed.configuredValue),
        ),
        ConfigSwitchTile(
          title: t(overrideLabels['allow-lan']!, 'Allow LAN connections'),
          source: lan.source,
          readOnly: lanScope.readOnly,
          value: lan.value,
          onReset: lanScope.reset('allow-lan'),
          resetLabel: lanScope.resetLabel,
          onChanged: (value) => lanScope.save({'allow-lan': value}),
        ),
        // Credentials always belong to the active profile, never global scope.
        if (showAccounts)
          ConfigEmphasisGroup(
            dimmed: !lan.value,
            children: [
              ConfigSelectTile(
                title: credentials,
                subtitle: data.profileScopeCaption(context),
                value: count == 0
                    ? null
                    : t(
                        '$count 个账号',
                        count == 1 ? '1 account' : '$count accounts',
                      ),
                source: accounts.source,
                readOnly: data.readOnly,
                onReset: data.reset('authentication'),
                resetLabel: data.resetLabel,
                onTap: () => PortsEditors(
                  context,
                  data,
                ).accounts(credentials, accounts.value),
              ),
            ],
          ),
      ]),
    ];
  }
}
