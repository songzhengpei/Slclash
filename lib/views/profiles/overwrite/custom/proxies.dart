import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart' hide FileInfo;
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'glass.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smooth_sheets/smooth_sheets.dart';

import 'widgets.dart';

part 'add_proxies.dart';

class EditProxiesView extends ConsumerStatefulWidget {
  const EditProxiesView({super.key});

  @override
  ConsumerState<EditProxiesView> createState() => _EditProxiesViewState();
}

class _EditProxiesViewState extends ConsumerState<EditProxiesView>
    with UniqueKeyStateMixin {
  late final ProviderContainer _container;
  final Set<String> _pendingRemovals = {};

  @override
  void initState() {
    super.initState();
    _container = ProviderScope.containerOf(context, listen: false);
    ref.listenManual(itemsProvider(key), (prev, next) {
      if (!const SetEquality().equals(prev, next)) {
        _handleRealRemove();
      }
    });
  }

  void _handleToAddProxiesView() {
    Navigator.of(
      context,
    ).push(PagedSheetRoute(builder: (context) => const AddProxiesView()));
  }

  void _handleRemove(String proxyName) {
    _pendingRemovals.add(proxyName);
    ref.read(itemsProvider(key).notifier).update((state) {
      final newSet = Set.from(state);
      newSet.add(proxyName);
      return newSet;
    });
  }

  void _applyRemovals(Set<String> items) {
    if (items.isEmpty || !_container.exists(proxyGroupProvider)) return;
    _container.read(proxyGroupProvider.notifier).update((state) {
      final newProxies = List<String>.from(state.proxies ?? []);
      newProxies.removeWhere(items.contains);
      return state.copyWith(proxies: newProxies);
    });
  }

  void _flushRemovals() {
    final pending = Set<String>.from(_pendingRemovals);
    _pendingRemovals.clear();
    _applyRemovals(pending);
    if (!mounted) return;
    ref.read(itemsProvider(key).notifier).update((_) => <dynamic>{});
  }

  void _handleRealRemove() {
    debouncer.call('${key}_handleRealRemove', () {
      _flushRemovals();
    }, duration: SurgeMotion.container);
  }

  @override
  void dispose() {
    debouncer.cancel('${key}_handleRealRemove');
    final remaining = Set<String>.from(_pendingRemovals);
    _pendingRemovals.clear();
    if (remaining.isNotEmpty) {
      Future.microtask(() => _applyRemovals(remaining));
    }
    super.dispose();
  }

  Widget _buildItem({
    required String proxyName,
    required String? proxyType,
    required int index,
    required int length,
    required ItemPosition position,
    required bool dismiss,
  }) {
    return ExternalDismissible(
      dismiss: dismiss,
      key: ValueKey(proxyName),
      onDismissed: _handleRealRemove,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: ItemPositionProvider(
          position: position,
          child: Consumer(
            builder: (_, ref, _) {
              final profileId = ProfileIdProvider.of(context)!.profileId;
              final isValid = ref.watch(
                customOverwriteTargetIsValidProvider(profileId, proxyName),
              );
              return OverwriteListItem(
                invalid: !isValid,
                title: TooltipText(
                  text: Text(
                    proxyName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                subtitle: proxyType != null
                    ? Text(proxyType)
                    : (RuleTarget.baseTargets.contains(proxyName)
                          ? Text(proxyName.toLowerCase())
                          : null),
                leading: OverwriteIconButton(
                  icon: SurgeIcons.remove,
                  onPressed: () {
                    _handleRemove(proxyName);
                  },
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!isValid)
                      InfoMessageButton(
                        message: context.appLocalizations.invalidProxy(
                          proxyName,
                        ),
                      ),
                    ReorderableDelayedDragStartListener(
                      index: index,
                      child: Container(
                        color: Colors.transparent,
                        padding: const EdgeInsets.all(8),
                        child: SlIcon(
                          OverwriteGlass.active(context)
                              ? SurgeIcons.reorderGrip
                              : SurgeIcons.dragHandle,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  void _handleReorder(int oldIndex, int newIndex) {
    ref.read(proxyGroupProvider.notifier).update((state) {
      final nextItems = List<String>.from(state.proxies ?? []);
      final item = nextItems.removeAt(oldIndex);
      nextItems.insert(newIndex, item);
      return state.copyWith(proxies: nextItems);
    });
  }

  void _handleChangeIncludeAllProxies() {
    ref
        .read(proxyGroupProvider.notifier)
        .update(
          (state) => state.copyWith(
            includeAllProxies: !(state.includeAllProxies ?? false),
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final surge = SurgeTheme.of(context);
    final profileId = ProfileIdProvider.of(context)!.profileId;
    final vm2 = ref.watch(
      proxyGroupProvider.select(
        (state) => VM2(state.includeAllProxies ?? false, state.proxies ?? []),
      ),
    );
    final dismissItems = ref.watch(itemsProvider(key));
    final includeAllProxies = vm2.a;
    final proxyNames = vm2.b;
    final proxyTypeMap =
        ref.watch(
          clashConfigProvider(
            profileId,
          ).select((state) => state.value?.proxyTypeMap),
        ) ??
        {};
    final isBottomSheet =
        SheetProvider.of(context)?.type == SheetType.bottomSheet;
    final height = isBottomSheet
        ? globalState.container.read(viewSizeProvider).height * 0.85
        : double.maxFinite;
    return SizedBox(
      height: height,
      child: AdaptiveSheetScaffold(
        nestedGlassClose: OverwriteGlass.of(context)?.close,
        materialPreview: OverwriteGlass.active(context),
        title: appLocalizations.editProxy,
        sheetTransparentToolBar: !OverwriteGlass.active(context),
        appBarActions: const [],
        body: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: SizedBox(
                height:
                    OverwriteGlass.top(context, context.sheetTopPadding) + 8,
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: SurgeActionCard(
                  variant: SurgeActionCardVariant.filled,
                  borderRadius: surge.radii.list,
                  child: ListItem.switchItem(
                    minTileHeight: 54,
                    title: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(appLocalizations.includeAllProxies),
                        ),
                        OverwriteIconButton(
                          icon: SurgeIcons.info,
                          onPressed: () => globalState.showMessage(
                            title: appLocalizations.tip,
                            message: TextSpan(
                              text: appLocalizations.includeAllProxiesTip,
                            ),
                            cancelable: false,
                          ),
                        ),
                      ],
                    ),
                    delegate: SwitchDelegate(
                      value: includeAllProxies,
                      onChanged: (_) {
                        _handleChangeIncludeAllProxies();
                      },
                    ),
                  ),
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 8)),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: InfoHeader(
                  info: Info(label: appLocalizations.proxies),
                  actions: [
                    SurgeAddButton(
                      onPressed: _handleToAddProxiesView,
                      label: appLocalizations.add,
                    ),
                  ],
                ),
              ),
            ),
            if (proxyNames.isNotEmpty)
              SliverReorderableList(
                itemBuilder: (_, index) {
                  final proxyName = proxyNames[index];
                  final position = ItemPosition.calculateVisualPosition(
                    index,
                    proxyNames,
                    dismissItems,
                  );
                  return _buildItem(
                    position: position,
                    dismiss: dismissItems.contains(proxyName),
                    proxyName: proxyName,
                    proxyType: proxyTypeMap[proxyName],
                    index: index,
                    length: proxyNames.length,
                  );
                },
                itemCount: proxyNames.length,
                proxyDecorator: (child, index, animation) {
                  final proxyName = proxyNames[index];
                  final position = ItemPosition.calculateVisualPosition(
                    index,
                    proxyNames,
                    dismissItems,
                  );
                  return commonProxyDecorator(
                    _buildItem(
                      position: position,
                      dismiss: dismissItems.contains(proxyName),
                      proxyName: proxyName,
                      proxyType: proxyTypeMap[proxyName],
                      index: index,
                      length: proxyNames.length,
                    ),
                    index,
                    animation,
                  );
                },
                onReorderItem: (int oldIndex, int newIndex) {
                  _handleReorder(oldIndex, newIndex);
                },
              )
            else
              SliverFillRemaining(
                child: NullStatus(
                  compact: true,
                  emptyIcon: SurgeIcons.network,
                  label: appLocalizations.proxiesEmpty,
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 16)),
          ],
        ),
      ),
    );
  }
}
