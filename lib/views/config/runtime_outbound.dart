import 'package:fl_clash/state.dart';
import 'package:fl_clash/services/mihomo_config/outbound_plan.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/runtime_evidence.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';

import 'runtime_task_row.dart';

String _modeLabel(BuildContext context, String? mode) => switch (mode) {
  'rule' => settingsText(context, '规则', 'Rule'),
  'direct' => settingsText(context, '直连', 'Direct'),
  'global' => settingsText(context, '全局', 'Global'),
  _ => settingsText(context, '未知', 'Unknown'),
};

class RuntimeOutboundRow extends StatefulWidget {
  const RuntimeOutboundRow({
    super.key,
    required this.draft,
    required this.projection,
    required this.update,
    required this.stale,
    this.readback = const {},
    this.selections = const {},
  }) : preview = null,
       openRuntime = null;

  const RuntimeOutboundRow.preview({
    super.key,
    required RuntimeDocument document,
    this.selections = const {},
    this.openRuntime,
  }) : preview = document,
       draft = null,
       projection = null,
       update = null,
       stale = false,
       readback = const {};

  final RuntimeDraft? draft;
  final RuntimeProjection? projection;
  final RuntimeDocument? preview;
  final void Function(VoidCallback)? update;
  final VoidCallback? openRuntime;
  final bool stale;
  final Document readback;
  final Map<String, String> selections;

  @override
  State<RuntimeOutboundRow> createState() => _RuntimeOutboundRowState();
}

class _RuntimeOutboundRowState extends State<RuntimeOutboundRow> {
  OutboundPlan? plan;
  ValueNotifier<bool>? visit;

  void _refresh() {
    final doc = widget.preview;
    plan = doc == null
        ? projectedOutbound(
            widget.projection!,
            widget.stale ? const {} : widget.readback,
            widget.selections,
          )
        : OutboundPlan(
            document: doc,
            projected: doc.submitted,
            selections: widget.selections,
          );
  }

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(RuntimeOutboundRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.projection != oldWidget.projection ||
        widget.stale != oldWidget.stale ||
        widget.preview != oldWidget.preview ||
        widget.readback != oldWidget.readback ||
        widget.selections != oldWidget.selections) {
      _expire();
      _refresh();
    }
  }

  void _expire() {
    final active = visit;
    if (active == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (visit == active) active.value = true;
    });
  }

  @override
  void dispose() {
    _expire();
    super.dispose();
  }

  Future<void> _open() async {
    final current = plan;
    if (current == null || visit != null) return;
    final expired = visit = ValueNotifier(widget.stale);
    final draft = widget.draft;
    final changed = widget.projection?.proposed != widget.projection?.saved;
    final canOpen = widget.openRuntime != null;
    final decision = await Navigator.of(context).push<_Decision>(
      MaterialPageRoute(
        builder: (context) => ValueListenableBuilder(
          valueListenable: expired,
          builder: (context, stale, _) => _OutboundDetail(
            plan: current,
            draft: draft,
            stale: stale,
            changed: changed,
            canOpen: canOpen,
          ),
        ),
      ),
    );
    visit = null;
    expired.dispose();
    if (!mounted || current != plan || decision == null || widget.stale) return;
    if (draft == null) {
      widget.openRuntime?.call();
      return;
    }
    widget.update!(() => current.stage(draft, decision.target));
  }

  @override
  Widget build(BuildContext context) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final p = plan;
    final title = t('流量去向', 'Traffic routing');
    if (p == null) {
      return Padding(
        padding: const EdgeInsets.all(14),
        child: Text(
          t('暂时无法预览出站，请检查草稿。', 'Check the draft to preview routing.'),
        ),
      );
    }
    final mode = _modeLabel(context, p.mode);
    final value = widget.stale
        ? t('已过期', 'Expired')
        : p.conflict
        ? t('规则冲突', 'Rule conflict')
        : p.mode == 'rule' && p.matchMissing
        ? t('目标缺失', 'Missing target')
        : p.sizes.rules.containsValue(0)
        ? t('有空规则集', 'Empty rule set')
        : p.sizes.proxies.containsValue(0)
        ? t('有空节点集', 'Empty proxy set')
        : widget.preview != null
        ? t('预览 · $mode', 'Preview · $mode')
        : widget.projection?.proposed != widget.projection?.saved
        ? t('草稿 · $mode', 'Draft · $mode')
        : p.observedMode != null
        ? _modeLabel(context, p.observedMode)
        : t('预计 · $mode', 'Expected · $mode');
    return RuntimeTaskRow(
      icon: SurgeIcons.outboundMode,
      title: title,
      value: value,
      onTap: _open,
    );
  }
}

class _Decision {
  const _Decision(this.target);
  final String? target;
}

class _OutboundDetail extends StatelessWidget {
  const _OutboundDetail({
    required this.plan,
    required this.draft,
    required this.stale,
    required this.changed,
    required this.canOpen,
  });
  final OutboundPlan plan;
  final RuntimeDraft? draft;
  final bool stale, changed, canOpen;

  String _explain(BuildContext context) {
    String t(String zh, String en) => settingsText(context, zh, en);
    if (plan.mode == 'direct') {
      return t(
        '直连模式下，普通请求不经过分流规则。',
        'Direct mode bypasses rules for ordinary requests.',
      );
    }
    if (plan.mode == 'global') {
      return t(
        '全局模式下，普通请求使用 GLOBAL 组。',
        'Global mode routes ordinary requests through GLOBAL.',
      );
    }
    if (plan.mode != 'rule' || plan.rules == null) {
      return t('模式或规则无法识别。', 'Could not identify the mode or rules.');
    }
    if (plan.matchMissing) {
      return t(
        'MATCH 的目标未在配置中找到，请检查规则。',
        'The MATCH target is missing. Review the rules.',
      );
    }
    if (plan.match == 'DIRECT') {
      return t(
        '已有 MATCH 明确指定直连。排在它前面的规则优先。',
        'MATCH explicitly selects DIRECT. Earlier rules take priority.',
      );
    }
    if (plan.match != null) {
      return t(
        '已有 MATCH。前面的规则优先，目标不支持 UDP 时可能继续匹配。',
        'Earlier rules take priority over MATCH. Unsupported UDP may skip it.',
      );
    }
    return plan.rules!.isEmpty
        ? t(
            '没有分流规则，普通请求将直连。',
            'No rules in rule mode. Ordinary requests go direct.',
          )
        : t(
            '规则按顺序匹配。没有 MATCH，普通未命中请求将直连。',
            'Rules run in order. Without MATCH, unmatched requests go direct.',
          );
  }

  Future<void> _choose(BuildContext context) async {
    String t(String zh, String en) => settingsText(context, zh, en);
    final colors = SurgeTheme.of(context);
    final selected = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (context) => CommonScaffold(
          title: settingsText(context, '选择默认去向', 'Default route'),
          backgroundColor: SurgeTheme.of(context).background,
          body: SafeArea(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              itemCount: plan.candidates.length,
              itemBuilder: (context, i) {
                final name = plan.candidates[i];
                final boundary = plan.candidateGroups.length;
                final first = i == 0 || i == boundary;
                final last =
                    i + 1 == boundary || i + 1 == plan.candidates.length;
                final radius = Radius.circular(colors.radii.list);
                final row = Material(
                  color: colors.card,
                  clipBehavior: Clip.antiAlias,
                  borderRadius: BorderRadius.vertical(
                    top: first ? radius : Radius.zero,
                    bottom: last ? radius : Radius.zero,
                  ),
                  child: ListTile(
                    title: Text(
                      name,
                      style: context.typography.rowTitle.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    onTap: () => Navigator.pop(context, name),
                  ),
                );
                if (!first) return row;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        4,
                        i == 0 ? 0 : colors.spacing.sectionSpacing,
                        4,
                        8,
                      ),
                      child: Semantics(
                        header: true,
                        child: Text(
                          i < boundary ? t('策略组', 'Groups') : t('节点', 'Nodes'),
                          style: context.typography.sectionTitle,
                        ),
                      ),
                    ),
                    row,
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
    if (!context.mounted || selected == null) return;
    await _confirm(context, selected);
  }

  Future<void> _confirm(BuildContext context, String? target) async {
    String t(String zh, String en) => settingsText(context, zh, en);
    final detail = target == null
        ? t(
            '仅移除为本订阅添加的默认去向，保留原有规则。',
            'Remove only the default route added to this profile. Keep the original rules.',
          )
        : [
            t(
              '仅对本订阅生效。已有规则优先，未匹配的流量将交给「$target」。',
              'Only for this profile. Existing rules take priority. Unmatched traffic will go to “$target”.',
            ),
            '',
            if (plan.candidateGroups.contains(target))
              t('策略组可能选择直连。', 'A group may select direct.'),
            t(
              '不支持的 UDP 请求可能跳过此规则。保存前可撤销。',
              'Unsupported UDP can skip this rule. You can undo before saving.',
            ),
          ].join('\n');
    final accepted = await globalState.showMessage(
      context: context,
      title: target == null
          ? t('恢复原规则？', 'Restore original rules?')
          : t('设置默认去向？', 'Set default route?'),
      message: TextSpan(text: detail),
      confirmText: t('确认选择', 'Confirm selection'),
    );
    if (accepted == true && context.mounted) {
      Navigator.pop(context, _Decision(target));
    }
  }

  String _target(BuildContext context, String name) {
    String t(String zh, String en) => settingsText(context, zh, en);
    return switch (name) {
      'DIRECT' || 'COMPATIBLE' => t('直连', 'Direct'),
      'REJECT' => t('拒绝连接', 'Reject'),
      'REJECT-DROP' => t('丢弃请求', 'Drop'),
      'PASS' || 'PASS-RULE' => t('继续匹配', 'Continue matching'),
      _ => name,
    };
  }

  String _groupStatus(BuildContext context, OutboundGroup group) {
    String t(String zh, String en) => settingsText(context, zh, en);
    if (group.missingReference) {
      return t('找不到成员或来源', 'Missing member or source');
    }
    if (group.empty || group.effectiveCount == 0) {
      return t('没有可用成员', 'No members');
    }
    if (group.fallbackOnly) return t('仅有备用目标', 'Fallback only');
    if (group.choiceMissing) return t('请重新选择', 'Selection unavailable');
    if (group.kind == 'load-balance') return t('分摊流量', 'Load balancing');
    if (group.observed case final selected?) {
      final name = _target(context, selected);
      return t('已选 $name', 'Selected · $name');
    }
    if (group.dynamicChoice) return t('已选订阅节点', 'Provider node selected');
    if (group.declaredChoice case final choice?) {
      final name = _target(context, choice);
      return group.saved != null
          ? t('已保存 $name', 'Saved · $name')
          : t('默认 · $name', 'Default · $name');
    }
    return switch (group.kind) {
      'select' => t('手动选择', 'Manual selection'),
      'fallback' => t('故障时自动切换', 'Automatic failover'),
      'url-test' => t('按延迟自动选择', 'Lowest latency'),
      _ => t('按配置选择', 'From configuration'),
    };
  }

  String _expected(BuildContext context) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final p = plan;
    if (p.mode == null || p.mode == 'rule' && p.rules == null) {
      return t('无法判断', 'Unknown');
    }
    if (p.mode == 'rule' && p.matchMissing) return t('找不到目标', 'Missing target');
    final name = switch (p.mode) {
      'direct' => 'DIRECT',
      'global' => t('全局策略组', 'Global group'),
      _ => p.match ?? 'DIRECT',
    };
    final target = _target(context, name);
    if (changed) return t('草稿 · $target', 'Draft · $target');
    if (draft == null) return t('预览 · $target', 'Preview · $target');
    return t('预计 · $target', 'Expected · $target');
  }

  Widget _pair(BuildContext context, String label, String value) {
    final colors = SurgeTheme.of(context);
    return MergeSemantics(
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        alignment: AlignmentDirectional.centerStart,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                label,
                style: context.typography.rowTitle.copyWith(
                  color: colors.textPrimary,
                ),
              ),
              Text(
                value,
                style: context.typography.supporting.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final colors = SurgeTheme.of(context);
    final p = plan;
    final d = draft;
    final choose = d != null && p.canAppend(d);
    final restore = d != null && p.canRestore(d);
    final emptyNodes = p.sizes.proxies.values.where((v) => v == 0).length;
    final emptyRules = p.sizes.rules.values.where((v) => v == 0).length;
    final warnings = [
      if (p.conflict)
        t('规则已变化，请先核对冲突。', 'Rules changed. Check conflicts first.'),
      if (emptyRules > 0)
        t('$emptyRules 个规则集为空', 'Empty rule sets · $emptyRules'),
      if (emptyNodes > 0)
        t('$emptyNodes 个节点集为空', 'Empty proxy sets · $emptyNodes'),
      if (!p.sourceKnown) t('无法核对订阅原文', 'Subscription source unavailable'),
      if (p.missingDefault && p.candidates.isEmpty)
        t('没有可选节点或策略组', 'No eligible proxies or groups'),
      if (p.missingDefault && d?.global == true)
        t(
          '切回当前订阅后可设置默认去向。',
          'Switch to this profile to choose its default route.',
        ),
    ];
    final mode = p.observedMode ?? p.mode;
    return CommonScaffold(
      title: t('流量去向', 'Traffic routing'),
      backgroundColor: colors.background,
      body: SafeArea(
        child: stale
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    t(
                      '快照已过期，请返回重新读取。',
                      'Snapshot expired. Go back and refresh.',
                    ),
                  ),
                ),
              )
            : ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  SurgeSection(
                    showDividers: true,
                    children: [
                      if (p.observedMode != null)
                        _pair(
                          context,
                          t('当前模式', 'Current mode'),
                          _modeLabel(context, p.observedMode),
                        ),
                      _pair(
                        context,
                        p.mode == 'rule'
                            ? t('未匹配的流量', 'Unmatched traffic')
                            : t('普通流量', 'Ordinary traffic'),
                        _expected(context),
                      ),
                      if (mode == 'direct' || mode == 'global')
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: Text(
                            mode == 'direct'
                                ? t(
                                    '直连模式不使用分流规则。',
                                    'Direct mode bypasses routing rules.',
                                  )
                                : t(
                                    '全局模式不使用分流规则。',
                                    'Global mode bypasses routing rules.',
                                  ),
                            style: context.typography.supporting.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      if (warnings.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: Text(
                            warnings.join(' · '),
                            style: context.typography.supporting.copyWith(
                              color: colors.red,
                            ),
                          ),
                        ),
                      if (restore && changed)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          child: Text(
                            t('回上页点「查看修改」再保存。', 'Go back to review and save.'),
                            style: context.typography.supporting.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      if (choose || restore || canOpen)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          child: OverflowBar(
                            alignment: MainAxisAlignment.end,
                            overflowAlignment: OverflowBarAlignment.end,
                            spacing: 8,
                            children: [
                              if (!canOpen)
                                TextButton(
                                  onPressed: restore
                                      ? () => _confirm(context, null)
                                      : () => Navigator.pop(context),
                                  child: Text(
                                    restore
                                        ? t('移除默认去向', 'Remove default route')
                                        : t('保持原样', 'Keep as is'),
                                  ),
                                ),
                              FilledButton(
                                onPressed: canOpen
                                    ? () => Navigator.pop(
                                        context,
                                        const _Decision(null),
                                      )
                                    : choose
                                    ? () => _choose(context)
                                    : () => Navigator.pop(context),
                                child: Text(
                                  canOpen
                                      ? t('编辑规则', 'Edit rules')
                                      : choose
                                      ? t('选择默认去向', 'Choose default route')
                                      : t('完成', 'Done'),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  if (p.groups.isNotEmpty)
                    SurgeSection(
                      title: t('策略组', 'Groups'),
                      showDividers: true,
                      children: [
                        for (final group in p.groups)
                          _pair(
                            context,
                            group.name,
                            _groupStatus(context, group),
                          ),
                      ],
                    ),
                  SurgeSection(
                    children: [
                      ExpansionTile(
                        shape: const Border(),
                        collapsedShape: const Border(),
                        title: Text(
                          t('查看详情', 'Details'),
                          style: context.typography.rowTitle.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                        iconColor: colors.textSecondary,
                        collapsedIconColor: colors.textSecondary,
                        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Builder(
                            builder: (c) =>
                                _diagnostics(c, emptyNodes, emptyRules),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }

  Widget _diagnostics(BuildContext context, int emptyNodes, int emptyRules) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final colors = SurgeTheme.of(context);
    final p = plan;
    final d = draft;
    final source = !p.sourceKnown
        ? t(
            '原文未核实，未知字段可能缺失。',
            'Only normalized data. Unknown fields could be missing.',
          )
        : !p.sourceSpecifiesRules
        ? t('订阅未提供规则。', 'No rules supplied.')
        : p.sourceCount == null
        ? t('订阅规则格式未核实。', 'Source rules unverified.')
        : t('订阅提供 ${p.sourceCount} 条规则。', '${p.sourceCount} source rules.');
    final mode = _modeLabel(context, p.mode);
    final previewMode = t('$mode模式', mode);
    final count = p.rules == null
        ? '—'
        : t('${p.rules!.length} 条', '${p.rules!.length} rules');
    final nodes = p.sizes.proxies.values;
    final rules = p.sizes.rules.values;
    int total(Iterable<int> values) => values.fold(0, (sum, n) => sum + n);
    final summary = <String>[
      if (p.conflict)
        t(
          '规则已变化，未重放冲突的覆写。请先核对规则。',
          'Rules changed. Conflicting overrides were skipped. Review the rules.',
        ),
      if (emptyRules > 0)
        t(
          '内核报告 $emptyRules 个规则集为 0 条。请核对规则提供方。',
          'The core reports zero entries for $emptyRules rule sets. Check the rule providers.',
        ),
      if (emptyRules > 0 && (p.observedMode ?? p.mode) == 'rule')
        t(
          '引用空集时，请求可能继续匹配后续规则。',
          'Requests may fall through to later rules when a set is empty.',
        ),
      if (emptyNodes > 0)
        t(
          '$emptyNodes 个节点集为空，请核对策略组成员和回退目标。',
          '$emptyNodes empty proxy sets. Check group members and fallback targets.',
        ),
      _explain(context),
      if (p.missingDefault && p.candidates.isEmpty)
        t('请检查节点、策略组和提供方引用。', 'Check nodes, groups and provider references.'),
      if (p.match != null && p.mode == 'rule' && !p.matchMissing)
        'MATCH → ${p.match}',
    ];
    Widget line(String title, String detail) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: context.typography.rowTitle.copyWith(
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            detail,
            style: context.typography.supporting.copyWith(
              color: colors.textSecondary,
            ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        line(
          '${changed ? t('草稿', 'Draft') : t('预计', 'Expected')} · $previewMode · $count',
          summary.join('\n'),
        ),
        line(
          t('订阅与合成', 'Source and preview'),
          [
            source,
            if (p.sourceMode != null)
              t(
                '订阅模式 · ${_modeLabel(context, p.sourceMode)}',
                'Source mode · ${_modeLabel(context, p.sourceMode)}',
              ),
            t(
              '已重新编码 YAML，未改动订阅原文。',
              'Preview YAML is re-encoded. The source is unchanged.',
            ),
          ].join('\n'),
        ),
        if (d != null)
          line(
            t('本次回读', 'Readback'),
            [
              if (p.observedMode != null)
                t(
                  '运行模式 · ${_modeLabel(context, p.observedMode)}',
                  'Live mode · ${_modeLabel(context, p.observedMode)}',
                ),
              if (p.parsedCount != null)
                t(
                  '内核解析 ${p.parsedCount} 条规则，内容未核实。',
                  '${p.parsedCount} rules parsed. Contents unverified.',
                ),
              if (p.observedMode == null && p.parsedCount == null)
                t('此版本尚无可比读数。', 'No matching observation for this version.'),
            ].join('\n'),
          ),
        if (p.providerCount + p.ruleProviderCount > 0)
          line(
            nodes.isEmpty && rules.isEmpty
                ? t('提供方声明', 'Provider declarations')
                : t('提供方快照', 'Provider snapshot'),
            [
              if (p.providerCount > 0)
                nodes.isEmpty
                    ? t(
                        '${p.providerCount} 个节点集 · 未核实',
                        '${p.providerCount} proxy sets · Unverified',
                      )
                    : t(
                        '${p.providerCount} 个节点集 · 载入 ${total(nodes)} 个节点',
                        '${p.providerCount} proxy sets · ${total(nodes)} nodes loaded',
                      ),
              if (p.ruleProviderCount > 0)
                rules.isEmpty
                    ? t(
                        '${p.ruleProviderCount} 个规则集 · 未核实',
                        '${p.ruleProviderCount} rule sets · Unverified',
                      )
                    : t(
                        '${p.ruleProviderCount} 个规则集 · 内核报告 ${total(rules)} 条规则',
                        '${p.ruleProviderCount} rule sets · ${total(rules)} rules reported',
                      ),
              if (nodes.isNotEmpty || rules.isNotEmpty)
                t(
                  '可能来自缓存，更新与可达性未核实。',
                  'May be cached. Latest update and reachability unverified.',
                ),
            ].join('\n'),
          ),
        if (p.groups.isNotEmpty)
          line(
            t('策略组详情', 'Group details'),
            [
              if (p.groups.any(
                (g) => g.dynamicMembers && g.effectiveCount == null,
              ))
                t(
                  '订阅中的节点可能变化，当前成员尚未核实。',
                  'Subscription nodes can change. Current membership is unverified.',
                ),
              for (final g in p.groups)
                [
                  g.name,
                  if (g.kind != null) g.kind,
                  if (g.missingReference)
                    t('成员或提供方引用缺失', 'Missing member or provider'),
                  if (g.empty) t('未声明成员', 'No declared members'),
                  if (g.choiceMissing)
                    t('选择已不在成员列表中', 'Selection not in group'),
                  if (g.declaredChoice != null && g.kind != 'load-balance')
                    '${g.saved != null ? t('已保存', 'Saved') : t('默认选择', 'Default')} · ${g.declaredChoice}',
                  if (g.fallbackOnly)
                    t('仅见备用目标 ${g.fallback}', 'Fallback only · ${g.fallback}')
                  else ...[
                    if (g.effectiveCount != null)
                      t(
                        '回读 ${g.effectiveCount} 个成员',
                        '${g.effectiveCount} observed members',
                      ),
                    if (g.observed != null)
                      t(
                        '回读选择 · ${g.observed}',
                        'Observed selection · ${g.observed}',
                      ),
                    if (g.dynamicChoice)
                      t('回读选择 · 动态成员', 'Observed selection · Dynamic member'),
                    if ((g.dynamicMembers || g.empty) &&
                        g.fallback != 'COMPATIBLE')
                      t('无成员时使用 ${g.fallback}', 'If empty · ${g.fallback}'),
                  ],
                ].join(' · '),
              if (p.groups.any(
                (g) =>
                    (g.dynamicMembers || g.empty) &&
                    g.fallback == 'COMPATIBLE' &&
                    !g.fallbackOnly,
              ))
                t(
                  '未指定备用目标的空组会使用 COMPATIBLE 直连。',
                  'Empty groups without a custom fallback use COMPATIBLE (direct).',
                ),
            ].join('\n'),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Text(
            t(
              '实际出口请在请求记录中核对。仅连接 VPN 或选中节点无法确认流量走向。',
              'Check the request record to verify a route. VPN status and node selections alone cannot confirm it.',
            ),
            style: context.typography.supporting.copyWith(
              color: colors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}
