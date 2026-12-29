import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/models/clash_config.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/advanced_renewal.dart';
import 'package:fl_clash/views/profiles/overwrite/custom/widgets.dart';
import 'package:fl_clash/views/profiles/overwrite/renewal.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The two sections share interactions but write to separate rule stores.
/// Only shared rules have a profile-specific enabled state.
class AddedRulesView extends ConsumerStatefulWidget {
  const AddedRulesView({
    super.key,
    required this.profileId,
    required this.shared,
  }) : assert(shared || profileId != null);
  final int? profileId;
  final bool shared;

  @override
  ConsumerState<AddedRulesView> createState() => _AddedRulesViewState();
}

class _AddedRulesViewState extends ConsumerState<AddedRulesView> {
  final _selected = <int>{};
  bool _editing = false;

  List<Rule> get _current =>
      (widget.shared
              ? ref.read(globalRulesProvider)
              : ref.read(profileAddedRulesProvider(widget.profileId!)))
          .value ??
      const [];

  Future<void> _edit([Rule? rule]) async {
    if (rule?.ruleAction == RuleAction.RAW) {
      globalState.showNotifier(RuleAction.RAW.getDesc(context));
      return;
    }
    final res = await globalState.showCommonDialog<Rule>(
      child: AddOrEditRuleDialog(rule: rule),
    );
    if (!mounted ||
        res == null ||
        res == rule ||
        (rule != null && !_current.contains(rule))) {
      return;
    }
    if (widget.shared) {
      ref.read(globalRulesProvider.notifier).put(res);
    } else {
      ref.read(profileAddedRulesProvider(widget.profileId!).notifier).put(res);
    }
  }

  Future<void> _delete() async {
    final selected = _selected.toSet();
    final snapshot = _current.where((r) => selected.contains(r.id)).toList();
    if (snapshot.isEmpty || snapshot.length != selected.length) return;
    final labels = context.appLocalizations;
    final confirmed = await globalState.showMessage(
      danger: true,
      confirmText: labels.delete,
      title: widget.shared
          ? overwriteCopy(context, '删除全局规则？', 'Delete shared rules?')
          : labels.tip,
      message: TextSpan(
        text: widget.shared
            ? overwriteCopy(
                context,
                '从所有订阅删除所选 ${snapshot.length} 条规则。',
                'Remove ${snapshot.length} rules from all profiles.',
              )
            : labels.deleteMultipTip(labels.rule),
      ),
    );
    if (!mounted || confirmed != true || !snapshot.every(_current.contains)) {
      return;
    }
    if (widget.shared) {
      ref.read(globalRulesProvider.notifier).delAll(selected);
    } else {
      ref
          .read(profileAddedRulesProvider(widget.profileId!).notifier)
          .delAll(selected);
    }
    _finish();
  }

  void _finish() => setState(() {
    _editing = false;
    _selected.clear();
  });

  @override
  Widget build(BuildContext context) {
    final id = widget.profileId;
    final labels = context.appLocalizations;
    final rules =
        (widget.shared
                ? ref.watch(globalRulesProvider)
                : ref.watch(profileAddedRulesProvider(id!)))
            .value ??
        const <Rule>[];
    final disabled = widget.shared && id != null
        ? ref.watch(profileDisabledRuleIdsProvider(id)).asData?.value
        : null;
    final label = widget.shared
        ? overwriteCopy(context, '全局附加规则', 'Global rules')
        : overwriteCopy(context, '本订阅附加规则', 'Profile rules');
    final subtitle = widget.shared
        ? (id == null
              ? overwriteCopy(
                  context,
                  '在脚本后追加，按列表从上到下优先匹配',
                  'Runs after script; matched top to bottom',
                )
              : overwriteCopy(
                  context,
                  '在脚本与本订阅规则后追加，可按订阅开关',
                  'Runs after script and profile rules; toggle per profile',
                ))
        : overwriteCopy(
            context,
            '在脚本后追加，按列表从上到下优先匹配（优先于全局规则）',
            'Runs after script; matched top to bottom before global rules',
          );
    return PopScope(
      canPop: !_editing,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && _editing) _finish();
      },
      child: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: OverwriteLibraryHeader(
              icon: widget.shared ? SurgeIcons.network : SurgeIcons.profileFile,
              count: rules.length,
              label: label,
              subtitle: subtitle,
              actions: [
                if (_editing) ...[
                  OverwriteTextButton(
                    label: labels.selectAll,
                    onPressed: () => setState(() {
                      if (_selected.length == rules.length) {
                        _selected.clear();
                      } else {
                        _selected.addAll(rules.map((rule) => rule.id));
                      }
                    }),
                  ),
                  OverwriteIconButton(
                    icon: SurgeIcons.delete,
                    destructive: true,
                    onPressed: _selected.isEmpty ? null : _delete,
                  ),
                  OverwriteTextButton(
                    label: overwriteCopy(context, '完成', 'Done'),
                    onPressed: _finish,
                  ),
                ] else ...[
                  if (rules.isNotEmpty)
                    OverwriteTextButton(
                      label: overwriteCopy(context, '多选', 'Select'),
                      onPressed: () => setState(() => _editing = true),
                    ),
                  OverwriteIconButton(icon: SurgeIcons.add, onPressed: _edit),
                ],
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverReorderableList(
              itemCount: rules.length,
              onReorderItem: (from, to) {
                final next = to > from ? to + 1 : to;
                if (from == to ||
                    _current.length != rules.length ||
                    _current[from] != rules[from]) {
                  return;
                }
                if (widget.shared) {
                  ref.read(globalRulesProvider.notifier).order(from, next);
                } else {
                  ref
                      .read(profileAddedRulesProvider(id!).notifier)
                      .order(from, next);
                }
              },
              itemBuilder: (_, index) {
                final rule = rules[index];
                return AddedRuleRow(
                  key: ValueKey(rule.id),
                  index: index,
                  count: rules.length,
                  rule: rule,
                  selected: _selected.contains(rule.id),
                  editing: _editing,
                  onSelect: () =>
                      setState(() => _selected.addOrRemove(rule.id)),
                  onEdit: () => _edit(rule),
                  showEdit: true,
                  action: _editing
                      ? null
                      : !widget.shared || id == null
                      ? null
                      : Semantics(
                          label: overwriteCopy(
                            context,
                            '本订阅启用',
                            'Enable for this profile',
                          ),
                          child: SurgeSwitch(
                            value:
                                disabled != null && !disabled.contains(rule.id),
                            onChanged: disabled == null
                                ? null
                                : (enabled) {
                                    final edits = ref.read(
                                      profileDisabledRuleIdsProvider(
                                        id,
                                      ).notifier,
                                    );
                                    if (enabled) {
                                      edits.del(rule.id);
                                    } else {
                                      edits.put(rule.id);
                                    }
                                  },
                          ),
                        ),
                );
              },
            ),
          ),
        ],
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
    this.action,
    this.showEdit = false,
  });
  final Rule rule;
  final int index;
  final int count;
  final bool selected;
  final bool editing;
  final VoidCallback onSelect;
  final VoidCallback onEdit;
  final Widget? action;

  /// Suppresses the standalone selector outside multi-select; tap the row to edit.
  final bool showEdit;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final strings = context.appLocalizations;
    final target = rule.realTarget ?? '';
    final invalid =
        rule.ruleAction == RuleAction.SUB_RULE ||
        (rule.ruleAction != RuleAction.RAW && target.trim().isEmpty);
    final content = rule.ruleAction == RuleAction.MATCH
        ? strings.ruleActionMatchDesc
        : rule.realContent ?? '';
    final detail = [
      rule.ruleAction == RuleAction.RAW
          ? rule.ruleAction.getDesc(context)
          : rule.ruleAction.value,
      if (rule.ruleAction.hasParams && rule.src) 'src',
      if (rule.ruleAction.hasParams && rule.noResolve) 'no-resolve',
    ].join('  ·  ');
    final title = context.typography.rowTitle.copyWith(
      color: surge.textPrimary,
    );
    return AdvancedListRow(
      index: index + 1,
      count: count + 1,
      selected: selected,
      child: Row(
        children: [
          Expanded(
            child: SurgePressable(
              scaleFeedback: false,
              onTap: editing ? onSelect : onEdit,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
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
          ?action,
          if (editing || action == null && !showEdit)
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
