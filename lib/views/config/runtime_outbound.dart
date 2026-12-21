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
    final title = widget.preview != null
        ? t('合成预览', 'Preview')
        : widget.projection?.proposed != widget.projection?.saved
        ? t('草稿出站', 'Draft route')
        : t('预计出站', 'Expected route');
    if (p == null) {
      return Padding(
        padding: const EdgeInsets.all(14),
        child: Text(
          t('暂时无法预览出站，请检查草稿。', 'Check the draft to preview routing.'),
        ),
      );
    }
    final value = widget.stale
        ? t('已过期', 'Expired')
        : p.conflict
        ? t('规则冲突', 'Rule conflict')
        : p.sizes.rules.containsValue(0)
        ? t('规则集计数为 0', 'Zero rule count')
        : p.sizes.proxies.containsValue(0)
        ? t('有空节点集', 'Empty proxy set')
        : p.missingDefault
        ? t('未命中直连', 'Direct fallback')
        : p.mode == 'rule' && p.match != null
        ? p.matchMissing
              ? t('目标缺失', 'Missing target')
              : p.match == 'DIRECT'
              ? t('指定直连', 'Explicit direct')
              : t('已有 MATCH', 'Has MATCH')
        : _modeLabel(context, p.mode);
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
          title: settingsText(context, '选择默认出站', 'Choose default route'),
          backgroundColor: SurgeTheme.of(context).background,
          body: SafeArea(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              itemCount: plan.candidates.length,
              itemBuilder: (context, i) {
                final name = plan.candidates[i];
                final group = plan.candidateGroups.contains(name);
                final radius = Radius.circular(colors.radii.list);
                return Material(
                  color: colors.card,
                  clipBehavior: Clip.antiAlias,
                  borderRadius: BorderRadius.vertical(
                    top: i == 0 ? radius : Radius.zero,
                    bottom: i == plan.candidates.length - 1
                        ? radius
                        : Radius.zero,
                  ),
                  child: ListTile(
                    title: Text(
                      name,
                      style: context.typography.rowTitle.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    subtitle: Text(
                      '${group ? t("策略组", "Group") : t("节点", "Node")} · ${plan.candidateKinds[name]}',
                      style: context.typography.supporting.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    onTap: () => Navigator.pop(context, name),
                  ),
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
            '仅移除本订阅末尾追加的 MATCH，保留继承的规则。',
            'Remove only this profile’s appended MATCH. Keep inherited rules.',
          )
        : [
            t('仅在本订阅的规则末尾追加', 'Append to the end of this profile’s rules'),
            'MATCH,$target',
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
          ? t('恢复跟随规则？', 'Restore inherited rules?')
          : t('添加默认出站？', 'Add default route?'),
      message: TextSpan(text: detail),
      confirmText: t('写入草稿', 'Add to draft'),
    );
    if (accepted == true && context.mounted) {
      Navigator.pop(context, _Decision(target));
    }
  }

  @override
  Widget build(BuildContext context) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final colors = SurgeTheme.of(context);
    final p = plan;
    final d = draft;
    final restore = d != null && p.canRestore(d);
    final choose = d != null && p.canAppend(d);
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
    final emptyNodes = nodes.where((n) => n == 0).length;
    final emptyRules = rules.where((n) => n == 0).length;
    int total(Iterable<int> values) => values.fold(0, (sum, n) => sum + n);
    final summary = <String>[
      if (p.conflict)
        t(
          '规则已变化，未重放冲突的覆写。请先核对规则。',
          'Rules changed. Conflicting overrides were skipped. Review the rules.',
        ),
      if (emptyRules > 0)
        t(
          '内核报告 $emptyRules 个规则集为 0 条。请到「全部字段 → 规则提供方」核对。',
          'The core reports zero entries for $emptyRules rule sets. Check All fields → rule-providers.',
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
    return CommonScaffold(
      title: t('出站与规则', 'Routing and rules'),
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
                      line(
                        '${changed ? t('草稿', 'Draft') : t('预计', 'Expected')} · $previewMode · $count',
                        summary.join('\n'),
                      ),
                      if (p.missingDefault && p.candidates.isEmpty)
                        line(
                          t('没有可选出站', 'No eligible routes'),
                          t(
                            '请检查节点、策略组和提供方引用。',
                            'Check nodes, groups and provider references.',
                          ),
                        ),
                      if (d?.global == true && p.missingDefault)
                        line(
                          t('全局范围', 'Global scope'),
                          t(
                            '切回当前订阅后可选择默认出站。',
                            'Switch to this profile to choose its default route.',
                          ),
                        ),
                    ],
                  ),
                  if (choose || restore || canOpen)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          FilledButton(
                            onPressed: canOpen
                                ? () => Navigator.pop(
                                    context,
                                    const _Decision(null),
                                  )
                                : choose
                                ? () => _choose(context)
                                : () => _confirm(context, null),
                            child: Text(
                              canOpen
                                  ? t('打开运行配置', 'Open runtime config')
                                  : choose
                                  ? t('选择默认出站', 'Choose default route')
                                  : t('恢复跟随规则', 'Restore inherited rules'),
                            ),
                          ),
                          if (!canOpen)
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: Text(t('保持原样', 'Keep as is')),
                            ),
                        ],
                      ),
                    ),
                  SurgeSection(
                    title: t('依据', 'Evidence'),
                    showDividers: true,
                    footer: t(
                      '实际出口请在请求记录中核对。仅连接 VPN 或选中节点无法确认流量走向。',
                      'Nodes, VPN status and counts cannot confirm a request’s route. Check its request record.',
                    ),
                    children: [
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
                              t(
                                '此版本尚无可比读数。',
                                'No matching observation for this version.',
                              ),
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
                    ],
                  ),
                  if (p.groups.isNotEmpty)
                    SurgeSection(
                      title: t('策略组', 'Groups'),
                      showDividers: true,
                      children: [
                        for (final g in p.groups)
                          line(
                            g.kind == null ? g.name : '${g.name} · ${g.kind}',
                            [
                              if (g.missingReference)
                                t('成员或提供方引用缺失', 'Missing member or provider'),
                              if (g.empty)
                                t(
                                  '未声明成员，无法使用',
                                  'No members declared. Unusable.',
                                ),
                              if (g.kind == 'load-balance')
                                t(
                                  '负载均衡，实际目标随请求而定。',
                                  'Load balancing depends on the request.',
                                ),
                              if (g.declaredChoice != null &&
                                  g.kind != 'load-balance')
                                '${g.saved != null ? t('已保存', 'Saved') : t('默认选择', 'Default')} · ${g.declaredChoice}',
                              if (g.choiceMissing)
                                t(
                                  '选择已不在成员列表中，请重新选择。',
                                  'Selection no longer in group. Choose again.',
                                ),
                              if (g.dynamicMembers && g.effectiveCount == null)
                                t('动态成员待核实', 'Dynamic members unverified'),
                              if (g.fallbackOnly)
                                t(
                                  '仅见空组回退目标 · ${g.fallback}',
                                  'Only fallback target observed · ${g.fallback}',
                                )
                              else ...[
                                if (g.effectiveCount != null)
                                  t(
                                    '回读 ${g.effectiveCount} 个成员',
                                    '${g.effectiveCount} effective members',
                                  ),
                                if (g.observed != null)
                                  t(
                                    '回读选择 · ${g.observed}',
                                    'Observed selection · ${g.observed}',
                                  ),
                                if (g.dynamicChoice)
                                  t(
                                    '回读选择 · 动态成员',
                                    'Observed selection · Dynamic member',
                                  ),
                                if (g.dynamicMembers || g.empty)
                                  t(
                                    '空组回退 · ${g.fallback}',
                                    'Empty fallback · ${g.fallback}',
                                  ),
                              ],
                              if (g.kind != 'load-balance' &&
                                  !g.dynamicMembers &&
                                  !g.empty &&
                                  g.declaredChoice == null &&
                                  g.observed == null)
                                t('选择未核实', 'Selection unverified'),
                            ].join('\n'),
                          ),
                      ],
                    ),
                ],
              ),
      ),
    );
  }
}
