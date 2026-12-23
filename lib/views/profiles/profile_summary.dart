part of 'profiles.dart';

class _CurrentProfileSummary extends StatelessWidget {
  const _CurrentProfileSummary({
    required this.profile,
    required this.profiles,
    required this.expanded,
    required this.onExpandChanged,
  });

  final Profile profile;
  final List<Profile> profiles;
  final bool expanded;
  final VoidCallback onExpandChanged;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return SurgeCard(
      shadow: true,
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _CurrentProfileTitle(profile: profile),
                const SizedBox(height: 8),
                _CurrentProfileDetails(profile: profile),
                const SizedBox(height: 10),
                Divider(
                  height: 1,
                  thickness: surge.spacing.hairline,
                  color: surge.separator.withValues(alpha: 0.62),
                ),
              ],
            ),
          ),
          _MediaCheckCompactRow(profile: profile, profiles: profiles),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 44, end: 16),
            child: Divider(
              height: 1,
              thickness: surge.spacing.hairline,
              color: surge.separator.withValues(alpha: 0.62),
            ),
          ),
          _CurrentProfileExpandButton(
            expanded: expanded,
            onTap: onExpandChanged,
          ),
          Consumer(
            builder: (_, ref, _) {
              final id = profile.id;
              return ProfileNodePreview(
                key: ValueKey(id),
                profileId: id,
                expanded: expanded,
                groups: ref.watch(groupsProvider),
                owner: ref.watch(groupsOwnerProfileIdProvider),
                freshness: ref.watch(proxyGroupsSnapshotProvider).freshness,
              );
            },
          ),
        ],
      ),
    );
  }
}

class _CurrentProfileDetails extends StatelessWidget {
  const _CurrentProfileDetails({required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final infoStyle = context.typography.detailLabel.copyWith(
      color: surge.textSecondary,
    );

    return Row(
      children: [
        SlIcon(
          SurgeIcons.schedule,
          size: 14,
          color: surge.textSecondary.withValues(alpha: 0.82),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: LastUpdateTimeText(
            lastUpdateDate: profile.lastUpdateDate,
            style: infoStyle,
          ),
        ),
      ],
    );
  }
}

class _CurrentProfileTitle extends ConsumerWidget {
  const _CurrentProfileTitle({required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final surge = SurgeTheme.of(context);
    final profileId = profile.id;
    final snapshot = ref.watch(proxyGroupsSnapshotProvider);
    final groupsOwnerProfileId = ref.watch(groupsOwnerProfileIdProvider);
    final groups = ref.watch(groupsProvider);
    final hasCurrentGroups =
        groupsOwnerProfileId == profileId && groups.isNotEmpty;

    late final String label;
    late final Color color;
    late final IconData? icon;

    final active =
        hasCurrentGroups ||
        (snapshot.hydrated &&
            groupsOwnerProfileId == profileId &&
            (snapshot.freshness == ProxyGroupsFreshnessState.fresh ||
                snapshot.freshness == ProxyGroupsFreshnessState.stale));
    if (active) {
      label = context.appLocalizations.currentlyUsed;
      color = surge.semantic.state.profileActive;
      icon = null;
    } else if (snapshot.freshness == ProxyGroupsFreshnessState.refreshing ||
        (groupsOwnerProfileId != null && groupsOwnerProfileId != profileId)) {
      label = context.appLocalizations.switching;
      color = surge.primary;
      icon = null;
    } else if (snapshot.freshness == ProxyGroupsFreshnessState.failed) {
      label = context.appLocalizations.unavailable;
      color = surge.red;
      icon = SurgeIcons.error;
    } else {
      label = context.appLocalizations.notReady;
      color = surge.textSecondary;
      icon = SurgeIcons.schedule;
    }

    final hideStatus = active;
    final title = Text(
      profile.realLabel,
      semanticsLabel: hideStatus ? '${profile.realLabel}, $label' : null,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: (context.typography.rootAppBarTitle).copyWith(
        color: surge.textPrimary,
      ),
    );
    if (hideStatus) return SizedBox(width: double.infinity, child: title);

    final loading = !active && icon == null;
    final status = _buildStatus(context, label, color, icon, loading);
    return LayoutBuilder(
      builder: (_, bounds) => Row(
        children: [
          Expanded(child: title),
          const SizedBox(width: 12),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: bounds.maxWidth / 2),
            child: status,
          ),
        ],
      ),
    );
  }

  Widget _buildStatus(
    BuildContext context,
    String label,
    Color color,
    IconData? icon,
    bool loading,
  ) {
    final surge = SurgeTheme.of(context);
    final ink = Color.lerp(surge.textSecondary, surge.textPrimary, .54);
    final style = context.typography.previewLabel.copyWith(color: ink);
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (loading && !MediaQuery.disableAnimationsOf(context))
            SizedBox.square(
              dimension: 14,
              child: CircularProgressIndicator(strokeWidth: 1.5, color: color),
            )
          else
            SlIcon(icon ?? SurgeIcons.sync, size: 17, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
        ],
      ),
    );
  }
}

class _CurrentProfileExpandButton extends StatelessWidget {
  const _CurrentProfileExpandButton({
    required this.expanded,

    required this.onTap,
  });

  final bool expanded;

  final VoidCallback onTap;

  String _label(BuildContext context) {
    if (expanded) {
      return Localizations.localeOf(context).languageCode == 'zh'
          ? '收起当前订阅节点'
          : 'Hide profile nodes';
    }
    return context.appLocalizations.expandCurrentProfileNodes;
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Semantics(
      button: true,
      enabled: true,
      expanded: expanded,
      child: SurgePressable(
        enabled: true,
        compact: true,
        behavior: HitTestBehavior.opaque,
        scaleFeedback: false,
        overlayInsets: EdgeInsets.only(top: surge.spacing.hairline),
        overlayBaseColor: surge.card,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: 52,
            maxHeight: double.infinity,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const _ProfileEntryIcon(SurgeIcons.hub),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _label(context),
                    style: context.typography.itemLabel.copyWith(
                      color: surge.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IgnorePointer(
                  child: AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : SurgeMotion.reveal,
                    child: _ProfileRoundIcon(
                      SurgeIcons.expand,
                      ink: surge.semantic.palette.file,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileProxyTestAllButton extends StatefulWidget {
  const _ProfileProxyTestAllButton({required this.proxies});

  final List<Proxy> proxies;

  @override
  State<_ProfileProxyTestAllButton> createState() =>
      _ProfileProxyTestAllButtonState();
}

class _ProfileProxyTestAllButtonState
    extends State<_ProfileProxyTestAllButton> {
  var _testing = false;

  Future<void> _handleTestAll() async {
    if (_testing) return;
    setState(() {
      _testing = true;
    });
    try {
      await delayTest(widget.proxies);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final label = context.appLocalizations.testAllLatencies;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: SurgePressable(
        semanticLabel: label,
        compact: true,
        enabled: !_testing,
        borderRadius: BorderRadius.circular(22),
        onTap: _handleTestAll,
        child: _testing
            ? SizedBox.square(
                dimension: 44,
                child: Center(
                  child: SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.6,
                      color: surge.textSecondary,
                    ),
                  ),
                ),
              )
            : const _ProfileRoundIcon(SurgeIcons.networkPing),
      ),
    );
  }
}

class _ProfileDelayBadge extends ConsumerWidget {
  const _ProfileDelayBadge({required this.proxy, required this.lineAreaHeight});

  final Proxy proxy;
  final double lineAreaHeight;

  Future<void> _handleTest(WidgetRef ref) async {
    final testUrl = ref.read(realTestUrlProvider(null));
    final proxiesAction = ref.read(proxiesActionProvider.notifier);
    final identity = proxiesAction.captureRuntimeProfileIdentity();
    if (identity == null || !proxiesAction.isRuntimeIdentityActive(identity)) {
      return;
    }
    proxiesAction.setDelayForRuntimeIdentity(
      identity,
      Delay(url: testUrl, name: proxy.name, value: 0),
    );
    try {
      proxiesAction.setDelayForRuntimeIdentity(
        identity,
        await coreController.getDelay(testUrl, proxy.name),
      );
    } catch (e) {
      commonPrint.log('_ProfileDelayBadge test failed for ${proxy.name}: $e');
      proxiesAction.setDelayForRuntimeIdentity(
        identity,
        Delay(url: testUrl, name: proxy.name, value: -1),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final delay = ref.watch(
      delayProvider(proxyName: proxy.name, testUrl: null),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
      child: ProxyDelayPill(
        delay: delay,
        compact: true,

        lineAreaHeight: lineAreaHeight,
        selected: false,
        onTap: () => _handleTest(ref),
      ),
    );
  }
}
