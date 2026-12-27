part of 'surge_dashboard_hero.dart';

class DashboardNodeSelectionSheet extends ConsumerStatefulWidget {
  const DashboardNodeSelectionSheet({
    super.key,

    required this.group,
    required this.currentProxyName,
  });

  final Group group;
  final String currentProxyName;

  @override
  ConsumerState<DashboardNodeSelectionSheet> createState() =>
      _DashboardNodeSelectionSheetState();
}

class _DashboardNodeSelectionSheetState
    extends ConsumerState<DashboardNodeSelectionSheet> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  String _searchQuery = '';
  bool _isDelayTesting = false;

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _delayTest(Group group) async {
    if (_isDelayTesting) return;
    setState(() => _isDelayTesting = true);
    try {
      await proxy_common.delayTest(group.all, group.testUrl);
    } finally {
      if (mounted) setState(() => _isDelayTesting = false);
    }
  }

  void _scrollToSelected(List<Proxy> proxies, String currentProxyName) {
    if (!_scrollController.hasClients) return;
    final selectedIndex = proxies.indexWhere(
      (p) => p.name == currentProxyName,
    );
    if (selectedIndex == -1) return;
    // Each node card: padding vertical 10*2 + text ~18 + bottom margin 6 = ~44
    // Use a safe offset that ensures the item is visible near the top
    final targetOffset = (selectedIndex * 44.0) - 80;
    _scrollController.animateTo(
      targetOffset.clamp(0.0, _scrollController.position.maxScrollExtent),
      duration: SurgeMotion.scroll,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final liveGroup = ref.watch(
      currentGroupsStateProvider.select(
        (state) => state.value.getGroup(widget.group.name),
      ),
    );
    final group = liveGroup ?? widget.group;
    final liveProxyName = ref.watch(selectedProxyNameProvider(group.name));
    final currentProxyName =
        liveProxyName != null && liveProxyName.isNotEmpty
        ? liveProxyName
        : widget.currentProxyName;
    final filteredProxies = group.all
        .where(
          (p) =>
              _searchQuery.isEmpty ||
              p.name.toLowerCase().contains(_searchQuery.toLowerCase()),
        )
        .toList();

    final canLocate = filteredProxies.any(
      (p) => p.name == currentProxyName,
    );
    return AdaptiveSheetScaffold(
      materialPreview: true,
      title: context.appLocalizations.nodes,
      body: group.all.isEmpty
          ? NullStatus(
              label: context.appLocalizations.proxyGroupEmpty,
              emptyIcon: SurgeIcons.proxyGroup,
              compact: true,
            )
          : Column(
              children: [
                // Search field with embedded action buttons
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 8,
                  ),
                  child: Builder(
                    builder: (context) => TextField(
                      controller: _searchController,
                      onChanged: (value) =>
                          setState(() => _searchQuery = value),
                      style: context.typography.body,
                      decoration: sheetGlassInput(
                        context,
                        InputDecoration(
                          hintText: context.appLocalizations.search,
                          hintStyle: context.typography.body.copyWith(
                            color: surge.textSecondary,
                          ),
                          prefixIcon: SlIcon(
                            SurgeIcons.search,
                            color: surge.textSecondary,
                            size: 20,
                          ),
                          suffixIcon: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.all(4),
                                onPressed: canLocate
                                    ? () => _scrollToSelected(
                                        filteredProxies,
                                        currentProxyName,
                                      )
                                    : null,
                                iconSize: 20,
                                icon: SlIcon(
                                  SurgeIcons.selector,
                                  color: !canLocate
                                      ? surge.textSecondary.withValues(
                                          alpha: .4,
                                        )
                                      : surge.textSecondary,
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.all(4),
                                onPressed: _isDelayTesting
                                    ? null
                                    : () => _delayTest(group),
                                iconSize: 20,
                                icon: _isDelayTesting
                                    ? SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: surge.textSecondary,
                                        ),
                                      )
                                    : SlIcon(
                                        SurgeIcons.networkPing,
                                        color: surge.textSecondary,
                                      ),
                              ),
                            ],
                          ),
                          isDense: true,
                          filled: true,
                          fillColor: surge.fill,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              surge.radii.input,
                            ),
                            borderSide: BorderSide(color: surge.separator),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              surge.radii.input,
                            ),
                            borderSide: BorderSide(color: surge.separator),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              surge.radii.input,
                            ),
                            borderSide: BorderSide(
                              color: surge.primary,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // Node list
                Expanded(
                  child: filteredProxies.isEmpty
                      ? NullStatus(
                          label: context.appLocalizations.noFilteredResults(
                            context.appLocalizations.search,
                          ),
                          emptyIcon: SurgeIcons.search,
                          compact: true,
                        )
                      : ListView.builder(
                          controller: _scrollController,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 8,
                          ),
                          itemCount: filteredProxies.length,
                          itemBuilder: (context, index) {
                            final proxy = filteredProxies[index];
                            return _NodeCard(
                              proxy: proxy,
                              group: group,
                              isSelected: proxy.name == currentProxyName,
                              onTap: () {
                                if (proxy_common.applyProxyGroupMemberTap(
                                  group: group,
                                  tappedName: proxy.name,
                                )) {
                                  Navigator.of(context).pop();
                                }
                              },
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}

class _NodeCard extends ConsumerWidget {
  const _NodeCard({
    required this.proxy,
    required this.group,
    required this.isSelected,
    required this.onTap,
  });

  final Proxy proxy;
  final Group group;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final delay = ref.watch(
      delayProvider(proxyName: proxy.name, testUrl: group.testUrl),
    );
    return DashboardSelectionRow(
      name: proxy.name,
      selected: isSelected,
      delay: delay,
      onTap: onTap,
    );
  }
}

class DashboardSelectionRow extends StatelessWidget {
  const DashboardSelectionRow({
    super.key,
    required this.name,
    required this.selected,
    required this.onTap,
    this.type,
    this.delay,
  });

  final String name;
  final bool selected;
  final VoidCallback onTap;
  final String? type;
  final int? delay;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final title = Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: context.typography.sheetRowTitle.copyWith(
        color: surge.textPrimary,
      ),
    );
    final type = this.type;
    final delay = this.delay;
    final delayColor = delay == null || delay == 0
        ? surge.textSecondary
        : delay < 0
        ? surge.red
        : utils.getDelayColor(delay) ?? surge.textSecondary;
    final badge = delay == null
        ? null
        : nodeDelayBadgeColors(context, accent: delayColor, selected: selected);

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: SurgeSelectableRow(
        selected: selected,
        onTap: onTap,
        presentation: SurgeSelectionPresentation.menu,
        showBorder: true,
        radius: surge.radii.menuRow,
        selectedSurfaceColor: surge.selectedFill,
        unselectedSurfaceColor: surge.fill,
        selectedBorderColor: surge.primary.withValues(alpha: 0.48),
        unselectedBorderColor: surge.separator,
        selectedBorderWidth: 1,
        unselectedBorderWidth: surge.spacing.hairline,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: selected
                    ? Row(
                        children: [
                          Flexible(child: title),
                          const SelectionCheck(),
                        ],
                      )
                    : title,
              ),
              if (type != null) ...[
                const SizedBox(width: 8),
                Text(
                  type,
                  style: context.typography.sheetLabel.copyWith(
                    color: sheetMenuTypeColor(context, selected: selected),
                  ),
                ),
              ],
              if (badge != null && delay != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: badge.background,
                    borderRadius: BorderRadius.circular(surge.radii.metric),
                  ),
                  child: Text(
                    delay == 0
                        ? '...'
                        : delay > 0
                        ? '${delay}ms'
                        : 'Timeout',
                    style: context.typography.sheetLabel.copyWith(
                      color: badge.foreground,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
