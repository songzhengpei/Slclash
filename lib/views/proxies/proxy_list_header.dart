part of 'list.dart';

class ListHeader extends StatefulWidget {
  final Group group;

  final Function(String groupName) onChange;
  final Function(String groupName) onScrollToSelected;
  final bool isExpand;
  final ProxyListRowPosition rowPosition;
  final bool showDivider;

  final bool pinned;
  final int playbackOrder;
  final ProxyLabelPlaybackCoordinator labelPlaybackCoordinator;

  final bool paired;

  const ListHeader({
    this.paired = false,
    super.key,
    this.pinned = false,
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
  static final Set<String> _activeGroupTests = <String>{};

  String get icon => widget.group.icon;

  String get groupName => widget.group.name;

  bool get isExpand => widget.isExpand;

  Future<void> _delayTest() async {
    final name = groupName;
    if (!_activeGroupTests.add(name)) return;
    try {
      await delayTest(widget.group.all, widget.group.testUrl);
    } finally {
      _activeGroupTests.remove(name);
    }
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
    final translucent = widget.pinned;
    final inset = widget.paired ? ProxyPairRow.outerInset : 16.0;
    final empty = widget.group.all.isEmpty;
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
                padding: EdgeInsets.symmetric(horizontal: inset, vertical: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Consumer(
                        builder: (_, ref, _) {
                          final proxyName = empty
                              ? ''
                              : ref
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
                          final tooltipMessage =
                              !empty && displayLabel.isNotEmpty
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
                                      ProxyGroupTitle(
                                        name: groupName,
                                        type: widget.group.type,
                                      ),
                                      const SizedBox(height: 4),
                                      Flexible(
                                        child: ProxyHeaderSubtitle(
                                          displayLabel: displayLabel,
                                          ownerKey: groupName,
                                          order: widget.playbackOrder,
                                          coordinator:
                                              widget.labelPlaybackCoordinator,
                                          expanded: isExpand,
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
                  left: inset,
                  right: inset,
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
    return card;
  }

  Widget _buildActions(BuildContext context) {
    final dock = ProxyHeaderActions(
      expanded: isExpand,
      toggleLabel: isExpand
          ? context.appLocalizations.collapse
          : context.appLocalizations.expand,
      onToggle: () => _handleChange(groupName),
      expandedActions: [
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
    );
    if (!widget.pinned) return dock;
    return HeaderActionShield(
      height: SoftOsMetrics.of(context).value(34),
      card: SurgeTheme.of(context).card,
      child: dock,
    );
  }
}

class ProxyHeaderSubtitle extends StatelessWidget {
  const ProxyHeaderSubtitle({
    super.key,
    required this.displayLabel,
    required this.ownerKey,
    required this.order,
    required this.coordinator,
    required this.expanded,
  });

  final String displayLabel;
  final String ownerKey;
  final int order;
  final ProxyLabelPlaybackCoordinator coordinator;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final style = context.typography.proxySelectorLabel;
    final path = ScrollingProxyLabel(
      text: displayLabel,
      ownerKey: ownerKey,
      order: order,
      enableInternalLongPress: false,
      coordinator: coordinator,
      replayToken: expanded,
      style: style.copyWith(color: surge.textPrimary.withValues(alpha: .86)),
    );
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: displayLabel.isEmpty
          ? ExcludeSemantics(child: Text(' ', style: style))
          : path,
    );
  }
}

class ProxyHeaderActions extends StatelessWidget {
  const ProxyHeaderActions({
    super.key,
    required this.expanded,
    required this.toggleLabel,
    required this.onToggle,
    required this.expandedActions,
  });

  final bool expanded;
  final String toggleLabel;
  final VoidCallback onToggle;
  final List<Widget> expandedActions;

  @override
  Widget build(BuildContext context) {
    final toggle = SoftOsDockButton(
      tooltip: toggleLabel,
      icon: SurgeIcons.expand,
      iconSize: 19,
      onTap: onToggle,
    );
    return ProxyActionGlass(
      expanded: expanded,
      actions: expandedActions,
      toggle: toggle,
    );
  }
}
