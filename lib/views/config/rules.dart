import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/common/common.dart';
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

  void _showFailure() {
    if (!mounted) return;
    context.showNotifier(
      Localizations.localeOf(context).languageCode == 'zh'
          ? '规则已改变或保存失败，请重试'
          : 'Rules changed or could not be saved. Try again.',
    );
  }

  Future<bool> _write(Future<void> Function() commit) async {
    if (_writing) return false;
    _writing = true;
    try {
      await commit();
      return true;
    } catch (_) {
      _showFailure();
      return false;
    } finally {
      _writing = false;
    }
  }

  Future<void> _reorder(List<Rule> rules, int from, int to) async {
    if (from == to || _writing) return;
    await _write(
      () => ref
          .read(globalRulesProvider.notifier)
          .order(from, to, snapshot: rules),
    );
  }

  Future<void> _handleAddOrUpdate([Rule? rule]) async {
    if (_writing) return;
    final rules = ref.read(globalRulesProvider).unwrapPrevious().asData?.value;
    if (rules == null || (rule != null && !rules.contains(rule))) {
      _showFailure();
      return;
    }
    final snapshot = List<Rule>.unmodifiable(rules);
    final res = await globalState.showCommonDialog<Rule>(
      child: AddOrEditRuleDialog(rule: rule),
    );
    if (!mounted || res == null) return;
    await _write(
      () => ref
          .read(globalRulesProvider.notifier)
          .put(res, previous: rule, snapshot: snapshot),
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
    if (_writing) return;
    final rules = ref.read(globalRulesProvider).unwrapPrevious().asData?.value;
    final selected = ref.read(itemsProvider(_key)).cast<int>().toSet();
    if (rules == null ||
        selected.isEmpty ||
        !rules.map((r) => r.id).toSet().containsAll(selected)) {
      _showFailure();
      return;
    }
    final snapshot = List<Rule>.unmodifiable(rules);
    final appLocalizations = context.appLocalizations;
    final res = await globalState.showMessage(
      danger: true,
      confirmText: appLocalizations.delete,
      title: settingsText(
        context,
        '删除选中的 ${selected.length} 条全局规则？',
        'Delete ${selected.length} selected global rules?',
      ),
      message: TextSpan(
        text: settingsText(
          context,
          '使用这些规则的订阅都会受到影响。',
          'This affects every profile using these rules.',
        ),
      ),
    );
    if (!mounted || res != true) return;
    final current = ref.read(itemsProvider(_key));
    if (current.length != selected.length || !current.containsAll(selected)) {
      _showFailure();
      return;
    }
    final saved = await _write(
      () => ref
          .read(globalRulesProvider.notifier)
          .delAll(selected, snapshot: snapshot),
    );
    if (mounted && saved) ref.read(itemsProvider(_key).notifier).value = {};
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    ref.listen(globalRulesProvider, (before, after) {
      final selected = ref.read(itemsProvider(_key));
      if (selected.isEmpty) return;
      // IDs from an earlier rule list must not select newly imported rows.
      final originals = {
        for (final row in before?.value ?? const <Rule>[]) row.id: row,
      };
      final kept = {
        for (final row
            in after.unwrapPrevious().asData?.value ?? const <Rule>[])
          if (selected.contains(row.id) && originals[row.id] == row) row.id,
      };
      if (kept.length != selected.length) {
        ref.read(itemsProvider(_key).notifier).value = kept;
      }
    });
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
                  label: settingsText(
                    context,
                    '还没有附加规则，点右上角添加',
                    'No additional rules. Tap + to add one.',
                  ),
                )
              : rules.isEmpty
              ? NullStatus(
                  label: settingsText(
                    context,
                    '还没有附加规则，点右上角添加',
                    'No additional rules. Tap + to add one.',
                  ),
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
