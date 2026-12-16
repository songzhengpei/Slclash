import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/proxies/list.dart';
import 'package:fl_clash/views/proxies/providers.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'header_lab.dart';
import 'list_layout.dart';
import 'proxy_polish.dart';
import 'proxy_toolbar.dart';
import 'setting.dart';

final _profileHasExternalProvidersProvider = FutureProvider.autoDispose
    .family<bool, int>((ref, profileId) async {
      final definitions = await readProfileProviderDefinitions(profileId);
      return definitions.external;
    });

class ProxiesView extends ConsumerStatefulWidget {
  const ProxiesView({super.key});

  @override
  ConsumerState<ProxiesView> createState() => _ProxiesViewState();
}

class _ProxiesViewState extends ConsumerState<ProxiesView> {
  final _lab = headerLabEnabled ? HeaderLab() : null;
  // Session preference only. Do not write the profile or its layout setting.
  static bool _twoColumns = false;

  bool _canPair(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return MediaQuery.sizeOf(context).width >= 344 &&
        scale <= 1.15 &&
        scale * 20 + SoftOsMetrics.of(context).value(30) <= 59;
  }

  int get _columns =>
      proxyDensityEnabled && _twoColumns && _canPair(context) ? 2 : 1;

  @override
  void dispose() {
    _lab?.dispose();
    super.dispose();
  }

  Iterable<int> _counts() {
    final state = ref.read(proxiesListStateProvider);
    final columns = _columns;
    return state.groups.map(
      (g) => state.currentUnfoldSet.contains(g.name)
          ? proxyRowCount(g.all.length, columns)
          : 0,
    );
  }

  bool _hasProviders() {
    final runtimeHasProviders = ref.watch(
      providersProvider.select((state) => state.isNotEmpty),
    );
    final currentProfileId = ref.watch(currentProfileIdProvider);
    final profileHasProviders =
        currentProfileId != null &&
        ref
                .watch(_profileHasExternalProvidersProvider(currentProfileId))
                .value ==
            true;
    return runtimeHasProviders || profileHasProviders;
  }

  Future<void> _handleProvidersPressed(BuildContext context) async {
    await ref.read(proxiesActionProvider.notifier).ensureCurrentProfileReady();
    if (!context.mounted) return;
    showSheet(
      context: context,
      props: const SheetProps(
        isScrollControlled: true,
        materialPreview: proxySheetsEnabled,
      ),
      builder: (_) {
        return const ProvidersView();
      },
    );
  }

  void _showSettings() {
    showSheet(
      context: context,
      props: const SheetProps(
        isScrollControlled: true,
        materialPreview: proxySheetsEnabled,
      ),
      builder: (_) => AdaptiveSheetScaffold(
        title: context.appLocalizations.settings,
        materialPreview: proxySheetsEnabled,
        body: !proxySheetsEnabled
            ? const ProxiesSetting()
            : StatefulBuilder(
                builder: (sheetContext, refresh) {
                  final available =
                      proxyDensityEnabled && _canPair(sheetContext);
                  return ProxiesSetting(
                    columns: available && _twoColumns ? 2 : 1,
                    onColumnsChanged: !available
                        ? null
                        : (value) {
                            if (!mounted || !sheetContext.mounted) return;
                            setState(() => _twoColumns = value == 2);
                            refresh(() {});
                          },
                  );
                },
              ),
      ),
    );
  }

  SlAppBarOverflowAction _buildOverflow(
    BuildContext context,
    bool hasProviders,
  ) {
    final appLocalizations = context.appLocalizations;
    return SlAppBarOverflowAction(
      tooltip: appLocalizations.more,
      popup: CommonPopupMenu(
        items: [
          if (hasProviders)
            PopupMenuItemData(
              icon: SurgeIcons.providerDownload,
              label: appLocalizations.providers,
              onPressed: () {
                unawaited(_handleProvidersPressed(context));
              },
            ),
          PopupMenuItemData(
            icon: SurgeIcons.tune,
            label: appLocalizations.settings,
            onPressed: _showSettings,
          ),
        ],
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      ref.read(proxiesStyleSettingProvider.notifier).update((state) {
        return state.copyWith(type: ProxiesType.list);
      });

      // A mounted page must not replace current runtime groups with an older
      // disk snapshot (or decode that snapshot again on every page entry).
      if (ref.read(groupsProvider).isEmpty ||
          ref.read(groupsOwnerProfileIdProvider) !=
              ref.read(currentProfileIdProvider)) {
        await ref
            .read(proxiesActionProvider.notifier)
            .hydrateProxyGroupsSnapshot();
      }
      if (!mounted) return;

      final ownerProfileId = ref.read(groupsOwnerProfileIdProvider);
      final currentProfileId = ref.read(currentProfileIdProvider);
      final groupsEmpty =
          ownerProfileId != currentProfileId ||
          ref.read(groupsProvider).isEmpty;
      final lastRefresh = ref.read(lastGroupsRefreshAtProvider);
      final expired =
          lastRefresh == null ||
          DateTime.now().difference(lastRefresh) > const Duration(seconds: 30);
      final plan = ProxyPageEntryPlan(
        ownerProfileId: ownerProfileId,
        currentProfileId: currentProfileId,
        groupsIsEmpty: ref.read(groupsProvider).isEmpty,
        expired: expired,
        snapshotHydrated: ref.read(groupsProvider).isNotEmpty,
      );
      StartupTrace.mark(
        'proxy_page_entry',
        extras: {
          'scenario': plan.scenarioId,
          'ensure_ready': plan.ensureReady,
          'force_apply': plan.forceApply,
          'expired': expired,
          'groups_empty': groupsEmpty,
        },
      );

      if (groupsEmpty || expired) {
        unawaited(
          ref
              .read(proxiesActionProvider.notifier)
              .ensureCurrentProfileReady(forceApply: groupsEmpty),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    ProxyTrace.noteHotspotBuild('proxies_view');
    final surge = SurgeTheme.of(context);
    final isLoading = ref.watch(loadingProvider(LoadingTag.proxies));
    final hasProviders = _hasProviders();
    final overflow = _buildOverflow(context, hasProviders);
    final canSwitch = proxyDensityEnabled && _canPair(context);
    void switchColumns() => setState(() => _twoColumns = !_twoColumns);
    final actions = <SlAppBarAction>[
      if (!proxyToolbarEnabled && canSwitch)
        SlAppBarIconAction(
          icon: _twoColumns ? SurgeIcons.list : SurgeIcons.twoColumns,
          tooltip:
              '${context.appLocalizations.columns} · ${_twoColumns ? 1 : 2}',
          onPressed: switchColumns,
        ),
      overflow,
    ];
    final title = context.appLocalizations.proxies;
    final lab = _lab;
    if (lab != null) {
      ref.listen(currentPageLabelProvider, (_, page) {
        if (page != PageLabel.proxies) lab.cancel();
      });
    }
    final page = CommonScaffold(
      isLoading: isLoading,
      resizeToAvoidBottomInset: false,
      appBarActions: actions,
      appBar: lab == null && !proxyToolbarEnabled && !proxySheetsEnabled
          ? null
          : AppBar(
              automaticallyImplyLeading: false,
              centerTitle: false,
              title: Text(
                title,
                style: context.typography.rootAppBarTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
              ),
              actions: [
                if (proxySheetsEnabled)
                  ProxyToolbar.sheets(
                    onSettings: _showSettings,
                    onProviders: hasProviders
                        ? () => unawaited(_handleProvidersPressed(context))
                        : null,
                    wrapMore: lab == null
                        ? null
                        : (child) => lab.target(counts: _counts, child: child),
                  )
                else if (proxyToolbarEnabled)
                  ProxyToolbar(
                    columns: _columns,
                    overflow: overflow,
                    onSwitch: canSwitch ? switchColumns : null,
                    wrapMore: lab == null
                        ? null
                        : (child) => lab.target(counts: _counts, child: child),
                  )
                else
                  lab!.target(
                    counts: _counts,
                    child: SlAppBarActionsRenderer(actions: actions),
                  ),
              ],
            ),
      title: title,
      titleVariant: SlAppBarTitleVariant.root,
      backgroundColor: surge.background,
      body: ColoredBox(
        color: surge.background,
        child: ProxiesListView(
          labController: lab?.controller,
          columns: _columns,
        ),
      ),
    );
    return lab == null
        ? page
        : Listener(onPointerDown: (_) => lab.cancel(), child: page);
  }
}
