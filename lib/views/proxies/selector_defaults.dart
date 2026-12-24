part of 'setting.dart';

final _manualSelectors = Provider.autoDispose<Map<String, String>>((ref) {
  final owner = ref.watch(groupsOwnerProfileIdProvider);
  if (owner == null || owner != ref.watch(currentProfileIdProvider)) {
    return const {};
  }
  final selected = ref.watch(selectedMapProvider);
  return {
    for (final group in ref.watch(groupsProvider))
      if (group.type == GroupType.Selector &&
          selected[group.name]?.isNotEmpty == true)
        group.name: selected[group.name]!,
  };
});

String _restoreLabel(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'zh'
    ? '恢复订阅默认'
    : 'Restore defaults';

BoxDecoration _groupSurface(BuildContext context) {
  final surge = SurgeTheme.of(context);
  final radius = BorderRadius.circular(surge.radii.card);
  return sheetGlassDecoration(
        context,
        radius: radius,
        borderWidth: surge.spacing.hairline,
      ) ??
      BoxDecoration(color: surge.card, borderRadius: radius);
}

class ProxySettingsSheet extends StatefulWidget {
  const ProxySettingsSheet({
    super.key,
    required this.columns,
    this.onColumnsChanged,
  });
  final int columns;
  final ValueChanged<int>? onColumnsChanged;

  @override
  State<ProxySettingsSheet> createState() => _ProxySettingsSheetState();
}

class _ProxySettingsSheetState extends State<ProxySettingsSheet> {
  RuntimeProfileIdentity? _picker;

  void _back() => setState(() => _picker = null);

  @override
  Widget build(BuildContext context) {
    final picker = _picker;
    final sheet = SheetProvider.of(context)!;
    return PopScope(
      canPop: picker == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _picker != null) _back();
      },
      child: sheet.copyWith(
        nestedNavigatorPop: picker == null ? null : ([_]) => _back(),
        child: AdaptiveSheetScaffold(
          title: picker == null
              ? context.appLocalizations.settings
              : _restoreLabel(context),
          materialPreview: true,
          backAction: picker == null ? null : _back,
          surfaceColor: SurgeTheme.of(context).background,
          body: AnimatedSize(
            alignment: Alignment.topCenter,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : SurgeMotion.container,
            curve: SurgeMotion.stateCurve,
            child: picker == null
                ? ProxiesSetting(
                    columns: widget.columns,
                    onColumnsChanged: widget.onColumnsChanged,
                    onRestore: (identity) => setState(() => _picker = identity),
                  )
                : _RestoreDefaultsList(
                    picker,
                    onRestore: (actions, group) {
                      if (_picker != picker) return;
                      _back();
                      actions.restoreSelectorDefault(group);
                    },
                  ),
          ),
        ),
      ),
    );
  }
}

class _RestoreDefaultsEntry extends ConsumerWidget {
  const _RestoreDefaultsEntry(this.open);

  final ValueChanged<RuntimeProfileIdentity> open;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(_manualSelectors).length;
    if (count == 0) return const SizedBox.shrink();
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final surge = SurgeTheme.of(context);
    final surface = _groupSurface(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 18),
        _SettingTitle(zh ? '代理组' : context.appLocalizations.proxyGroup),
        const SizedBox(height: _segmentTrackInset),
        DecoratedBox(
          decoration: surface,
          child: SurgePressable(
            scaleFeedback: false,
            borderRadius: surface.borderRadius!,
            onTap: () {
              final identity = ref
                  .read(proxiesActionProvider.notifier)
                  .captureRuntimeProfileIdentity();
              if (identity == null ||
                  identity.profileId !=
                      ref.read(groupsOwnerProfileIdProvider)) {
                return;
              }
              open(identity);
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  spacing: 6,
                  children: [
                    Expanded(
                      child: Text(
                        _restoreLabel(context),
                        style: context.typography.rowTitle.copyWith(
                          color: surge.textPrimary,
                        ),
                      ),
                    ),
                    Text(
                      zh ? '$count 组' : '$count',
                      style: context.typography.supporting.copyWith(
                        color: surge.textSecondary,
                      ),
                    ),
                    SlIcon(
                      SurgeIcons.chevronRight,
                      size: 18,
                      color: surge.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _RestoreDefaultsList extends ConsumerWidget {
  const _RestoreDefaultsList(this.identity, {required this.onRestore});

  final RuntimeProfileIdentity identity;
  final void Function(ProxiesAction actions, String group) onRestore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final surge = SurgeTheme.of(context);
    final detail = context.typography.supporting.copyWith(
      color: Color.lerp(surge.textSecondary, surge.textPrimary, .25),
    );
    final groups = ref.watch(_manualSelectors);
    final actions = ref.read(proxiesActionProvider.notifier);
    final valid =
        actions.isRuntimeIdentityCurrent(identity) &&
        ref.watch(groupsOwnerProfileIdProvider) == identity.profileId;
    if (!valid || groups.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 36),
        child: Text(
          !valid
              ? (zh ? '订阅已切换' : 'Profile changed')
              : (zh ? '没有手动选择的组' : 'No manual selections'),
          style: detail,
        ),
      );
    }
    void restore(MapEntry<String, String> choice) {
      // A replacement profile can have the same group names or even reuse an ID.
      if (!context.mounted ||
          ModalRoute.of(context)?.isCurrent != true ||
          !actions.isRuntimeIdentityCurrent(identity) ||
          ref.read(_manualSelectors)[choice.key] != choice.value) {
        return;
      }
      onRestore(actions, choice.key);
    }

    final choices = groups.entries.toList();
    return CustomScrollView(
      shrinkWrap: true,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
          sliver: DecoratedSliver(
            decoration: _groupSurface(context),
            sliver: SliverList.separated(
              itemCount: choices.length,
              separatorBuilder: (_, _) => Divider(
                height: 0,
                indent: 14,
                endIndent: 14,
                thickness: .5,
                color: surge.separator.withValues(alpha: .55),
              ),
              itemBuilder: (context, index) {
                final choice = choices[index];
                return Semantics(
                  excludeSemantics: true,
                  button: true,
                  label: zh
                      ? '恢复${choice.key}的订阅默认'
                      : 'Restore default for ${choice.key}',
                  value: choice.value,
                  onTap: () => restore(choice),
                  child: SurgePressable(
                    key: ValueKey(choice.key),
                    scaleFeedback: false,
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => restore(choice),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        spacing: 12,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 5,
                              children: [
                                Text(
                                  choice.key,
                                  style: context.typography.rowTitle.copyWith(
                                    color: surge.textPrimary,
                                  ),
                                ),
                                Text(choice.value, style: detail),
                              ],
                            ),
                          ),
                          SlIcon(
                            SurgeIcons.undo,
                            size: 19,
                            color: surge.textSecondary,
                          ),
                        ],
                      ),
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
