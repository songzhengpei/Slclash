import 'dart:math';

import 'package:fl_clash/common/ui_renewal.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/providers/provider_readiness_service.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'card.dart';
import 'common.dart';
import 'empty.dart';
import 'header_lab.dart';
import 'header_material.dart';
import 'list_layout.dart';
import 'proxy_fold.dart';
import 'proxy_header_detail.dart';
import 'proxy_pair_row.dart';
import 'proxy_polish.dart';
import 'proxy_section.dart';
import 'scrolling_label.dart';

typedef GroupNameProxiesMap = Map<String, List<Proxy>>;

// Profiles defaults to [] until Drift returns its first result. A group
// refresh can outlive that result on a fresh installation.
bool proxyProfilesConfirmedEmpty(
  AsyncValue<List<Profile>> stored,
  List<Profile> profiles,
) =>
    !stored.isLoading &&
    !stored.hasError &&
    stored.value?.isEmpty == true &&
    profiles.isEmpty;

class ProxyListScrollbar extends StatelessWidget {
  const ProxyListScrollbar({
    super.key,
    required this.controller,
    required this.child,
    this.polished = proxyPolishEnabled,
  });

  final ScrollController controller;
  final Widget child;
  final bool polished;

  @override
  Widget build(BuildContext context) {
    if (!polished) {
      return CommonScrollBar(
        controller: controller,
        thumbVisibility: true,
        trackVisibility: true,
        child: child,
      );
    }
    return RawScrollbar(
      controller: controller,
      interactive: true,
      thumbVisibility: false,
      trackVisibility: false,
      thumbColor: Theme.of(context).brightness == Brightness.light
          ? const Color(0x66000000)
          : const Color(0x80FFFFFF),
      thickness: 3,
      radius: const Radius.circular(1.5),
      // Keep the 48 dp touch target centered as far inward as the 6 dp thumb.
      crossAxisMargin: 3.5,
      minThumbLength: 48,
      child: child,
    );
  }
}

/// One layout-time correction per column change. Normal scrolls and folds
/// use Flutter's standard position without an outstanding correction.
class ProxyColumnScrollController extends ScrollController {
  void anchor(double target) {
    final current = position as _ColumnPosition;
    if (current.isScrollingNotifier.value) current.goIdle();
    current.target = target;
  }

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _ColumnPosition(
    physics: physics,
    context: context,
    oldPosition: oldPosition,
  );
}

class _ColumnPosition extends ScrollPositionWithSingleContext {
  _ColumnPosition({
    required super.physics,
    required super.context,
    super.oldPosition,
  });

  double? target;
  bool _anchoring = false;

  @override
  bool applyViewportDimension(double viewportDimension) {
    final next = target;
    if (next != null) {
      target = null;
      _anchoring = true;
      correctBy(next - pixels);
    }
    return super.applyViewportDimension(viewportDimension);
  }

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    if (_anchoring) {
      _anchoring = false;
      final bounded = pixels.clamp(minScrollExtent, maxScrollExtent);
      if (bounded != pixels) {
        correctBy(bounded - pixels);
        return false;
      }
    }
    return super.applyContentDimensions(minScrollExtent, maxScrollExtent);
  }
}

double proxySectionInset({required bool refinedPair, bool renewal = useR53}) =>
    refinedPair && !renewal ? 10 : 16;

void scrollToProxyOffset(
  BuildContext context,
  ScrollController controller,
  double offset,
) {
  if (!controller.hasClients) return;
  final position = controller.position;
  final target = offset.clamp(position.minScrollExtent, position.maxScrollExtent);
  if (MediaQuery.disableAnimationsOf(context)) {
    controller.jumpTo(target);
  } else {
    controller.animateTo(
      target,
      duration: SurgeMotion.scroll,
      curve: Curves.easeIn,
    );
  }
}

class ProxiesListView extends StatefulWidget {
  const ProxiesListView({super.key, this.labController, this.columns = 1});

  final ValueNotifier<ScrollController?>? labController;
  final int columns;

  @override
  State<ProxiesListView> createState() => _ProxiesListViewState();
}

class _ProxiesListViewState extends State<ProxiesListView>
    with SingleTickerProviderStateMixin {
  late final ProxyFoldMotion? _fold;
  final _controller = proxyToolbarEnabled
      ? ProxyColumnScrollController()
      : ScrollController();
  double? _returnOffset;
  final _labPosition = headerMaterialEnabled
      ? ValueNotifier<HeaderPosition?>(null)
      : null;
  final _labelPlaybackCoordinator = ProxyLabelPlaybackCoordinator();
  final _headerStateNotifier = ValueNotifier<ProxiesListHeaderSelectorState?>(
    null,
  );
  List<double> _headerOffset = [];
  ProxiesListState? _sectionState;
  bool get _refinedPair => proxyRefinementEnabled && widget.columns == 2;
  double get _sectionInset => proxySectionInset(refinedPair: _refinedPair);
  double containerHeight = 0;

  @override
  void initState() {
    super.initState();
    _fold = proxyDetailEnabled || proxyDensityEnabled
        ? ProxyFoldMotion(this)
        : null;
    if (proxyDensityEnabled) _fold?.clock.addListener(_syncSectionOffsets);
    _controller.addListener(_onScrollPosition);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (headerLabEnabled) widget.labController?.value = _controller;
      _adjustHeader();
    });
  }

  @override
  void didUpdateWidget(ProxiesListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (proxyRefinementEnabled && oldWidget.columns != widget.columns) {
      _labelPlaybackCoordinator.setListScrolling(false);
    }
    if (oldWidget.columns == widget.columns || !_controller.hasClients) return;
    final pixels = _controller.offset;
    final before = _headerOffset;
    _fold?.finish();
    final state = _sectionState;
    final controller = _controller;
    if (controller is ProxyColumnScrollController && state != null && state.groups.isNotEmpty) {
      _syncSectionOffsets();
      final counts = [
        for (final group in state.groups)
          state.currentUnfoldSet.contains(group.name) ? group.all.length : 0,
      ];
      final nodeHeight = getProxyTileHeight();
      final offset = _returnOffset ?? proxyPinnedColumnOffset(
        pixels: pixels,
        before: before,
        after: _headerOffset,
        nodeCounts: counts,
        oldColumns: oldWidget.columns,
        columns: widget.columns,
        nodeHeight: nodeHeight,
      );
      final end = 16 + _headerOffset.last + listHeaderHeight +
          proxyRowCount(counts.last, widget.columns) * nodeHeight +
          SurgeBottomNavLayout.mainPageBottomPadding(context);
      final target = offset
          .clamp(0.0, max(0.0, end - controller.position.viewportDimension))
          .toDouble();
      controller.anchor(target);
      _returnOffset = pixels;
      _adjustHeader(target);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && controller.hasClients) _adjustHeader();
      });
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final offset = proxyColumnOffset(
        pixels: pixels,
        before: before,
        after: _headerOffset,
        oldColumns: oldWidget.columns,
        columns: widget.columns,
        headerHeight: listHeaderHeight,
        nodeHeight: getProxyTileHeight(),
      );
      _controller.jumpTo(offset.clamp(0.0, _controller.position.maxScrollExtent));
      _adjustHeader();
    });
  }

  void _syncSectionOffsets() {
    final state = _sectionState;
    if (state == null) return;
    final offsets = <double>[];
    final nodeHeight = getProxyTileHeight();
    final headerHeight = listHeaderHeight;
    var offset = 0.0;
    for (final group in state.groups) {
      offsets.add(offset);
      final full = proxyRowCount(group.all.length, widget.columns) * nodeHeight;
      final height = _fold?.height(group.name)?.clamp(0.0, full) ??
          (state.currentUnfoldSet.contains(group.name) ? full : 0.0);
      offset += headerHeight + height;
    }
    _headerOffset = offsets;
  }

  ProxiesListHeaderSelectorState _getProxiesListHeaderSelectorState(
    double initOffset,
  ) {
    final index = _headerOffset.findInterval(initOffset);
    final currentIndex = index;
    double headerOffset = 0.0;
    if (index + 1 <= _headerOffset.length - 1) {
      final endOffset = _headerOffset[index + 1];
      final startOffset = endOffset - listHeaderHeight;
      if (initOffset > startOffset && initOffset < endOffset) {
        headerOffset = initOffset - startOffset;
      }
    }
    return ProxiesListHeaderSelectorState(
      offset: max(headerOffset, 0),
      currentIndex: currentIndex,
    );
  }

  void _onScrollPosition() {
    _returnOffset = null;
    _adjustHeader();
  }

  void _adjustHeader([double? anchor]) {
    if (headerMaterialEnabled) {
      _labPosition!.value = _controller.hasClients
          ? pinnedHeaderPosition(
              _headerOffset,
              anchor ?? _controller.offset,
              listHeaderHeight,
            )
          : null;
      return;
    }
    _headerStateNotifier.value = _getProxiesListHeaderSelectorState(
      anchor ?? (!_controller.hasClients ? 0 : _controller.offset),
    );
  }

  @override
  void dispose() {
    _fold?.dispose();
    _labelPlaybackCoordinator.dispose();
    if (headerLabEnabled && widget.labController?.value == _controller) {
      widget.labController?.value = null;
    }
    _labPosition?.dispose();
    _headerStateNotifier.dispose();
    _controller.removeListener(_onScrollPosition);
    _controller.dispose();
    super.dispose();
  }

  bool _onUserScroll(UserScrollNotification notification) {
    if (notification.direction != ScrollDirection.idle) {
      if (!_refinedPair) _labelPlaybackCoordinator.cancelActive();
      if (_fold?.clock.isAnimating == true && notification.depth == 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _fold?.finish();
        });
      }
    }
    return false;
  }

  bool _onListMotion(ScrollNotification notification) {
    if (!_refinedPair || notification.depth != 0) return false;
    if (notification is ScrollStartNotification) {
      _labelPlaybackCoordinator.setListScrolling(true);
    } else if (notification is ScrollEndNotification) {
      _labelPlaybackCoordinator.setListScrolling(false);
    }
    return false;
  }

  void _handleChange(Set<String> currentUnfoldSet, Group group) {
    _returnOffset = null;
    final groupName = group.name;
    _labelPlaybackCoordinator.requestReplayFor(groupName);
    _autoScrollToGroup(groupName);
    final tempUnfoldSet = Set<String>.from(currentUnfoldSet);
    if (tempUnfoldSet.contains(groupName)) {
      tempUnfoldSet.remove(groupName);
    } else {
      tempUnfoldSet.add(groupName);
    }
    if (_fold != null && group.all.isNotEmpty) {
      final visible = _controller.position.extentInside +
          _controller.offset -
          _getGroupOffset(groupName, forReveal: true) -
          listHeaderHeight -
          16; // ListView top padding.
      _fold.toggle(
        group: groupName,
        opening: tempUnfoldSet.contains(groupName),
        extent: visible.clamp(
          0.0,
          proxyRowCount(group.all.length, widget.columns) * getProxyTileHeight(),
        ),
        reduced: MediaQuery.disableAnimationsOf(context),
      );
    }
    updateCurrentUnfoldSet(tempUnfoldSet);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _adjustHeader();
    });
  }

  bool _shouldShowStickyHeader({
    required int index,
    required Group group,
    required Set<String> currentUnfoldSet,
  }) {
    if (!_controller.hasClients ||
        index < 0 ||
        index >= _headerOffset.length ||
        _controller.offset <= _headerOffset[index] + 0.5) {
      return false;
    }
    if (!currentUnfoldSet.contains(group.name)) {
      return false;
    }
    return true;
  }

  void _toggleSection(String name) {
    final state = _sectionState;
    final group = state?.groups.getGroup(name);
    if (state != null && group != null) {
      _handleChange(state.currentUnfoldSet, group);
    }
  }

  Widget _buildRow(
    int groupIndex,
    int proxyIndex, {
    required List<Group> groups,
    required Set<String> currentUnfoldSet,
    required ProxyCardType cardType,
  }) {
    final group = groups[groupIndex];
    final isFirstGroup = groupIndex == 0;
    final isLastGroup = groupIndex == groups.length - 1;
    final expanded = currentUnfoldSet.contains(group.name);
    if (proxyIndex < 0) {
      final hasProxies = group.all.isNotEmpty &&
          (expanded || (!proxyDensityEnabled && (_fold?.height(group.name) ?? 0) > 0));
      return SizedBox(
        key: ValueKey(group.name),
        height: listHeaderHeight,
        child: ListHeader(
          key: ValueKey('proxy-header-${group.name}'),
          // Folding a group remounts later rows at new list indices.
          // Their headers must already be visible on the first frame.
          enterAnimated: !proxyHierarchyEnabled && !proxyDetailEnabled && !proxyDensityEnabled,
          labelPlaybackCoordinator: _labelPlaybackCoordinator,
          playbackOrder: groupIndex,
          onScrollToSelected: _scrollToGroupSelected,
          isExpand: expanded,
          rowPosition: isFirstGroup
              ? (isLastGroup && !hasProxies
                    ? ProxyListRowPosition.single
                    : ProxyListRowPosition.first)
              : (isLastGroup && !hasProxies
                    ? ProxyListRowPosition.last
                    : ProxyListRowPosition.middle),
          showDivider: !(isLastGroup && !hasProxies),
          group: group,
          onChange: proxyDensityEnabled
              ? _toggleSection
              : (_) => _handleChange(currentUnfoldSet, group),
        ),
      );
    }
    final proxy = group.all[proxyIndex];
    final last = isLastGroup && proxyIndex == group.all.length - 1;
    return SizedBox(
      height: getProxyTileHeight(),
      child: ProxyCard(
        compactColumn: widget.columns == 2,
        coordinator: _refinedPair ? _labelPlaybackCoordinator : null,
        playbackOrder: groupIndex,
        testUrl: group.testUrl,
        type: cardType,
        groupType: group.type,
        key: ValueKey('${group.name}.${proxy.name}'),
        proxy: proxy,
        groupName: group.name,
        isExpanded: true,
        rowPosition: last
            ? ProxyListRowPosition.last
            : ProxyListRowPosition.middle,
        showDivider: !last,
      ),
    );
  }

  Widget _buildHeader(
    WidgetRef ref, {
    required Group group,
    required Set<String> currentUnfoldSet,
    required int playbackOrder,
    ProxyListRowPosition? rowPosition,
    HeaderMaterial? material,
  }) {
    final groupName = group.name;
    final isExpand = currentUnfoldSet.contains(groupName);
    return SizedBox(
      height: listHeaderHeight,
      child: ListHeader(
        labelPlaybackCoordinator: _labelPlaybackCoordinator,
        playbackOrder: playbackOrder,
        enterAnimated: false,
        material: material,
        onScrollToSelected: _scrollToGroupSelected,
        key: Key(groupName),
        isExpand: isExpand,
        rowPosition:
            rowPosition ??
            (isExpand
                ? ProxyListRowPosition.first
                : ProxyListRowPosition.single),
        showDivider: isExpand,
        group: group,
        onChange: (_) => _handleChange(currentUnfoldSet, group),
      ),
    );
  }

  Widget _labHeader(WidgetRef ref, List<Group> groups, Set<String> unfolded) {
    final surge = SurgeTheme.of(context);
    return ValueListenableBuilder(
      valueListenable: _labPosition!,
      builder: (_, position, _) {
        if (position == null || position.index >= groups.length) {
          return const SizedBox.shrink();
        }
        final group = groups[position.index];
        if (!unfolded.contains(group.name)) return const SizedBox.shrink();
        return Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: -position.push,
              height: listHeaderHeight,
              child: ValueListenableBuilder(
                valueListenable: headerMaterialChoice,
                builder: (_, material, _) => HeaderSurface(
                  horizontalInset: _sectionInset,
                  material: material,
                  card: surge.card,
                  background: surge.background,
                  radius: BorderRadius.vertical(
                    top: Radius.circular(surge.radii.card),
                  ),
                  reveal: position.reveal,
                  child: _buildHeader(
                    ref,
                    group: group,
                    currentUnfoldSet: unfolded,
                    playbackOrder: position.index,
                    material: material,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  double _getGroupOffset(String groupName, {bool forReveal = false}) {
    if (!forReveal && _controller.position.maxScrollExtent == 0) {
      return 0;
    }
    final currentGroups = getCurrentGroups();
    final findIndex = currentGroups.indexWhere(
      (item) => item.name == groupName,
    );
    final index = findIndex != -1 ? findIndex : 0;
    return _headerOffset[index];
  }

  void _scrollToMakeVisibleWithPadding({
    required double containerHeight,
    required double pixels,
    required double start,
    required double end,
    double padding = 24,
  }) {
    final visibleStart = pixels;
    final visibleEnd = pixels + containerHeight;

    final isElementVisible = start >= visibleStart && end <= visibleEnd;
    if (isElementVisible) {
      return;
    }

    double targetScrollOffset;

    if (end <= visibleStart) {
      targetScrollOffset = start;
    } else if (start >= visibleEnd) {
      targetScrollOffset = end - containerHeight + padding;
    } else {
      final visibleTopPart = end - visibleStart;
      final visibleBottomPart = visibleEnd - start;
      if (visibleTopPart.abs() >= visibleBottomPart.abs()) {
        targetScrollOffset = end - containerHeight + padding;
      } else {
        targetScrollOffset = start;
      }
    }

    targetScrollOffset = targetScrollOffset.clamp(
      _controller.position.minScrollExtent,
      _controller.position.maxScrollExtent,
    );

    _controller.jumpTo(targetScrollOffset);
  }

  void _autoScrollToGroup(String groupName) {
    final pixels = _controller.position.pixels;
    final offset = _getGroupOffset(groupName);
    _scrollToMakeVisibleWithPadding(
      containerHeight: containerHeight,
      pixels: pixels,
      start: offset,
      end: offset + listHeaderHeight,
    );
  }

  void _scrollToGroupSelected(String groupName) {
    if (!mounted || !_controller.hasClients) return;
    if (_fold?.clock.isAnimating == true) {
      _fold?.finish();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _controller.hasClients) _scrollToGroupSelected(groupName);
      });
      return;
    }
    final currentInitOffset = _getGroupOffset(groupName);
    final currentGroups = getCurrentGroups();
    final proxies = currentGroups.getGroup(groupName)?.all;
    scrollToProxyOffset(
      context,
      _controller,
      currentInitOffset +
          getScrollToSelectedOffset(
            columns: widget.columns,
            groupName: groupName,
            proxies: proxies ?? [],
          ),
    );
  }

  Widget _buildSections(ProxiesListState state, int? profileId) {
    if (!identical(_sectionState, state)) _returnOffset = null;
    _sectionState = state;
    _syncSectionOffsets();
    final columns = widget.columns;
    final headerHeight = listHeaderHeight;
    final nodeHeight = getProxyTileHeight();
    final sections = <Widget>[
      // Invalidate the viewport even when every mounted child keeps its size.
      // Only the spacer changes identity, never the headers or node sections.
      SliverToBoxAdapter(
        key: proxyToolbarEnabled ? ValueKey(columns) : null,
        child: const SizedBox(height: 16),
      ),
    ];
    var semanticOffset = 0;
    for (var i = 0; i < state.groups.length; i++) {
      final group = state.groups[i];
      final expanded = state.currentUnfoldSet.contains(group.name);
      final animating = _fold?.height(group.name) != null;
      final count = proxyRowCount(group.all.length, columns);
      final isLast = i == state.groups.length - 1;
      // Identity changes on a fresh runtime snapshot, including sorting and
      // filtering. Avoid comparing every member of a large immutable group.
      final identity = (profileId, ObjectKey(group), i, isLast);
      Widget row(int index) {
        final current = _sectionState!;
        return _buildRow(
          i,
          index,
          groups: current.groups,
          currentUnfoldSet: current.currentUnfoldSet,
          cardType: current.proxyCardType,
        );
      }
      sections.add(
        ProxySection(
          key: ValueKey((group.name, true)),
          revision: (identity, expanded, headerHeight, _sectionInset),
          count: 1,
          semanticOffset: semanticOffset++,
          itemExtent: headerHeight,
          builder: (_, _) => Padding(
            padding: EdgeInsets.symmetric(horizontal: _sectionInset),
            child: row(-1),
          ),
        ),
      );
      if ((!expanded && !animating) || count == 0) continue;
      sections.add(
        ProxySection(
          key: ValueKey((group.name, false)),
          revision: (identity, columns, nodeHeight, state.proxyCardType),
          group: group.name,
          fold: animating ? _fold : null,
          expanded: expanded,
          count: count,
          semanticOffset: semanticOffset,
          itemExtent: nodeHeight,
          builder: (_, index) {
            final first = index * columns;
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: _sectionInset),
              child: columns == 1
                  ? row(first)
                  : ProxyPairRow(
                      first: row(first),
                      second: first + 1 < group.all.length ? row(first + 1) : null,
                      last: isLast && index == count - 1,
                    ),
            );
          },
        ),
      );
      if (expanded) semanticOffset += count;
    }
    sections.add(
      SliverToBoxAdapter(
        child: SizedBox(height: SurgeBottomNavLayout.mainPageBottomPadding(context)),
      ),
    );
    return CustomScrollView(
      key: proxiesListStoreKey,
      controller: _controller,
      slivers: sections,
    );
  }

  Widget _buildList(ProxiesListState state, int? profileId) {
    if (proxyDensityEnabled) return _buildSections(state, profileId);
    final nodeHeight = getProxyTileHeight();
    final fold = _fold;
    // Reuse rows during this animation only. The provider rebuilds this
    // closure on data changes, so a subsequent toggle gets fresh callbacks.
    final rows = <(int, int), Widget>{};
    Widget buildList(BuildContext context, Widget? _) {
      final reveals = <int, double>{
        if (fold != null && !fold.clock.isCompleted)
          for (var i = 0; i < state.groups.length; i++)
            i: ?fold.height(state.groups[i].name),
      };
      if (reveals.isEmpty) rows.clear();
      final layout = ProxyListLayout(
        nodeCounts: [
          for (var i = 0; i < state.groups.length; i++)
            reveals.containsKey(i) ||
                    state.currentUnfoldSet.contains(state.groups[i].name)
                ? state.groups[i].all.length
                : 0,
        ],
        revealedHeights: reveals,
        headerHeight: listHeaderHeight,
        nodeHeight: nodeHeight,
      );
      _headerOffset = layout.headerOffsets;
      return ListView.builder(
        key: proxiesListStoreKey,
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          SurgeBottomNavLayout.mainPageBottomPadding(context),
        ),
        controller: _controller,
        itemCount: layout.rowCount,
        itemExtentBuilder: (index, _) =>
            index < layout.rowCount ? layout.extentAt(index) : null,
        itemBuilder: (_, index) {
          final row = layout.rowAt(index);
          Widget buildRow() => _buildRow(
            row.groupIndex,
            row.proxyIndex,
            groups: state.groups,
            currentUnfoldSet: state.currentUnfoldSet,
            cardType: state.proxyCardType,
          );
          if (reveals.isEmpty) return buildRow();
          final child = rows.putIfAbsent(
            (row.groupIndex, row.proxyIndex),
            buildRow,
          );
          if (row.proxyIndex < 0 || !reveals.containsKey(row.groupIndex)) {
            return child;
          }
          return ProxyFoldRow(height: nodeHeight, child: child);
        },
      );
    }

    if (fold == null) return buildList(context, null);
    return AnimatedBuilder(animation: fold.clock, builder: buildList);
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (_, ref, _) {
        ProxyTrace.noteHotspotBuild('proxies_list');
        ref.listen<PageLabel>(currentPageLabelProvider, (previous, next) {
          _labelPlaybackCoordinator.setPageActive(next == PageLabel.proxies);
        });
        _labelPlaybackCoordinator.setPageActive(
          ref.read(currentPageLabelProvider) == PageLabel.proxies,
        );
        final state = ref.watch(proxiesListStateProvider);
        final snapshotState = ref.watch(proxyGroupsSnapshotProvider);
        ref.watch(themeSettingProvider.select((state) => state.textScale));
        final hasGroups = state.groups.isNotEmpty;
        if (hasGroups) {
          ProxyTrace.noteFirstGroupVisible();
        }
        final freshness = snapshotState.freshness;
        if (!hasGroups) {
          _sectionState = null;
          final zh =
              useR54 && Localizations.localeOf(context).languageCode == 'zh';
          if (useR54 &&
              proxyProfilesConfirmedEmpty(
                ref.watch(profilesStreamProvider),
                ref.watch(profilesProvider),
              )) {
            return NullStatus(
              label: context.appLocalizations.noProfiles,
              symbol: const ProxyStatusSymbol(size: 52),
              action: EmptyStatusAction(
                label: zh ? '前往配置' : context.appLocalizations.profiles,
                icon: SurgeIcons.forward,
                onPressed: () =>
                    ref.read(currentPageLabelProvider.notifier).toProfiles(),
              ),
            );
          }
          final isFailed = freshness == ProxyGroupsFreshnessState.failed;
          final isRefreshing =
              freshness == ProxyGroupsFreshnessState.refreshing;
          final canRefresh = freshness != ProxyGroupsFreshnessState.refreshing;
          final readinessError = snapshotState.error;
          final emptyKind = isRefreshing
              ? ProxiesEmptyStateKind.loading
              : readinessError is ProviderReadinessCoreUnavailable
              ? ProxiesEmptyStateKind.coreUnavailable
              : readinessError is ProviderReadinessTimeout
              ? ProxiesEmptyStateKind.timeout
              : isFailed
              ? ProxiesEmptyStateKind.failed
              : ProxiesEmptyStateKind.empty;
          final emptyLabel = switch (emptyKind) {
            ProxiesEmptyStateKind.loading =>
              context.appLocalizations.syncingProxyGroups,
            ProxiesEmptyStateKind.timeout =>
              zh ? '提供者未就绪' : context.appLocalizations.providerNotReady,
            ProxiesEmptyStateKind.coreUnavailable =>
              context.appLocalizations.proxyCoreUnavailable,
            ProxiesEmptyStateKind.failed =>
              zh ? '提供者加载失败' : context.appLocalizations.providerLoadFailed,
            ProxiesEmptyStateKind.empty =>
              context.appLocalizations.noProxyGroups,
          };
          final emptyDescription = switch (emptyKind) {
            ProxiesEmptyStateKind.loading =>
              zh ? '正在从提供者获取节点，请稍候。' : context.appLocalizations.fetchingProviderNodes,
            ProxiesEmptyStateKind.timeout =>
              context.appLocalizations.checkNetworkAndRetry,
            ProxiesEmptyStateKind.coreUnavailable =>
              context.appLocalizations.reconnectPrompt,
            ProxiesEmptyStateKind.failed =>
              context.appLocalizations.tryAgainLater,
            ProxiesEmptyStateKind.empty =>
              context.appLocalizations.noAvailableNodesInProfile,
          };
          return ProxiesEmptyState(
            label: emptyLabel,
            description: emptyDescription,
            actionLabel: canRefresh
                ? emptyKind == ProxiesEmptyStateKind.coreUnavailable
                      ? context.appLocalizations.reconnect
                      : emptyKind == ProxiesEmptyStateKind.empty
                      ? context.appLocalizations.refreshProxyGroups
                      : context.appLocalizations.reload
                : null,
            onAction: canRefresh
                ? () {
                    globalState.loadingRun(
                      () async {
                        await ref
                            .read(proxiesActionProvider.notifier)
                            .ensureCurrentProfileReady(forceApply: true);
                      },
                      silence: false,
                      tag: LoadingTag.proxies,
                    );
                  }
                : null,
            actionLoading: isRefreshing,
            kind: emptyKind,
          );
        }
        return ProxyListScrollbar(
          controller: _controller,
          child: Stack(
            children: [
              Positioned.fill(
                child: ScrollConfiguration(
                  behavior: HiddenBarScrollBehavior(),
                  child: NotificationListener<UserScrollNotification>(
                    onNotification: _onUserScroll,
                    child: NotificationListener<ScrollNotification>(
                      onNotification: _onListMotion,
                      child: _buildList(
                        state,
                        proxyDensityEnabled ? ref.watch(currentProfileIdProvider) : null,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: LayoutBuilder(
                  builder: (_, container) {
                    containerHeight = container.maxHeight;
                    if (headerMaterialEnabled) {
                      return _labHeader(
                        ref,
                        state.groups,
                        state.currentUnfoldSet,
                      );
                    }
                    return ValueListenableBuilder(
                      valueListenable: _headerStateNotifier,
                      builder: (_, headerState, _) {
                        if (headerState == null) {
                          return const SizedBox.shrink();
                        }
                        final index = headerState.currentIndex;
                        if (index < 0 ||
                            index >= state.groups.length ||
                            index >= _headerOffset.length) {
                          return const SizedBox.shrink();
                        }
                        final group = state.groups[index];
                        if (!_shouldShowStickyHeader(
                          index: index,
                          group: group,
                          currentUnfoldSet: state.currentUnfoldSet,
                        )) {
                          return const SizedBox.shrink();
                        }
                        return Stack(
                          children: [
                            Positioned(
                              top: 0,
                              child: SizedBox(
                                width: container.maxWidth,
                                height: listHeaderHeight,
                                child: ColoredBox(
                                  color: SurgeTheme.of(context).background,
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: _sectionInset,
                                    ),
                                    child: _buildHeader(
                                      ref,
                                      group: group,
                                      currentUnfoldSet: state.currentUnfoldSet,
                                      playbackOrder: index,
                                      rowPosition: ProxyListRowPosition.first,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class ListHeader extends StatefulWidget {
  final Group group;

  final Function(String groupName) onChange;
  final Function(String groupName) onScrollToSelected;
  final bool isExpand;
  final ProxyListRowPosition rowPosition;
  final bool showDivider;

  final bool enterAnimated;
  final HeaderMaterial? material;
  final int playbackOrder;
  final ProxyLabelPlaybackCoordinator labelPlaybackCoordinator;

  final bool renewed;

  const ListHeader({
    this.renewed = useR54,
    super.key,
    this.enterAnimated = true,
    this.material,
    this.rowPosition = ProxyListRowPosition.single,
    this.showDivider = false,
    this.playbackOrder = 0,
    required this.group,
    required this.onChange,
    required this.onScrollToSelected,
    required this.isExpand,
    required this.labelPlaybackCoordinator,
  });

  @override
  State<ListHeader> createState() => _ListHeaderState();
}

class _ListHeaderState extends State<ListHeader> {
  var isLock = false;

  String get icon => widget.group.icon;

  String get groupName => widget.group.name;

  String get groupType => widget.group.type.name;

  bool get isExpand => widget.isExpand;

  Future<void> _delayTest() async {
    if (isLock) return;
    isLock = true;
    await delayTest(widget.group.all, widget.group.testUrl);
    isLock = false;
  }

  void _handleChange(String groupName) {
    widget.onChange(groupName);
  }

  Widget _buildIcon() {
    return Consumer(
      builder: (_, ref, child) {
        final surge = SurgeTheme.of(context);
        final iconStyle = ref.watch(
          proxiesStyleSettingProvider.select((state) => state.iconStyle),
        );
        return switch (iconStyle) {
          ProxiesIconStyle.standard => LayoutBuilder(
            builder: (_, constraints) {
              return Container(
                margin: const EdgeInsets.only(right: 12),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Container(
                    height: constraints.maxHeight,
                    width: constraints.maxWidth,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(surge.radii.input),
                      color: surge.textSecondary.withValues(alpha: 0.08),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: IconTheme.merge(
                      data: IconThemeData(size: constraints.maxHeight - 12),
                      child: CommonTargetIcon(src: icon),
                    ),
                  ),
                ),
              );
            },
          ),
          ProxiesIconStyle.icon => Container(
            margin: const EdgeInsets.only(right: 12),
            child: LayoutBuilder(
              builder: (_, constraints) {
                return IconTheme.merge(
                  data: IconThemeData(size: constraints.maxHeight - 8),
                  child: CommonTargetIcon(src: icon),
                );
              },
            ),
          ),
          ProxiesIconStyle.none => Container(),
        };
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    ProxyTrace.noteHotspotBuild('list_header');
    final surge = SurgeTheme.of(context);
    final radius = BorderRadius.vertical(
      top:
          widget.rowPosition == ProxyListRowPosition.first ||
              widget.rowPosition == ProxyListRowPosition.single
          ? Radius.circular(surge.radii.card)
          : Radius.zero,
      bottom:
          widget.rowPosition == ProxyListRowPosition.last ||
              widget.rowPosition == ProxyListRowPosition.single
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
          widget.rowPosition == ProxyListRowPosition.first ||
              widget.rowPosition == ProxyListRowPosition.single
          ? BorderSide(
              color: surge.separator.withValues(alpha: 0.78),
              width: 0.5,
            )
          : BorderSide.none,
      bottom:
          widget.rowPosition == ProxyListRowPosition.last ||
              widget.rowPosition == ProxyListRowPosition.single
          ? BorderSide(
              color: surge.separator.withValues(alpha: 0.78),
              width: 0.5,
            )
          : BorderSide.none,
    );
    final translucent =
        widget.material != null && widget.material != HeaderMaterial.solid;
    final empty = widget.renewed && widget.group.all.isEmpty;
    final card = Material(
      key: widget.key,
      color: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      borderRadius: radius,
      child: Ink(
        decoration: BoxDecoration(
          color: translucent ? null : surge.card,
          borderRadius: radius,
          border: border,
          boxShadow:
              !translucent &&
                  (widget.rowPosition == ProxyListRowPosition.first ||
                      widget.rowPosition == ProxyListRowPosition.single)
              ? [
                  BoxShadow(
                    color: surge.shadow.withValues(alpha: 0.10),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: SurgePressable(
          scaleFeedback: false,
          overlayInsets: EdgeInsets.symmetric(vertical: surge.spacing.hairline),
          overlayBaseColor: surge.card,
          onTap: empty ? null : () => _handleChange(groupName),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Consumer(
                        builder: (_, ref, _) {
                          final proxyName = empty ? '' : ref
                              .watch(selectedProxyNameProvider(groupName))
                              .takeFirstValid([]);
                          final displayLabel = empty
                              ? context.appLocalizations.proxyGroupEmpty
                              : proxyName.isEmpty
                              ? ''
                              : proxyFullDisplayName(
                                  visibleName: proxyName,
                                  resolved: ref.watch(
                                    realSelectedProxyStateProvider(proxyName),
                                  ),
                                );
                          final tooltipMessage = !empty && displayLabel.isNotEmpty
                              ? displayLabel
                              : groupName;
                          return LongPressFullText(
                            message: tooltipMessage,
                            onLongPress: () {
                              widget.labelPlaybackCoordinator.requestReplayFor(
                                groupName,
                              );
                            },
                            child: Row(
                              children: [
                                _buildIcon(),
                                Flexible(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (proxyDetailEnabled || empty)
                                        ProxyGroupTitle(
                                          name: groupName,
                                          type: widget.group.type,
                                        )
                                      else
                                        EmojiText(
                                          groupName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: context
                                              .typography
                                              .proxyGroupTitle
                                              .copyWith(
                                                color: surge.textPrimary,
                                              ),
                                        ),
                                      const SizedBox(height: 4),
                                      Flexible(
                                        child: ProxyHeaderSubtitle(
                                          groupType: groupType,
                                          displayLabel: displayLabel,
                                          ownerKey: groupName,
                                          order: widget.playbackOrder,
                                          coordinator:
                                              widget.labelPlaybackCoordinator,
                                          expanded: isExpand,
                                          hierarchy: proxyHierarchyEnabled,
                                          detail: proxyDetailEnabled || empty,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    if (!empty) _buildActions(context),
                  ],
                ),
              ),
              if (widget.showDivider)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 0,
                  child: Divider(
                    height: 0,
                    thickness: surge.spacing.hairline,
                    color: surge.separator,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return widget.enterAnimated ? FadeScaleEnterBox(child: card) : card;
  }

  Widget _buildActions(BuildContext context) {
    final dock = ProxyHeaderActions(
      detail: proxyDetailEnabled,
      hierarchy: proxyHierarchyEnabled,
      expanded: isExpand,
      toggleLabel: isExpand
          ? context.appLocalizations.collapse
          : context.appLocalizations.expand,
      onToggle: () => _handleChange(groupName),
      expandedActions: [
        if (isExpand || proxyDetailEnabled) ...[
          SoftOsDockButton(
            tooltip: context.appLocalizations.locateCurrentNode,
            icon: SurgeIcons.selector,
            iconSize: 15.5,
            onTap: () => widget.onScrollToSelected(groupName),
          ),
          const SoftOsDockDivider(height: 18),
          SoftOsDockButton(
            tooltip: context.appLocalizations.testLatency,
            icon: SurgeIcons.networkPing,
            iconSize: 15.5,
            onTap: _delayTest,
          ),
          const SoftOsDockDivider(height: 18),
        ],
      ],
    );
    final material = widget.material;
    if (material == null) return dock;
    return HeaderActionShield(
      enabled: material.protectsActions,
      height: SoftOsMetrics.of(context).value(34),
      card: SurgeTheme.of(context).card,
      child: dock,
    );
  }
}

class ProxyHeaderSubtitle extends StatelessWidget {
  const ProxyHeaderSubtitle({
    super.key,
    this.detail = false,
    required this.groupType,
    required this.displayLabel,
    required this.ownerKey,
    required this.order,
    required this.coordinator,
    required this.expanded,
    required this.hierarchy,
  });

  final String groupType;
  final bool detail;
  final String displayLabel;
  final String ownerKey;
  final int order;
  final ProxyLabelPlaybackCoordinator coordinator;
  final bool expanded;
  final bool hierarchy;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final style = context.typography.proxySelectorLabel;
    final type = Text(
      groupType,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style.copyWith(color: surge.textSecondary),
    );
    final path = ScrollingProxyLabel(
      text: displayLabel,
      ownerKey: ownerKey,
      order: order,
      enableInternalLongPress: false,
      coordinator: coordinator,
      replayToken: expanded,
      style: style.copyWith(
        color: surge.textPrimary.withValues(
          alpha: hierarchy || detail ? 0.86 : 0.78,
        ),
      ),
    );
    if (detail) {
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: displayLabel.isEmpty
            ? ExcludeSemantics(child: Text(' ', style: style))
            : path,
      );
    }
    if (!hierarchy) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          type,
          const SizedBox(width: 12),
          if (displayLabel.isNotEmpty) Flexible(child: path),
        ],
      );
    }
    if (displayLabel.isEmpty) return type;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: LayoutBuilder(
        builder: (_, constraints) {
          final width = constraints.maxWidth;
          if (width < 96) {
            return Semantics(label: groupType, child: path);
          }
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: path),
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: width * 0.38),
                child: type,
              ),
            ],
          );
        },
      ),
    );
  }
}

class ProxyHeaderActions extends StatelessWidget {
  const ProxyHeaderActions({
    super.key,
    this.detail = false,
    required this.hierarchy,
    required this.expanded,
    required this.toggleLabel,
    required this.onToggle,
    required this.expandedActions,
  });

  final bool hierarchy;
  final bool detail;
  final bool expanded;
  final String toggleLabel;
  final VoidCallback onToggle;
  final List<Widget> expandedActions;

  @override
  Widget build(BuildContext context) {
    final toggle = SoftOsDockButton(
      tooltip: toggleLabel,
      icon: !hierarchy && !detail && expanded
          ? SurgeIcons.collapse
          : SurgeIcons.expand,
      iconSize: hierarchy || detail ? 19 : 15.5,
      onTap: onToggle,
    );
    if (detail) {
      return ProxyActionGlass(
        expanded: expanded,
        actions: expandedActions,
        toggle: toggle,
      );
    }
    if (!hierarchy) {
      return SoftOsControlDock(
        height: 34,
        children: [...expandedActions, toggle],
      );
    }
    final width = SoftOsMetrics.of(
      context,
    ).value(SurgeTheme.of(context).controls.dockButtonWidth);
    // Keep the trailing control mounted when its two neighbours appear.
    return Stack(
      alignment: Alignment.centerRight,
      children: [
        if (expanded)
          SoftOsControlDock(
            height: 34,
            children: [
              ...expandedActions,
              SizedBox(width: width),
            ],
          ),
        AnimatedRotation(
          turns: expanded ? 0.5 : 0,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: toggle,
        ),
      ],
    );
  }
}
