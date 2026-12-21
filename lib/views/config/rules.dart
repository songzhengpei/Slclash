import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/database/database.dart' show database;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/models/clash_config.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/advanced_renewal.dart';
import 'package:fl_clash/views/tool_detail.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AddedRulesView extends ConsumerStatefulWidget {
  const AddedRulesView({super.key});

  @override
  ConsumerState<AddedRulesView> createState() => _AddedRulesViewState();
}

class _AddedRulesViewState extends ConsumerState<AddedRulesView> {
  final _key = utils.id;
  bool _writing = false;

  Future<bool> _write(
    List<Rule> original,
    Future<void> Function() commit,
  ) async {
    if (_writing) return false;
    _writing = true;
    try {
      await database.transaction(() async {
        final current = await database.rulesDao.queryGlobalAddedRules().get();
        if (!listEquals(original, current)) throw StateError('Rules changed');
        await commit();
      });
      return true;
    } catch (_) {
      if (mounted) {
        context.showNotifier(
          Localizations.localeOf(context).languageCode == 'zh'
              ? '规则已改变或保存失败，请重试'
              : 'Rules changed or could not be saved. Try again.',
        );
      }
      return false;
    } finally {
      _writing = false;
    }
  }

  Future<void> _reorder(List<Rule> rules, int from, int to) async {
    if (from == to || _writing) return;
    await _write(rules, () async {
      final next = [...rules];
      final moved = next.removeAt(from);
      final order = indexing.generateKeyBetween(
        next.safeGet(to - 1)?.order,
        next.safeGet(to)?.order,
      )!;
      await database.rulesDao.orderGlobalRule(ruleId: moved.id, order: order);
    });
  }

  Future<void> _handleAddOrUpdate([Rule? rule]) async {
    final rules = ref.read(globalRulesProvider).asData?.value;
    if (_writing || rules == null) return;
    final res = await globalState.showCommonDialog<Rule>(
      child: AddOrEditRuleDialog(rule: rule),
    );
    if (!mounted || res == null) return;
    await _write(
      rules,
      () => database.rulesDao.putGlobalRule(
        res.autoOrder(res, null, rules.firstOrNull?.order),
      ),
    );
  }

  void _handleSelected(int ruleId) {
    ref.read(itemsProvider(_key).notifier).update((selectedRules) {
      final newSelectedRules = Set<int>.from(selectedRules)
        ..addOrRemove(ruleId);
      return newSelectedRules;
    });
  }

  void _handleSelectAll() {
    final ids =
        ref.read(globalRulesProvider).value?.map((item) => item.id).toSet() ??
        {};
    ref.read(itemsProvider(_key).notifier).update((selected) {
      return selected.containsAll(ids) ? {} : ids;
    });
  }

  Future<void> _handleDelete() async {
    final rules = ref.read(globalRulesProvider).asData?.value;
    if (_writing || rules == null) return;
    final selected = ref.read(itemsProvider(_key)).cast<int>().toSet();
    final appLocalizations = context.appLocalizations;
    final res = await globalState.showMessage(
      danger: true,
      confirmText: useR50 ? appLocalizations.delete : null,
      title: appLocalizations.tip,
      message: TextSpan(
        text: appLocalizations.deleteMultipTip(appLocalizations.rule),
      ),
    );
    if (!mounted || res != true) return;
    final saved = await _write(
      rules,
      () => database.rulesDao.delRules(selected),
    );
    if (mounted && saved) ref.read(itemsProvider(_key).notifier).value = {};
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final rules = ref.watch(globalRulesProvider).value ?? [];
    final selectedRules = ref.watch(itemsProvider(_key));
    return CommonPopScope(
      onPop: (_) {
        if (selectedRules.isNotEmpty) {
          ref.read(itemsProvider(_key).notifier).value = {};
          return false;
        }
        Navigator.of(context).pop();
        return false;
      },

      child: CommonScaffold(
        title: appLocalizations.addedRules,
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
        body: ColoredBox(
          color: SurgeTheme.of(context).background,
          child: useR46 && rules.isEmpty
              ? AdvancedEmpty(
                  symbol: ToolSymbol.strategy,
                  label: appLocalizations.nullTip(appLocalizations.rule),
                )
              : rules.isEmpty
              ? NullStatus(
                  label: appLocalizations.nullTip(appLocalizations.rule),
                  illustration: const RuleEmptyIllustration(),
                )
              : ReorderableList(
                  padding: const EdgeInsets.symmetric(
                    vertical: 16,
                    horizontal: 16,
                  ),
                  itemBuilder: (context, index) {
                    final rule = rules[index];
                    if (useR46) {
                      return AddedRuleRow(
                        key: ValueKey(rule.id),
                        index: index,
                        count: rules.length,
                        rule: rule,
                        selected: selectedRules.contains(rule.id),
                        editing: selectedRules.isNotEmpty,
                        onSelect: () => _handleSelected(rule.id),
                        onEdit: () => _handleAddOrUpdate(rule),
                      );
                    }
                    final position = ItemPosition.get(index, rules.length);
                    return ReorderableDelayedDragStartListener(
                      key: ObjectKey(rule),
                      index: index,
                      child: ItemPositionProvider(
                        position: position,
                        child: RuleItem(
                          hasMatch: true,
                          isEditing: selectedRules.isNotEmpty,
                          rule: rule,
                          isSelected: selectedRules.contains(rule.id),
                          onSelected: () {
                            _handleSelected(rule.id);
                          },
                          onEdit: (Rule rule) {
                            _handleAddOrUpdate(rule);
                          },
                        ),
                      ),
                    );
                  },
                  proxyDecorator: useR46
                      ? (child, _, _) => Material(
                          type: MaterialType.transparency,
                          child: child,
                        )
                      : null,
                  itemExtent: useR46 ? null : ruleItemHeight,
                  itemCount: rules.length,
                  onReorderItem: (from, to) => _reorder(rules, from, to),
                ),
        ),
      ),
    );
  }
}

class AddedRuleRow extends StatelessWidget {
  const AddedRuleRow({
    super.key,
    required this.rule,
    required this.index,
    required this.count,
    required this.selected,
    required this.editing,
    required this.onSelect,
    required this.onEdit,
  });
  final Rule rule;
  final int index;
  final int count;
  final bool selected;
  final bool editing;
  final VoidCallback onSelect;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final strings = context.appLocalizations;
    final target = rule.realTarget ?? '';
    final invalid =
        rule.ruleAction == RuleAction.SUB_RULE ||
        !const {'DIRECT', 'REJECT', 'MATCH'}.contains(target.toUpperCase());
    final content = rule.ruleAction == RuleAction.MATCH
        ? strings.ruleActionMatchDesc
        : rule.realContent ?? '';
    final detail = [
      rule.ruleAction.value,
      if (rule.ruleAction.hasParams && rule.src) 'src',
      if (rule.ruleAction.hasParams && rule.noResolve) 'no-resolve',
    ].join('  ·  ');
    final title = context.typography.rowTitle.copyWith(
      color: surge.textPrimary,
    );
    return AdvancedListRow(
      index: index,
      count: count,
      selected: selected,
      child: Row(
        children: [
          Expanded(
            child: SurgePressable(
              scaleFeedback: false,
              onTap: editing ? onSelect : onEdit,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 0, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    OverflowBar(
                      alignment: MainAxisAlignment.spaceBetween,
                      spacing: 8,
                      overflowSpacing: 3,
                      children: [
                        Text(content, style: title),
                        Text(
                          target,
                          style: context.typography.itemLabel.copyWith(
                            color: invalid ? surge.red : surge.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      detail,
                      style: context.typography.techLabel.copyWith(
                        color: surge.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (invalid)
            IconButton(
              tooltip: strings.tip,
              onPressed: () => globalState.showMessage(
                message: TextSpan(
                  text: rule.targetErrorTip(
                    strings.invalidSubRule(rule.subRule ?? ''),
                    strings.invalidPolicy(target),
                  ),
                ),
              ),
              icon: SlIcon(SurgeIcons.info, size: 18, color: surge.red),
            ),
          Semantics(
            checked: selected,
            label: content,
            child: IconButton(
              onPressed: onSelect,
              icon: SurgeSelectIndicator(
                selected: selected,
                size: 21,
                iconSize: 14,
              ),
            ),
          ),
          ReorderableDragStartListener(
            index: index,
            child: Semantics(
              label: strings.sort,
              child: Container(
                color: Colors.transparent,
                width: 44,
                height: 48,
                child: SlIcon(
                  SurgeIcons.reorderGrip,
                  size: 21,
                  color: surge.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
