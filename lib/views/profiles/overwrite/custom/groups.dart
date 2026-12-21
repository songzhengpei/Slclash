import 'dart:async';

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart' hide FileInfo;
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/overwrite/custom/proxy_providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'glass.dart';
import 'validation.dart';
import '../renewal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smooth_sheets/smooth_sheets.dart';

import 'icon.dart';
import 'proxies.dart';
import 'widgets.dart';

class CustomProxyGroupsView extends ConsumerStatefulWidget {
  final int profileId;

  const CustomProxyGroupsView(
    this.profileId, {
    super.key,
    this.renewal = useR47,
  });
  final bool renewal;

  @override
  ConsumerState createState() => _CustomProxyGroupsViewState();
}

class _CustomProxyGroupsViewState extends ConsumerState<CustomProxyGroupsView> {
  late final ScrollController _scrollController;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
  }

  void _handleReorder(int oldIndex, int newIndex) {
    final nextIndex = oldIndex < newIndex ? newIndex + 1 : newIndex;
    ref
        .read(proxyGroupsProvider(widget.profileId).notifier)
        .order(oldIndex, nextIndex);
  }

  void _handleEditProxyGroup(
    BuildContext context,
    ProxyGroup proxyGroup,
    int index,
  ) {
    showSheet(
      context: context,
      props: const SheetProps(
        isScrollControlled: true,
        materialPreview: useR51,
        backgroundColor: Colors.transparent,
        maxWidth: double.maxFinite,
      ),
      builder: (context) {
        return ProfileIdProvider(
          profileId: widget.profileId,
          child: ProviderScope(
            overrides: [
              proxyGroupProvider.overrideWithBuild((_, _) => proxyGroup),
            ],
            child: const AddOrEditProxyGroupNestedSheet(),
          ),
        );
      },
    );
  }

  void _handleAdd() {
    showSheet(
      context: context,
      props: const SheetProps(
        isScrollControlled: true,
        materialPreview: useR51,
        backgroundColor: Colors.transparent,
        maxWidth: double.maxFinite,
      ),
      builder: (context) {
        return ProfileIdProvider(
          profileId: widget.profileId,
          child: ProviderScope(
            overrides: [
              proxyGroupProvider.overrideWithBuild(
                (_, _) => const ProxyGroup(
                  id: -1,
                  name: '',
                  type: GroupType.Selector,
                ),
              ),
            ],
            child: const AddOrEditProxyGroupNestedSheet(),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final proxyGroups = ref
        .watch(
          customOverwriteDateProvider(
            widget.profileId,
          ).select((state) => VM(state.proxyGroups)),
        )
        .a;
    return CommonScaffold(
      backgroundColor: widget.renewal
          ? SurgeTheme.of(context).background
          : null,
      title: appLocalizations.proxyGroup,
      appBarActions: [
        SlAppBarIconAction(
          icon: SurgeIcons.add,
          tooltip: appLocalizations.add,
          onPressed: _handleAdd,
        ),
      ],
      body: widget.renewal && proxyGroups.isEmpty
          ? overwriteEmpty(
              appLocalizations.proxyGroupEmpty,
              icon: SurgeIcons.proxyGroup,
            )
          : proxyGroups.isEmpty
          ? NullStatus(emptyIcon: SurgeIcons.proxyGroup, label: appLocalizations.proxyGroupEmpty)
          : CommonScrollBar(
              controller: _scrollController,
              child: ReorderableListView.builder(
                scrollController: _scrollController,
                buildDefaultDragHandles: false,
                padding: const EdgeInsets.symmetric(
                  vertical: 12,
                ).copyWith(bottom: 24),
                itemBuilder: (context, index) {
                  final proxyGroup = proxyGroups[index];
                  return _ProxyGroupItem(
                    key: ValueKey(proxyGroup.id),
                    profileId: widget.profileId,
                    proxyGroup: proxyGroup,
                    total: proxyGroups.length,
                    renewal: widget.renewal,
                    index: index,
                    onPressed: () {
                      _handleEditProxyGroup(context, proxyGroup, index);
                    },
                  );
                },
                proxyDecorator: (child, index, animation) {
                  final proxyGroup = proxyGroups[index];
                  return commonProxyDecorator(
                    _ProxyGroupItem(
                      key: ValueKey(proxyGroup.id),
                      profileId: widget.profileId,
                      proxyGroup: proxyGroup,
                      total: proxyGroups.length,
                      renewal: widget.renewal,
                      index: index,
                      onPressed: () {
                        _handleEditProxyGroup(context, proxyGroup, index);
                      },
                    ),
                    index,
                    animation,
                  );
                },
                itemCount: proxyGroups.length,
                itemExtent: widget.renewal
                    ? null
                    : globalState.measure.bodyLargeHeight +
                          globalState.measure.bodyMediumHeight +
                          16,
                onReorderItem: (oldIndex, newIndex) {
                  _handleReorder(oldIndex, newIndex);
                },
              ),
            ),
    );
  }
}

class _ProxyGroupItem extends ConsumerWidget {
  final int profileId;
  final ProxyGroup proxyGroup;
  final bool renewal;
  final int index;
  final int total;
  final VoidCallback onPressed;

  const _ProxyGroupItem({
    super.key,
    required this.profileId,
    required this.proxyGroup,
    required this.renewal,
    required this.index,
    required this.total,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final isValid = ref.watch(
      customOverwriteGroupIsValidProvider(profileId, proxyGroup),
    );
    if (renewal) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: OverwriteRow(
          index: index,
          count: total,
          name: proxyGroup.name,
          kind: [
            proxyGroup.type.name,
            if (proxyGroup.hidden == true)
              overwriteCopy(context, '已隐藏', 'Hidden'),
          ].join(' · '),
          icon: SizedBox.square(
            dimension: 26,
            child: IconTheme.merge(
              data: const IconThemeData(size: 26),
              child: CommonTargetIcon(src: proxyGroup.icon ?? ''),
            ),
          ),
          warning: isValid ? null : appLocalizations.proxyGroupDetectedAbnormal,
          onTap: onPressed,
          trailing: ReorderableDelayedDragStartListener(
            index: index,
            child: Container(
              width: 46,
              height: 48,
              color: Colors.transparent,
              alignment: Alignment.center,
              child: SlIcon(
                SurgeIcons.reorderGrip,
                size: 20,
                color: SurgeTheme.of(context).textSecondary,
              ),
            ),
          ),
        ),
      );
    }
    final position = ItemPosition.get(index, total);
    return ItemPositionProvider(
      position: position,
      child: Consumer(
        builder: (_, ref, _) {
          return OverwriteListItem(
            invalid: !isValid,
            onPressed: onPressed,
            leading: SizedBox.square(
              dimension: 28,
              child: IconTheme.merge(
                data: const IconThemeData(size: 28),
                child: CommonTargetIcon(src: proxyGroup.icon ?? ''),
              ),
            ),
            title: TooltipText(
              text: Text(
                proxyGroup.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            subtitle: Text(proxyGroup.type.name),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (!isValid)
                  InfoMessageButton(
                    message: appLocalizations.proxyGroupDetectedAbnormal,
                  ),
                ReorderableDelayedDragStartListener(
                  index: index,
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    color: Colors.transparent,
                    child: const SlIcon(SurgeIcons.dragHandle),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

bool _handleSaveProxyGroup(BuildContext context, WidgetRef ref) {
  final appLocalizations = context.appLocalizations;
  final proxyGroup = ref.read(proxyGroupProvider);
  final profileId = ProfileIdProvider.of(context)!.profileId;
  final ready = ref.read(proxyGroupsProvider(profileId)).hasValue &&
      ref.read(clashConfigProvider(profileId)).hasValue;
  final problem = !ready
      ? appLocalizations.notReady
      : switch (checkGroupDraft(
          proxyGroup,
          ref.read(customOverwriteDateProvider(profileId)),
        )) {
          GroupIssue.empty => appLocalizations.proxyGroupNameEmpty,
          GroupIssue.duplicate => appLocalizations.proxyGroupNameDuplicate,
          GroupIssue.missingMember => overwriteCopy(
            context, '组内有失效节点或代理组，请重新选择', 'Select valid group members.'),
          GroupIssue.missingProvider => overwriteCopy(
            context, '代理提供者已失效，请重新选择', 'Select valid proxy providers.'),
          GroupIssue.cycle => overwriteCopy(
            context, '代理组存在循环引用，请检查组内节点', 'Group cycle. Check the group members.'),
          null => null,
        };
  if (problem != null) {
    globalState.showMessage(
      message: TextSpan(text: problem),
      cancelable: false,
    );
    return false;
  }
  final ProxyGroup newProxyGroup;
  if (proxyGroup.id == -1) {
    newProxyGroup = proxyGroup.copyWith(id: snowflake.id);
  } else {
    newProxyGroup = proxyGroup;
  }
  final isRepeat = ref
      .read(proxyGroupsProvider(profileId).notifier)
      .put(newProxyGroup);
  if (isRepeat == false) {
    globalState.showMessage(
      message: TextSpan(text: appLocalizations.proxyGroupNameDuplicate),
      cancelable: false,
    );
    return false;
  } else {
    return true;
  }
}

class AddOrEditProxyGroupNestedSheet extends ConsumerStatefulWidget {
  const AddOrEditProxyGroupNestedSheet({super.key, this.renewal = useR51});
  final bool renewal;

  @override
  ConsumerState<AddOrEditProxyGroupNestedSheet> createState() =>
      _AddOrEditProxyGroupNestedSheetState();
}

class _AddOrEditProxyGroupNestedSheetState
    extends ConsumerState<AddOrEditProxyGroupNestedSheet> {
  final GlobalKey<NavigatorState> _nestedNavigatorKey = GlobalKey();
  late final ProxyGroup _originProxyGroup;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _originProxyGroup = ref.read(proxyGroupProvider);
    });
  }

  Future<void> _handleClose() async {
    final state = _nestedNavigatorKey.currentState;
    if (state != null && state.canPop()) {
      final res = await globalState.showMessage(
        message: TextSpan(text: currentAppLocalizations.confirmExitWindow),
      );
      if (res != true) {
        return;
      }
    }
    if (context.mounted) {
      _handleExit();
    }
  }

  Future<void> _handleExit() async {
    final proxyGroup = ref.read(proxyGroupProvider);
    if (_originProxyGroup == proxyGroup) {
      Navigator.of(context).pop();
      return;
    }
    final res = await globalState.showMessage(
      cancelText: overwriteCopy(context, '放弃修改', 'Discard'),
      message: TextSpan(text: currentAppLocalizations.dataChangedSave),
    );
    if (!mounted || res == null) return;
    if (!res) {
      Navigator.of(context).pop();
      return;
    }
    if (_handleSaveProxyGroup(context, ref)) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _handlePop() async {
    final state = _nestedNavigatorKey.currentState;
    if (state != null && state.canPop()) {
      state.pop();
    } else {
      _handleExit();
    }
  }

  @override
  Widget build(BuildContext context) {
    final nestedNavigator = Navigator(
      key: _nestedNavigatorKey,
      onGenerateInitialRoutes: (navigator, initialRoute) {
        return [
          PagedSheetRoute(
            builder: (context) {
              return const _EditProxyGroupView();
            },
          ),
        ];
      },
    );
    final sheetProvider = SheetProvider.of(context);
    final glass = widget.renewal && sheetProvider?.type == SheetType.bottomSheet;
    final fillColor = sheetProvider?.type == SheetType.bottomSheet
        ? context.colorScheme.surfaceContainerLow
        : context.colorScheme.surface;
    return CommonPopScope(
      onPop: (_) async {
        _handlePop();
        return false;
      },
      child: sheetProvider!.copyWith(
        nestedNavigatorPop: ([data]) {
          Navigator.of(context).pop(data);
        },
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                onTap: () async {
                  _handleClose();
                },
              ),
            ),
            SizedBox(
              width: sheetProvider.type == SheetType.sideSheet ? 400 : null,
              child: SheetViewport(
                child: PagedSheetRouteTheme(
                  data: const PagedSheetRouteThemeData(
                    transitionsBuilder: fadeAndSlideTransition,
                    transitionDuration: SurgeMotion.container,
                  ),
                  child: PagedSheet(
                    decoration: glass ? overwriteDecoration(fillColor) : MaterialSheetDecoration(
                      size: SheetSize.stretch,
                      color: fillColor,
                      borderRadius: sheetProvider.type == SheetType.bottomSheet
                          ? const BorderRadius.vertical(
                              top: Radius.circular(28),
                            )
                          : BorderRadius.zero,
                      clipBehavior: Clip.antiAlias,
                    ),
                    navigator: glass
                        ? OverwriteGlass(close: _handleClose, child: nestedNavigator)
                        : nestedNavigator,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EditProxyGroupView extends ConsumerStatefulWidget {
  const _EditProxyGroupView();

  @override
  ConsumerState createState() => _EditProxyGroupViewState();
}

class _EditProxyGroupViewState extends ConsumerState<_EditProxyGroupView> {
  Future<void> _showTypeOptions(GroupType type) async {
    final value = await globalState.showCommonDialog<GroupType>(
      child: OptionsDialog<GroupType>(
        title: context.appLocalizations.proxyType,
        options: GroupType.values,
        textBuilder: (item) => item.name,
        value: type,
      ),
    );
    if (value == null) {
      return;
    }
    ref
        .read(proxyGroupProvider.notifier)
        .update((state) => state.copyWith(type: value));
  }

  Future<void> _showIconEdit(String? icon) async {
    final value = await Navigator.of(
      context,
    ).push<String>(PagedSheetRoute(builder: (context) => IconEditView(icon)));
    if (value == null) {
      return;
    }
    ref
        .read(proxyGroupProvider.notifier)
        .update((state) => state.copyWith(icon: value));
  }

  Widget _buildItem({
    required Widget title,
    Widget? trailing,
    final VoidCallback? onPressed,
    bool invalid = false,
  }) {
    return OverwriteListItem(
      invalid: invalid,
      onPressed: onPressed,
      title: title,
      trailing: trailing,
    );
  }

  void _handleToProxiesView() {
    Navigator.of(
      context,
    ).push(PagedSheetRoute(builder: (context) => const EditProxiesView()));
  }

  void _handleToProvidersView() {
    Navigator.of(context).push(
      PagedSheetRoute(builder: (context) => const EditProxyProvidersView()),
    );
  }

  Widget _buildProvidersItem(bool includeAllProviders, List<String> use) {
    final appLocalizations = context.appLocalizations;
    final profileId = ProfileIdProvider.of(context)!.profileId;
    return Consumer(
      builder: (_, ref, _) {
        final invalid = !ref.watch(
          customOverwriteUseIsValidProvider(profileId, use),
        );
        return _buildItem(
          invalid: invalid,
          title: Text(appLocalizations.selectProxyProviders),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 2,
            children: [
              invalid
                  ? InfoMessageButton(
                      message: appLocalizations.proxyProviderDetectedAbnormal,
                    )
                  : (!includeAllProviders
                        ? _NumberCard(number: use.length)
                        : const _CheckIcon()),
              const SlIcon(SurgeIcons.forward),
            ],
          ),
          onPressed: _handleToProvidersView,
        );
      },
    );
  }

  Widget _buildFilterItem(String? filter) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.proxyFilter),
      trailing: SurgeInlineTextFormField(
        initialValue: filter,
        onChanged: (value) {
          ref
              .read(proxyGroupProvider.notifier)
              .update((state) => state.copyWith(filter: value));
        },
        hintText: appLocalizations.optional,
      ),
    );
  }

  Widget _buildMaxFailedTimesItem(int? maxFailedTimes) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.maxFailedTimes),
      trailing: SurgeInlineTextFormField(
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        initialValue: maxFailedTimes?.toString(),
        onChanged: (value) {
          ref
              .read(proxyGroupProvider.notifier)
              .update(
                (state) => state.copyWith(maxFailedTimes: int.tryParse(value)),
              );
        },
        hintText: appLocalizations.optional,
      ),
    );
  }

  Widget _buildUrlItem(String? url) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.testUrl),
      trailing: SurgeInlineTextFormField(
        keyboardType: TextInputType.url,
        initialValue: url,
        onChanged: (value) {
          ref
              .read(proxyGroupProvider.notifier)
              .update((state) => state.copyWith(url: value));
        },
        hintText: appLocalizations.optional,
      ),
    );
  }

  Widget _buildIntervalItem(int? interval) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.testInterval),
      trailing: SurgeInlineTextFormField(
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        initialValue: interval?.toString(),
        onChanged: (value) {
          ref
              .read(proxyGroupProvider.notifier)
              .update((state) => state.copyWith(interval: int.tryParse(value)));
        },
        hintText: appLocalizations.optional,
      ),
    );
  }

  Widget _buildExcludeFilterItem(String? excludeFilter) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.excludeProxyFilter),
      trailing: SurgeInlineTextFormField(
        initialValue: excludeFilter,
        onChanged: (value) {
          ref
              .read(proxyGroupProvider.notifier)
              .update((state) => state.copyWith(excludeFilter: value));
        },
        hintText: appLocalizations.optional,
      ),
    );
  }

  Widget _buildExcludeTypeItem(String? type) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.excludeType),
      trailing: SurgeInlineTextFormField(
        initialValue: type,
        onChanged: (value) {
          ref
              .read(proxyGroupProvider.notifier)
              .update((state) => state.copyWith(excludeType: value));
        },
        hintText: appLocalizations.optional,
      ),
    );
  }

  Widget _buildExpectedStatusItem(String? expectedStatus) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.expectedStatus),
      trailing: SurgeInlineTextFormField(
        initialValue: expectedStatus,
        onChanged: (value) {
          ref
              .read(proxyGroupProvider.notifier)
              .update((state) => state.copyWith(expectedStatus: value));
        },
        hintText: appLocalizations.optional,
      ),
    );
  }

  Widget _buildProxiesItem(bool includeAllProxies, List<String> proxies) {
    final appLocalizations = context.appLocalizations;
    final profileId = ProfileIdProvider.of(context)!.profileId;
    return Consumer(
      builder: (_, ref, _) {
        final invalid = !ref.watch(
          customOverwriteProxiesIsValidProvider(profileId, proxies),
        );
        return _buildItem(
          invalid: invalid,
          title: Text(appLocalizations.selectProxies),
          trailing: Row(
            spacing: 2,
            mainAxisSize: MainAxisSize.min,
            children: [
              invalid
                  ? InfoMessageButton(
                      message: appLocalizations.proxyDetectedAbnormal,
                    )
                  : (!includeAllProxies
                        ? _NumberCard(number: proxies.length)
                        : const _CheckIcon()),
              const SlIcon(SurgeIcons.forward),
            ],
          ),
          onPressed: _handleToProxiesView,
        );
      },
    );
  }

  Widget _direction(Widget value, IconData icon) {
    if (!OverwriteGlass.active(context)) return value;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: value),
        const SizedBox(width: 6),
        SlIcon(icon),
      ],
    );
  }

  Widget _buildTypeItem(GroupType type) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.proxyType),
      onPressed: () {
        _showTypeOptions(type);
      },
      trailing: _direction(Text(type.name), SurgeIcons.expand),
    );
  }

  Widget _buildIconItem(String? icon) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.icon),
      onPressed: () {
        _showIconEdit(icon);
      },
      trailing: _direction(
        TooltipText(
          text: Text(
            icon?.value ?? appLocalizations.optional,
            maxLines: 1,
            style: context.textTheme.bodyLarge?.copyWith(
              color: icon == null ? context.colorScheme.onSurfaceVariant : null,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        SurgeIcons.forward,
      ),
    );
  }

  Widget _buildNameItem(String name) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.name),
      trailing: SurgeInlineTextFormField(
        initialValue: name,
        keyboardType: TextInputType.name,
        onChanged: (value) {
          ref
              .read(proxyGroupProvider.notifier)
              .update((state) => state.copyWith(name: value));
        },
        onFieldSubmitted: (_) {
          _handleSave();
        },
        hintText: appLocalizations.inputProxyGroupName,
      ),
    );
  }

  Widget _buildHiddenItem(bool? hidden) {
    final appLocalizations = context.appLocalizations;
    void handleChangeHidden() {
      ref
          .read(proxyGroupProvider.notifier)
          .update((state) => state.copyWith(hidden: !(hidden ?? false)));
    }

    return _buildItem(
      title: Text(appLocalizations.hideFromList),
      onPressed: handleChangeHidden,
      trailing: Switch(
        value: hidden ?? false,
        onChanged: (_) {
          handleChangeHidden();
        },
      ),
    );
  }

  Widget _buildLazyItem(bool? lazy) {
    final appLocalizations = context.appLocalizations;
    void handleChangeLazy() {
      ref
          .read(proxyGroupProvider.notifier)
          .update((state) => state.copyWith(lazy: !(lazy ?? false)));
    }

    return _buildItem(
      title: Text(appLocalizations.testWhenUsed),
      onPressed: handleChangeLazy,
      trailing: Switch(
        value: lazy ?? false,
        onChanged: (_) {
          handleChangeLazy();
        },
      ),
    );
  }

  Widget _buildDisableUDPItem(bool? disableUDP) {
    final appLocalizations = context.appLocalizations;
    void handleChangeDisableUDP() {
      ref
          .read(proxyGroupProvider.notifier)
          .update(
            (state) => state.copyWith(disableUDP: !(disableUDP ?? false)),
          );
    }

    return _buildItem(
      title: Text(appLocalizations.disableUDP),
      onPressed: handleChangeDisableUDP,
      trailing: Switch(
        value: disableUDP ?? false,
        onChanged: (_) {
          handleChangeDisableUDP();
        },
      ),
    );
  }

  Future<void> _handleDelete(int profileId, int groupId) async {
    final res = await globalState.showMessage(
      danger: true,
      confirmText: useR51 ? context.appLocalizations.delete : null,
      message: TextSpan(text: context.appLocalizations.confirmDeleteProxyGroup),
    );
    if (res == true && mounted) {
      // A rename in this sheet is still a draft. Never delete by that name.
      final groups = ref.read(proxyGroupsProvider(profileId)).asData?.value;
      final rules = ref.read(profileCustomRulesProvider(profileId)).asData?.value;
      final saved = groups?.where((item) => item.id == groupId).firstOrNull;
      if (saved == null || groups == null || rules == null) {
        globalState.showNotifier(context.appLocalizations.notReady);
        return;
      }
      if (groupInUse(saved, groups, rules)) {
        globalState.showMessage(
          cancelable: false,
          message: TextSpan(text: overwriteCopy(
            context,
            '其他代理组或规则仍在使用此组，请先移除引用',
            'Remove references from other groups and rules before deleting this group.',
          )),
        );
        return;
      }
      ref.read(proxyGroupsProvider(profileId).notifier).del(saved.name);
      context.safeNestedPop();
    }
  }

  Future<void> _handleSave() async {
    if (_handleSaveProxyGroup(context, ref)) {
      context.safeNestedPop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final isBottomSheet =
        SheetProvider.of(context)?.type == SheetType.bottomSheet;
    final profileId = ProfileIdProvider.of(context)!.profileId;
    final proxyGroup = ref.watch(proxyGroupProvider);
    final height = isBottomSheet
        ? globalState.container.read(viewSizeProvider).height * 0.65
        : double.maxFinite;
    return AdaptiveSheetScaffold(
      nestedGlassClose: OverwriteGlass.of(context)?.close,
      materialPreview: OverwriteGlass.active(context),
      sheetTransparentToolBar: !OverwriteGlass.active(context),
      appBarActions: [
        SlAppBarIconAction(
          icon: SurgeIcons.confirm,
          tooltip: appLocalizations.confirm,
          onPressed: _handleSave,
        ),
      ],
      body: SizedBox(
        height: height,
        child: ListView(
          padding: const EdgeInsets.symmetric(
            horizontal: 16,
          ).copyWith(bottom: 20, top: OverwriteGlass.top(context, context.sheetTopPadding)),
          children: [
            overwriteSection(context,
              title: appLocalizations.general,
              items: [
                _buildNameItem(proxyGroup.name),
                _buildTypeItem(proxyGroup.type),
                _buildIconItem(proxyGroup.icon),
                _buildHiddenItem(proxyGroup.hidden),
                _buildDisableUDPItem(proxyGroup.disableUDP),
              ],
            ),
            overwriteSection(context,
              title: appLocalizations.proxies,
              items: [
                _buildProxiesItem(
                  proxyGroup.includeAllProxies ?? false,
                  proxyGroup.proxies ?? [],
                ),
                _buildProvidersItem(
                  proxyGroup.includeAllProviders ?? false,
                  proxyGroup.use ?? [],
                ),
                _buildFilterItem(proxyGroup.filter),
                _buildExcludeFilterItem(proxyGroup.excludeFilter),
                _buildExcludeTypeItem(proxyGroup.excludeType),
                _buildExpectedStatusItem(proxyGroup.expectedStatus),
              ],
            ),
            overwriteSection(context,
              title: appLocalizations.other,
              items: [
                _buildUrlItem(proxyGroup.url),
                _buildMaxFailedTimesItem(proxyGroup.maxFailedTimes),
                _buildLazyItem(proxyGroup.lazy),
                _buildIntervalItem(proxyGroup.interval),
              ],
            ),
            overwriteSection(context,
              title: appLocalizations.action,
              items: [
                if (proxyGroup.id != -1)
                  _buildItem(
                    title: Text(
                      appLocalizations.delete,
                      style: context.textTheme.bodyLarge?.copyWith(
                        color: context.colorScheme.error,
                      ),
                    ),
                    onPressed: () {
                      _handleDelete(profileId, proxyGroup.id);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
      title: proxyGroup.id == -1
          ? appLocalizations.addProxyGroup
          : appLocalizations.editProxyGroup,
    );
  }
}

class _CheckIcon extends StatelessWidget {
  const _CheckIcon();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(6),
      child: SlIcon(
        SurgeIcons.successOutline,
        size: 20,
        color: Colors.greenAccent.harmonizeWith(context.colorScheme.primary),
      ),
    );
  }
}

class _NumberCard extends StatelessWidget {
  final int number;

  const _NumberCard({required this.number});

  @override
  Widget build(BuildContext context) {
    return OverwriteCountPill(value: number);
  }
}
