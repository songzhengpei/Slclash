part of 'runtime_view.dart';

String _ruleMessage(RuntimeTranslate t, RuntimeRuleError reason) =>
    switch (reason) {
      RuntimeRuleError.unsupported => t(
        '暂不支持此表达式，保留原文',
        'Unsupported expression. Original retained.',
      ),
      RuntimeRuleError.reference => t(
        '目标或规则集不存在',
        'Target or rule set not found',
      ),
      RuntimeRuleError.match => t('请检查匹配条件', 'Check the condition'),
      RuntimeRuleError.target => t('请检查规则目标', 'Check the target'),
      RuntimeRuleError.cycle => t('子规则不能循环引用', 'Circular sub-rule reference'),
      RuntimeRuleError.parameters => t(
        '无法识别附加参数，保留原文',
        'Unsupported parameters. Original retained.',
      ),
    };

/// Route-local copy. A cancelled child, group or top-level dialog cannot
/// modify the original rule. Child order is significant for short-circuiting.
class _ConditionPage extends StatefulWidget {
  const _ConditionPage(this.owner, this.children);
  final RuntimeFieldControl owner;
  final List<String> children;
  @override
  State<_ConditionPage> createState() => _ConditionPageState();
}

class _ConditionPageState extends State<_ConditionPage> {
  late final items = [...widget.children];
  RuntimeFieldControl get owner => widget.owner;
  String t(String zh, String en) => settingsText(context, zh, en);

  Future<void> _edit([int? index]) async {
    final child = RuntimeFieldControl(
      owner.spec,
      index == null ? null : items[index],
      t,
      predicateDepth: owner.predicateDepth + 1,
    );
    final value = await showSheet<String>(
      context: context,
      props: const SheetProps(materialPreview: true, isScrollControlled: true),
      builder: (_) => StatefulBuilder(
        builder: (c, redraw) {
          return AdaptiveSheetScaffold(
            title: t('匹配条件', 'Condition'),
            materialPreview: true,
            body: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  child.build(c, redraw),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: child.ready
                        ? () {
                            final result = child.parse();
                            if (child.error != null) {
                              redraw(() {});
                              child.revealError();
                              return;
                            }
                            Navigator.pop(c, result);
                          }
                        : null,
                    child: Text(t('确定', 'Done')),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (value == null || !mounted) return;
    setState(() {
      if (index == null) {
        items.add(value);
      } else {
        items[index] = value;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = SurgeTheme.of(context);
    final type = owner.type;
    final single = type == 'NOT' || type == 'SUB-RULE';
    final title = switch (type) {
      'AND' => t('全部满足', 'All conditions'),
      'OR' => t('满足任一', 'Any condition'),
      'NOT' => t('取反', 'Negate condition'),
      _ => t('子规则条件', 'Sub-rule condition'),
    };
    return CommonScaffold(
      backgroundColor: colors.background,
      title: '$type · $title',
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                itemCount: items.length + 1,
                itemBuilder: (c, i) {
                  if (i == items.length) {
                    if (single && items.isNotEmpty) {
                      return const SizedBox.shrink();
                    }
                    return TextButton(
                      onPressed: () => _edit(),
                      child: Text(t('添加条件', 'Add condition')),
                    );
                  }
                  final child = splitRuntimeRule(items[i], classical: true);
                  final children = runtimeConditions(child.type, child.match);
                  final summary = children == null
                      ? child.match
                      : children.length == 1
                      ? splitRuntimeRule(children.single, classical: true).type
                      : t('${children.length} 项', '${children.length} items');
                  return Material(
                    color: colors.card,
                    clipBehavior: Clip.antiAlias,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(i == 0 ? 19 : 0),
                      bottom: Radius.circular(i == items.length - 1 ? 19 : 0),
                    ),
                    child: Column(
                      children: [
                        ListTile(
                          contentPadding: const EdgeInsetsDirectional.only(
                            start: 16,
                            end: 4,
                          ),
                          key: ValueKey('runtime-child-$i'),
                          onTap: () => _edit(i),
                          title: LayoutBuilder(
                            builder: (c, box) {
                              final title = Text(
                                child.type,
                                style: c.typography.rowTitle.copyWith(
                                  color: colors.textPrimary,
                                ),
                              );
                              final compact =
                                  summary.length <= 8 &&
                                  child.type.length <= 10 &&
                                  box.maxWidth >=
                                      MediaQuery.textScalerOf(c).scale(145);
                              final value = Text(
                                summary,
                                textAlign: compact
                                    ? TextAlign.end
                                    : TextAlign.start,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: c.typography.supporting.copyWith(
                                  color: colors.textSecondary,
                                ),
                              );
                              return compact
                                  ? Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Flexible(flex: 3, child: title),
                                        const SizedBox(width: 6),
                                        Flexible(flex: 2, child: value),
                                      ],
                                    )
                                  : Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [title, value],
                                    );
                            },
                          ),
                          trailing: PopupMenuButton<String>(
                            icon: const SlIcon(SurgeIcons.more),
                            tooltip: t('更多操作', 'More actions'),
                            itemBuilder: (_) => [
                              if (i > 0)
                                PopupMenuItem(
                                  value: 'up',
                                  child: Text(t('上移', 'Move up')),
                                ),
                              if (i + 1 < items.length)
                                PopupMenuItem(
                                  value: 'down',
                                  child: Text(t('下移', 'Move down')),
                                ),
                              PopupMenuItem(
                                value: 'remove',
                                child: Text(t('移除', 'Remove')),
                              ),
                            ],
                            onSelected: (command) => setState(() {
                              final item = items.removeAt(i);
                              if (command != 'remove') {
                                items.insert(
                                  i + (command == 'up' ? -1 : 1),
                                  item,
                                );
                              }
                            }),
                          ),
                        ),
                        if (i + 1 < items.length)
                          Divider(
                            indent: 16,
                            height: 1,
                            thickness: colors.spacing.hairline,
                            color: colors.separator,
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: items.isEmpty
                      ? null
                      : () => Navigator.pop(
                          context,
                          joinRuntimeConditions(type, items),
                        ),
                  child: Text(t('完成', 'Done')),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
