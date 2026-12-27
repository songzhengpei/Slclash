import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/core.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/sheet_glass_controls.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ProvidersView extends ConsumerStatefulWidget {
  const ProvidersView({super.key});

  @override
  ConsumerState<ProvidersView> createState() => _ProvidersViewState();
}

class _ProvidersViewState extends ConsumerState<ProvidersView> {
  bool _updatingAll = false;

  Future<void> _updateProviders() async {
    if (_updatingAll) return;
    setState(() => _updatingAll = true);
    try {
      final ref = globalState.container;
      final proxiesAction = ref.read(proxiesActionProvider.notifier);
      final identity = proxiesAction.captureRuntimeProfileIdentity();
      if (identity == null) return;
      final messages = await proxiesAction.refreshAllProviders(identity);
      if (messages == null || !proxiesAction.isRuntimeIdentityActive(identity)) {
        return;
      }
      proxiesAction.updateGroupsDebounce(expectedProfileId: identity.profileId);
      if (messages.isNotEmpty) {
        globalState.showAllUpdatingMessagesDialog(messages);
      }
    } finally {
      if (mounted) {
        setState(() => _updatingAll = false);
      }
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
    final hasSyncableProvider = providers.any(
      (item) => item.vehicleType == 'HTTP',
    );

    return AdaptiveSheetScaffold(
      materialPreview: true,
      surfaceColor: surge.background,
      appBarActions: [
        if (hasSyncableProvider)
          SlAppBarIconAction(
            icon: SurgeIcons.sync,
            tooltip: appLocalizations.sync,
            onPressed: _updatingAll ? null : _updateProviders,
          ),
      ],
      body: proxyProviders.isEmpty && ruleProviders.isEmpty
          ? NullStatus(
              label: appLocalizations.noData,
              emptyIcon: SurgeIcons.resources,
              compact: true,
            )
          : _ProviderList(proxies: proxyProviders, rules: ruleProviders),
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

class ProviderItem extends StatelessWidget {
  const ProviderItem({
    super.key,
    required this.provider,
    this.showDivider = false,
  });

  final ExternalProvider provider;
  final bool showDivider;

  Future<void> _handleUpdateProvider() async {
    if (provider.vehicleType != 'HTTP') return;
    final ref = globalState.container;
    final proxiesAction = ref.read(proxiesActionProvider.notifier);
    final identity = proxiesAction.captureRuntimeProfileIdentity();
    if (identity == null) return;
    var shouldRefresh = false;
    await globalState.safeRun(() async {
      final message = await proxiesAction.updateProvider(
        provider,
        identity: identity,
        showLoading: true,
      );
      if (message == null) return;
      if (message.isNotEmpty) throw message;
      shouldRefresh = true;
    }, silence: false);
    if (shouldRefresh && proxiesAction.isRuntimeIdentityActive(identity)) {
      proxiesAction.updateGroupsDebounce(expectedProfileId: identity.profileId);
    }
  }

  Future<void> _handleSideLoadProvider() async {
    final ref = globalState.container;
    final proxiesAction = ref.read(proxiesActionProvider.notifier);
    final identity = proxiesAction.captureRuntimeProfileIdentity();
    if (identity == null) return;
    var shouldRefresh = false;
    await globalState.safeRun<void>(() async {
      final platformFile = await picker.pickerFile();
      final bytes = platformFile?.bytes;
      if (bytes == null) return;
      final message = await proxiesAction.sideLoadProvider(
        identity: identity,
        provider: provider,
        bytes: bytes,
      );
      if (message == null) return;
      if (message.isNotEmpty) throw message;
      shouldRefresh = true;
    }, silence: false);
    if (shouldRefresh && proxiesAction.isRuntimeIdentityActive(identity)) {
      proxiesAction.updateGroupsDebounce(expectedProfileId: identity.profileId);
    }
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
    return Material(
      color: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.zero,
      child: Ink(
        decoration: const BoxDecoration(),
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
                            LongPressFullText(
                              message: provider.name,
                              child: name,
                            ),
                            const SizedBox(height: 5),
                            Text(
                              [
                                if (hasUpdated)
                                  provider.updateAt.getLastUpdateTimeDesc(
                                    context,
                                  ),
                                '${provider.count}${context.appLocalizations.entries}',
                              ].join('  ·  '),
                              overflow: TextOverflow.visible,
                              style: context.typography.supporting.copyWith(
                                color: Color.lerp(
                                  surge.textSecondary,
                                  surge.textPrimary,
                                  .25,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      _ProviderActionDock(
                        uploadLabel: context.appLocalizations.upload,
                        syncLabel: context.appLocalizations.sync,
                        canSync: provider.vehicleType == 'HTTP',
                        onUpload: _handleSideLoadProvider,
                        onSync: _handleUpdateProvider,
                        updatingKey: provider.updatingKey,
                      ),
                    ],
                  ),
                  if (provider.subscriptionInfo != null &&
                      provider.subscriptionInfo!.total > 0) ...[
                    const SizedBox(height: 10),
                    ProgressIndicatorTheme(
                      data: ProgressIndicatorTheme.of(
                        context,
                      ).copyWith(borderRadius: BorderRadius.circular(3)),
                      child: subscription,
                    ),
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
    required this.uploadLabel,
    required this.syncLabel,
    required this.canSync,
    required this.onUpload,
    required this.onSync,
    required this.updatingKey,
  });

  final String uploadLabel;
  final String syncLabel;
  final bool canSync;
  final VoidCallback onUpload;
  final VoidCallback onSync;
  final String updatingKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isUpdating = canSync && ref.watch(isUpdatingProvider(updatingKey));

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
}
