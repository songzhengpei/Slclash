import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';

import 'package:fl_clash/models/clash_config.dart';
import 'package:fl_clash/models/state.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/overwrite/custom/widgets.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'glass.dart';
import '../renewal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smooth_sheets/smooth_sheets.dart';

part 'rule_editor.dart';
part 'rule_pickers.dart';

class CustomRulesView extends ConsumerStatefulWidget {
  final int profileId;

  const CustomRulesView(this.profileId, {super.key});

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
    final profileId = _profileId;
    final rules = profileCustomRulesProvider(profileId);
    final selected = ref.read(itemsProvider(key)).cast<int>().toSet();
    final snapshot = ref
        .read(rules)
        .value
        ?.where((r) => selected.contains(r.id))
        .toList();
    if (selected.isEmpty ||
        snapshot == null ||
        snapshot.length != selected.length) {
      return;
    }
    final appLocalizations = context.appLocalizations;
    final res = await globalState.showMessage(
      title: appLocalizations.tip,
      danger: true,
      confirmText: context.appLocalizations.delete,
      message: TextSpan(
        text: appLocalizations.deleteMultipTip(appLocalizations.rule),
      ),
    );
    if (!mounted || res != true || profileId != _profileId) return;
    final current = ref.read(rules).value;
    if (current == null || !snapshot.every(current.contains)) return;
    ref.read(rules.notifier).delAll(selected);
    ref.read(itemsProvider(key).notifier).value = {};
  }

  void _handleAddOrUpdate({Rule? rule}) {
    if (rule?.ruleAction == RuleAction.RAW) {
      globalState.showNotifier(RuleAction.RAW.getDesc(context));
      return;
    }
    showSheet(
      context: context,
      props: const SheetProps(
        isScrollControlled: true,
        materialPreview: true,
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
      backgroundColor: SurgeTheme.of(context).background,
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
      body: rules.isEmpty
          ? overwriteEmpty(appLocalizations.ruleEmpty)
          : rules.isEmpty
          ? NullStatus(
              emptyIcon: SurgeIcons.rule,
              label: appLocalizations.ruleEmpty,
            )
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
                itemExtent: null,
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
  const AddOrEditRuleNestedSheet({super.key});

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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _originRule = ref.read(ruleProvider);
    });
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

  Future<void> _handleExit() async {
    final rule = ref.read(ruleProvider);
    if (_originRule == rule) {
      Navigator.of(context).pop();
      return;
    }
    final res = await globalState.showMessage(
      message: TextSpan(text: context.appLocalizations.dataChangedSave),
    );
    if (!mounted) {
      return;
    }
    if (res != true) {
      Navigator.of(context).pop();
      return;
    }
    if (_handleSaveRule(context, ref)) {
      Navigator.of(context).pop();
    }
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
              return const _AddOrEditRuleView();
            },
          ),
        ];
      },
    );
    final sheetProvider = SheetProvider.of(context);
    final glass = sheetProvider?.type == SheetType.bottomSheet;
    final fillColor = sheetProvider?.type == SheetType.bottomSheet
        ? SurgeTheme.of(context).elevatedCard
        : SurgeTheme.of(context).card;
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
                    decoration: glass
                        ? overwriteDecoration(fillColor)
                        : MaterialSheetDecoration(
                            animationDuration: Duration.zero,
                            size: SheetSize.stretch,
                            color: fillColor,
                            borderRadius:
                                sheetProvider.type == SheetType.bottomSheet
                                ? const BorderRadius.vertical(
                                    top: Radius.circular(28),
                                  )
                                : BorderRadius.zero,
                            clipBehavior: Clip.antiAlias,
                          ),
                    navigator: glass
                        ? OverwriteGlass(
                            close: _handleClose,
                            child: nestedNavigator,
                          )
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
  if (!OverwriteGlass.active(context)) {
    return context.appLocalizations.proxyType;
  }
  return Localizations.localeOf(context).languageCode == 'zh'
      ? '规则类型'
      : 'Rule type';
}
