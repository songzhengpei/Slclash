import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class TUNButton extends StatelessWidget {
  const TUNButton({super.key});

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return SizedBox(
      height: getWidgetHeight(1),
      child: _QuickOptionCard(
        title: appLocalizations.tun,
        icon: SurgeIcons.proxyGroup,
        onTap: () {
          showSheet(
            context: context,
            builder: (_) {
              return Builder(
                builder: (context) {
                  return AdaptiveSheetScaffold(
                    body: generateListView(
                      generateSection(
                        items: [
                          if (system.isDesktop) const _TunSwitch(),
                          if (system.isMacOS) const _SystemDnsSwitch(),
                          const _TunStackChoice(),
                        ],
                      ),
                    ),
                    title: appLocalizations.tun,
                    appBarActions: const [],
                  );
                },
              );
            },
          );
        },
        child: Consumer(
          builder: (_, ref, _) {
            final enable = ref.watch(
              patchClashConfigProvider.select((state) => state.tun.enable),
            );
            return SurgeSwitch(
              value: enable,
              onChanged: (value) {
                ref
                    .read(patchClashConfigProvider.notifier)
                    .update((state) => state.copyWith.tun(enable: value));
              },
            );
          },
        ),
      ),
    );
  }
}

class SystemProxyButton extends StatelessWidget {
  const SystemProxyButton({super.key});

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return SizedBox(
      height: getWidgetHeight(1),
      child: _QuickOptionCard(
        title: appLocalizations.systemProxy,
        icon: SurgeIcons.connections,
        onTap: () {
          showSheet(
            context: context,
            builder: (_) {
              return AdaptiveSheetScaffold(
                body: generateListView(
                  generateSection(
                    items: [const _SystemProxySwitch(), const _BypassDomains()],
                  ),
                ),
                title: appLocalizations.systemProxy,
                appBarActions: const [],
              );
            },
          );
        },
        child: Consumer(
          builder: (_, ref, _) {
            final systemProxy = ref.watch(
              networkSettingProvider.select((state) => state.systemProxy),
            );
            return SurgeSwitch(
              value: systemProxy,
              onChanged: (value) {
                ref
                    .read(networkSettingProvider.notifier)
                    .update((state) => state.copyWith(systemProxy: value));
              },
            );
          },
        ),
      ),
    );
  }
}

class VpnButton extends StatelessWidget {
  const VpnButton({super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: getWidgetHeight(1),
      child: _QuickOptionCard(
        title: 'VPN',
        icon: SurgeIcons.vpn,
        onTap: () {
          showSheet(
            context: context,
            builder: (_) {
              return AdaptiveSheetScaffold(
                body: generateListView(
                  generateSection(
                    items: [
                      const _VpnSwitch(),
                      const _VpnProxySwitch(),
                      const _TunStackChoice(),
                    ],
                  ),
                ),
                title: 'VPN',
                appBarActions: const [],
              );
            },
          );
        },
        child: Consumer(
          builder: (_, ref, _) {
            final enable = ref.watch(
              vpnSettingProvider.select((state) => state.enable),
            );
            return SurgeSwitch(
              value: enable,
              onChanged: (value) {
                ref
                    .read(vpnSettingProvider.notifier)
                    .update((state) => state.copyWith(enable: value));
              },
            );
          },
        ),
      ),
    );
  }
}

class _QuickOptionCard extends StatelessWidget {
  const _QuickOptionCard({
    required this.title,
    required this.icon,
    required this.child,
    this.onTap,
  });

  final String title;
  final IconData icon;
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return SurgeActionCard(
      onTap: onTap,
      variant: SurgeActionCardVariant.filled,
      borderRadius: surge.radii.card,
      padding: EdgeInsets.all(surge.spacing.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              SlIcon(
                icon,
                color: useR49 ? surge.textPrimary : surge.primary,
                size: 20,
                duotone: true,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.typography.cardTitle.copyWith(
                    color: surge.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                context.appLocalizations.options,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.typography.supporting.copyWith(
                  color: surge.textSecondary,
                ),
              ),
              const SizedBox(width: 12),
              child,
            ],
          ),
        ],
      ),
    );
  }
}

class _VpnSwitch extends ConsumerWidget {
  const _VpnSwitch();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final enable = ref.watch(
      vpnSettingProvider.select((state) => state.enable),
    );
    return ListItem.switchItem(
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
    );
  }
}

class _TunSwitch extends ConsumerWidget {
  const _TunSwitch();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final enable = ref.watch(
      patchClashConfigProvider.select((state) => state.tun.enable),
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

class _VpnProxySwitch extends ConsumerWidget {
  const _VpnProxySwitch();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final systemProxy = ref.watch(
      vpnSettingProvider.select((state) => state.systemProxy),
    );
    return ListItem.switchItem(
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
    );
  }
}

class _SystemProxySwitch extends ConsumerWidget {
  const _SystemProxySwitch();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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

class _SystemDnsSwitch extends ConsumerWidget {
  const _SystemDnsSwitch();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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

class _TunStackChoice extends ConsumerWidget {
  const _TunStackChoice();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final stack = ref.watch(
      patchClashConfigProvider.select((state) => state.tun.stack),
    );

    return ListItem.options(
      title: Text(appLocalizations.stackMode),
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
        title: appLocalizations.stackMode,
      ),
    );
  }
}

class _BypassDomains extends ConsumerWidget {
  const _BypassDomains();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final bypassDomain = ref.watch(
      networkSettingProvider.select((state) => state.bypassDomain),
    );
    return ListItem.open(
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
    );
  }
}
