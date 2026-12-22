import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/views/smart_pause_applications.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'config_field_tile.dart';
import 'config_override_actions.dart';
import 'network_editors.dart';
import 'network_trigger_preview.dart';
import 'override_labels.dart';

class NetworkPage extends ConsumerWidget {
  const NetworkPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // These local preferences bypass the runtime queue, including changes
    // made on the trigger-app route while this page remains mounted.
    ref.listen(vpnSettingProvider, (before, after) {
      if (before == null) return;
      if (before.smartAutoStop != after.smartAutoStop ||
          !listEquals(before.smartAutoStopNetworks, after.smartAutoStopNetworks) ||
          !listEquals(before.smartAutoStopApplications, after.smartAutoStopApplications)) {
        showSettingsMessage(settingsText(context, '本机智能暂停设置已保存', 'Device Smart Pause settings saved'));
      }
    });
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
    final modified = modifiedConfigKeys(
      edits, all, owner,
      globalAllowedKeys.where((key) => key == 'ipv6' || key.startsWith('sniffer.')),
    );
    void save(Map<String, dynamic> changes) =>
        editConfigOverrides(ref, profile?.id, all, all ? null : owner, changes);
    final editors = NetworkEditors(ref);
    final surge = SurgeTheme.of(context);
    String t(String zh, String en) => settingsText(context, zh, en);

    VoidCallback? reset(String key) => modified.contains(key) ? () => save({key: null}) : null;

    Widget toggle(String key, String title, {String? subtitle}) {
      final value = config!.field<bool>(key.split('.'));
      return ConfigSwitchTile(
        title: title,
        subtitle: subtitle ?? (key == 'sniffer.enable' ? key : key.split('.').last),
        value: value.configuredValue,
        source: value.source,
        onChanged: (next) => save({key: next}),
        onReset: reset(key),
      );
    }

    Widget list(String name, String en) {
      final key = 'sniffer.$name';
      final title = t(overrideLabels[key]!, en);
      final field = config!.field<List<String>>(['sniffer', name]);
      final items = field.configuredValue;
      return ConfigSelectTile(
        title: title,
        subtitle: name,
        preview: _preview(items),
        value: _count(context, items),
        source: field.source,
        onReset: reset(key),
        onTap: () => editors.sniffList(
          title: title,
          domains: name.endsWith('-domain'),
          items: items,
          global: all,
          reset: reset(key),
          save: (next) => save({key: next}),
        ),
      );
    }

    Widget protocols() {
      const key = 'sniffer.sniff';
      final title = t(overrideLabels[key]!, 'Sniffing protocols & ports');
      final field = config!.field<Map<String, dynamic>>(['sniffer', 'sniff']);
      final items = field.configuredValue;
      final names = items.keys.map((k) => k.toUpperCase()).toList();
      return ConfigSelectTile(
        title: title,
        subtitle: 'sniff',
        preview: names.join(' · '),
        value: _count(context, names),
        source: field.source,
        onReset: reset(key),
        onTap: () => editors.protocols(
          title: title,
          items: items,
          global: all,
          reset: reset(key),
          save: (next) => save({key: next}),
        ),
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
          if (config != null) ...[
            const SizedBox(height: 12),
            SurgeListSurface(
              child: toggle(
                'ipv6',
                'IPv6',
                subtitle: config.field<dynamic>(['dns', 'ipv6']).constraint != null
                    ? t('关闭时 DNS 不返回此类地址', 'DNS won’t return these addresses while off')
                    : t('同时控制代理内核和本机 VPN', 'Applies to the proxy core and VPN'),
              ),
            ),
            _Group(t('流量嗅探', 'Traffic sniffing'), [
              for (final (key, en) in const [
                ('sniffer.enable', 'Enable sniffing'),
                ('sniffer.override-destination', 'Override destination'),
                ('sniffer.force-dns-mapping', 'Sniff DNS mappings'),
                ('sniffer.parse-pure-ip', 'Sniff IP-only traffic'),
              ])
                toggle(key, t(overrideLabels[key]!, en)),
              protocols(),
              list('skip-domain', 'Skip domains'),
              list('force-domain', 'Force sniffing for domains'),
              list('skip-src-address', 'Skip source networks'),
              list('skip-dst-address', 'Skip destination networks'),
            ]),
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
          if (all) ...[
            const _DeviceVpn(),
            const NetworkSmartPauseGroup(key: Key('smart-pause-section')),
            const _Routing(),
          ],
        ],
      ),
    );
  }
}

String? _preview(List<String> values) => values.isEmpty ? null : values.take(3).join(' · ');

String _count(BuildContext context, List<String> values) => values.isEmpty
    ? settingsText(context, '未设置', 'Not set')
    : settingsText(context, '${values.length} 项', '${values.length}');

class _DeviceVpn extends ConsumerWidget {
  const _DeviceVpn();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vpn = ref.watch(vpnSettingProvider);
    final domains = ref.watch(networkSettingProvider.select((state) => state.bypassDomain));
    final editors = NetworkEditors(ref);
    String t(String zh, String en) => settingsText(context, zh, en);
    void update(VpnProps Function(VpnProps) change) => ref.read(vpnSettingProvider.notifier).update(change);

    return _Group(t('Android VPN（本机）', 'Android VPN · This device'), [
      ConfigSwitchTile(
        title: t('VPN 接管（TUN）', 'Use VPN (TUN)'),
        subtitle: t('通过 Android VPN 建立 TUN 虚拟网卡接管流量', 'Route traffic through the Android VPN TUN interface'),
        value: vpn.enable,
        onChanged: (value) => update((old) => old.copyWith(enable: value)),
      ),
      ConfigSwitchTile(
        title: t('允许绕过', 'Allow bypass'),
        subtitle: t('允许应用主动绕过 VPN 直连', 'Allow apps to connect outside the VPN'),
        value: vpn.allowBypass,
        onChanged: (value) => update((old) => old.copyWith(allowBypass: value)),
      ),
      ConfigSwitchTile(
        title: t('系统代理', 'System proxy'),
        subtitle: t('向支持代理的应用提供本机 HTTP 代理', 'Advertise a local HTTP proxy to compatible apps'),
        value: vpn.systemProxy,
        onChanged: (value) => update((old) => old.copyWith(systemProxy: value)),
      ),
      if (vpn.systemProxy)
        ConfigSelectTile(
          title: t('系统代理绕过域名', 'System proxy bypass domains'),
          subtitle: _preview(domains) ?? t('仅对本机 HTTP 系统代理生效', 'Only for the local HTTP system proxy'),
          subtitleLines: 1,
          value: _count(context, domains),
          onTap: editors.bypass,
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
    return _Group(t('智能暂停（本机）', 'Smart Pause · This device'), [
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
          subtitle: _preview(networks),
          subtitleLines: 1,
          value: _count(context, networks),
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
    return _Group(t('路由与协议栈（本机）', 'Routing & stack · This device'), [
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
          subtitle: _preview(tun.routeAddress) ?? 'tun.route-address',
          subtitleLines: 1,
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
