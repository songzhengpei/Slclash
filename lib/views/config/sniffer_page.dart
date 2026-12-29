import 'package:fl_clash/common/yaml.dart' as codec;
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config_field_tile.dart';
import 'config_hierarchy.dart';
import 'config_scope_page.dart';
import 'network_editors.dart';
import 'override_labels.dart';

final _snifferKeys = globalAllowedKeys
    .where((key) => key.startsWith('sniffer.'))
    .toSet();

class SnifferPage extends ConsumerWidget {
  const SnifferPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String zh, String en) => settingsText(context, zh, en);
    return ConfigScopePage(
      title: t('流量嗅探', 'Traffic sniffing'),
      keys: _snifferKeys,
      yaml: (config, _) => codec.yaml.encode({
        'sniffer': config.field<dynamic>(['sniffer']).value,
      }),
      builder: (context, data) => _sections(context, ref, data),
    );
  }

  List<Widget> _sections(
    BuildContext context,
    WidgetRef ref,
    ConfigScope data,
  ) {
    if (!data.hasProfile) return const [];
    final config = data.config;
    final editors = NetworkEditors(ref);
    String t(String zh, String en) => settingsText(context, zh, en);

    Widget toggle(String key, String en) {
      final field = config.field<bool>(key.split('.'));
      return ConfigSwitchTile(
        title: t(overrideLabels[key]!, en),
        readOnly: data.readOnly,
        onReadOnlyTap: data.onReadOnlyTap,
        value: data.display(field),
        source: field.source,
        onChanged: (next) => data.save({key: next}),
        onReset: data.reset(key),
        resetLabel: data.resetLabel,
      );
    }

    Widget list(String name, String en) {
      final key = 'sniffer.$name';
      final title = t(overrideLabels[key]!, en);
      final field = config.field<List<String>>(['sniffer', name]);
      final items = data.display(field);
      return ConfigSelectTile(
        title: title,
        readOnly: data.readOnly,
        onReadOnlyTap: data.onReadOnlyTap,
        onView: () => editors.view(key, items),
        value: items.isEmpty
            ? t('未设置', 'Not set')
            : t('${items.length} 项', '${items.length}'),
        source: field.source,
        onReset: data.reset(key),
        resetLabel: data.resetLabel,
        onTap: () => editors.sniffList(
          title: title,
          domains: name.endsWith('-domain'),
          items: items,
          global: false,
          reset: data.reset(key),
          save: (next) => data.save({key: next}),
        ),
      );
    }

    Widget protocols() {
      const key = 'sniffer.sniff';
      final title = t(overrideLabels[key]!, 'Sniffing protocols & ports');
      final field = config.field<Map<String, dynamic>>(['sniffer', 'sniff']);
      final items = data.display(field);
      final names = items.keys.map((k) => k.toUpperCase()).toList();
      return ConfigSelectTile(
        title: title,
        readOnly: data.readOnly,
        onReadOnlyTap: data.onReadOnlyTap,
        onView: () => editors.view(key, items),
        value: names.isEmpty
            ? t('未设置', 'Not set')
            : t('${names.length} 项', '${names.length}'),
        source: field.source,
        onReset: data.reset(key),
        resetLabel: data.resetLabel,
        onTap: () => editors.protocols(
          title: title,
          items: items,
          global: false,
          reset: data.reset(key),
          save: (next) => data.save({key: next}),
        ),
      );
    }

    final enabled = data.display(config.field<bool>(['sniffer', 'enable']));
    return [
      data.profileSection(
        context,
        title: t('嗅探参数', 'Sniffing options'),
        rows: [
          toggle('sniffer.enable', 'Enable sniffing'),
          ConfigEmphasisGroup(
            dimmed: !enabled,
            children: [
              toggle('sniffer.override-destination', 'Override destination'),
              toggle('sniffer.force-dns-mapping', 'Sniff DNS mappings'),
              toggle('sniffer.parse-pure-ip', 'Sniff IP-only traffic'),
              protocols(),
              list('skip-domain', 'Skip domains'),
              list('force-domain', 'Force sniffing for domains'),
              list('skip-src-address', 'Skip source networks'),
              list('skip-dst-address', 'Skip destination networks'),
            ],
          ),
        ],
      ),
    ];
  }
}
