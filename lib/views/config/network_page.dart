import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/views/smart_pause_applications.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'config_field_tile.dart';
import 'config_override_actions.dart';
import 'network_editors.dart';
import 'network_trigger_preview.dart';

class NetworkPage extends ConsumerWidget {
  const NetworkPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider);
    return _NetworkSettings(profile, key: ValueKey(profile?.id));
  }
}

class _NetworkSettings extends ConsumerStatefulWidget {
  const _NetworkSettings(this.profile, {super.key});
  final Profile? profile;

  @override
  ConsumerState<_NetworkSettings> createState() => _NetworkSettingsState();
}

class _NetworkSettingsState extends ConsumerState<_NetworkSettings> {
  bool global = false;

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final all = global || profile == null;
    final edits = ref.watch(configOverridesProvider);
    final actual = profile == null ? null : ref.watch(effectiveConfigProvider);
    final owner = actual?.value?.scopeKey;
    final local = edits.profiles[owner];
    final preview = all && local != null ? ref.watch(sharedEffectiveConfigProvider) : actual;
    final current = owner == null || owner.startsWith('${profile?.id}:');
    final config = profile == null
        ? synthesizeEffectiveConfig(source: const {}, overrides: edits)
        : current && preview?.hasError == false && preview?.value?.scopeKey == owner
        ? preview?.value
        : null;
    final modified = (all ? edits.global : local?.fields ?? const <String, dynamic>{}).keys
        .where(const {'ipv6', 'sniffer.enable'}.contains)
        .toSet();
    void save(Map<String, dynamic> changes) =>
        editConfigOverrides(ref, profile?.id, all, all ? null : owner, changes);
    final editors = NetworkEditors(ref);
    final surge = SurgeTheme.of(context);
    String t(String zh, String en) => settingsText(context, zh, en);

    Widget field(String name, String title) {
      final value = config!.field<bool>(name.split('.'));
      final restricted = name == 'ipv6' && config.field<dynamic>(['dns', 'ipv6']).constraint != null;
      return ConfigSwitchTile(
        title: title,
        subtitle: restricted ? t('ipv6 · 关闭时 DNS IPv6 解析不生效', 'ipv6 · DNS IPv6 is inactive while off') : name,
        value: value.configuredValue,
        source: value.source,
        onChanged: (next) => save({name: next}),
        onReset: modified.contains(name) ? () => save({name: null}) : null,
      );
    }

    return CommonScaffold(
      backgroundColor: surge.background,
      appBar: AppBar(
        centerTitle: false,
        titleSpacing: 4,
        leading: SlAppBarIconButton(
          icon: SurgeIcons.back,
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => Navigator.maybePop(context),
        ),
        title: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(t('网络与 VPN', 'Network & VPN'), style: context.typography.appBarTitle),
        ),
        actions: [
          if (profile != null)
            TextButton(
              onPressed: current && actual?.value != null ? () => editors.yaml(actual!.value!) : null,
              child: const Text('YAML'),
            ),
          if (modified.isNotEmpty && current)
            TextButton(
              onPressed: () => editors.clear(all, () => save({for (final key in modified) key: null})),
              child: Text(t('清空覆写', 'Clear overrides')),
            ),
          const SizedBox(width: 6),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 32 + MediaQuery.paddingOf(context).bottom),
        children: [
          if (profile != null)
            ConfigScopeBar(
              profileName: profile.realLabel,
              global: global,
              onChanged: (value) => setState(() => global = value),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Text(
                t(
                  '当前未选择订阅，以下修改将作为所有订阅共用设置',
                  'No profile selected. Network overrides will apply to all profiles.',
                ),
                style: context.typography.supporting.copyWith(color: surge.textSecondary),
              ),
            ),
          _Group(t('订阅网络配置', 'Profile network settings'), [
            if (config != null) ...[
              field('ipv6', t('代理 IPv6', 'Proxy IPv6')),
              field('sniffer.enable', t('流量嗅探', 'Traffic sniffing')),
            ] else if (preview?.isLoading == true)
              const LinearProgressIndicator()
            else
              TextButton(
                onPressed: () {
                  ref.invalidate(effectiveConfigProvider);
                  ref.invalidate(sharedEffectiveConfigProvider);
                },
                child: Text(t('无法读取订阅，点此重试', 'Unable to read profile. Retry')),
              ),
          ]),
          const _DeviceVpn(),
          const NetworkSmartPauseGroup(key: Key('smart-pause-section')),
          const _Routing(),
        ],
      ),
    );
  }
}

String _count(BuildContext context, List<String> values) => values.isEmpty
    ? settingsText(context, '未设置', 'Not set')
    : settingsText(context, '${values.length} 项', '${values.length}');

class _DeviceVpn extends ConsumerWidget {
  const _DeviceVpn();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vpn = ref.watch(vpnSettingProvider);
    final domains = ref.watch(networkSettingProvider.select((state) => state.bypassDomain));
    final status = ref.watch(vpnStatusProvider);
    final editors = NetworkEditors(ref);
    String t(String zh, String en) => settingsText(context, zh, en);
    void update(VpnProps Function(VpnProps) change) => ref.read(vpnSettingProvider.notifier).update(change);

    return _Group(t('Android VPN（这台手机）', 'Android VPN · This device'), [
      ConfigSwitchTile(
        title: t('VPN 接管', 'Use VPN'),
        subtitle: t('通过 Android VPN 接管流量', 'Route device traffic through Android VPN'),
        value: vpn.enable,
        onChanged: (value) => update((old) => old.copyWith(enable: value)),
      ),
      ConfigSwitchTile(
        title: t('VPN IPv6 接管', 'VPN IPv6'),
        subtitle: t(
          '允许 VPN 虚拟网卡接管应用 IPv6 流量（独立于上方代理 IPv6）',
          'Capture app IPv6 traffic independently of proxy IPv6',
        ),
        value: vpn.ipv6,
        onChanged: (value) => update((old) => old.copyWith(ipv6: value)),
      ),
      ConfigSwitchTile(
        title: t('系统代理', 'System proxy'),
        subtitle: t('向支持代理的应用提供 HTTP 系统代理', 'Advertise an HTTP proxy to compatible apps'),
        value: vpn.systemProxy,
        onChanged: (value) => update((old) => old.copyWith(systemProxy: value)),
      ),
      ConfigSelectTile(
        title: t('绕过域名', 'Bypass domains'),
        subtitle: domains.isEmpty ? null : domains.take(2).join(' · '),
        subtitleLines: 1,
        value: _count(context, domains),
        onTap: editors.bypass,
      ),
      ConfigSwitchTile(
        title: t('允许绕过', 'Allow bypass'),
        subtitle: t('允许应用主动绕过 VPN 直连', 'Allow apps to connect outside the VPN'),
        value: vpn.allowBypass,
        onChanged: (value) => update((old) => old.copyWith(allowBypass: value)),
      ),
      ConfigSelectTile(
        title: t('VPN 连接状态', 'VPN status'),
        value: status.summary(context),
        onTap: editors.status,
      ),
    ]);
  }
}

class NetworkSmartPauseGroup extends ConsumerWidget {
  const NetworkSmartPauseGroup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vpn = ref.watch(vpnSettingProvider);
    final networks = vpn.smartAutoStopNetworks;
    String t(String zh, String en) => settingsText(context, zh, en);
    return _Group(t('智能暂停（这台手机）', 'Smart Pause · This device'), [
      ConfigSwitchTile(
        title: t('智能暂停', 'Smart Pause'),
        subtitle: t(
          '遇到可信网络或触发应用时暂停整机代理',
          'Pause the device proxy on trusted networks or when trigger apps are in use',
        ),
        value: vpn.smartAutoStop,
        onChanged: (value) =>
            ref.read(vpnSettingProvider.notifier).update((old) => old.copyWith(smartAutoStop: value)),
      ),
      if (vpn.smartAutoStop) ...[
        ConfigSelectTile(
          title: t('可信网络', 'Trusted Networks'),
          value: networks.isEmpty ? _count(context, networks) : networks.take(2).join(' · '),
          onTap: NetworkEditors(ref).trusted,
        ),
        ConfigSelectTile(
          title: t('触发应用', 'Trigger apps'),
          valueWidget: const NetworkTriggerPreview(),
          onTap: () => showExtend(context, builder: (_) => const SmartPauseApplicationsPage()),
        ),
      ],
    ]);
  }
}

class _Routing extends ConsumerWidget {
  const _Routing();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tun = ref.watch(patchClashConfigProvider.select((state) => state.tun));
    final mode = ref.watch(networkSettingProvider.select((state) => state.routeMode));
    final editors = NetworkEditors(ref);
    String t(String zh, String en) => settingsText(context, zh, en);
    return _Group(t('路由与协议栈（这台手机）', 'Routing & stack · This device'), [
      ConfigSelectTile(
        title: t('TUN 协议栈', 'TUN stack'),
        subtitle: 'tun.stack',
        value: tun.stack.name,
        onTap: editors.stack,
      ),
      ConfigSelectTile(
        title: t('路由模式', 'Route mode'),
        subtitle: t('决定哪些网段进入 VPN', 'Choose which networks use the VPN'),
        value: Intl.message('routeMode_${mode.name}'),
        onTap: editors.mode,
      ),
      if (mode != RouteMode.bypassPrivate)
        ConfigSelectTile(
          title: t('自定义路由地址', 'Custom routes'),
          subtitle: 'tun.route-address',
          value: _count(context, tun.routeAddress),
          onTap: editors.routes,
        ),
    ]);
  }
}

class _Group extends StatelessWidget {
  const _Group(this.title, this.rows);
  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 0, 7),
          child: Text(title, style: context.typography.sectionTitle.copyWith(color: surge.textSecondary)),
        ),
        SurgeListSurface(
          child: Column(
            children: [
              for (final (i, row) in rows.indexed) ...[
                if (i > 0)
                  Divider(height: 0, indent: 16, thickness: surge.spacing.hairline, color: surge.separator),
                row,
              ],
            ],
          ),
        ),
      ],
    );
  }
}
