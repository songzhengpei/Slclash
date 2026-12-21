import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/network_matcher.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/smart_pause_applications.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';


import 'network_trigger_preview.dart';
import 'network_evidence.dart';

part 'network_settings.dart';

const bool useR41 = uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R41');

class VPNItem extends ConsumerWidget {
  const VPNItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final enable = ref.watch(
      vpnSettingProvider.select((state) => state.enable),
    );
    return _networkRow(
      context,
      _NetworkGlyph.vpn,
      ListItem.switchItem(
        title: const Text('VPN'),
        subtitle: Text(appLocalizations.vpnEnableDesc),
        delegate: SwitchDelegate(
          value: enable,
          onChanged: (value) async {
            ref
                .read(vpnSettingProvider.notifier)
                .update((state) => state.copyWith(enable: value));
          },
        ),
      ),
    );
  }
}

class TUNItem extends ConsumerWidget {
  const TUNItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final enable = ref.watch(
      effectivePatchProvider.select((state) => state.tun.enable),
    );

    return ListItem.switchItem(
      title: Text(appLocalizations.tun),
      subtitle: Text(appLocalizations.tunDesc),
      delegate: SwitchDelegate(
        value: enable,
        onChanged: (value) async {
          ref
              .read(patchClashConfigProvider.notifier)
              .update((state) => state.copyWith.tun(enable: value));
        },
      ),
    );
  }
}

class AllowBypassItem extends ConsumerWidget {
  const AllowBypassItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final allowBypass = ref.watch(
      vpnSettingProvider.select((state) => state.allowBypass),
    );
    return _networkRow(
      context,
      _NetworkGlyph.bypass,
      ListItem.switchItem(
        title: Text(appLocalizations.allowBypass),
        subtitle: Text(appLocalizations.allowBypassDesc),
        delegate: SwitchDelegate(
          value: allowBypass,
          onChanged: (bool value) async {
            ref
                .read(vpnSettingProvider.notifier)
                .update((state) => state.copyWith(allowBypass: value));
          },
        ),
      ),
    );
  }
}

class VpnSystemProxyItem extends ConsumerWidget {
  const VpnSystemProxyItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final systemProxy = ref.watch(
      vpnSettingProvider.select((state) => state.systemProxy),
    );
    return _networkRow(
      context,
      _NetworkGlyph.systemProxy,
      ListItem.switchItem(
        title: Text(appLocalizations.systemProxy),
        subtitle: Text(appLocalizations.systemProxyDesc),
        delegate: SwitchDelegate(
          value: systemProxy,
          onChanged: (bool value) async {
            ref
                .read(vpnSettingProvider.notifier)
                .update((state) => state.copyWith(systemProxy: value));
          },
        ),
      ),
    );
  }
}

class SystemProxyItem extends ConsumerWidget {
  const SystemProxyItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final systemProxy = ref.watch(
      networkSettingProvider.select((state) => state.systemProxy),
    );

    return ListItem.switchItem(
      title: Text(appLocalizations.systemProxy),
      subtitle: Text(appLocalizations.systemProxyDesc),
      delegate: SwitchDelegate(
        value: systemProxy,
        onChanged: (bool value) async {
          ref
              .read(networkSettingProvider.notifier)
              .update((state) => state.copyWith(systemProxy: value));
        },
      ),
    );
  }
}

class Ipv6Item extends ConsumerWidget {
  const Ipv6Item({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final ipv6 = ref.watch(vpnSettingProvider.select((state) => state.ipv6));
    return _networkRow(
      context,
      _NetworkGlyph.ipv6,
      ListItem.switchItem(
        title: const Text('IPv6'),
        subtitle: Text(
          Localizations.localeOf(context).languageCode == 'zh'
              ? '让 VPN 处理 IPv6 流量。代理的 IPv6 需单独设置。'
              : 'Handle IPv6 traffic in the VPN. Proxy IPv6 is configured separately.',
        ),
        delegate: SwitchDelegate(
          value: ipv6,
          onChanged: (bool value) async {
            ref
                .read(vpnSettingProvider.notifier)
                .update((state) => state.copyWith(ipv6: value));
          },
        ),
      ),
    );
  }
}

class AutoSetSystemDnsItem extends ConsumerWidget {
  const AutoSetSystemDnsItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final autoSetSystemDns = ref.watch(
      networkSettingProvider.select((state) => state.autoSetSystemDns),
    );
    return ListItem.switchItem(
      title: Text(appLocalizations.autoSetSystemDns),
      delegate: SwitchDelegate(
        value: autoSetSystemDns,
        onChanged: (bool value) async {
          ref
              .read(networkSettingProvider.notifier)
              .update((state) => state.copyWith(autoSetSystemDns: value));
        },
      ),
    );
  }
}

class TunStackItem extends ConsumerWidget {
  const TunStackItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final stackTitle = Localizations.localeOf(context).languageCode == 'zh' ? 'VPN 协议栈' : 'VPN protocol stack';
    final stack = ref.watch(
      effectivePatchProvider.select((state) => state.tun.stack),
    );

    return _networkRow(
      context,
      _NetworkGlyph.stack,
      ListItem.options(
        title: Text(stackTitle),
        subtitle: Text(stack.name),
        delegate: OptionsDelegate<TunStack>(
          value: stack,
          options: tunStacksForMihomoVersion(globalState.mihomoVersion),
          textBuilder: (value) => value.name,
          onChanged: (value) {
            if (value == null) {
              return;
            }
            ref
                .read(patchClashConfigProvider.notifier)
                .update((state) => state.copyWith.tun(stack: value));
          },
          title: stackTitle,
        ),
      ),
    );
  }
}

class BypassDomainItem extends ConsumerWidget {
  const BypassDomainItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final bypassDomain = ref.watch(
      networkSettingProvider.select((state) => state.bypassDomain),
    );
    return _networkRow(
      context,
      _NetworkGlyph.domains,
      ListItem.open(
        title: Text(appLocalizations.bypassDomain),
        subtitle: Text(appLocalizations.bypassDomainDesc),
        delegate: OpenDelegate(
          blur: false,
          widget: ListInputPage(
            title: appLocalizations.bypassDomain,
            items: bypassDomain,
            titleBuilder: (item) => Text(item),
          ),
          onChanged: (items) {
            ref
                .read(networkSettingProvider.notifier)
                .update(
                  (state) => state.copyWith(bypassDomain: List.from(items)),
                );
          },
        ),
      ),
      values: bypassDomain,
    );
  }
}

class DNSHijackingItem extends ConsumerWidget {
  const DNSHijackingItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    return ListItem(
      title: Text(appLocalizations.dnsHijacking),
      subtitle: Text(
        Localizations.localeOf(context).languageCode == 'zh'
            ? 'VPN 开启时处理普通 DNS 请求'
            : 'Handle standard DNS requests while the VPN is on',
      ),
    );
  }
}

class RouteModeItem extends ConsumerWidget {
  const RouteModeItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    String routeLabel(RouteMode mode) => switch (mode) {
      RouteMode.bypassPrivate => zh ? '绕过私有地址' : 'Bypass private addresses',
      RouteMode.config => zh ? '按指定网段' : 'Use specified networks',
    };
    final routeMode = ref.watch(
      networkSettingProvider.select((state) => state.routeMode),
    );
    return _networkRow(
      context,
      _NetworkGlyph.route,
      ListItem<RouteMode>.options(
        title: Text(appLocalizations.routeMode),
        subtitle: Text(routeLabel(routeMode)),
        delegate: OptionsDelegate<RouteMode>(
          title: appLocalizations.routeMode,
          options: RouteMode.values,
          onChanged: (RouteMode? value) {
            if (value == null) {
              return;
            }
            ref
                .read(networkSettingProvider.notifier)
                .update((state) => state.copyWith(routeMode: value));
          },
          textBuilder: (routeMode) =>
              routeLabel(routeMode),
          value: routeMode,
        ),
      ),
    );
  }
}

class RouteAddressItem extends ConsumerWidget {
  const RouteAddressItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final bypassPrivate = ref.watch(
      networkSettingProvider.select(
        (state) => state.routeMode == RouteMode.bypassPrivate,
      ),
    );
    if (bypassPrivate) {
      return Container();
    }
    final routeAddress = ref.watch(
      effectivePatchProvider.select((state) => state.tun.routeAddress),
    );
    return _networkRow(
      context,
      _NetworkGlyph.address,
      ListItem.open(
        title: Text(appLocalizations.routeAddress),
        subtitle: Text(appLocalizations.routeAddressDesc),
        delegate: OpenDelegate(
          blur: false,
          maxWidth: 360,
          widget: ListInputPage(
            title: appLocalizations.routeAddress,
            items: routeAddress,
            validator: validateRouteCidr,
            valueLabel: appLocalizations.routeAddress,
            addTitle: appLocalizations.routeAddress,
            showFieldLabels: false,
            titleBuilder: (item) => Text(item),
          ),
          onChanged: (items) {
            ref
                .read(patchClashConfigProvider.notifier)
                .update(
                  (state) => state.copyWith.tun(routeAddress: List.from(items)),
                );
          },
        ),
      ),
      values: routeAddress,
    );
  }
}

class SmartAutoStopItem extends ConsumerWidget {
  const SmartAutoStopItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final smartAutoStop = ref.watch(
      vpnSettingProvider.select((state) => state.smartAutoStop),
    );
    return _networkRow(
      context,
      _NetworkGlyph.pause,
      ListItem.switchItem(
        title: Text(appLocalizations.smartAutoStop),
        subtitle: Text(
          Localizations.localeOf(context).languageCode == 'zh'
              ? '连接可信网络或打开所选应用时，暂停整台设备的代理。'
              : 'Pause the entire device’s proxy on trusted networks or while using selected apps.',
        ),
        delegate: SwitchDelegate(
          value: smartAutoStop,
          onChanged: (bool value) async {
            ref
                .read(vpnSettingProvider.notifier)
                .update((state) => state.copyWith(smartAutoStop: value));
          },
        ),
      ),
    );
  }
}

class SmartAutoStopNetworksItem extends ConsumerWidget {
  const SmartAutoStopNetworksItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final networks = ref.watch(
      vpnSettingProvider.select((state) => state.smartAutoStopNetworks),
    );
    final smartAutoStop = ref.watch(
      vpnSettingProvider.select((state) => state.smartAutoStop),
    );
    if (!smartAutoStop) return const SizedBox.shrink();
    return _networkRow(
      context,
      _NetworkGlyph.trusted,
      ListItem.open(
        title: Text(appLocalizations.trustedNetworks),
        subtitle: Text(
          networks.isEmpty
              ? appLocalizations.networksEmpty
              : networks.join(', '),
        ),
        delegate: OpenDelegate(
          blur: false,
          widget: ListInputPage(
            title: appLocalizations.trustedNetworks,
            items: networks,
            normalizeSubmittedValue: NetworkMatcher.normalizeInput,
            validator: (value) {
              if (NetworkMatcher.isValidInput(value)) return null;
              return Localizations.localeOf(context).languageCode == 'zh'
                  ? '请输入 IPv4 地址或网段，如 192.168.1.0/24'
                  : 'Enter an IPv4 address or network, e.g. 192.168.1.0/24';
            },
            valueLabel: appLocalizations.networkAddress,
            valueHint: '192.168.100.0/24',
            addTitle: appLocalizations.networkAddress,
            showFieldLabels: false,
            titleBuilder: (item) => Text(item),
          ),
          onChanged: (items) {
            ref
                .read(vpnSettingProvider.notifier)
                .update(
                  (state) =>
                      state.copyWith(smartAutoStopNetworks: List.from(items)),
                );
          },
        ),
      ),
      values: networks,
    );
  }
}

class SmartAutoStopSection extends ConsumerWidget {
  const SmartAutoStopSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(
      vpnSettingProvider.select((vpn) => vpn.smartAutoStop),
    );
    final surge = SurgeTheme.of(context);
    return Column(
      key: const Key('smart-pause-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SmartAutoStopItem(),
        if (enabled)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 16, 12),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: surge.background,
                borderRadius: BorderRadius.circular(surge.radii.list),
                border: Border.all(
                  color: surge.separator,
                  width: surge.spacing.hairline,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SmartAutoStopNetworksItem(),
                  Divider(
                    height: 0,
                    thickness: surge.spacing.hairline,
                    color: surge.separator,
                  ),
                  const SmartAutoStopApplicationsItem(),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class NetworkListView extends StatelessWidget {
  const NetworkListView({super.key, this.renewal = useR41});
  final bool renewal;

  @override
  Widget build(BuildContext context) {
    if (renewal && system.isAndroid) return const _NetworkSettings();
    final appLocalizations = context.appLocalizations;
    return generateListView([
      if (system.isAndroid) const VPNItem(),
      if (system.isAndroid) ...[
        const VpnSystemProxyItem(),
        const BypassDomainItem(),
        const SmartAutoStopSection(),
        const AllowBypassItem(),
        const Ipv6Item(),
        const DNSHijackingItem(),
      ],
      if (system.isDesktop)
        ...generateSection(
          title: appLocalizations.system,
          items: [const SystemProxyItem(), const BypassDomainItem()],
        ),
      ...[
        if (system.isDesktop) const TUNItem(),
        if (system.isMacOS) const AutoSetSystemDnsItem(),
        const TunStackItem(),
        if (!system.isDesktop) ...[
          const RouteModeItem(),
          const RouteAddressItem(),
        ],
      ],
    ]);
  }
}
