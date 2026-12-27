part of 'proxy_providers.dart';

class _AddProxyProvidersView extends ConsumerStatefulWidget {
  const _AddProxyProvidersView();

  @override
  ConsumerState<_AddProxyProvidersView> createState() =>
      _AddProxyProvidersViewState();
}

class _AddProxyProvidersViewState extends ConsumerState<_AddProxyProvidersView>
    with UniqueKeyStateMixin {
  late final ProviderContainer _container;
  final Set<String> _pendingAdditions = {};

  @override
  void initState() {
    super.initState();
    _container = ProviderScope.containerOf(context, listen: false);
    ref.listenManual(itemsProvider(key), (prev, next) {
      if (!const SetEquality().equals(prev, next)) {
        _handleRealAdd();
      }
    });
  }

  void _handleAdd(String name) {
    _pendingAdditions.add(name);
    ref.read(itemsProvider(key).notifier).update((state) {
      final newSet = Set.from(state);
      newSet.add(name);
      return newSet;
    });
  }

  void _applyAdditions(List<String> items) {
    if (items.isEmpty || !_container.exists(proxyGroupProvider)) return;
    _container.read(proxyGroupProvider.notifier).update((state) {
      final existing = state.use ?? const <String>[];
      return state.copyWith(
        use: [
          ...existing,
          ...items.where((item) => !existing.contains(item)),
        ],
      );
    });
  }

  void _flushAdditions() {
    final pending = _pendingAdditions.toList();
    _pendingAdditions.clear();
    _applyAdditions(pending);
    if (!mounted) return;
    ref.read(itemsProvider(key).notifier).update((_) => <dynamic>{});
  }

  void _handleRealAdd() {
    debouncer.call('${key}_handleRealAdd', () {
      _flushAdditions();
    }, duration: SurgeMotion.reveal);
  }

  @override
  void dispose() {
    debouncer.cancel('${key}_handleRealAdd');
    final remaining = _pendingAdditions.toList();
    _pendingAdditions.clear();
    if (remaining.isNotEmpty) {
      Future.microtask(() => _applyAdditions(remaining));
    }
    super.dispose();
  }

  Widget _buildItem({
    required String title,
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
            title: Text(title),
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
    final profileId = ProfileIdProvider.of(context)!.profileId;
    final dismissProxyProviders = ref.watch(itemsProvider(key));
    final allProxyProviders = ref
        .watch(
          clashConfigProvider(
            profileId,
          ).select((state) => VM(state.value?.proxyProviders ?? [])),
        )
        .a;
    final excludeProxyProviderNames = ref
        .watch(
          proxyGroupProvider.select((state) {
            return VM([...?state.use]);
          }),
        )
        .a;
    final providerNames = allProxyProviders
        .where((item) => !excludeProxyProviderNames.contains(item))
        .toList();
    final height = isBottomSheet
        ? globalState.container.read(viewSizeProvider).height * 0.80
        : double.maxFinite;
    return SizedBox(
      height: height,
      child: AdaptiveSheetScaffold(
        nestedGlassClose: OverwriteGlass.of(context)?.close,
        materialPreview: OverwriteGlass.active(context),
        sheetTransparentToolBar: !OverwriteGlass.active(context),
        title: appLocalizations.addProxyProviders,
        appBarActions: const [],
        body: providerNames.isEmpty
            ? NullStatus(
                compact: true,
                emptyIcon: SurgeIcons.resources,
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
                  if (providerNames.isNotEmpty) ...[
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverToBoxAdapter(
                        child: InfoHeader(
                          padding: OverwriteGlass.active(context)
                              ? const EdgeInsets.fromLTRB(4, 16, 16, 16)
                              : null,
                          info: Info(label: appLocalizations.proxyProviders),
                        ),
                      ),
                    ),
                    SliverList(
                      delegate: SliverChildBuilderDelegate((_, index) {
                        final providerName = providerNames[index];
                        final position = ItemPosition.calculateVisualPosition(
                          index,
                          providerNames,
                          dismissProxyProviders,
                        );
                        return _buildItem(
                          title: providerName,
                          position: position,
                          dismiss: dismissProxyProviders.contains(providerName),
                          onAdd: () {
                            _handleAdd(providerName);
                          },
                        );
                      }, childCount: providerNames.length),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}
