import 'package:fl_clash/providers/basic_preview.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'runtime_trial.dart';

typedef ReviewBasicDraft =
    Future<bool> Function(WidgetRef ref, RuntimeDraft draft);

final reviewBasicProvider = Provider<ReviewBasicDraft>(
  (_) =>
      (ref, draft) => reviewRuntimeDraft(
        ref,
        draft,
        changes: draft.changesTemplate ? null : _summary(ref.context, draft),
      ),
);

/// Never include a host, custom UA or user-entered address in confirmation.
List<String> _summary(BuildContext context, RuntimeDraft draft) {
  String t(String zh, String en) => settingsText(context, zh, en);
  final before = draft.document.submitted;
  final Document after;
  try {
    after = draft.resolved;
  } on FormatException {
    // The shared trial will report the conflicting field and block saving.
    return [t('配置冲突，请检查端口与监听。', 'Check for conflicting ports and listeners.')];
  }
  final fields = {
    for (final c in draft.changes) c.path.first,
    for (final key in {...draft.resetKeys, ...draft.pinned}) pathOf(key).first,
    if (before['mixed-port'] != after['mixed-port']) 'mixed-port',
  };
  String label(dynamic value) => switch (value) {
    true => t('开启', 'On'),
    false => t('关闭', 'Off'),
    final int n => '$n',
    _ => '—',
  };
  final lines = <String>[
    if (draft.resetKeys.isNotEmpty) t('恢复跟随上层设置', 'Follow inherited values'),
    if (draft.pinned.isNotEmpty && draft.changes.isEmpty)
      t('固定当前设置', 'Pin current values'),
    for (final key in fields)
      if (key == 'dns')
        'DNS IPv6 · ${label(before['dns']?['ipv6'])} → ${label(after['dns']?['ipv6'])}'
      else if (after[key] is int || after[key] is bool)
        '$key · ${label(before[key])} → ${label(after[key])}'
      else
        '$key · ${t("已修改", "Changed")}',
    if (fields.contains('ipv6') &&
        before['dns']?['ipv6'] != after['dns']?['ipv6'])
      'DNS IPv6 · ${label(before['dns']?['ipv6'])} → ${label(after['dns']?['ipv6'])}',
    if (fields.contains('mixed-port') &&
        before['mixed-port'] != after['mixed-port'])
      t(
        '切换混合端口可能中断现有连接。',
        'Switching the mixed port may interrupt connections.',
      ),
  ];
  return lines;
}

Future<bool> reviewBasic(WidgetRef ref, RuntimeDraft draft) async {
  // A list editor may still be leaving the navigator. Wait for the host
  // route to resume before presenting the review or changing its providers.
  await WidgetsBinding.instance.endOfFrame;
  if (!ref.context.mounted ||
      !identical(draft.document, ref.read(basicDocumentProvider))) {
    return false;
  }
  return ref.read(reviewBasicProvider)(ref, draft);
}
