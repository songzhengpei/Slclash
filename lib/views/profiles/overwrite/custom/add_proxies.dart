part of 'proxies.dart';

class AddProxiesView extends ConsumerStatefulWidget {
  const AddProxiesView({super.key});

  @override
  ConsumerState<AddProxiesView> createState() => _AddProxiesViewState();
}

class _AddProxiesViewState extends ConsumerState<AddProxiesView>
    with UniqueKeyStateMixin {
  @override
  void initState() {
    super.initState();
    ref.listenManual(itemsProvider('${key}_groups'), (prev, next) {
      if (!const SetEquality().equals(prev, next)) {
        _handleRealAdd('groups');
      }
    });
    ref.listenManual(itemsProvider('${key}_proxies'), (prev, next) {
      if (!const SetEquality().equals(prev, next)) {
        _handleRealAdd('proxies');
      }
    });
    ref.listenManual(itemsProvider('${key}_targets'), (prev, next) {
      if (!const SetEquality().equals(prev, next)) {
        _handleRealAdd('targets');
      }
    });
  }

  void _handleAdd(String name, String scene) {
    final realKey = '${key}_$scene';
    ref.read(itemsProvider(realKey).notifier).update((state) {
      final newSet = Set.from(state);
      newSet.add(name);
      return newSet;
    });
  }

  void _handleRealAdd(String scene) {
    debouncer.call('_AddProxiesViewState_handleRealAdd_$scene', () {
      if (!ref.context.mounted) {
        return;
      }
      final realKey = '${key}_$scene';
      final dismissItems = ref.read(itemsProvider(realKey));
      ref.read(proxyGroupProvider.notifier).update((state) {
        return state.copyWith(
          proxies: [...state.proxies ?? [], ...dismissItems],
        );
      });
      ref.read(itemsProvider(realKey).notifier).update((state) => <dynamic>{});
    }, duration: SurgeMotion.reveal);
  }

  Widget _buildItem({
    required String title,
    required String subtitle,
    required ItemPosition position,
    required bool dismiss,
    required VoidCallback onAdd,
  }) {
    return ExternalDismissible(
      effect: ExternalDismissibleEffect.resize,
      key: ValueKey(title),
      dismiss: dismiss,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: ItemPositionProvider(
          position: position,
          child: OverwriteListItem(
            title: TooltipText(
              text: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            subtitle: Text(subtitle),
            trailing: OverwriteIconButton(
              icon: SurgeIcons.add,
              onPressed: onAdd,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final isBottomSheet =
        SheetProvider.of(context)?.type == SheetType.bottomSheet;
    final height = isBottomSheet
        ? globalState.container.read(viewSizeProvider).height * 0.8
        : double.maxFinite;
    final profileId = ProfileIdProvider.of(context)!.profileId;
    final dismissGroups = ref.watch(itemsProvider('${key}_groups'));
    final dismissProxies = ref.watch(itemsProvider('${key}_proxies'));
    final dismissTargets = ref.watch(itemsProvider('${key}_targets'));
    final excludeProxyNames = ref
        .watch(
          proxyGroupProvider.select((state) {
            return VM(<String>{...?state.proxies, state.name});
          }),
        )
        .a;
    final vm2 = ref.watch(
      customOverwriteDateProvider(profileId).select((state) {
        final filteredProxies = <Proxy>[];
        final filteredGroups = <ProxyGroup>[];
        for (final item in state.proxies) {
          if (!excludeProxyNames.contains(item.name)) {
            filteredProxies.add(item);
          }
        }
        for (final item in state.proxyGroups) {
          if (!excludeProxyNames.contains(item.name)) {
            filteredGroups.add(item);
          }
        }
        return VM2(filteredProxies, filteredGroups);
      }),
    );
    final proxies = vm2.a;
    final proxyGroups = vm2.b;
    final targets = <String>[];
    for (final item in RuleTarget.baseTargets) {
      if (!excludeProxyNames.contains(item)) {
        targets.add(item);
      }
    }
    final groupNames = proxyGroups.map((item) => item.name).toList();
    final proxyNames = proxies.map((item) => item.name).toList();
    return SizedBox(
      height: height,
      child: AdaptiveSheetScaffold(
        nestedGlassClose: OverwriteGlass.of(context)?.close,
        materialPreview: OverwriteGlass.active(context),
        sheetTransparentToolBar: !OverwriteGlass.active(context),
        title: appLocalizations.addProxies,
        appBarActions: const [],
        body: proxies.isEmpty && proxyGroups.isEmpty && (targets.isEmpty)
            ? NullStatus(
                compact: true,
                emptyIcon: SurgeIcons.network,
                label: appLocalizations.noData,
              )
            : CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: OverwriteGlass.top(
                        context,
                        context.sheetTopPadding,
                      ),
                    ),
                  ),
                  if (targets.isNotEmpty) ...[
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverToBoxAdapter(
                        child: InfoHeader(
                          padding: OverwriteGlass.active(context)
                              ? const EdgeInsets.fromLTRB(4, 16, 16, 16)
                              : null,
                          info: Info(label: appLocalizations.basicStrategy),
                        ),
                      ),
                    ),
                    SliverList(
                      delegate: SliverChildBuilderDelegate((_, index) {
                        final target = targets[index];
                        final position = ItemPosition.calculateVisualPosition(
                          index,
                          targets,
                          dismissTargets,
                        );
                        return _buildItem(
                          title: target,
                          subtitle: target.toLowerCase(),
                          position: position,
                          dismiss: dismissTargets.contains(target),
                          onAdd: () {
                            _handleAdd(target, 'targets');
                          },
                        );
                      }, childCount: targets.length),
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: 8)),
                  ],
                  if (proxyGroups.isNotEmpty) ...[
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverToBoxAdapter(
                        child: InfoHeader(
                          padding: OverwriteGlass.active(context)
                              ? const EdgeInsets.fromLTRB(4, 16, 16, 16)
                              : null,
                          info: Info(label: appLocalizations.proxyGroup),
                        ),
                      ),
                    ),
                    SliverList(
                      delegate: SliverChildBuilderDelegate((_, index) {
                        final proxyGroup = proxyGroups[index];
                        final position = ItemPosition.calculateVisualPosition(
                          index,
                          groupNames,
                          dismissGroups,
                        );
                        return _buildItem(
                          title: proxyGroup.name,
                          subtitle: OverwriteGlass.active(context)
                              ? proxyGroup.type.name
                              : proxyGroup.type.value,
                          position: position,
                          dismiss: dismissGroups.contains(proxyGroup.name),
                          onAdd: () {
                            _handleAdd(proxyGroup.name, 'groups');
                          },
                        );
                      }, childCount: proxyGroups.length),
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: 8)),
                  ],
                  if (proxies.isNotEmpty) ...[
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverToBoxAdapter(
                        child: InfoHeader(
                          padding: OverwriteGlass.active(context)
                              ? const EdgeInsets.fromLTRB(4, 16, 16, 16)
                              : null,
                          info: Info(label: appLocalizations.proxies),
                        ),
                      ),
                    ),
                    SliverList(
                      delegate: SliverChildBuilderDelegate((_, index) {
                        final proxy = proxies[index];
                        final position = ItemPosition.calculateVisualPosition(
                          index,
                          proxyNames,
                          dismissProxies,
                        );
                        return _buildItem(
                          title: proxy.name,
                          subtitle: proxy.type,
                          position: position,
                          dismiss: dismissProxies.contains(proxy.name),
                          onAdd: () {
                            _handleAdd(proxy.name, 'proxies');
                          },
                        );
                      }, childCount: proxies.length),
                    ),
                  ],
                  const SliverToBoxAdapter(child: SizedBox(height: 16)),
                ],
              ),
      ),
    );
  }
}
