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

part 'add_proxy_providers.dart';

class EditProxyProvidersView extends ConsumerStatefulWidget {
  const EditProxyProvidersView({super.key});

  @override
  ConsumerState<EditProxyProvidersView> createState() =>
      _EditProxyProvidersViewState();
}

class _EditProxyProvidersViewState extends ConsumerState<EditProxyProvidersView>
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

  void _handleToAddProxyProvidersView() {
    Navigator.of(context).push(
      PagedSheetRoute(builder: (context) => const _AddProxyProvidersView()),
    );
  }

  void _handleRemove(String providerName) {
    _pendingRemovals.add(providerName);
    ref.read(itemsProvider(key).notifier).update((state) {
      final newSet = Set.from(state);
      newSet.add(providerName);
      return newSet;
    });
  }

  void _applyRemovals(Set<String> items) {
    if (items.isEmpty || !_container.exists(proxyGroupProvider)) return;
    _container.read(proxyGroupProvider.notifier).update((state) {
      final newProxyProviders = List<String>.from(state.use ?? []);
      newProxyProviders.removeWhere(items.contains);
      return state.copyWith(use: newProxyProviders);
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
    required String providerName,
    required int index,
    required int length,
    required ItemPosition position,
    required bool dismiss,
  }) {
    return ExternalDismissible(
      dismiss: dismiss,
      key: ValueKey(providerName),
      onDismissed: _handleRealRemove,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: ItemPositionProvider(
          position: position,
          child: Consumer(
            builder: (_, ref, _) {
              final profileId = ProfileIdProvider.of(context)!.profileId;
              final isValid = ref.watch(
                customOverwriteProxyProviderIsValidProvider(
                  profileId,
                  providerName,
                ),
              );
              return OverwriteListItem(
                invalid: !isValid,
                title: TooltipText(
                  text: Text(
                    providerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                leading: OverwriteIconButton(
                  icon: SurgeIcons.remove,
                  onPressed: () {
                    _handleRemove(providerName);
                  },
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!isValid)
                      InfoMessageButton(
                        message: context.appLocalizations.invalidProxyProvider(
                          providerName,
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
      final nextItems = List<String>.from(state.use ?? []);
      final item = nextItems.removeAt(oldIndex);
      nextItems.insert(newIndex, item);
      return state.copyWith(use: nextItems);
    });
  }

  void _handleChangeIncludeAllProxyProviders() {
    ref
        .read(proxyGroupProvider.notifier)
        .update(
          (state) => state.copyWith(
            includeAllProviders: !(state.includeAllProviders ?? false),
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final surge = SurgeTheme.of(context);
    final vm2 = ref.watch(
      proxyGroupProvider.select(
        (state) => VM2(state.includeAllProviders ?? false, state.use ?? []),
      ),
    );
    final dismissItems = ref.watch(itemsProvider(key));
    final includeAllProxyProviders = vm2.a;
    final proxyProviderNames = vm2.b;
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
        title: OverwriteGlass.active(context)
            ? (Localizations.localeOf(context).languageCode == 'zh'
                  ? '编辑代理集'
                  : 'Edit proxy providers')
            : appLocalizations.editProxy,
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
                          child: Text(
                            appLocalizations.includeAllProxyProviders,
                          ),
                        ),
                        OverwriteIconButton(
                          icon: SurgeIcons.info,
                          onPressed: () => globalState.showMessage(
                            title: appLocalizations.tip,
                            message: TextSpan(
                              text:
                                  appLocalizations.includeAllProxyProvidersTip,
                            ),
                            cancelable: false,
                          ),
                        ),
                      ],
                    ),
                    delegate: SwitchDelegate(
                      value: includeAllProxyProviders,
                      onChanged: (_) {
                        _handleChangeIncludeAllProxyProviders();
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
                  info: Info(label: appLocalizations.proxyProviders),
                  actions: [
                    SurgeAddButton(
                      onPressed: _handleToAddProxyProvidersView,
                      label: appLocalizations.add,
                    ),
                  ],
                ),
              ),
            ),
            if (proxyProviderNames.isNotEmpty)
              SliverReorderableList(
                itemBuilder: (_, index) {
                  final providerName = proxyProviderNames[index];
                  final position = ItemPosition.calculateVisualPosition(
                    index,
                    proxyProviderNames,
                    dismissItems,
                  );
                  return _buildItem(
                    position: position,
                    dismiss: dismissItems.contains(providerName),
                    providerName: providerName,
                    index: index,
                    length: proxyProviderNames.length,
                  );
                },
                itemCount: proxyProviderNames.length,
                proxyDecorator: (child, index, animation) {
                  final providerName = proxyProviderNames[index];
                  final position = ItemPosition.calculateVisualPosition(
                    index,
                    proxyProviderNames,
                    dismissItems,
                  );
                  return commonProxyDecorator(
                    _buildItem(
                      position: position,
                      dismiss: dismissItems.contains(providerName),
                      providerName: providerName,
                      index: index,
                      length: proxyProviderNames.length,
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
                hasScrollBody: false,
                child: NullStatus(
                  compact: true,
                  emptyIcon: SurgeIcons.resources,
                  label: appLocalizations.proxyProvidersEmpty,
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 16)),
          ],
        ),
      ),
    );
  }
}
