part of 'rules.dart';

class _AddOrEditRuleView extends ConsumerStatefulWidget {
  const _AddOrEditRuleView();

  @override
  ConsumerState<_AddOrEditRuleView> createState() => _AddOrEditRuleViewState();
}

class _AddOrEditRuleViewState extends ConsumerState<_AddOrEditRuleView> {
  Widget _buildItem({
    required Widget title,
    Widget? trailing,
    bool? invalid,
    final VoidCallback? onPressed,
  }) {
    return OverwriteListItem(
      invalid: invalid ?? false,
      onPressed: onPressed,
      title: title,
      trailing: trailing,
    );
  }

  Future<void> _handleSelectedType() async {
    final res = await Navigator.of(context).push(
      PagedSheetRoute(builder: (context) => const _RuleTypeSelectedView()),
    );
    if (res == null) {
      return;
    }
    ref
        .read(ruleProvider.notifier)
        .update((state) => state.copyWith(ruleAction: res));
  }

  Widget _buildTypeItem(RuleAction action) {
    return _buildItem(
      title: Text(_ruleTypeLabel(context)),
      onPressed: () {
        _handleSelectedType();
      },
      trailing: Row(
        spacing: 4,
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              action == RuleAction.REMATCH_NAME ? action.value : action.name,
              style: context.textTheme.bodyLarge?.copyWith(
                color: SurgeTheme.of(context).textSecondary,
              ),
            ),
          ),
          const SlIcon(SurgeIcons.forward),
        ],
      ),
    );
  }

  Widget _buildContentItem(String? content) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.content),
      trailing: SurgeInlineTextFormField(
        initialValue: content,
        keyboardType: TextInputType.name,
        onChanged: (value) {
          ref
              .read(ruleProvider.notifier)
              .update((state) => state.copyWith(content: value));
        },
        hintText: appLocalizations.inputRuleContent,
      ),
    );
  }

  Future<void> _handleSelectedRuleProvider() async {
    final res = await Navigator.of(context).push(
      PagedSheetRoute(builder: (context) => const _RuleProviderSelectedView()),
    );
    if (res == null) {
      return;
    }
    ref
        .read(ruleProvider.notifier)
        .update((state) => state.copyWith(ruleProvider: res));
  }

  Widget _buildRuleProviderItem(String? ruleProvider) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.ruleSet),
      onPressed: _handleSelectedRuleProvider,
      trailing: Row(
        spacing: 4,
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: TooltipText(
              text: Text(
                ruleProvider ?? appLocalizations.selectRuleSet,
                maxLines: 1,
                style: context.textTheme.bodyLarge?.copyWith(
                  color: SurgeTheme.of(context).textSecondary,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
          const SlIcon(SurgeIcons.forward),
        ],
      ),
    );
  }

  Future<void> _handleSelectedTarget() async {
    final res = await Navigator.of(context).push(
      PagedSheetRoute(builder: (context) => const _RuleTargetSelectedView()),
    );
    if (res == null) {
      return;
    }
    ref
        .read(ruleProvider.notifier)
        .update((state) => state.copyWith(ruleTarget: res));
  }

  Widget _buildTargetItem(int profileId, String? target) {
    final appLocalizations = context.appLocalizations;
    return Consumer(
      builder: (_, ref, _) {
        final invalid =
            target != null &&
            target.isNotEmpty &&
            !ref.watch(customOverwriteTargetIsValidProvider(profileId, target));
        final foregroundColor = invalid
            ? SurgeTheme.of(context).red
            : SurgeTheme.of(context).textSecondary;
        return _buildItem(
          invalid: invalid,
          title: Text(appLocalizations.splitStrategy),
          onPressed: _handleSelectedTarget,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (invalid)
                InfoMessageButton(
                  message: appLocalizations.invalidPolicy(target),
                ),
              Flexible(
                flex: 1,
                child: TooltipText(
                  text: Text(
                    target ?? appLocalizations.selectSplitStrategy,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.textTheme.bodyLarge?.copyWith(
                      color: foregroundColor,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              SlIcon(SurgeIcons.forward, color: foregroundColor),
            ],
          ),
        );
      },
    );
  }

  Future<void> _handleSelectedSubRule() async {
    final res = await Navigator.of(
      context,
    ).push(PagedSheetRoute(builder: (context) => const _SubRuleSelectedView()));
    if (res == null) {
      return;
    }
    ref
        .read(ruleProvider.notifier)
        .update((state) => state.copyWith(subRule: res));
  }

  Widget _buildSubRuleItem(int profileId, String? subRule) {
    final appLocalizations = context.appLocalizations;
    return Consumer(
      builder: (_, ref, _) {
        return _buildItem(
          title: Text(appLocalizations.subRule),
          onPressed: _handleSelectedSubRule,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              Flexible(
                flex: 1,
                child: TooltipText(
                  text: Text(
                    subRule ?? appLocalizations.selectSubRule,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.textTheme.bodyLarge?.copyWith(
                      color: SurgeTheme.of(context).textSecondary,
                    ),
                  ),
                ),
              ),
              const SlIcon(SurgeIcons.forward),
            ],
          ),
        );
      },
    );
  }

  Widget _buildNoResolveItem(bool? noResolve) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.noResolveHostname),
      trailing: SurgeSwitch(
        glass: OverwriteGlass.active(context),
        value: noResolve ?? false,
        onChanged: (value) {
          ref
              .read(ruleProvider.notifier)
              .update((state) => state.copyWith(noResolve: value));
        },
      ),
    );
  }

  Widget _buildSrcItem(bool? src) {
    final appLocalizations = context.appLocalizations;
    return _buildItem(
      title: Text(appLocalizations.matchSourceIp),
      trailing: SurgeSwitch(
        glass: OverwriteGlass.active(context),
        value: src ?? false,
        onChanged: (value) {
          ref
              .read(ruleProvider.notifier)
              .update((state) => state.copyWith(src: value));
        },
      ),
    );
  }

  Future<void> _handleSave() async {
    if (_handleSaveRule(context, ref)) {
      context.safeNestedPop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final profileId = ProfileIdProvider.of(context)!.profileId;
    final isBottomSheet =
        SheetProvider.of(context)?.type == SheetType.bottomSheet;
    final rule = ref.watch(ruleProvider);
    final height = isBottomSheet
        ? globalState.container.read(viewSizeProvider).height * 0.60
        : double.maxFinite;
    return AdaptiveSheetScaffold(
      nestedGlassClose: OverwriteGlass.of(context)?.close,
      materialPreview: OverwriteGlass.active(context),
      appBarActions: [
        SlAppBarIconAction(
          icon: SurgeIcons.confirm,
          tooltip: appLocalizations.confirm,
          onPressed: _handleSave,
        ),
      ],
      sheetTransparentToolBar: !OverwriteGlass.active(context),
      body: Container(
        constraints: BoxConstraints(maxHeight: height),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(horizontal: 16).copyWith(
            bottom: 20,
            top: OverwriteGlass.top(context, context.sheetTopPadding),
          ),
          children: [
            overwriteSection(
              context,
              title: appLocalizations.basicInfo,
              items: [
                _buildTypeItem(rule.ruleAction),
                if (rule.ruleAction != RuleAction.MATCH)
                  rule.ruleAction == RuleAction.RULE_SET
                      ? _buildRuleProviderItem(rule.ruleProvider)
                      : _buildContentItem(rule.content),
                rule.ruleAction != RuleAction.SUB_RULE
                    ? _buildTargetItem(profileId, rule.ruleTarget)
                    : _buildSubRuleItem(profileId, rule.subRule),
              ],
            ),
            if (rule.ruleAction.hasParams)
              overwriteSection(
                context,
                title: appLocalizations.additionalParameters,
                items: [
                  _buildNoResolveItem(rule.noResolve),
                  _buildSrcItem(rule.src),
                ],
              ),
          ],
        ),
      ),
      title: rule.id == -1
          ? appLocalizations.addRule
          : appLocalizations.editRule,
    );
  }
}
