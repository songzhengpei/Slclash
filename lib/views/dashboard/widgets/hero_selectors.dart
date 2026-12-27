part of 'surge_dashboard_hero.dart';

class _SubscriptionSelectorBar extends ConsumerWidget {
  const _SubscriptionSelectorBar({
    required this.profileLabel,
    required this.currentProfileId,
    required this.layout,
    required this.surfaceState,
  });

  final String profileLabel;
  final int? currentProfileId;
  final DashboardResponsiveLayout layout;
  final HeroLinkState surfaceState;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final surge = SurgeTheme.of(context);
    final brightness = Theme.of(context).brightness;
    final statusColor = HeroLivingSurface.secondaryInk(
      surfaceState,
      brightness,
      surge,
    );
    final titleColor = HeroLivingSurface.primaryInk(
      surfaceState,
      brightness,
      surge,
    );

    final title = context.typography.screenTitle.copyWith(color: titleColor);
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Tooltip(
            message: profileLabel,
            excludeFromSemantics: true,
            child: CompactProxyName(
              name: profileLabel,
              style: title,
              inline: true,

              trailingControl: true,
            ),
          ),
        ),
        SizedBox(width: layout.geometry(6)),
        AnimatedContainer(
          duration: SurgeMotion.reveal,
          child: SlIcon(
            SurgeIcons.expand,
            size: layout.geometry(14),
            color: statusColor,
          ),
        ),
      ],
    );

    return SurgePressable(
      onTap: () => _showSubscriptionSelectorSheet(context),
      behavior: HitTestBehavior.opaque,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: 1,
          child: content,
        ),
      ),
    );
  }

  void _showSubscriptionSelectorSheet(BuildContext context) {
    showSheet(
      context: context,
      props: const SheetProps(isScrollControlled: false, materialPreview: true),
      builder: (sheetContext) {
        return AdaptiveSheetScaffold(
          materialPreview: true,
          title: context.appLocalizations.selectProfile,
          appBarActions: const [],
          body: Consumer(
            builder: (context, ref, _) {
              final profiles = ref.watch(profilesProvider);
              final selectedId = ref.watch(currentProfileIdProvider);
              if (profiles.isEmpty) {
                return NullStatus(
                  label: sheetContext.appLocalizations.noProfiles,
                  emptyIcon: SurgeIcons.profiles,
                  compact: true,
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                itemCount: profiles.length,
                itemBuilder: (context, index) {
                  final profile = profiles[index];
                  final isSelected = profile.id == selectedId;
                  return DashboardSelectionRow(
                    name: profile.realLabel,
                    type: profile.type == ProfileType.url
                        ? 'URL'
                        : context.appLocalizations.local,
                    selected: isSelected,
                    onTap: () {
                      ref
                          .read(proxiesActionProvider.notifier)
                          .beginRuntimeProfileTransition(profile.id);
                      ref.read(currentProfileIdProvider.notifier).value =
                          profile.id;
                      Navigator.of(context).pop();
                    },
                  );
                },
              );
            },
          ),
        );
      },
    );
  }
}

class _HeroDockSection extends ConsumerWidget {
  const _HeroDockSection({
    required this.layout,
    required this.mode,
    required this.onChangeMode,
  });

  final DashboardResponsiveLayout layout;
  final Mode mode;
  final FutureOr<void> Function(Mode) onChangeMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(currentGroupsStateProvider).value;
    final currentGroupName = ref.watch(
      currentProfileProvider.select((state) => state?.currentGroupName ?? ''),
    );
    final selectedGroupName =
        currentGroupName.isNotEmpty &&
            groups.any((g) => g.name == currentGroupName)
        ? currentGroupName
        : (groups.isNotEmpty ? groups.first.name : '');

    final selectedProxyName = selectedGroupName.isNotEmpty
        ? ref.watch(selectedProxyNameProvider(selectedGroupName))
        : null;

    final groupName = selectedGroupName.isEmpty ? '–' : selectedGroupName;
    final nodeName = selectedProxyName == null || selectedProxyName.isEmpty
        ? '–'
        : selectedProxyName;

    return HeroControlDock(
      layout: layout,
      mode: mode,
      onChangeMode: onChangeMode,
      groupName: groupName,
      nodeName: nodeName,
      onGroupTap: () => _showHeroGroupSelectorSheet(context),
      onNodeTap: selectedGroupName.isNotEmpty
          ? () => _showHeroNodeSelectorSheet(
              context,
              ref,
              selectedGroupName,
              selectedProxyName ?? '',
            )
          : null,
    );
  }
}

void _showHeroGroupSelectorSheet(BuildContext context) {
  showSheet(
    context: context,
    props: const SheetProps(isScrollControlled: true, materialPreview: true),
    builder: (sheetContext) {
      return SizedBox(
        height: MediaQuery.of(context).size.height * 0.65,
        child: AdaptiveSheetScaffold(
          materialPreview: true,
          title: sheetContext.appLocalizations.proxyGroup,
          appBarActions: const [],
          body: Consumer(
            builder: (context, ref, _) {
              final groups = ref.watch(currentGroupsStateProvider).value;
              final currentGroupName = ref.watch(
                currentProfileProvider.select(
                  (state) => state?.currentGroupName ?? '',
                ),
              );
              final selectedGroupName =
                  currentGroupName.isNotEmpty &&
                      groups.any((g) => g.name == currentGroupName)
                  ? currentGroupName
                  : (groups.isNotEmpty ? groups.first.name : '');
              if (groups.isEmpty) {
                return NullStatus(
                  label: sheetContext.appLocalizations.noProxyGroups,
                  emptyIcon: SurgeIcons.proxyGroup,
                  compact: true,
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                itemCount: groups.length,
                itemBuilder: (context, index) {
                  final group = groups[index];
                  final isSelected = group.name == selectedGroupName;
                  return DashboardSelectionRow(
                    name: group.name,
                    type: group.type.name,
                    selected: isSelected,
                    onTap: () {
                      proxy_common.updateCurrentGroupName(group.name);
                      Navigator.of(context).pop();
                    },
                  );
                },
              );
            },
          ),
        ),
      );
    },
  );
}

void _showHeroNodeSelectorSheet(
  BuildContext context,
  WidgetRef ref,
  String groupName,
  String currentProxyName,
) {
  final groups = ref.read(groupsProvider);
  if (groups.isEmpty) return;
  final matchingGroups = groups.where((g) => g.name == groupName);
  final group = matchingGroups.isNotEmpty ? matchingGroups.first : groups.first;
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: previewSheetBarrier(context),
    sheetAnimationStyle: bottomSheetAnimationStyle(context),
    elevation: 0,
    builder: (_) => SizedBox(
      height: MediaQuery.of(context).size.height * 0.65,
      child: SheetProvider(
        type: SheetType.bottomSheet,
        child: DashboardNodeSelectionSheet(
          group: group,
          currentProxyName: currentProxyName,
        ),
      ),
    ),
  );
}
