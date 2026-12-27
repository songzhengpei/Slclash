part of 'rules.dart';

class _RuleTypeSelectedView extends ConsumerWidget {
  const _RuleTypeSelectedView();

  @override
  Widget build(BuildContext context, ref) {
    final isBottomSheet =
        SheetProvider.of(context)?.type == SheetType.bottomSheet;
    final height = isBottomSheet
        ? globalState.container.read(viewSizeProvider).height * 0.70
        : double.maxFinite;
    final currentRuleAction = ref.watch(
      ruleProvider.select((state) => state.ruleAction),
    );
    return AdaptiveSheetScaffold(
      nestedGlassClose: OverwriteGlass.of(context)?.close,
      materialPreview: OverwriteGlass.active(context),
      sheetTransparentToolBar: !OverwriteGlass.active(context),
      appBarActions: const [],
      body: SizedBox(
        height: height,
        child: ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 16).copyWith(
            bottom: 20,
            top: OverwriteGlass.top(context, context.sheetTopPadding),
          ),
          itemCount: RuleAction.editable.length,
          itemBuilder: (_, index) {
            final ruleAction = RuleAction.editable[index];
            final position = ItemPosition.get(
              index,
              RuleAction.editable.length,
            );
            return ItemPositionProvider(
              position: position,
              child: OverwriteListItem(
                margin: EdgeInsets.zero,
                onPressed: () {
                  Navigator.of(context).pop(ruleAction);
                },
                selected: ruleAction == currentRuleAction,
                subtitle: Text(
                  OverwriteGlass.active(context) &&
                          ruleAction == RuleAction.DOMAIN_REGEX
                      ? (Localizations.localeOf(context).languageCode == 'zh'
                            ? '用正则表达式匹配域名'
                            : 'Match domain names with a regular expression')
                      : ruleAction.getDesc(context),
                ),
                title: Text(
                  ruleAction == RuleAction.REMATCH_NAME
                      ? ruleAction.value
                      : ruleAction.name,
                ),
                trailing: ruleAction == currentRuleAction
                    ? const OverwriteCheck()
                    : null,
              ),
            );
          },
        ),
      ),
      title: _ruleTypeLabel(context),
    );
  }
}

class _RuleTargetSelectedView extends ConsumerWidget {
  const _RuleTargetSelectedView();

  Widget _buildItem({
    required String title,
    String? subtitle,
    required ItemPosition position,
    bool isSelected = true,
    final VoidCallback? onPressed,
  }) {
    return ItemPositionProvider(
      position: position,
      child: OverwriteListItem(
        margin: EdgeInsets.zero,
        onPressed: onPressed,
        subtitle: subtitle != null ? Text(subtitle) : null,
        title: TooltipText(
          text: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        selected: isSelected,
        trailing: isSelected ? const OverwriteCheck() : null,
      ),
    );
  }

  void _handleSelected(BuildContext context, String target) {
    Navigator.of(context).pop(target);
  }

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final isBottomSheet =
        SheetProvider.of(context)?.type == SheetType.bottomSheet;
    final profileId = ProfileIdProvider.of(context)!.profileId;
    final height = isBottomSheet
        ? globalState.container.read(viewSizeProvider).height * 0.70
        : double.maxFinite;
    final vm2 = ref.watch(
      customOverwriteDateProvider(profileId).select((state) {
        return VM2(state.proxies, state.proxyGroups);
      }),
    );
    final proxies = vm2.a;
    final proxyGroups = vm2.b;
    final headerPadding = OverwriteGlass.active(context)
        ? const EdgeInsets.fromLTRB(12, 14, 12, 8)
        : null;
    final currentRuleTarget = ref.watch(
      ruleProvider.select((state) => state.ruleTarget),
    );
    return AdaptiveSheetScaffold(
      nestedGlassClose: OverwriteGlass.of(context)?.close,
      materialPreview: OverwriteGlass.active(context),
      sheetTransparentToolBar: !OverwriteGlass.active(context),
      appBarActions: const [],
      body: SizedBox(
        height: height,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: SizedBox(
                height: OverwriteGlass.top(context, context.sheetTopPadding),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: InfoHeader(
                  padding: headerPadding,
                  info: Info(label: appLocalizations.basicStrategy),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.builder(
                itemBuilder: (_, index) {
                  final target = RuleTarget.routingTargets[index];
                  final position = ItemPosition.get(
                    index,
                    RuleTarget.routingTargets.length,
                  );
                  return _buildItem(
                    title: target,
                    position: position,
                    onPressed: () {
                      _handleSelected(context, target);
                    },
                    isSelected: currentRuleTarget == target,
                  );
                },
                itemCount: RuleTarget.routingTargets.length,
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: InfoHeader(
                  padding: headerPadding,
                  info: Info(label: appLocalizations.ruleTarget),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.builder(
                itemBuilder: (_, index) {
                  final proxyGroup = proxyGroups[index];
                  final position = ItemPosition.get(index, proxyGroups.length);
                  return _buildItem(
                    title: proxyGroup.name,
                    subtitle: proxyGroup.type.name,
                    position: position,
                    onPressed: () {
                      _handleSelected(context, proxyGroup.name);
                    },
                    isSelected: currentRuleTarget == proxyGroup.name,
                  );
                },
                itemCount: proxyGroups.length,
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: InfoHeader(
                  padding: headerPadding,
                  info: Info(label: appLocalizations.proxies),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.builder(
                itemBuilder: (_, index) {
                  final proxy = proxies[index];
                  final position = ItemPosition.get(index, proxies.length);
                  return _buildItem(
                    title: proxy.name,
                    subtitle: proxy.type,
                    position: position,
                    onPressed: () {
                      _handleSelected(context, proxy.name);
                    },
                    isSelected: currentRuleTarget == proxy.name,
                  );
                },
                itemCount: proxies.length,
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 16)),
          ],
        ),
      ),
      title: appLocalizations.splitStrategy,
    );
  }
}

class _RuleProviderSelectedView extends ConsumerWidget {
  const _RuleProviderSelectedView();

  Widget _buildItem({
    required Widget title,
    final VoidCallback? onPressed,
    bool isSelected = false,
  }) {
    return OverwriteListItem(
      margin: EdgeInsets.zero,
      onPressed: onPressed,
      selected: isSelected,
      trailing: isSelected ? const OverwriteCheck() : null,
      title: title,
    );
  }

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final isBottomSheet =
        SheetProvider.of(context)?.type == SheetType.bottomSheet;
    final profileId = ProfileIdProvider.of(context)!.profileId;
    final height = isBottomSheet
        ? globalState.container.read(viewSizeProvider).height * 0.70
        : double.maxFinite;
    final ruleProviders = ref
        .watch(
          clashConfigProvider(
            profileId,
          ).select((state) => VM(state.value?.ruleProviders ?? [])),
        )
        .a;
    final currentRuleProvider = ref.watch(
      ruleProvider.select((state) => state.ruleProvider),
    );
    return AdaptiveSheetScaffold(
      nestedGlassClose: OverwriteGlass.of(context)?.close,
      materialPreview: OverwriteGlass.active(context),
      sheetTransparentToolBar: !OverwriteGlass.active(context),
      appBarActions: const [],
      body: SizedBox(
        height: height,
        child: ruleProviders.isEmpty
            ? NullStatus(
                compact: true,
                emptyIcon: SurgeIcons.rule,
                label: appLocalizations.nullTip(appLocalizations.ruleProviders),
              )
            : ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 16).copyWith(
                  bottom: 20,
                  top: OverwriteGlass.top(context, context.sheetTopPadding),
                ),
                itemCount: ruleProviders.length,
                itemBuilder: (_, index) {
                  final ruleProvider = ruleProviders[index];
                  final position = ItemPosition.get(
                    index,
                    ruleProviders.length,
                  );
                  return ItemPositionProvider(
                    position: position,
                    child: _buildItem(
                      onPressed: () {
                        Navigator.of(context).pop(ruleProvider);
                      },
                      title: Text(ruleProvider),
                      isSelected: currentRuleProvider == ruleProvider,
                    ),
                  );
                },
              ),
      ),
      title: appLocalizations.ruleSet,
    );
  }
}

class _SubRuleSelectedView extends ConsumerWidget {
  const _SubRuleSelectedView();

  Widget _buildItem({
    required Widget title,
    final VoidCallback? onPressed,
    bool isSelected = false,
  }) {
    return OverwriteListItem(
      margin: EdgeInsets.zero,
      selected: isSelected,
      onPressed: onPressed,
      title: title,
      trailing: isSelected ? const OverwriteCheck() : null,
    );
  }

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final isBottomSheet =
        SheetProvider.of(context)?.type == SheetType.bottomSheet;
    final profileId = ProfileIdProvider.of(context)!.profileId;
    final height = isBottomSheet
        ? globalState.container.read(viewSizeProvider).height * 0.70
        : double.maxFinite;

    final subRules = ref
        .watch(
          clashConfigProvider(
            profileId,
          ).select((state) => VM(state.value?.subRules ?? [])),
        )
        .a;
    final currentSubRule = ref.watch(
      ruleProvider.select((state) => state.subRule),
    );
    return AdaptiveSheetScaffold(
      nestedGlassClose: OverwriteGlass.of(context)?.close,
      materialPreview: OverwriteGlass.active(context),
      sheetTransparentToolBar: !OverwriteGlass.active(context),
      appBarActions: const [],
      body: SizedBox(
        height: height,
        child: subRules.isEmpty
            ? NullStatus(
                compact: true,
                emptyIcon: SurgeIcons.rule,
                label: appLocalizations.subRuleEmpty,
              )
            : ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 16).copyWith(
                  bottom: 20,
                  top: OverwriteGlass.top(context, context.sheetTopPadding),
                ),
                itemCount: subRules.length,
                itemBuilder: (_, index) {
                  final subRule = subRules[index];
                  final position = ItemPosition.get(index, subRules.length);
                  return ItemPositionProvider(
                    position: position,
                    child: _buildItem(
                      onPressed: () {
                        Navigator.of(context).pop(subRule);
                      },
                      title: Text(subRule),
                      isSelected: currentSubRule == subRule,
                    ),
                  );
                },
              ),
      ),
      title: appLocalizations.subRule,
    );
  }
}

bool _handleSaveRule(BuildContext context, WidgetRef ref) {
  final rule = ref.read(ruleProvider);
  final appLocalizations = context.appLocalizations;
  if (rule.ruleAction != RuleAction.MATCH &&
      rule.realContent?.isNotEmpty != true) {
    globalState.showMessage(
      cancelable: false,
      message: TextSpan(
        text: rule.ruleAction == RuleAction.RULE_SET
            ? appLocalizations.proxyProvidersNotEmpty
            : appLocalizations.contentNotEmpty,
      ),
    );
    return false;
  }
  if (rule.realTarget?.isNotEmpty != true) {
    globalState.showMessage(
      cancelable: false,
      message: TextSpan(
        text: rule.ruleAction == RuleAction.SUB_RULE
            ? appLocalizations.subRuleNotEmpty
            : appLocalizations.splitStrategyNotEmpty,
      ),
    );
    return false;
  }
  final profileId = ProfileIdProvider.of(context)!.profileId;
  Rule addedRule = rule;
  if (rule.id == -1) {
    addedRule = rule.copyWith(id: snowflake.id);
  }
  ref.read(profileCustomRulesProvider(profileId).notifier).put(addedRule);
  return true;
}
