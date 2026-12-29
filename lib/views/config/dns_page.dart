import 'package:fl_clash/common/yaml.dart' as codec;
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config_dialogs.dart';
import 'config_field_tile.dart';
import 'config_hierarchy.dart';
import 'config_scope_page.dart';
import 'dns_editors.dart';

class DnsPage extends ConsumerWidget {
  const DnsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final append = ref.watch(
      networkSettingProvider.select((state) => state.appendSystemDns),
    );
    return ConfigScopePage(
      title: 'DNS',
      keys: globalAllowedKeys
          .where((key) => key == 'hosts' || key.startsWith('dns.'))
          .toSet(),
      yaml: (config, _) => codec.yaml.encode({
        for (final key in ['ipv6', 'dns', 'hosts'])
          key: config.field<dynamic>([key]).value,
      }),
      builder: (context, data) => _sections(
        context,
        data,
        ConfigSwitchTile(
          title: settingsText(context, '追加系统 DNS', 'Append system DNS'),
          value: append,
          onChanged: (enabled) => ref
              .read(networkSettingProvider.notifier)
              .update((old) => old.copyWith(appendSystemDns: enabled)),
        ),
      ),
    );
  }

  List<Widget> _sections(
    BuildContext context,
    ConfigScope data,
    Widget appendDns,
  ) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final config = data.config;
    final modified = data.modified;
    void reset(Set<String> keys) => data.save({for (final k in keys) k: null});
    final edit = DnsEditors(
      context: context,
      config: config,
      shared: data.shared.config,
      global: false,
      modified: modified,
      save: data.save,
      reset: reset,
    );
    void view(Map<String, dynamic> entries) =>
        globalState.showCommonDialog<void>(
          context: context,
          child: ConfigYamlDialog(yaml: codec.yaml.encode(entries)),
        );
    const fakeKeys = {
      'dns.fake-ip-range',
      'dns.fake-ip-disable-mapping',
      'dns.fake-ip-filter',
    };
    final fakeEdits = modified.intersection(fakeKeys);
    final fakeSource = fakeKeys
        .map((key) => config.field(key.split('.')).source)
        .where(
          (source) =>
              source == FieldSource.profileOverride ||
              source == FieldSource.globalOverride,
        )
        .toSet();
    final mode = config.field<String>(['dns', 'enhanced-mode']);
    final displayedMode = data.display(mode);
    final enabledField = config.field<bool>(['dns', 'enable']);
    final dnsEnabled = data.display(enabledField);

    Widget toggle(String name, String title) {
      final field = config.field<bool>(['dns', name]);
      final key = 'dns.$name';
      return ConfigSwitchTile(
        title: title,
        source: field.source,
        readOnly: data.readOnly,
        onReadOnlyTap: data.onReadOnlyTap,
        value: data.display(field),
        onChanged: (value) => data.save({key: value}),
        onReset: data.reset(key),
        resetLabel: data.resetLabel,
      );
    }

    Widget servers(String name, String title) {
      final field = config.field<List<String>>(['dns', name]);
      final key = 'dns.$name';
      final values = data.display(field);
      final lazy = key == 'dns.fallback'
          ? config.field<bool?>(fallbackLazyKey.split('.'))
          : null;
      final source =
          lazy?.source == FieldSource.profileOverride ||
              (lazy?.overridden == true && !field.overridden)
          ? lazy!.source
          : field.source;
      return ConfigSelectTile(
        title: title,
        value: values.isEmpty
            ? t('未启用', 'Disabled')
            : t('${values.length} 项', '${values.length}'),
        source: values.isEmpty && !field.overridden && lazy?.overridden != true
            ? null
            : source,
        readOnly: data.readOnly,
        onReadOnlyTap: data.onReadOnlyTap,
        onView: () => view({
          key: values,
          if (lazy != null && data.display(lazy) != null)
            fallbackLazyKey: data.display(lazy),
        }),
        onTap: () => edit.servers(key, title),
        onReset: data.reset(key),
        resetLabel: data.resetLabel,
      );
    }

    Widget mapping(String key, String title) {
      final field = config.field<Map<String, dynamic>>(key.split('.'));
      final values = data.display(field);
      return ConfigSelectTile(
        title: title,
        value: values.isEmpty
            ? t('未设置', 'Not set')
            : t('${values.length} 条', '${values.length}'),
        source: field.source,
        readOnly: data.readOnly,
        onReadOnlyTap: data.onReadOnlyTap,
        onView: () => view({key: values}),
        onTap: () => edit.mapping(key, title),
        onReset: data.reset(key),
        resetLabel: data.resetLabel,
      );
    }

    final useHosts = data.display(config.field<bool>(['dns', 'use-hosts']));
    final hostsValues = data.display(
      config.field<Map<String, dynamic>>(['hosts']),
    );
    return [
      ConfigSection.general(t('本机增强', 'Device enhancement'), [appendDns]),
      if (data.hasProfile)
        data.profileSection(
          context,
          title: t('订阅 DNS 配置', 'Profile DNS settings'),
          rows: [
            toggle('enable', t('启用 DNS', 'Enable DNS')),
            ConfigEmphasisGroup(
              dimmed: !dnsEnabled,
              children: [
                ConfigSelectTile(
                  title: t('解析模式', 'DNS mode'),
                  value: switch (displayedMode) {
                    'fake-ip' => 'Fake-IP',
                    'redir-host' => 'Redir-Host',
                    _ => displayedMode,
                  },
                  source: mode.source,
                  readOnly: data.readOnly,
                  onReadOnlyTap: data.onReadOnlyTap,
                  onTap: edit.mode,
                  onReset: data.reset('dns.enhanced-mode'),
                  resetLabel: data.resetLabel,
                ),
                if (displayedMode == 'fake-ip' || fakeEdits.isNotEmpty)
                  ConfigNestedGroup(
                    children: [
                      ConfigSelectTile(
                        title: t('Fake-IP 设置', 'Fake-IP settings'),
                        source: fakeSource.contains(FieldSource.profileOverride)
                            ? FieldSource.profileOverride
                            : fakeSource.firstOrNull,
                        readOnly: data.readOnly,
                        onReadOnlyTap: data.onReadOnlyTap,
                        onView: () => view({
                          for (final key in fakeKeys)
                            if (config.field<dynamic>(key.split('.')).value !=
                                null)
                              key: data.display(
                                config.field<dynamic>(key.split('.')),
                              ),
                        }),
                        onTap: edit.fakeIp,
                        onReset:
                            fakeEdits.isEmpty ? null : () => reset(fakeEdits),
                        resetLabel: data.resetLabel,
                      ),
                    ],
                  ),
                toggle('ipv6', t('IPv6 解析', 'IPv6 DNS')),
                if (!data.readOnly)
                  ConfigSelectTile(
                    title: t('套用常用预设', 'Apply preset'),
                    onTap: edit.presets,
                  ),
                servers('nameserver', t('默认 DNS', 'Default nameservers')),
                servers('fallback', t('备用 DNS', 'Fallback nameservers')),
                servers('default-nameserver', t('基础 DNS', 'Bootstrap DNS')),
                servers(
                  'proxy-server-nameserver',
                  t('节点域名 DNS', 'Proxy server nameservers'),
                ),
                mapping(
                  'dns.nameserver-policy',
                  t('域名解析策略', 'Nameserver policy'),
                ),
                toggle('use-hosts', t('启用自定义 Hosts', 'Use custom hosts')),
                if (useHosts || hostsValues.isNotEmpty || modified.contains('hosts'))
                  ConfigNestedGroup(
                    dimmed: !useHosts,
                    children: [
                      mapping('hosts', t('自定义 Hosts', 'Custom hosts')),
                    ],
                  ),
                toggle('respect-rules', t('遵循分流规则', 'Respect rules')),
                toggle('prefer-h3', t('优先 HTTP/3', 'Prefer HTTP/3')),
                toggle('use-system-hosts', t('启用系统 Hosts', 'Use system hosts')),
              ],
            ),
          ],
        ),
    ];
  }
}
