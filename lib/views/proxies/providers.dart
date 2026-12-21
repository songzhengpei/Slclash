import 'package:fl_clash/common/ui_renewal.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/models/core.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/sheet_glass_controls.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'common.dart';
import 'proxy_polish.dart';

class ProvidersView extends ConsumerStatefulWidget {
  const ProvidersView({super.key, this.glass = proxySheetsEnabled});

  final bool glass;

  @override
  ConsumerState<ProvidersView> createState() => _ProvidersViewState();
}

class _ProvidersViewState extends ConsumerState<ProvidersView> {
  Future<void> _updateProviders() async {
    final ref = globalState.container;
    final proxiesAction = ref.read(proxiesActionProvider.notifier);
    final identity = proxiesAction.captureRuntimeProfileIdentity();
    if (identity == null) return;
    final providers = ref
        .read(providersProvider)
        .where(
          (item) =>
              item.vehicleType == 'HTTP' &&
              !ref.read(isUpdatingProvider(item.updatingKey)),
        )
        .toList();
    if (providers.isEmpty) return;
    final messages = <UpdatingMessage>[];
    final failure = context.appLocalizations.providerLoadFailed;
    var refreshed = false;
    await Future.wait(
      providers.map((provider) async {
        try {
          final message = await proxiesAction.updateProvider(
            provider,
            identity: identity,
            showLoading: true,
          );
          if (message == null) return;
          if (message.isEmpty) {
            refreshed = true;
            return;
          }
        } catch (_) {
          // Individual providers can fail independently.
        }
        messages.add(UpdatingMessage(label: provider.name, message: failure));
      }),
    );
    if (!proxiesAction.isRuntimeIdentityActive(identity)) return;
    if (refreshed) {
      proxiesAction.updateGroupsDebounce(expectedProfileId: identity.profileId);
    }
    if (mounted &&
        ModalRoute.isCurrentOf(context) == true &&
        messages.isNotEmpty) {
      globalState.showAllUpdatingMessagesDialog(messages);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final surge = SurgeTheme.of(context);
    final providers = ref.watch(providersProvider);
    final proxyProviders = providers
        .where((item) => item.type == 'Proxy')
        .toList();
    final ruleProviders = providers
        .where((item) => item.type == 'Rule')
        .toList();

    return AdaptiveSheetScaffold(
      materialPreview: widget.glass,
      surfaceColor: surge.background,
      appBarActions: [
        if (providers.any((item) => item.vehicleType == 'HTTP'))
          SlAppBarIconAction(
            icon: SurgeIcons.sync,
            tooltip: appLocalizations.sync,
            onPressed: _updateProviders,
          ),
      ],
      body: useR54 && proxyProviders.isEmpty && ruleProviders.isEmpty
          ? NullStatus(
              label: appLocalizations.noData,
              emptyIcon: SurgeIcons.resources,
              compact: true,
            )
          : widget.glass
          ? _ProviderList(proxies: proxyProviders, rules: ruleProviders)
          : ColoredBox(
              color: surge.background,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                children: [
                  if (proxyProviders.isNotEmpty)
                    _ProviderSection(
                      title: appLocalizations.proxyProviders,
                      providers: proxyProviders,
                    ),
                  if (proxyProviders.isNotEmpty && ruleProviders.isNotEmpty)
                    const SizedBox(height: 14),
                  if (ruleProviders.isNotEmpty)
                    _ProviderSection(
                      title: appLocalizations.ruleProviders,
                      providers: ruleProviders,
                    ),
                ],
              ),
            ),
      title: appLocalizations.providers,
    );
  }
}

class _ProviderList extends StatelessWidget {
  const _ProviderList({required this.proxies, required this.rules});

  final List<ExternalProvider> proxies;
  final List<ExternalProvider> rules;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final labels = context.appLocalizations;
    final radius = BorderRadius.circular(surge.radii.card);
    final surface =
        sheetGlassDecoration(
          context,
          radius: radius,
          borderWidth: surge.spacing.hairline,
        ) ??
        BoxDecoration(color: surge.card, borderRadius: radius);

    return CustomScrollView(
      shrinkWrap: true,
      slivers: [
        if (proxies.isEmpty && rules.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 30, 20, 52),
              child: Text(
                labels.noData,
                textAlign: TextAlign.center,
                style: context.typography.body.copyWith(
                  color: surge.textSecondary,
                ),
              ),
            ),
          ),
        for (final (title, items) in [
          if (proxies.isNotEmpty) (labels.proxyProviders, proxies),
          if (rules.isNotEmpty) (labels.ruleProviders, rules),
        ]) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              child: Text(
                title,
                style: context.typography.rowTitle.copyWith(
                  color: surge.textPrimary,
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            sliver: DecoratedSliver(
              decoration: surface,
              sliver: SliverList.builder(
                itemCount: items.length,
                itemBuilder: (context, index) => ProviderItem(
                  provider: items[index],
                  glass: true,
                  showDivider: index + 1 < items.length,
                ),
              ),
            ),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 10)),
      ],
    );
  }
}

class _ProviderSection extends StatelessWidget {
  const _ProviderSection({required this.title, required this.providers});

  final String title;
  final List<ExternalProvider> providers;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(
            title,
            style: context.typography.rowTitle.copyWith(
              color: surge.textPrimary,
            ),
          ),
        ),
        Column(
          children: [
            for (var i = 0; i < providers.length; i++)
              ProviderItem(
                provider: providers[i],
                rowPosition: providers.length == 1
                    ? ProxyListRowPosition.single
                    : i == 0
                    ? ProxyListRowPosition.first
                    : i == providers.length - 1
                    ? ProxyListRowPosition.last
                    : ProxyListRowPosition.middle,
                showDivider: i != providers.length - 1,
              ),
          ],
        ),
      ],
    );
  }
}

class ProviderItem extends StatelessWidget {
  const ProviderItem({
    super.key,
    required this.provider,
    this.rowPosition = ProxyListRowPosition.single,
    this.showDivider = false,
    this.glass = false,
  });

  final ExternalProvider provider;
  final ProxyListRowPosition rowPosition;
  final bool showDivider;
  final bool glass;

  Future<void> _handleUpdateProvider(BuildContext context) async {
    if (provider.vehicleType != 'HTTP') return;
    final ref = globalState.container;
    if (ref.read(isUpdatingProvider(provider.updatingKey))) return;
    final proxiesAction = ref.read(proxiesActionProvider.notifier);
    final identity = proxiesAction.captureRuntimeProfileIdentity();
    if (identity == null) return;
    try {
      final message = await proxiesAction.updateProvider(
        provider,
        identity: identity,
        showLoading: true,
      );
      if (message == null || !proxiesAction.isRuntimeIdentityActive(identity)) {
        return;
      }
      if (message.isEmpty) {
        proxiesAction.updateGroupsDebounce(
          expectedProfileId: identity.profileId,
        );
        return;
      }
    } catch (_) {
      // Keep network details and subscription URLs out of dialogs.
    }
    if (!context.mounted ||
        ModalRoute.isCurrentOf(context) != true ||
        !proxiesAction.isRuntimeIdentityActive(identity)) {
      return;
    }
    globalState.showNotifier(context.appLocalizations.providerLoadFailed);
  }

  Future<void> _handleSideLoadProvider(BuildContext context) async {
    final proxiesAction = globalState.container.read(proxiesActionProvider.notifier);
    final identity = proxiesAction.captureRuntimeProfileIdentity();
    if (identity == null) return;
    try {
      final bytes = (await picker.pickerFile())?.bytes;
      if (bytes == null ||
          !context.mounted ||
          ModalRoute.isCurrentOf(context) != true ||
          !proxiesAction.isRuntimeIdentityActive(identity)) {
        return;
      }
      final message = await proxiesAction.sideLoadProvider(
        identity: identity,
        provider: provider,
        bytes: bytes,
      );
      if (message == null || !proxiesAction.isRuntimeIdentityActive(identity)) {
        return;
      }
      if (message.isEmpty) {
        proxiesAction.updateGroupsDebounce(
          expectedProfileId: identity.profileId,
        );
        return;
      }
    } catch (_) {
      // A picker error may contain a file path or a source URL.
    }
    if (!context.mounted ||
        ModalRoute.isCurrentOf(context) != true ||
        !proxiesAction.isRuntimeIdentityActive(identity)) {
      return;
    }
    globalState.showNotifier(context.appLocalizations.providerLoadFailed);
  }

  String _providerDesc(BuildContext context) {
    final baseInfo = provider.updateAt.getLastUpdateTimeDesc(context);
    final count = provider.count;
    return count == 0
        ? baseInfo
        : '$baseInfo  ·  $count${context.appLocalizations.entries}';
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final hasUpdated = provider.updateAt.microsecondsSinceEpoch > 0;
    final name = Text(
      provider.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: context.typography.rowTitle.copyWith(color: surge.textPrimary),
    );
    final subscription = SubscriptionInfoView(
      subscriptionInfo: provider.subscriptionInfo,
    );
    final radius = BorderRadius.vertical(
      top:
          rowPosition == ProxyListRowPosition.first ||
              rowPosition == ProxyListRowPosition.single
          ? Radius.circular(surge.radii.card)
          : Radius.zero,
      bottom:
          rowPosition == ProxyListRowPosition.last ||
              rowPosition == ProxyListRowPosition.single
          ? Radius.circular(surge.radii.card)
          : Radius.zero,
    );
    final border = Border(
      left: BorderSide(
        color: surge.separator.withValues(alpha: 0.78),
        width: 0.5,
      ),
      right: BorderSide(
        color: surge.separator.withValues(alpha: 0.78),
        width: 0.5,
      ),
      top:
          rowPosition == ProxyListRowPosition.first ||
              rowPosition == ProxyListRowPosition.single
          ? BorderSide(
              color: surge.separator.withValues(alpha: 0.78),
              width: 0.5,
            )
          : BorderSide.none,
      bottom:
          rowPosition == ProxyListRowPosition.last ||
              rowPosition == ProxyListRowPosition.single
          ? BorderSide(
              color: surge.separator.withValues(alpha: 0.78),
              width: 0.5,
            )
          : BorderSide.none,
    );

    return Material(
      color: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      borderRadius: glass ? BorderRadius.zero : radius,
      child: Ink(
        decoration: glass
            ? const BoxDecoration()
            : BoxDecoration(
                color: surge.card,
                borderRadius: radius,
                border: border,
                boxShadow:
                    rowPosition == ProxyListRowPosition.first ||
                        rowPosition == ProxyListRowPosition.single
                    ? [
                        BoxShadow(
                          color: surge.shadow.withValues(alpha: 0.10),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : null,
              ),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (glass)
                              LongPressFullText(
                                message: provider.name,
                                child: name,
                              )
                            else
                              name,
                            const SizedBox(height: 5),
                            Text(
                              glass
                                  ? [
                                      if (hasUpdated)
                                        provider.updateAt.getLastUpdateTimeDesc(
                                          context,
                                        ),
                                      '${provider.count}${context.appLocalizations.entries}',
                                    ].join('  ·  ')
                                  : hasUpdated
                                  ? _providerDesc(context)
                                  : provider.type,
                              maxLines: glass ? null : 1,
                              overflow: glass
                                  ? TextOverflow.visible
                                  : TextOverflow.ellipsis,
                              style: context.typography.supporting.copyWith(
                                color: glass
                                    ? Color.lerp(
                                        surge.textSecondary,
                                        surge.textPrimary,
                                        .25,
                                      )
                                    : surge.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      _ProviderActionDock(
                        glass: glass,
                        uploadLabel: context.appLocalizations.upload,
                        syncLabel: context.appLocalizations.sync,
                        canSync: provider.vehicleType == 'HTTP',
                        onUpload: () => _handleSideLoadProvider(context),
                        onSync: () => _handleUpdateProvider(context),
                        updatingKey: provider.updatingKey,
                      ),
                    ],
                  ),
                  if (provider.subscriptionInfo != null &&
                      (!glass || provider.subscriptionInfo!.total > 0)) ...[
                    const SizedBox(height: 10),
                    if (glass)
                      ProgressIndicatorTheme(
                        data: ProgressIndicatorTheme.of(
                          context,
                        ).copyWith(borderRadius: BorderRadius.circular(3)),
                        child: subscription,
                      )
                    else
                      subscription,
                  ],
                ],
              ),
            ),
            if (showDivider)
              Positioned(
                left: 14,
                right: 14,
                bottom: 0,
                child: Divider(
                  height: 0,
                  thickness: 0.5,
                  color: surge.separator.withValues(alpha: 0.55),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ProviderActionDock extends ConsumerWidget {
  const _ProviderActionDock({
    required this.glass,
    required this.uploadLabel,
    required this.syncLabel,
    required this.canSync,
    required this.onUpload,
    required this.onSync,
    required this.updatingKey,
  });

  final String uploadLabel;
  final bool glass;
  final String syncLabel;
  final bool canSync;
  final VoidCallback onUpload;
  final VoidCallback onSync;
  final String updatingKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isUpdating = canSync && ref.watch(isUpdatingProvider(updatingKey));

    if (glass) {
      final surge = SurgeTheme.of(context);
      final dark = Theme.of(context).brightness == Brightness.dark;
      final radius = BorderRadius.circular(18);
      final ink = surge.textPrimary;
      Widget button(
        String label,
        IconData icon,
        VoidCallback onTap, {
        bool loading = false,
      }) => Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: SurgePressable(
          semanticLabel: label,
          enabled: !loading,
          onTap: onTap,
          compact: true,
          borderRadius: radius,
          overlayInsets: const EdgeInsets.all(-4),
          child: SizedBox.square(
            dimension: 44,
            child: Center(
              child: loading
                  ? SizedBox.square(
                      dimension: 15,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.6,
                        color: ink,
                      ),
                    )
                  : SlIcon(
                      icon,
                      size: 17,
                      color: ink.withValues(alpha: dark ? .86 : .76),
                    ),
            ),
          ),
        ),
      );
      return Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            left: 4,
            right: 4,
            height: 36,
            child: DecoratedBox(
              decoration:
                  sheetGlassActionDecoration(
                    context,
                    radius: radius,
                    borderWidth: surge.spacing.hairline,
                  ) ??
                  BoxDecoration(color: surge.fill, borderRadius: radius),
            ),
          ),
          if (canSync)
            SizedBox(
              width: surge.spacing.hairline,
              height: 16,
              child: ColoredBox(color: ink.withValues(alpha: dark ? .22 : .16)),
            ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              button(uploadLabel, SurgeIcons.uploadFile, onUpload),
              if (canSync)
                button(syncLabel, SurgeIcons.sync, onSync, loading: isUpdating),
            ],
          ),
        ],
      );
    }

    return SoftOsControlDock(
      children: [
        SoftOsDockButton(
          tooltip: uploadLabel,
          icon: SurgeIcons.uploadFile,
          onTap: onUpload,
        ),
        if (canSync) ...[
          const SoftOsDockDivider(),
          SoftOsDockButton(
            tooltip: syncLabel,
            icon: SurgeIcons.sync,
            loading: isUpdating,
            onTap: onSync,
          ),
        ],
      ],
    );
  }
}
