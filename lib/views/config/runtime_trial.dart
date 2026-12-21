import 'package:fl_clash/providers/runtime_editor.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'listener_risk.dart';

String reviewedLabel(RuntimeTrial trial, int ordinal) {
  final label = trial.profiles[ordinal - 1].label.trim();
  if (label.isEmpty ||
      label.length > 48 ||
      RegExp(r'[:@/?#=&\\]|[a-zA-Z0-9_-]{24}|[\x00-\x1f]').hasMatch(label)) {
    return '#$ordinal';
  }
  return '#$ordinal  $label';
}

/// A dismissed route cancels the *read* stage. Nothing is persisted by the
/// dialog. Publish only after a second check against the reviewed snapshot.
Future<bool> reviewRuntimeDraft(
  WidgetRef ref,
  RuntimeDraft draft, {
  List<String>? changes,
}) async {
  final context = ref.context;
  String t(String zh, String en) => settingsText(context, zh, en);
  void message(String v) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(v)));
  final scope = draft.scope;
  final trial = await showDialog<RuntimeTrial>(
    context: context,
    builder: (c) => RuntimeTrialReview(
      draft: draft,
      changes: changes,
      run: (owners, cancelled) =>
          trialDraft(ref, draft, owners: owners, cancelled: cancelled),
    ),
  );
  if (trial == null || !context.mounted || draft.scope != scope) return false;
  try {
    await commitDraft(
      ref,
      draft,
      trial: trial,
      acceptUnverified: (items) async {
        return await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                scrollable: true,
                title: Text(t('脚本尚未核实', 'Scripts not verified')),
                content: Text(
                  t(
                    '订阅 ${items.map((i) => "#$i").join("、")} 缺少可复用的结果，未执行脚本。普通全局覆写将在启用时重新检查。',
                    'Some profiles have no matching result. Scripts were not run. Recheck on activation.',
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(t('取消', 'Cancel')),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(t('仍保存全局覆写', 'Save anyway')),
                  ),
                ],
              ),
            ) ??
            false;
      },
    );
    if (context.mounted) {
      message(
        trial.fence?.state == 'RUNNING'
            ? t('修改已保存，等待应用结果', 'Saved. Awaiting application.')
            : t('已保存，启动或恢复后再核对', 'Saved. Check after starting or resuming.'),
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      message(
        e is StaleDraft
            ? t(
                '来源、设置或会话已变化，请重新核对',
                'Source, settings or session changed. Review again.',
              )
            : t('未保存，原设置保留', 'Not saved. Check the previous settings.'),
      );
    }
    return false;
  }
}

typedef TrialLoader =
    Future<RuntimeTrial> Function(
      Set<String>? owners,
      bool Function() cancelled,
    );

class RuntimeTrialReview extends StatefulWidget {
  const RuntimeTrialReview({
    super.key,
    required this.draft,
    required this.run,
    this.changes,
  });
  final RuntimeDraft draft;
  final TrialLoader run;
  final List<String>? changes;
  @override
  State<RuntimeTrialReview> createState() => _RuntimeTrialReviewState();
}

class _RuntimeTrialReviewState extends State<RuntimeTrialReview> {
  late Future<RuntimeTrial> future;
  final owners = <String>{};
  bool selected = false;
  @override
  void initState() {
    super.initState();
    future = widget.run(null, () => !mounted);
  }

  @override
  Widget build(BuildContext context) {
    String t(String zh, String en) => settingsText(context, zh, en);
    return FutureBuilder<RuntimeTrial>(
      future: future,
      builder: (context, s) {
        final trial = s.connectionState == ConnectionState.done ? s.data : null;
        final choose =
            trial != null && !selected && needsOwnerSelection(widget.draft);
        final canSave = trial != null && !trial.blocked && !choose;
        return AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          title: Text(
            textAlign: TextAlign.center,
            choose
                ? t('限定敏感修改范围', 'Select recipients')
                : t('确认修改', 'Review changes'),
          ),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (s.hasError)
                  Text(
                    t(
                      '试算未完成，请刷新来源再试。未更改设置。',
                      'Preview failed. Refresh and retry. Nothing saved.',
                    ),
                  )
                else if (trial == null) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 12),
                  Text(t('正在逐份离线检查…', 'Checking profiles offline…')),
                ] else if (choose) ...[
                  Text(
                    t(
                      '只对本次勾选且来源匹配的订阅生效。新增、换源和未核实脚本不继承。',
                      'Only selected sources receive sensitive edits. New sources and unchecked scripts do not inherit.',
                    ),
                  ),
                  if (trial.eligible.isEmpty)
                    Text(
                      t(
                        '没有可确认的来源，请刷新或先启用对应订阅。',
                        'No verified sources. Refresh or activate a profile first.',
                      ),
                    ),
                  for (final e in trial.eligible.entries)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: owners.contains(e.value),
                      title: Text(reviewedLabel(trial, e.key)),
                      onChanged: (v) => setState(() {
                        if (v == true) {
                          owners.add(e.value);
                        } else {
                          owners.remove(e.value);
                        }
                      }),
                    ),
                ] else ...[
                  if (selected) ...[
                    Text(
                      t('本次敏感修改仅用于', 'Sensitive changes only for'),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    Text(
                      [
                        for (final entry in trial.eligible.entries)
                          if (owners.contains(entry.value))
                            reviewedLabel(trial, entry.key),
                      ].join(' · '),
                    ),
                    const Divider(),
                  ],
                  TrialSummary(trial: trial, global: widget.draft.global),
                  const Divider(),
                  if (widget.draft.changesTemplate)
                    Text(widget.draft.templateDescription)
                  else if (widget.changes != null)
                    for (final line in widget.changes!)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Text(line),
                      )
                  else ...[
                    for (final change in widget.draft.changes)
                      Text(change.path.first),
                    if (widget.draft.changes.isEmpty)
                      Text(
                        t('调整跟随或固定设置', 'Update inheritance or pinned values'),
                      ),
                  ],
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(t('取消', 'Cancel')),
            ),
            if (choose)
              FilledButton(
                onPressed: owners.isEmpty
                    ? null
                    : () => setState(() {
                        selected = true;
                        future = widget.run({...owners}, () => !mounted);
                      }),
                child: Text(t('核对影响', 'Review impact')),
              )
            else if (canSave)
              FilledButton(
                onPressed: () => Navigator.pop(context, trial),
                child: Text(t('保存修改', 'Save changes')),
              ),
          ],
        );
      },
    );
  }
}

class TrialSummary extends StatelessWidget {
  const TrialSummary({super.key, required this.trial, required this.global});
  final RuntimeTrial trial;
  final bool global;
  @override
  Widget build(BuildContext context) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final cost = trial.fence?.state != 'RUNNING'
        ? t('启动或恢复后核对', 'Check after start or resume')
        : switch (trial.kind) {
            SettingsApplyKind.none => t(
              '当前订阅预计不变',
              'No effective change expected',
            ),
            SettingsApplyKind.hot => t('预计在线更新，必要时重载', 'Hot update or reload'),
            SettingsApplyKind.reload => t(
              '预计重载配置',
              'Configuration reload expected',
            ),
            SettingsApplyKind.vpn => t(
              '预计重建 VPN，连接可能中断',
              'VPN restart may interrupt connections',
            ),
          };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          global
              ? t('全局 · 单独覆写优先', 'Global · Local edits win')
              : t('仅当前订阅', 'Current profile only'),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        Text(
          trial.blocked
              ? t('存在未解决项，不能提交', 'Resolve errors before saving')
              : cost,
        ),
        for (final row in trial.impacts) ...[
          const SizedBox(height: 10),
          Text(
            [
              if (global) reviewedLabel(trial, row.ordinal),
              switch (row.effect) {
                TrialEffect.changed => t(
                  '预计变化 ${row.updates} 项',
                  '${row.updates} changes',
                ),
                TrialEffect.unchanged => t('预计配置不变', 'No change expected'),
                TrialEffect.shadowed => t('已有单独覆写', 'Overridden locally'),
                TrialEffect.unchecked => t('脚本未核实', 'Script not verified'),
                TrialEffect.conflict when row.field == 'shared-endpoint' => t(
                  '公共端点已有覆写。请仅在当前订阅修改凭据，或先恢复端点。',
                  'Shared endpoint edited. Change credentials locally or reset the endpoint first.',
                ),
                TrialEffect.conflict => t(
                  '覆写冲突，请回到该订阅核对',
                  'Review conflicting edits in this profile',
                ),
                TrialEffect.invalid => t(
                  '校验失败，请修改 ${row.field}',
                  'Check ${row.field}',
                ),
              },
            ].join(' · '),
            style: row.blocked
                ? TextStyle(color: Theme.of(context).colorScheme.error)
                : null,
          ),
          if (row.lan)
            Text(
              t('允许局域网访问，请核对绑定与认证', 'Check LAN exposure and authentication'),
            ),
          if (row.dnsListener)
            Text(t('DNS 监听已配置，请核对地址范围', 'Review the DNS listener address')),
          if (row.independent)
            Text(
              t(
                '隧道或独立服务可能开放端口，请核对地址范围和认证。',
                'A tunnel or service may expose a port. Review binding and authentication.',
              ),
            ),
          if (row.controller)
            Text(
              t(
                '请核对本机控制器的密钥与访问范围',
                'Review local controller credentials and access',
              ),
            ),
          for (final item in row.listeners)
            Text('${t("独立监听", "Listener")} · ${listenerRisk(item, t)}'),
        ],
        const SizedBox(height: 8),
        Text(
          t(
            '离线检查不验证网络可达或实际端口绑定。',
            'Offline checks cannot test connectivity or binding.',
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
