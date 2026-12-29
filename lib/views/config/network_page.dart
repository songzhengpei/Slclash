import 'package:fl_clash/common/yaml.dart' as codec;
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/smart_pause_applications.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'config_field_tile.dart';
import 'config_hierarchy.dart';
import 'config_scope_page.dart';
import 'network_editors.dart';
import 'network_trigger_preview.dart';
import 'sniffer_page.dart';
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
    final vpnSection = _vpnSection(context, ref);
    return ConfigScopePage(
      title: t('网络与 VPN', 'Network & VPN'),
      keys: const {'ipv6'},
      yaml: (config, _) => codec.yaml.encode({
        'ipv6': config.field<bool>(['ipv6']).value,
        'sniffer': config.field<dynamic>(['sniffer']).value,
      }),
      builder: (context, data) => [
        vpnSection,
        const NetworkSmartPauseGroup(key: Key('smart-pause-section')),
        ConfigSection(t('家庭网络', 'Home network'), const [
          TailscaleSettings.entry(),
        ]),
        if (data.hasProfile) _profileSection(context, data),
      ],
    );
  }

  Widget _profileSection(BuildContext context, ConfigScope data) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final ipv6 = data.config.field<bool>(['ipv6']);
    final sniffer = data.config.field<bool>(['sniffer', 'enable']);
    final sniffingOn = sniffer.value;
    return data.profileSection(
      context,
      title: t('订阅网络配置', 'Profile network settings'),
      rows: [
        ConfigSwitchTile(
          title: 'IPv6',
          readOnly: data.readOnly,
          onReadOnlyTap: data.onReadOnlyTap,
          value: data.display(ipv6),
          source: ipv6.source,
          onChanged: (next) => data.save({'ipv6': next}),
          onReset: data.reset('ipv6'),
          resetLabel: data.resetLabel,
        ),
        ConfigSelectTile(
          title: t('流量嗅探', 'Traffic sniffing'),
          value: sniffingOn ? t('已开启', 'On') : t('未开启', 'Off'),
          source: sniffer.source,
          onTap: () => Navigator.push<void>(
            context,
            MaterialPageRoute(builder: (_) => const SnifferPage()),
          ),
        ),
      ],
    );
  }
}

String _count(BuildContext context, List<String> values) => values.isEmpty
    ? settingsText(context, '未设置', 'Not set')
    : settingsText(context, '${values.length} 项', '${values.length}');

Widget _vpnSection(BuildContext context, WidgetRef ref) {
  final vpn = ref.watch(vpnSettingProvider);
  final tun = ref.watch(patchClashConfigProvider.select((state) => state.tun));
  final network = ref.watch(networkSettingProvider);
  final editors = NetworkEditors(ref);
  String t(String zh, String en) => settingsText(context, zh, en);
  void update(VpnProps Function(VpnProps) change) =>
      ref.read(vpnSettingProvider.notifier).update(change);

  return ConfigSection(t('VPN 接管（TUN）', 'Use VPN (TUN)'), [
    ConfigSwitchTile(
      title: t('VPN 接管（TUN）', 'Use VPN (TUN)'),
      value: vpn.enable,
      onChanged: (value) => update((old) => old.copyWith(enable: value)),
    ),
    if (vpn.enable)
      ConfigNestedGroup(
        children: [
          ConfigSwitchTile(
            title: t('允许绕过', 'Allow bypass'),
            value: vpn.allowBypass,
            onChanged: (value) =>
                update((old) => old.copyWith(allowBypass: value)),
          ),
          ConfigSelectTile(
            title: t('TUN 协议栈', 'TUN stack'),
            value: tun.stack.name,
            onTap: editors.stack,
          ),
          ConfigSelectTile(
            title: t('路由模式', 'Route mode'),
            value: Intl.message('routeMode_${network.routeMode.name}'),
            onTap: editors.mode,
          ),
          if (network.routeMode != RouteMode.bypassPrivate)
            ConfigNestedGroup(
              level: 2,
              children: [
                ConfigSelectTile(
                  title: t('自定义路由地址', 'Custom routes'),
                  value: _count(context, tun.routeAddress),
                  onTap: editors.routes,
                ),
              ],
            ),
          ConfigSwitchTile(
            title: t('系统代理', 'System proxy'),
            value: vpn.systemProxy,
            onChanged: (value) =>
                update((old) => old.copyWith(systemProxy: value)),
          ),
          if (vpn.systemProxy)
            ConfigNestedGroup(
              level: 2,
              children: [
                ConfigSelectTile(
                  title: t('系统代理绕过域名', 'System proxy bypass domains'),
                  value: _count(context, network.bypassDomain),
                  onTap: editors.bypass,
                ),
              ],
            ),
        ],
      ),
  ]);
}

class NetworkSmartPauseGroup extends ConsumerWidget {
  const NetworkSmartPauseGroup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vpn = ref.watch(vpnSettingProvider);
    final networks = vpn.smartAutoStopNetworks;
    String t(String zh, String en) => settingsText(context, zh, en);
    return ConfigSection(t('智能暂停', 'Smart Pause'), [
      ConfigSwitchTile(
        title: t('智能暂停', 'Smart Pause'),
        value: vpn.smartAutoStop,
        onChanged: (value) => ref
            .read(vpnSettingProvider.notifier)
            .update((old) => old.copyWith(smartAutoStop: value)),
      ),
      if (vpn.smartAutoStop)
        ConfigNestedGroup(
          children: [
            ConfigSelectTile(
              title: t('可信网络', 'Trusted Networks'),
              value: _count(context, networks),
              onTap: NetworkEditors(ref).trusted,
            ),
            ConfigSelectTile(
              title: t('触发应用', 'Trigger apps'),
              valueWidget: const NetworkTriggerPreview(),
              onTap: () => showExtend(
                context,
                builder: (_) => const SmartPauseApplicationsPage(),
              ),
            ),
          ],
        ),
    ]);
  }
}
