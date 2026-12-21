import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/overwrite/rule.dart';
import 'package:fl_clash/models/clash_config.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/overwrite/custom/widgets.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'renewal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class StandardContent extends ConsumerStatefulWidget {
  const StandardContent({super.key, this.renewal = useR47});
  final bool renewal;

  @override
  ConsumerState createState() => _StandardContentState();
}

class _StandardContentState extends ConsumerState<StandardContent> {
  final _key = utils.id;
  late int _profileId;

  Future<void> _handleAddOrUpdate([Rule? rule]) async {
    final owner = _profileId;
    final res = await globalState.showCommonDialog<Rule>(
      child: AddOrEditRuleDialog(rule: rule),
    );
    if (!mounted || res == null || owner != _profileId) return;
    await persistOverwrite(
      context,
      () => ref.read(profileAddedRulesProvider(owner).notifier).put(res, previous: rule),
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
        ref
            .read(profileAddedRulesProvider(_profileId))
            .value
            ?.map((item) => item.id)
            .toSet() ??
        {};
    ref.read(itemsProvider(_key).notifier).update((selected) {
      return selected.containsAll(ids) ? {} : ids;
    });
  }

  Future<void> _handleDelete() async {
    final owner = _profileId;
    final ids = ref.read(itemsProvider(_key)).toSet();
    final rows = ref.read(profileAddedRulesProvider(owner)).asData?.value;
    if (rows == null || ids.isEmpty) return;
    final selected = rows.where((rule) => ids.contains(rule.id)).toList();
    if (selected.length != ids.length) {
      context.showNotifier(context.appLocalizations.notReady);
      return;
    }
    final appLocalizations = context.appLocalizations;
    final res = await globalState.showMessage(
      danger: true,
      confirmText: useR50 ? appLocalizations.delete : null,
      title: appLocalizations.tip,
      message: TextSpan(
        text: appLocalizations.deleteMultipTip(appLocalizations.rule),
      ),
    );
    if (!mounted || res != true || owner != _profileId) return;
    final saved = await persistOverwrite(
      context,
      () => ref.read(profileAddedRulesProvider(owner).notifier).delAll(selected),
    );
    if (!mounted || !saved || owner != _profileId) return;
    ref.read(itemsProvider(_key).notifier).update(
      (current) => current.difference(ids),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _profileId = ProfileIdProvider.of(context)!.profileId;
  }

  void _handleToEditGlobalAddedRules() {
    BaseNavigator.push(
      context,
      EditGlobalAddedRules(_profileId, renewal: widget.renewal),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    _profileId = ProfileIdProvider.of(context)!.profileId;
    final addedRules =
        ref.watch(profileAddedRulesProvider(_profileId)).value ?? [];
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
      child: SliverMainAxisGroup(
        slivers: [
          if (widget.renewal)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SurgeListSurface(
                  child: OverwriteLink(
                    label: overwriteCopy(context, '全局附加规则', 'Global rules'),
                    subtitle: overwriteCopy(
                      context,
                      '选择本订阅启用的全局规则',
                      'Choose which global rules apply to this profile',
                    ),
                    onTap: _handleToEditGlobalAddedRules,
                  ),
                ),
              ),
            )
          else
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          SliverToBoxAdapter(
            child: OverwriteSectionHeader(
              label: widget.renewal
                  ? overwriteCopy(context, '本订阅附加规则', 'Profile rules')
                  : appLocalizations.addedRules,
              actions: [
                if (selectedRules.isNotEmpty) ...[
                  SoftOsActionButton(
                    icon: SurgeIcons.delete,
                    onPressed: _handleDelete,
                  ),
                  const SizedBox(width: 4),
                ],
                selectedRules.isNotEmpty
                    ? SoftOsActionTextButton(
                        onPressed: _handleSelectAll,
                        label: appLocalizations.selectAll,
                      )
                    : SoftOsActionTextButton(
                        onPressed: () {
                          _handleAddOrUpdate();
                        },
                        label: appLocalizations.add,
                      ),
              ],
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
          if (addedRules.isEmpty && widget.renewal)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
                child: Text(
                  overwriteCopy(
                    context,
                    '暂无附加规则，点「添加」为本订阅创建规则。',
                    'Tap Add to create a rule for this profile.',
                  ),
                  style: context.typography.supporting.copyWith(
                    color: SurgeTheme.of(context).textSecondary,
                  ),
                ),
              ),
            )
          else if (addedRules.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SurgeCard(
                  shadow: false,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 18,
                  ),
                  child: Row(
                    children: [
                      SlIcon(
                        SurgeIcons.rule,
                        color: SurgeTheme.of(context).textSecondary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          appLocalizations.nullTip(appLocalizations.rule),
                          style: context.typography.supporting.copyWith(
                            color: SurgeTheme.of(context).textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Consumer(
            builder: (_, ref, _) {
              return SliverReorderableList(
                itemCount: addedRules.length,
                itemBuilder: (_, index) {
                  final rule = addedRules[index];
                  if (widget.renewal) {
                    void select() => _handleSelected(rule.id);
                    final selected = selectedRules.contains(rule.id);
                    return ReorderableDelayedDragStartListener(
                      key: ValueKey(rule.id),
                      index: index,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: OverwriteRuleRow(
                          index: index,
                          count: addedRules.length,
                          rule: rule,
                          selected: selected,
                          checkInvalid: (rule) => !{
                            'DIRECT',
                            'REJECT',
                            'MATCH',
                          }.contains(rule.ruleTarget?.toUpperCase()),
                          onTap: selectedRules.isNotEmpty
                              ? select
                              : () => _handleAddOrUpdate(rule),
                          trailing: OverwriteSelector(
                            selected: selected,
                            label: rule.realContent ?? rule.ruleAction.value,
                            onSelect: select,
                          ),
                        ),
                      ),
                    );
                  }
                  final position = ItemPosition.get(index, addedRules.length);
                  return ReorderableDelayedDragStartListener(
                    key: ObjectKey(rule),
                    index: index,
                    child: ItemPositionProvider(
                      position: position,
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 16),
                        child: RuleItem(
                          hasMatch: true,
                          isEditing: selectedRules.isNotEmpty,
                          isSelected: selectedRules.contains(rule.id),
                          rule: rule,
                          onSelected: () {
                            _handleSelected(rule.id);
                          },
                          onEdit: (rule) {
                            _handleAddOrUpdate(rule);
                          },
                        ),
                      ),
                    ),
                  );
                },
                itemExtent: widget.renewal ? null : ruleItemHeight,
                onReorderItem: (oldIndex, newIndex) {
                  final nextIndex = oldIndex < newIndex
                      ? newIndex + 1
                      : newIndex;
                  ref
                      .read(profileAddedRulesProvider(_profileId).notifier)
                      .order(oldIndex, nextIndex);
                },
              );
            },
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
          if (!widget.renewal)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SurgeActionCard(
                  onTap: _handleToEditGlobalAddedRules,
                  variant: SurgeActionCardVariant.plain,
                  borderRadius: SurgeTheme.of(context).radii.list,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      SlIcon(
                        SurgeIcons.rule,
                        color: SurgeTheme.of(context).primary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              appLocalizations.controlGlobalAddedRules,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.typography.rowTitle,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              appLocalizations.addedRules,
                              style: context.typography.supporting.copyWith(
                                color: SurgeTheme.of(context).textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      SlIcon(
                        SurgeIcons.forward,
                        color: SurgeTheme.of(context).textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class EditGlobalAddedRules extends ConsumerWidget {
  final int profileId;

  const EditGlobalAddedRules(
    this.profileId, {
    super.key,
    this.renewal = useR47,
  });
  final bool renewal;

  void _handleChange(WidgetRef ref, int profileId, bool status, int ruleId) {
    if (status) {
      ref.read(profileDisabledRuleIdsProvider(profileId).notifier).put(ruleId);
    } else {
      ref.read(profileDisabledRuleIdsProvider(profileId).notifier).del(ruleId);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final disabledRuleIds =
        ref.watch(profileDisabledRuleIdsProvider(profileId)).value ?? [];
    final rules = ref.watch(globalRulesProvider).value ?? [];
    return CommonScaffold(
      backgroundColor: renewal ? SurgeTheme.of(context).background : null,
      title: appLocalizations.editGlobalRules,
      body: renewal && rules.isEmpty
          ? overwriteEmpty(appLocalizations.nullTip(appLocalizations.rule))
          : rules.isEmpty
          ? NullStatus(
              label: appLocalizations.nullTip(appLocalizations.rule),
              illustration: const RuleEmptyIllustration(),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemExtent: renewal ? null : ruleItemHeight,
              itemBuilder: (context, index) {
                final rule = rules[index];
                if (renewal) {
                  final enabled = !disabledRuleIds.contains(rule.id);
                  void toggle() =>
                      _handleChange(ref, profileId, enabled, rule.id);
                  return MergeSemantics(
                    child: Semantics(
                      toggled: enabled,
                      child: OverwriteRuleRow(
                        index: index,
                        count: rules.length,
                        rule: rule,
                        muted: !enabled,
                        onTap: toggle,
                        trailing: ExcludeSemantics(
                          child: IgnorePointer(
                            child: SurgeSwitch(
                              glass: true,
                              value: enabled,
                              onChanged: (_) => toggle(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }
                final position = ItemPosition.get(index, rules.length);
                return ItemPositionProvider(
                  position: position,
                  child: RuleStatusItem(
                    status: !disabledRuleIds.contains(rule.id),
                    rule: rule,
                    onChange: (status) {
                      _handleChange(ref, profileId, !status, rule.id);
                    },
                  ),
                );
              },
              itemCount: rules.length,
            ),
    );
  }
}
