part of 'profiles.dart';

Future<List<Proxy>> _readPreview(int id, List<Group> groups) async {
  // The resolver can recover a runtime failure through the offline profile or
  // groups. An empty fallback alone cannot confirm that the runtime is empty.
  var runtimeFailed = false;
  final proxies = await loadProfileLeafProxies(
    profileId: id,
    currentProfileId: id,
    fallbackGroups: groups,
    runtimeLoader: () async {
      try {
        return await coreController.getRuntimeLeafProxies();
      } catch (_) {
        runtimeFailed = true;
        rethrow;
      }
    },
  );
  if (runtimeFailed && proxies.isEmpty) {
    throw StateError('Runtime nodes unavailable');
  }
  return proxies;
}

class ProfileNodePreview extends StatefulWidget {
  const ProfileNodePreview({
    super.key,
    required this.profileId,
    this.source,
    required this.expanded,
    required this.groups,
    required this.owner,
    required this.freshness,
    this.load = _readPreview,
  });

  final int profileId;
  final (String, DateTime?)? source;
  final bool expanded;
  final List<Group> groups;
  final int? owner;
  final ProxyGroupsFreshnessState freshness;
  final Future<List<Proxy>> Function(int, List<Group>) load;

  @override
  State<ProfileNodePreview> createState() => _ProfileNodePreviewState();
}

class _ProfileNodePreviewState extends State<ProfileNodePreview> {
  int _generation = 0;
  List<Proxy>? _nodes;
  bool _failed = false;
  bool _fromGroups = false;

  // A failed snapshot refresh does not invalidate groups already owned by
  // this profile. Match the active-profile indicator above the preview.
  bool get _ready =>
      widget.owner == widget.profileId &&
      (widget.groups.isNotEmpty ||
          widget.freshness == ProxyGroupsFreshnessState.fresh ||
          widget.freshness == ProxyGroupsFreshnessState.stale);

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(ProfileNodePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed =
        widget.profileId != oldWidget.profileId ||
        widget.source != oldWidget.source ||
        widget.groups != oldWidget.groups ||
        widget.owner != oldWidget.owner;
    // Once the runtime is fresh, replace any offline result the resolver may
    // have returned while the group snapshot was still being refreshed.
    final becameFresh =
        widget.freshness == ProxyGroupsFreshnessState.fresh &&
        oldWidget.freshness != widget.freshness;
    if (changed || becameFresh) _nodes = null;
    if (changed ||
        widget.expanded != oldWidget.expanded ||
        widget.freshness != oldWidget.freshness) {
      _refresh();
    }
  }

  void _refresh() {
    _generation++;
    if (!widget.expanded || !_ready) return;
    if (!_fromGroups && (_nodes?.isNotEmpty ?? false)) return;
    _nodes = null;
    _failed = false;
    _fromGroups = false;
    unawaited(_read(_generation));
  }

  Future<void> _read(int generation) async {
    bool active() => mounted && generation == _generation;
    const backoff = [Duration(milliseconds: 400), Duration(seconds: 1)];
    for (var attempt = 0; attempt <= backoff.length; attempt++) {
      if (attempt > 0) await Future<void>.delayed(backoff[attempt - 1]);
      if (!active()) return;
      try {
        final nodes = await widget
            .load(widget.profileId, widget.groups)
            .timeout(const Duration(seconds: 8));
        if (!active()) return;
        if (nodes.isEmpty && attempt < backoff.length) continue;
        setState(() {
          _fromGroups = nodes.isEmpty && widget.groups.isNotEmpty;
          final visible = _fromGroups
              ? getLeafProxiesFromGroups(widget.groups)
              : nodes;
          // Runtime delay and selection APIs address a leaf by name.
          final seen = <String>{};
          _nodes = visible.where((item) => seen.add(item.name)).toList();
        });
      } catch (_) {
        if (!active()) return;
        setState(() {
          _nodes = getLeafProxiesFromGroups(widget.groups);
          _fromGroups = _nodes!.isNotEmpty;
          _failed = !_fromGroups;
        });
      }
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final l10n = context.appLocalizations;
    final nodes = _nodes;
    final message = switch (widget.freshness) {
      ProxyGroupsFreshnessState.failed when !_ready => l10n.unavailable,
      _ when !_ready => l10n.notReady,
      _ when _failed => l10n.unavailable,
      _ when nodes == null => l10n.readingCurrentProfileNodes,
      _ when nodes.isEmpty && widget.groups.isNotEmpty => l10n.notReady,
      _ when nodes.isEmpty => l10n.currentProfileHasNoNodes,
      _ => null,
    };
    return IgnorePointer(
      ignoring: !widget.expanded,
      child: SurgeAnimatedReveal(
        visible: widget.expanded,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Divider(
                height: 1,
                thickness: surge.spacing.hairline,
                color: surge.separator.withValues(alpha: .55),
              ),
              if (message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Text(
                    message,
                    style: context.typography.supporting.copyWith(
                      color: surge.textSecondary,
                    ),
                  ),
                )
              else
                _PreviewWindow(nodes: nodes!),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewWindow extends StatefulWidget {
  const _PreviewWindow({required this.nodes});

  final List<Proxy> nodes;

  @override
  State<_PreviewWindow> createState() => _PreviewWindowState();
}

class _PreviewWindowState extends State<_PreviewWindow> {
  final _scroll = ScrollController(keepScrollOffset: false);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nodes = widget.nodes;
    final surge = SurgeTheme.of(context);
    final title = context.typography.compactRowTitle.copyWith(
      color: surge.textPrimary,
    );
    final detail = context.typography.proxyCardSubtitle.copyWith(
      color: surge.textSecondary,
    );
    double height(TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: 'Hg节点', style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final result = painter.height;
      painter.dispose();
      return result;
    }

    final detailExtent = height(detail) + 2;
    final extent = math.max(54.0, height(title) + detailExtent + 14);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Flexible(
                    child: Text(
                      context.appLocalizations.nodeList,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.typography.itemLabel.copyWith(
                        color: surge.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    '${nodes.length}',
                    style: context.typography.countLabel.copyWith(
                      color: surge.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _ProfileProxyTestAllButton(proxies: nodes, refined: true),
          ],
        ),
        SizedBox(
          height: math.min(5, nodes.length) * extent,
          child: RawScrollbar(
            controller: _scroll,
            radius: const Radius.circular(2),
            thickness: 3,
            thumbColor: surge.textSecondary.withValues(alpha: .42),
            child: ListView.builder(
              controller: _scroll,
              padding: EdgeInsets.zero,
              itemExtent: extent,
              itemCount: nodes.length,
              itemBuilder: (context, index) {
                final proxy = nodes[index];
                return DecoratedBox(
                  decoration: BoxDecoration(
                    border: index == 0
                        ? null
                        : Border(
                            top: BorderSide(
                              width: surge.spacing.hairline,
                              color: surge.separator.withValues(alpha: .35),
                            ),
                          ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Expanded(
                          child: LongPressFullText(
                            message: proxy.name,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                CompactProxyName(
                                  name: proxy.name,
                                  style: title,
                                  refined: true,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  proxy.type,
                                  style: detail,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _ProfileDelayBadge(
                          proxy: proxy,
                          lineAreaHeight: extent - detailExtent,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
