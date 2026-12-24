import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/common/yaml.dart' as codec;
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';

import 'package:fl_clash/views/smart_pause_applications.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';

import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'config_field_tile.dart';
import 'config_scope_page.dart';
import 'network_editors.dart';
import 'network_trigger_preview.dart';
import 'override_labels.dart';
import 'tailscale.dart';

class NetworkPage extends ConsumerWidget {
  const NetworkPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // These local preferences bypass the runtime queue, including changes
    // made on the trigger-app route while this page remains mounted.
    ref.listen(vpnSettingProvider, (before, after) {
      if (before == null) return;
      if (before.smartAutoStop != after.smartAutoStop ||
          !listEquals(
            before.smartAutoStopNetworks,
            after.smartAutoStopNetworks,
          ) ||
          !listEquals(
            before.smartAutoStopApplications,
            after.smartAutoStopApplications,
          )) {
        showSettingsMessage(
          settingsText(
            context,
            '本机智能暂停设置已保存',
            'Device Smart Pause settings saved',
          ),
        );
      }
    });
    String t(String zh, String en) => settingsText(context, zh, en);
    final device = _deviceRows(context, ref);
    return ConfigScopePage(
      title: t('网络与 VPN', 'Network & VPN'),
      keys: globalAllowedKeys
          .where((key) => key == 'ipv6' || key.startsWith('sniffer.'))
          .toSet(),
      yaml: (config, _) => codec.yaml.encode({
        'ipv6': config.field<bool>(['ipv6']).value,
        'sniffer': config.field<dynamic>(['sniffer']).value,
      }),
      builder: (context, data) => _sections(context, ref, data, device),
    );
  }

  List<Widget> _sections(
    BuildContext context,
    WidgetRef ref,
    ConfigScope data,
    List<Widget> device,
  ) {
    final config = data.config;
    final editors = NetworkEditors(ref);
    String t(String zh, String en) => settingsText(context, zh, en);
    final ipv6 = data.common('ipv6');
    Widget toggle(ConfigScope scope, String key, String title) {
      final value = scope.config.field<bool>(key.split('.'));
      return ConfigSwitchTile(
        title: title,
        subtitle: key,
        readOnly: scope.readOnly,
        value: scope.display(value),
        source: value.source,
        onChanged: (next) => scope.save({key: next}),
        onReset: scope.reset(key),
      );
    }

    Widget list(String name, String en) {
      final key = 'sniffer.$name';
      final title = t(overrideLabels[key]!, en);
      final field = config.field<List<String>>(['sniffer', name]);
      final items = data.display(field);
      return ConfigSelectTile(
        title: title,
        subtitle: key,
        readOnly: data.readOnly,
        onView: () => editors.view(key, items),
        value: _count(context, items),
        source: field.source,
        onReset: data.reset(key),
        onTap: () => editors.sniffList(
          title: title,
          domains: name.endsWith('-domain'),
          items: items,
          global: data.all,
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
        subtitle: key,
        readOnly: data.readOnly,
        onView: () => editors.view(key, items),
        value: _count(context, names),
        source: field.source,
        onReset: data.reset(key),
        onTap: () => editors.protocols(
          title: title,
          items: items,
          global: data.all,
          reset: data.reset(key),
          save: (next) => data.save({key: next}),
        ),
      );
    }

    return [
      if (!data.all)
        ConfigSection.general(t('通用设置', 'General settings'), [
          if (ipv6.all) toggle(ipv6, 'ipv6', 'IPv6'),
          ...device,
        ]),
      if (data.all || data.hasProfile)
        ConfigSection(
          data.all
              ? t('网络与嗅探', 'Network & sniffing')
              : t('订阅配置', 'Profile settings'),
          [
            if (data.all || !ipv6.all) toggle(ipv6, 'ipv6', 'IPv6'),
            for (final (key, en) in const [
              ('sniffer.enable', 'Enable sniffing'),
              ('sniffer.override-destination', 'Override destination'),
              ('sniffer.force-dns-mapping', 'Sniff DNS mappings'),
              ('sniffer.parse-pure-ip', 'Sniff IP-only traffic'),
            ])
              toggle(data, key, t(overrideLabels[key]!, en)),
            protocols(),
            list('skip-domain', 'Skip domains'),
            list('force-domain', 'Force sniffing for domains'),
            list('skip-src-address', 'Skip source networks'),
            list('skip-dst-address', 'Skip destination networks'),
          ],
        ),
    ];
  }
}

String _count(BuildContext context, List<String> values) => values.isEmpty
    ? settingsText(context, '未设置', 'Not set')
    : settingsText(context, '${values.length} 项', '${values.length}');

List<Widget> _deviceRows(BuildContext context, WidgetRef ref) {
  final vpn = ref.watch(vpnSettingProvider);
  final domains = ref.watch(
    networkSettingProvider.select((state) => state.bypassDomain),
  );
  final editors = NetworkEditors(ref);
  String t(String zh, String en) => settingsText(context, zh, en);
  void update(VpnProps Function(VpnProps) change) =>
      ref.read(vpnSettingProvider.notifier).update(change);

  return [
    ConfigSwitchTile(
      title: t('VPN 接管（TUN）', 'Use VPN (TUN)'),
      subtitle: 'vpn.enable',
      value: vpn.enable,
      onChanged: (value) => update((old) => old.copyWith(enable: value)),
    ),
    ConfigSwitchTile(
      title: t('允许绕过', 'Allow bypass'),
      subtitle: 'allow-bypass',
      value: vpn.allowBypass,
      onChanged: (value) => update((old) => old.copyWith(allowBypass: value)),
    ),
    ConfigSwitchTile(
      title: t('系统代理', 'System proxy'),
      subtitle: 'system-proxy',
      value: vpn.systemProxy,
      onChanged: (value) => update((old) => old.copyWith(systemProxy: value)),
    ),
    if (vpn.systemProxy)
      ConfigSelectTile(
        title: t('系统代理绕过域名', 'System proxy bypass domains'),
        subtitle: 'bypass-domain',
        subtitleLines: 1,
        value: _count(context, domains),
        onTap: editors.bypass,
      ),
    const NetworkSmartPauseGroup(key: Key('smart-pause-section')),
    const TailscaleSettings.entry(),
    ..._routing(context, ref),
  ];
}

class NetworkSmartPauseGroup extends ConsumerWidget {
  const NetworkSmartPauseGroup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vpn = ref.watch(vpnSettingProvider);
    final networks = vpn.smartAutoStopNetworks;
    String t(String zh, String en) => settingsText(context, zh, en);
    final surge = SurgeTheme.of(context);
    Widget separator() => Divider(
      height: 0,
      indent: 16,
      thickness: surge.spacing.hairline,
      color: surge.separator,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConfigSwitchTile(
          title: t('智能暂停', 'Smart Pause'),
          subtitle: 'smart-auto-stop',
          value: vpn.smartAutoStop,
          onChanged: (value) => ref
              .read(vpnSettingProvider.notifier)
              .update((old) => old.copyWith(smartAutoStop: value)),
        ),
        if (vpn.smartAutoStop) ...[
          separator(),
          ConfigSelectTile(
            title: t('可信网络', 'Trusted Networks'),
            subtitle: 'smart-auto-stop-networks',
            subtitleLines: 1,
            value: _count(context, networks),
            onTap: NetworkEditors(ref).trusted,
          ),
          separator(),
          ConfigSelectTile(
            title: t('触发应用', 'Trigger apps'),
            subtitle: 'smart-auto-stop-applications',
            valueWidget: const NetworkTriggerPreview(),
            onTap: () => showExtend(
              context,
              builder: (_) => const SmartPauseApplicationsPage(),
            ),
          ),
        ],
      ],
    );
  }
}

List<Widget> _routing(BuildContext context, WidgetRef ref) {
  final tun = ref.watch(patchClashConfigProvider.select((state) => state.tun));
  final mode = ref.watch(
    networkSettingProvider.select((state) => state.routeMode),
  );
  final editors = NetworkEditors(ref);
  String t(String zh, String en) => settingsText(context, zh, en);
  return [
    ConfigSelectTile(
      title: t('TUN 协议栈', 'TUN stack'),
      subtitle: 'tun.stack',
      value: tun.stack.name,
      onTap: editors.stack,
    ),
    ConfigSelectTile(
      title: t('路由模式', 'Route mode'),
      subtitle: 'route-mode',
      value: Intl.message('routeMode_${mode.name}'),
      onTap: editors.mode,
    ),
    if (mode != RouteMode.bypassPrivate)
      ConfigSelectTile(
        title: t('自定义路由地址', 'Custom routes'),
        subtitle: 'tun.route-address',
        subtitleLines: 1,
        value: _count(context, tun.routeAddress),
        onTap: editors.routes,
      ),
  ];
}
