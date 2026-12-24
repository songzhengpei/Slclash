import 'package:fl_clash/common/yaml.dart' as codec;
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config_dialogs.dart';
import 'config_field_tile.dart';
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
          title: '追加系统 DNS',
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
    final config = data.config;
    final modified = data.modified;
    void reset(Set<String> keys) => data.save({for (final k in keys) k: null});
    final edit = DnsEditors(
      context: context,
      config: config,
      shared: data.shared.config,
      global: data.all,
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
    final enable = data.common('dns.enable');
    Widget toggle(String name, String title) {
      final scope = name == 'enable' ? enable : data;
      final field = scope.config.field<bool>(['dns', name]);
      final key = 'dns.$name';
      return ConfigSwitchTile(
        title: title,
        source: field.source,
        readOnly: scope.readOnly,
        value: scope.display(field),
        onChanged: (value) => scope.save({key: value}),
        onReset: scope.reset(key),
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
        value: values.isEmpty ? '未启用' : '${values.length} 项',
        source: values.isEmpty && !field.overridden && lazy?.overridden != true
            ? null
            : source,
        readOnly: data.readOnly,
        onView: () => view({
          key: values,
          if (lazy != null && data.display(lazy) != null)
            fallbackLazyKey: data.display(lazy),
        }),
        onTap: () => edit.servers(key, title),
        onReset: data.reset(key),
      );
    }

    Widget mapping(String key, String title) {
      final field = config.field<Map<String, dynamic>>(key.split('.'));
      final values = data.display(field);
      return ConfigSelectTile(
        title: title,
        value: values.isEmpty ? '未设置' : '${values.length} 条',
        source: field.source,
        readOnly: data.readOnly,
        onView: () => view({key: values}),
        onTap: () => edit.mapping(key, title),
        onReset: data.reset(key),
      );
    }

    return [
      if (!data.all)
        ConfigSection.general('通用设置', [
          if (enable.all) toggle('enable', '启用 DNS'),
          appendDns,
        ]),
      if (data.all || data.hasProfile)
        ConfigSection(data.all ? '共用解析配置' : '订阅配置', [
          if (data.all || !enable.all) toggle('enable', '启用 DNS'),
          ConfigSelectTile(
            title: '解析模式',
            value: switch (displayedMode) {
              'fake-ip' => 'Fake-IP',
              'redir-host' => 'Redir-Host',
              _ => displayedMode,
            },
            source: mode.source,
            readOnly: data.readOnly,
            onTap: edit.mode,
            onReset: data.reset('dns.enhanced-mode'),
          ),
          if (displayedMode == 'fake-ip' || fakeEdits.isNotEmpty)
            ConfigSelectTile(
              title: 'Fake-IP 设置',
              source: fakeSource.contains(FieldSource.profileOverride)
                  ? FieldSource.profileOverride
                  : fakeSource.firstOrNull,
              readOnly: data.readOnly,
              onView: () => view({
                for (final key in fakeKeys)
                  if (config.field<dynamic>(key.split('.')).value != null)
                    key: data.display(config.field<dynamic>(key.split('.'))),
              }),
              onTap: edit.fakeIp,
              onReset: fakeEdits.isEmpty ? null : () => reset(fakeEdits),
            ),
          toggle('ipv6', 'IPv6 解析'),
          if (!data.readOnly)
            ConfigSelectTile(title: '套用常用预设', onTap: edit.presets),
          servers('nameserver', '默认 DNS'),
          servers('fallback', '备用 DNS'),
          servers('default-nameserver', '基础 DNS'),
          servers('proxy-server-nameserver', '节点域名 DNS'),
          mapping('dns.nameserver-policy', '域名解析策略'),
          mapping('hosts', '自定义 Hosts'),
          toggle('respect-rules', '遵循分流规则'),
          toggle('prefer-h3', '优先 HTTP/3'),
          toggle('use-hosts', '启用自定义 Hosts'),
          toggle('use-system-hosts', '启用系统 Hosts'),
        ]),
    ];
  }
}
