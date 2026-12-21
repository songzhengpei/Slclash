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
                title: Text(t('有些订阅暂时无法检查', 'Scripts not verified')),
                content: Text(
                  t(
                    '订阅 ${items.map((i) => "#$i").join("、")} 没有可用的脚本结果。本次不会运行脚本，启用订阅时会重新检查。',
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
                    child: Text(t('仍然保存', 'Save anyway')),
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
            ? t('已保存，正在应用', 'Saved. Awaiting application.')
            : t('已保存，启动或恢复连接后再检查', 'Saved. Check after starting or resuming.'),
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      message(
        e is StaleDraft
            ? t(
                '订阅或连接已变化，请重新检查',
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
                ? t('选择使用这些修改的订阅', 'Select recipients')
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
                      '检查失败，未更改设置。请刷新后重试。',
                      'Preview failed. Refresh and retry. Nothing saved.',
                    ),
                  )
                else if (trial == null) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 12),
                  Text(t('正在检查订阅…', 'Checking profiles offline…')),
                ] else if (choose) ...[
                  Text(
                    t(
                      '只用于你勾选的订阅。新增订阅、来源改变或脚本无法检查时，不会自动使用。',
                      'Only selected sources receive sensitive edits. New sources and unchecked scripts do not inherit.',
                    ),
                  ),
                  if (trial.eligible.isEmpty)
                    Text(
                      t(
                        '没有可选的订阅。请先启用订阅，再刷新。',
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
                child: Text(t('查看影响', 'Review impact')),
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
            SettingsApplyKind.hot => t('可直接更新，必要时重新加载', 'Hot update or reload'),
            SettingsApplyKind.reload => t(
              '需要重新加载设置',
              'Configuration reload expected',
            ),
            SettingsApplyKind.vpn => t(
              '可能需要重连 VPN，连接会短暂中断',
              'VPN restart may interrupt connections',
            ),
          };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          global
              ? t('所有订阅，单独设置的订阅优先', 'Global · Local edits win')
              : t('仅此订阅', 'Current profile only'),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        Text(
          trial.blocked
              ? t('请先处理以下问题再保存', 'Resolve errors before saving')
              : cost,
        ),
        for (final row in trial.impacts) ...[
          const SizedBox(height: 10),
          Text(
            [
              if (global) reviewedLabel(trial, row.ordinal),
              switch (row.effect) {
                TrialEffect.changed => t(
                  '将修改 ${row.updates} 项',
                  '${row.updates} changes',
                ),
                TrialEffect.unchanged => t('预计配置不变', 'No change expected'),
                TrialEffect.shadowed => t('保留单独设置', 'Overridden locally'),
                TrialEffect.unchecked => t('脚本尚未检查', 'Script not verified'),
                TrialEffect.conflict when row.field == 'shared-endpoint' => t(
                  '连接地址已改。请在对应订阅中修改登录信息，或先恢复连接地址。',
                  'Shared endpoint edited. Change credentials locally or reset the endpoint first.',
                ),
                TrialEffect.conflict => t(
                  '设置冲突，请在此订阅中检查',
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
              t('已允许局域网访问，请检查监听地址和密码', 'Check LAN exposure and authentication'),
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
                '请检查远程管理的密钥与访问范围',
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
