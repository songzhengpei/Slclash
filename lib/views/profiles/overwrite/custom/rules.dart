import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/overwrite/rule.dart';
import 'package:fl_clash/models/clash_config.dart';
import 'package:fl_clash/models/state.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/overwrite/custom/widgets.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'glass.dart';
import 'validation.dart';
import '../renewal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smooth_sheets/smooth_sheets.dart';

class CustomRulesView extends ConsumerStatefulWidget {
  final int profileId;

  const CustomRulesView(this.profileId, {super.key, this.renewal = useR47});
  final bool renewal;

  @override
  ConsumerState createState() => _CustomRulesViewState();
}

class _CustomRulesViewState extends ConsumerState<CustomRulesView>
    with UniqueKeyStateMixin {
  int get _profileId => widget.profileId;
  late final ScrollController _scrollController;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
  }

  void _handleReorder(int oldIndex, int newIndex) {
    final nextIndex = oldIndex < newIndex ? newIndex + 1 : newIndex;
    ref
        .read(profileCustomRulesProvider(_profileId).notifier)
        .order(oldIndex, nextIndex);
  }

  void _handleSelected(int ruleId) {
    ref.read(itemsProvider(key).notifier).update((selectedRules) {
      final newSelectedRules = Set<int>.from(selectedRules)
        ..addOrRemove(ruleId);
      return newSelectedRules;
    });
  }

  void _handleSelectAll() {
    final ids =
        ref
            .read(profileCustomRulesProvider(_profileId))
            .value
            ?.map((item) => item.id)
            .toSet() ??
        {};
    ref.read(itemsProvider(key).notifier).update((selected) {
      return selected.containsAll(ids) ? {} : ids;
    });
  }

  Future<void> _handleDelete() async {
    final owner = _profileId;
    final ids = ref.read(itemsProvider(key)).toSet();
    final rows = ref.read(profileCustomRulesProvider(owner)).asData?.value;
    if (rows == null || ids.isEmpty) return;
    final selected = rows.where((rule) => ids.contains(rule.id)).toList();
    if (selected.length != ids.length) {
      context.showNotifier(context.appLocalizations.notReady);
      return;
    }
    final appLocalizations = context.appLocalizations;
    final res = await globalState.showMessage(
      title: appLocalizations.tip,
      danger: true,
      confirmText: useR51 ? context.appLocalizations.delete : null,
      message: TextSpan(
        text: appLocalizations.deleteMultipTip(appLocalizations.rule),
      ),
    );
    if (!mounted || res != true || owner != _profileId) return;
    final saved = await persistOverwrite(
      context,
      () => ref.read(profileCustomRulesProvider(owner).notifier).delAll(selected),
    );
    if (!mounted || !saved || owner != _profileId) return;
    ref.read(itemsProvider(key).notifier).update(
      (current) => current.difference(ids),
    );
  }

  void _handleAddOrUpdate({Rule? rule}) {
    showSheet(
      context: context,
      props: const SheetProps(
        isScrollControlled: true,
        materialPreview: useR51,
        backgroundColor: Colors.transparent,
        maxWidth: double.maxFinite,
      ),
      builder: (context) {
        return ProfileIdProvider(
          profileId: widget.profileId,
          child: ProviderScope(
            overrides: [
              ruleProvider.overrideWithBuild((_, _) => rule ?? Rule.init()),
            ],
            child: const AddOrEditRuleNestedSheet(),
          ),
        );
      },
    );
  }

  bool _handleCheckInvalid(
    Rule rule,
    Set<String> ruleTargets,
    Set<String> subRules,
  ) {
    final ruleTarget = rule.realTarget;
    if (rule.ruleAction == RuleAction.SUB_RULE) {
      return !subRules.contains(ruleTarget);
    }
    return !ruleTargets.contains(ruleTarget);
  }

  Widget _buildItem({
    required Rule rule,
    required bool isEditing,
    required bool isSelected,
    required int index,
    required int total,
    required Function() onSelected,
    required Function(Rule rule) onEdit,
    required bool Function(Rule rule) checkInvalidHandler,
  }) {
    if (widget.renewal) {
      return ReorderableDelayedDragStartListener(
        key: ValueKey(rule.id),
        index: index,
        child: OverwriteRuleRow(
          index: index,
          count: total,
          rule: rule,
          selected: isSelected,
          checkInvalid: checkInvalidHandler,
          onTap: isEditing ? () => onSelected() : () => onEdit(rule),
          trailing: OverwriteSelector(
            selected: isSelected,
            label: rule.realContent ?? rule.ruleAction.value,
            onSelect: () => onSelected(),
          ),
        ),
      );
    }
    final position = ItemPosition.get(index, total);
    return ReorderableDelayedDragStartListener(
      key: ValueKey(rule),
      index: index,
      child: ItemPositionProvider(
        position: position,
        child: RuleItem(
          checkInvalidHandler: checkInvalidHandler,
          isEditing: isEditing,
          isSelected: isSelected,
          rule: rule,
          onSelected: () {
            _handleSelected(rule.id);
          },
          onEdit: (rule) {
            _handleAddOrUpdate(rule: rule);
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(context) {
    final appLocalizations = context.appLocalizations;
    final rules = ref.watch(profileCustomRulesProvider(_profileId)).value ?? [];
    final selectedRules = ref.watch(itemsProvider(key));
    final vm2 = ref.watch(
      customOverwriteDateProvider(
        widget.profileId,
      ).select((state) => VM2(state.ruleTargets, state.subRules)),
    );
    final ruleTargets = vm2.a;
    final subRules = vm2.b;
    return CommonScaffold(
      backgroundColor: widget.renewal
          ? SurgeTheme.of(context).background
          : null,
      title: appLocalizations.rule,
      appBarActions: [
        if (selectedRules.isNotEmpty)
          SlAppBarIconAction(
            icon: SurgeIcons.delete,
            tooltip: appLocalizations.delete,
            onPressed: _handleDelete,
            tone: SlAppBarActionTone.destructive,
          ),
        SlAppBarIconAction(
          icon: selectedRules.isNotEmpty
              ? SurgeIcons.selectAll
              : SurgeIcons.add,
          tooltip: selectedRules.isNotEmpty
              ? appLocalizations.selectAll
              : appLocalizations.add,
          onPressed: () {
            if (selectedRules.isNotEmpty) {
              _handleSelectAll();
            } else {
              _handleAddOrUpdate();
            }
          },
        ),
      ],
      body: widget.renewal && rules.isEmpty
          ? overwriteEmpty(appLocalizations.ruleEmpty)
          : rules.isEmpty
          ? NullStatus(emptyIcon: SurgeIcons.rule, label: appLocalizations.ruleEmpty)
          : CommonScrollBar(
              controller: _scrollController,
              child: ReorderableListView.builder(
                scrollController: _scrollController,
                buildDefaultDragHandles: false,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ).copyWith(bottom: 24),
                itemBuilder: (_, index) {
                  final rule = rules[index];
                  return _buildItem(
                    index: index,
                    checkInvalidHandler: (rule) {
                      return _handleCheckInvalid(rule, ruleTargets, subRules);
                    },
                    total: rules.length,
                    isEditing: selectedRules.isNotEmpty,
                    isSelected: selectedRules.contains(rule.id),
                    rule: rule,
                    onSelected: () {
                      _handleSelected(rule.id);
                    },
                    onEdit: (rule) {
                      _handleAddOrUpdate(rule: rule);
                    },
                  );
                },
                itemExtent: widget.renewal ? null : ruleItemHeight,
                itemCount: rules.length,
                proxyDecorator: (child, index, animation) {
                  final rule = rules[index];
                  return commonProxyDecorator(
                    _buildItem(
                      index: index,
                      checkInvalidHandler: (target) {
                        return _handleCheckInvalid(
                          target,
                          ruleTargets,
                          subRules,
                        );
                      },
                      total: rules.length,
                      isEditing: selectedRules.isNotEmpty,
                      isSelected: selectedRules.contains(rule.id),
                      rule: rule,
                      onSelected: () {
                        _handleSelected(rule.id);
                      },
                      onEdit: (rule) {
                        _handleAddOrUpdate(rule: rule);
                      },
                    ),
                    index,
                    animation,
                  );
                },
                onReorderItem: _handleReorder,
              ),
            ),
    );
  }
}

class AddOrEditRuleNestedSheet extends ConsumerStatefulWidget {
  const AddOrEditRuleNestedSheet({super.key, this.renewal = useR51});
  final bool renewal;

  @override
  ConsumerState<AddOrEditRuleNestedSheet> createState() =>
      _AddOrEditRuleNestedSheetState();
}

class _AddOrEditRuleNestedSheetState
    extends ConsumerState<AddOrEditRuleNestedSheet> {
  final GlobalKey<NavigatorState> _nestedNavigatorKey = GlobalKey();
  late final Rule _originRule;

  @override
  void initState() {
    super.initState();
    _originRule = ref.read(ruleProvider);
  }

  Future<void> _handleClose() async {
    final state = _nestedNavigatorKey.currentState;
    if (state != null && state.canPop()) {
      final res = await globalState.showMessage(
        message: TextSpan(text: context.appLocalizations.confirmExitWindow),
      );
      if (res != true) {
        return;
      }
    }
    if (context.mounted) {
      _handleExit();
    }
  }

  bool _writing = false;

  Future<bool> _save() async {
    if (_writing) return false;
    _writing = true;
    try {
      return await _handleSaveRule(context, ref, _originRule);
    } finally {
      _writing = false;
    }
  }

  Future<void> _handleExit() async {
    if (_writing) return;
    final rule = ref.read(ruleProvider);
    if (_originRule == rule) {
      Navigator.of(context).pop();
      return;
    }
    final res = await globalState.showMessage(
      cancelText: overwriteCopy(context, '放弃修改', 'Discard'),
      message: TextSpan(text: context.appLocalizations.dataChangedSave),
    );
    if (!mounted || res == null) return;
    if (!res) {
      Navigator.of(context).pop();
      return;
    }
    if (await _save() && mounted) Navigator.of(context).pop();
  }

  Future<void> _handlePop() async {
    final state = _nestedNavigatorKey.currentState;
    if (state != null && state.canPop()) {
      state.pop();
    } else {
      _handleExit();
    }
  }

  @override
  Widget build(BuildContext context) {
    final nestedNavigator = Navigator(
      key: _nestedNavigatorKey,
      onGenerateInitialRoutes: (navigator, initialRoute) {
        return [
          PagedSheetRoute(
            builder: (context) {
              return _AddOrEditRuleView(_originRule, _save);
            },
          ),
        ];
      },
    );
    final sheetProvider = SheetProvider.of(context);
    final glass = widget.renewal && sheetProvider?.type == SheetType.bottomSheet;
    final fillColor = sheetProvider?.type == SheetType.bottomSheet
        ? context.colorScheme.surfaceContainerLow
        : context.colorScheme.surface;
    return CommonPopScope(
      onPop: (_) async {
        _handlePop();
        return false;
      },
      child: sheetProvider!.copyWith(
        nestedNavigatorPop: ([_]) {
          Navigator.of(context).pop();
        },
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                onTap: () async {
                  _handleClose();
                },
              ),
            ),
            SizedBox(
              width: sheetProvider.type == SheetType.sideSheet ? 400 : null,
              child: SheetViewport(
                child: PagedSheetRouteTheme(
                  data: const PagedSheetRouteThemeData(
                    transitionsBuilder: fadeAndSlideTransition,
                    transitionDuration: SurgeMotion.container,
                  ),
                  child: PagedSheet(
                    decoration: glass ? overwriteDecoration(fillColor) : MaterialSheetDecoration(
                      animationDuration: Duration.zero,
                      size: SheetSize.stretch,
                      color: fillColor,
                      borderRadius: sheetProvider.type == SheetType.bottomSheet
                          ? const BorderRadius.vertical(
                              top: Radius.circular(28),
                            )
                          : BorderRadius.zero,
                      clipBehavior: Clip.antiAlias,
                    ),
                    navigator: glass
                        ? OverwriteGlass(close: _handleClose, child: nestedNavigator)
                        : nestedNavigator,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _ruleTypeLabel(BuildContext context) {
  if (!OverwriteGlass.active(context)) return context.appLocalizations.proxyType;
  return Localizations.localeOf(context).languageCode == 'zh'
      ? '规则类型'
      : 'Rule type';
}

class _AddOrEditRuleView extends ConsumerStatefulWidget {
  const _AddOrEditRuleView(this.original, this.save);

  final Rule original;
  final Future<bool> Function() save;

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
          Flexible(child: Text(
            action.name,
            style: context.textTheme.bodyLarge?.copyWith(
              color: context.colorScheme.onSurfaceVariant,
            ),
          )),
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
          Flexible(child: TooltipText(
            text: Text(
              ruleProvider ?? appLocalizations.selectRuleSet,
              maxLines: 1,
              style: context.textTheme.bodyLarge?.copyWith(
                color: context.colorScheme.onSurfaceVariant,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )),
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
        final invalid = !ref.watch(
          customOverwriteTargetIsValidProvider(profileId, target),
        );
        final foregroundColor = invalid
            ? context.colorScheme.error
            : context.colorScheme.onSurfaceVariant;
        return _buildItem(
          invalid: invalid,
          title: Text(appLocalizations.splitStrategy),
          onPressed: _handleSelectedTarget,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (invalid)
                InfoMessageButton(
                  message: target == null
                      ? appLocalizations.splitStrategyNotEmpty
                      : appLocalizations.invalidPolicy(target),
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
                      color: context.colorScheme.onSurfaceVariant,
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
      trailing: Switch(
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
      trailing: Switch(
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
    if (await widget.save() && mounted) context.safeNestedPop();
  }

  Future<void> _handleDelete() async {
    final profileId = ProfileIdProvider.of(context)!.profileId;
    final original = widget.original;
    final labels = context.appLocalizations;
    final confirmed = await globalState.showMessage(
      danger: true,
      confirmText: labels.delete,
      message: TextSpan(text: labels.deleteTip(labels.rule)),
    );
    if (!mounted || confirmed != true) return;
    final saved = await persistOverwrite(
      context,
      () => ref.read(profileCustomRulesProvider(profileId).notifier).delAll([original]),
    );
    if (mounted && saved) context.safeNestedPop();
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
          padding: const EdgeInsets.symmetric(
            horizontal: 16,
          ).copyWith(bottom: 20, top: OverwriteGlass.top(context, context.sheetTopPadding)),
          children: [
            overwriteSection(context,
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
              overwriteSection(context,
                title: appLocalizations.additionalParameters,
                items: [
                  _buildNoResolveItem(rule.noResolve),
                  _buildSrcItem(rule.src),
                ],
              ),
            overwriteSection(context,
              title: appLocalizations.action,
              items: [
                if (!OverwriteGlass.active(context) && rule.id != -1)
                  _buildItem(
                    title: Text(
                      appLocalizations.delete,
                      style: context.textTheme.bodyLarge?.copyWith(
                        color: context.colorScheme.error,
                      ),
                    ),
                    onPressed: () {
                      _handleDelete();
                    },
                  ),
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
          padding: const EdgeInsets.symmetric(
            horizontal: 16,
          ).copyWith(bottom: 20, top: OverwriteGlass.top(context, context.sheetTopPadding)),
          itemCount: RuleAction.values.length,
          itemBuilder: (_, index) {
            final ruleAction = RuleAction.values[index];
            final position = ItemPosition.get(index, RuleAction.values.length);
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
                title: Text(ruleAction.name),
                trailing: ruleAction == currentRuleAction
                    ? const SlIcon(SurgeIcons.confirm)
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
        trailing: isSelected ? const SlIcon(SurgeIcons.confirm) : null,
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
              child: SizedBox(height: OverwriteGlass.top(context, context.sheetTopPadding)),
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
                  final target = RuleTarget.values[index];
                  final position = ItemPosition.get(
                    index,
                    RuleTarget.values.length,
                  );
                  return _buildItem(
                    title: target.name,
                    position: position,
                    onPressed: () {
                      _handleSelected(context, target.name);
                    },
                    isSelected: currentRuleTarget == target.name,
                  );
                },
                itemCount: RuleTarget.values.length,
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
      trailing: isSelected ? const SlIcon(SurgeIcons.confirm) : null,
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
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                ).copyWith(bottom: 20, top: OverwriteGlass.top(context, context.sheetTopPadding)),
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
      trailing: isSelected ? const SlIcon(SurgeIcons.confirm) : null,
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
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                ).copyWith(bottom: 20, top: OverwriteGlass.top(context, context.sheetTopPadding)),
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

Future<bool> _handleSaveRule(BuildContext context, WidgetRef ref, Rule original) async {
  final rule = ref.read(ruleProvider);
  final appLocalizations = context.appLocalizations;
  final profileId = ProfileIdProvider.of(context)!.profileId;
  final config = ref.read(clashConfigProvider(profileId)).asData?.value;
  final problem = config == null || !ref.read(proxyGroupsProvider(profileId)).hasValue
      ? appLocalizations.notReady
      : switch (checkRuleDraft(
          rule,
          ref.read(customOverwriteDateProvider(profileId)),
          config.ruleProviders,
        )) {
          RuleIssue.content => rule.ruleAction == RuleAction.RULE_SET
              ? overwriteCopy(context, '请选择规则集', 'Select a rule set.')
              : appLocalizations.contentNotEmpty,
          RuleIssue.target => rule.ruleAction == RuleAction.SUB_RULE
              ? appLocalizations.subRuleNotEmpty
              : overwriteCopy(context, '请选择有效的分流策略', 'Select a valid target.'),
          RuleIssue.provider => overwriteCopy(
            context, '请选择有效的规则集', 'Select a valid rule set.'),
          null => null,
        };
  if (problem != null) {
    globalState.showMessage(
      cancelable: false,
      message: TextSpan(text: problem),
    );
    return false;
  }
  Rule addedRule = rule;
  if (rule.id == -1) {
    addedRule = rule.copyWith(id: snowflake.id);
  }
  return persistOverwrite(
    context,
    () => ref.read(profileCustomRulesProvider(profileId).notifier).put(
      addedRule,
      previous: original.id == -1 ? null : original,
    ),
  );
}
