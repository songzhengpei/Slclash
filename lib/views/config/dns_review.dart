import 'dart:convert';

import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/basic_preview.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/structural_config_diff.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'basic_review.dart';

/// DNS presets precede field-level overrides. Do not materialize them as
/// ordinary overrides: switching to subscription DNS must keep the preset.
class DnsTemplateDraft extends RuntimeDraft {
  DnsTemplateDraft(
    super.document,
    super.settings,
    this.change,
    this.templateDescription,
  );
  final Document change;

  @override
  final String templateDescription;
  @override
  bool get changesTemplate => true;
  @override
  bool get dirty => !deepConfigEquals(proposed, store);
  @override
  Document get proposed {
    final key = dnsTemplateKey(scope);
    return {
      ...store,
      key: {...editsIn(store, key), ...change},
    };
  }
}

Future<bool> reviewDnsToggle(
  WidgetRef ref,
  RuntimeDocument? doc,
  bool enabled,
) async {
  if (!ref.context.mounted || doc == null) return false;
  return reviewBasic(
    ref,
    DnsTemplateDraft(
      doc,
      ref.read(configProvider),
      {'override': enabled},
      enabled
          ? settingsText(ref.context, '使用应用的 DNS 设置', 'Use app DNS settings')
          : settingsText(
              ref.context,
              '停止强制使用应用设置，已保存的预设会保留',
              'Stop overriding DNS. Saved app presets are kept.',
            ),
    ),
  );
}

Future<bool> reviewDnsPreset(
  WidgetRef ref,
  RuntimeDocument? doc,
  Dns Function(Dns) edit, {
  bool reset = false,
}) async {
  if (!ref.context.mounted ||
      doc == null ||
      (doc.sourceDns && !doc.input.template) ||
      !identical(doc, ref.read(basicDocumentProvider))) {
    return false;
  }
  final config = ref.read(configProvider);
  final previous = dnsTemplate(
    doc.input.store,
    doc.input.scope,
    config.patchClashConfig.dns,
  );
  final next = edit(previous);
  if (next == previous && !reset) return false;
  final updated = jsonDecode(jsonEncode(next)) as Document;
  final original = doc.input.store[dnsTemplateKey(doc.input.scope)]?['preset'];
  final preset = <String, dynamic>{
    if (original is Map) ...Document.from(original),
    ...updated,
    if (original is Map && original['fallback-filter'] is Map)
      'fallback-filter': <String, dynamic>{
        ...original['fallback-filter'] as Map,
        ...updated['fallback-filter'] as Map,
      },
  };
  final saved = jsonDecode(jsonEncode(previous)) as Document;
  final changed = updated.keys.where(
    (key) => !deepConfigEquals(saved[key], updated[key]),
  );
  final path = changed.length == 1 ? changed.single : null;
  final value = path == null ? null : updated[path];
  final description = [
    settingsText(
      ref.context,
      '修改本订阅的 DNS 预设',
      'Edit DNS presets for this subscription',
    ),
    if (path != null) 'dns.$path',
    if (value is bool)
      value
          ? settingsText(ref.context, '开启', 'On')
          : settingsText(ref.context, '关闭', 'Off'),
  ].join(' · ');
  final draft = DnsTemplateDraft(
    doc,
    config,
    {'preset': preset},
    reset
        ? settingsText(ref.context, '重置应用的 DNS 预设', 'Reset DNS presets')
        : description,
  );
  return draft.dirty && await reviewBasic(ref, draft);
}

Future<bool> reviewDnsReset(WidgetRef ref) => reviewDnsPreset(
  ref,
  ref.read(basicDocumentProvider),
  (_) => defaultDns,
  reset: true,
);
