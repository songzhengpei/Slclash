import 'package:collection/collection.dart';
import 'package:fl_clash/providers/override_scope.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'yaml_override_actions.dart';

const privateDnsMessage = '含个人路径、参数或认证信息的 DNS 仅支持在当前订阅中设置';

String sharedPrivateDnsMessage(BuildContext context) => settingsText(
  context,
  privateDnsMessage,
  'DNS endpoints with custom paths, parameters, or credentials can only be set per profile',
);

Set<String> modifiedConfigKeys(
  ConfigOverrides edits,
  bool all,
  String? scope,
  Iterable<String> keys,
) => {
  for (final key in keys)
    if (all
        ? edits.global.containsKey(key)
        : scope != null &&
              (edits.profiles[scope]?.fields.containsKey(key) == true ||
                  edits.hasYamlPatchPath(scope, key.split('.'))))
      key,
};

// Build the entire candidate before publishing it. A malformed patch or a
// scalar parent must never be treated as an absent field.
class PageOverrideReset {
  PageOverrideReset(this.before, this.scope, Set<String> keys)
    : keys = Set.unmodifiable(keys);
  final ConfigOverrides before;
  final String scope;
  final Set<String> keys;

  late final modified = modifiedConfigKeys(before, false, scope, keys);
  late final yamlKeys = {
    for (final key in modified)
      if (before.hasYamlPatchPath(scope, key.split('.'))) key,
  };

  ConfigOverrides build() {
    ensureEditablePaths(before, scope, keys);
    var next = before;
    for (final key in modified) {
      if (yamlKeys.contains(key)) {
        next = next.withoutYamlPatchPath(scope, key.split('.'));
      }
      if (next.profiles[scope]?.fields.containsKey(key) == true) {
        next = next.clearField(key, scope: scope);
      }
    }
    ensureEditablePaths(next, scope, keys);
    if (modifiedConfigKeys(next, false, scope, keys).isNotEmpty) {
      throw const FormatException('Incomplete reset');
    }
    return next;
  }
}

void ensureEditablePaths(
  ConfigOverrides edits,
  String scope,
  Iterable<String> keys,
) {
  final entry = edits.profiles[scope];
  for (final key in keys) {
    if (!globalAllowedKeys.contains(key) &&
        key != 'authentication' &&
        key != 'rules') {
      throw const FormatException('Unknown field path');
    }
    if (entry == null) continue;
    final parts = key.split('.');
    for (var i = 1; i < parts.length; i++) {
      if (entry.fields.containsKey(parts.take(i).join('.'))) {
        throw const FormatException('Conflicting parent');
      }
    }
    if (entry.yamlPatch == null) continue;
    dynamic node = entry.patchMap;
    if (node == null) throw const FormatException('Invalid YAML');
    for (final name in parts.take(parts.length - 1)) {
      if (!(node as Map).containsKey(name)) break;
      node = node[name];
      if (node is! Map) throw const FormatException('Conflicting YAML parent');
    }
  }
}

// The global layer inherits from the source and mobile defaults, not from
// the currently applied global value or a profile-specific override.
Object? _sharedBaseline(EffectiveConfig shared, String key, Object? proposed) {
  final field = shared.field<dynamic>(key.split('.'));
  if (!field.overridden && field.configuredValue != null) {
    return field.configuredValue;
  }
  final source = field.sourceValue;
  final original = source ?? field.appDefaultValue;
  return switch (key) {
    'mode' => (original as String?)?.toLowerCase(),
    // The editable intent is auto-allocation, not the runtime port.
    'mixed-port' => source ?? 0,
    'dns.enable' => true,
    'dns.nameserver' when source is List && source.isEmpty =>
      field.appDefaultValue,
    'sniffer.force-dns-mapping' ||
    'sniffer.parse-pure-ip' ||
    'sniffer.override-destination' => source ?? true,
    'sniffer.sniff' when original is Map => {
      for (final entry in original.entries)
        entry.key: entry.value is Map && entry.value['ports'] is List
            ? {
                ...entry.value as Map,
                'ports': [
                  for (final port in entry.value['ports']) port.toString(),
                ],
              }
            : entry.value,
    },
    _ =>
      original ??
          switch (proposed) {
            List() => const [],
            Map() => const {},
            _ => null,
          },
  };
}

/// The shared preview supplies the value to follow when a local edit is undone.
Future<void> editConfigOverrides(
  WidgetRef ref,
  int? id,
  bool all,
  String? scope,
  Map<String, dynamic> changes, {
  required EffectiveConfig? shared,
}) async {
  final context = ref.context;
  if (!context.mounted || (!all && id == null) || shared == null) return;
  final isZh = Localizations.localeOf(context).languageCode == 'zh';
  String t(String zh, String en) => isZh ? zh : en;
  if (all && changes.keys.any((k) => !globalOverrideWhitelist.contains(k))) {
    return;
  }
  final before = ref.read(configOverridesProvider);
  final preview = all ? null : ref.read(effectiveConfigProvider).value;
  EffectiveConfig? inherited;
  if (!all && id != null) {
    try {
      if (scope != null) ensureEditablePaths(before, scope, changes.keys);
      if (changes.values.any((v) => v != null)) {
        // Without local edits the actual preview already is the inherited one.
        final hasLocal = ref
            .read(configOverridesProvider)
            .profiles
            .containsKey(scope);
        inherited = await ref.read(
          (hasLocal ? sharedEffectiveConfigProvider : effectiveConfigProvider)
              .future,
        );
        if (!context.mounted) return;
        if (inherited == null || inherited.scopeKey != scope) {
          globalState.showNotifier(
            t('订阅已更新，请重新编辑', 'Profile updated. Please edit again.'),
          );
          return;
        }
      }
      scope ??= await ref.read(yamlDocumentsProvider).createScope(id);
    } catch (_) {
      if (context.mounted) {
        globalState.showNotifier(
          t('无法保存，请稍后重试', 'Could not save. Try again later.'),
        );
      }
      return;
    }
  }
  if (!context.mounted || ref.read(currentProfileProvider)?.id != id) return;
  if (scope != null && !scope.startsWith('$id:')) return;
  final current = all
      ? null
      : ref.read(effectiveConfigProvider).value?.scopeKey;
  if (!all && current != null && current != scope) {
    globalState.showNotifier(
      t('订阅已更新，请重新编辑', 'Profile updated. Please edit again.'),
    );
    return;
  }
  if (!identical(before, ref.read(configOverridesProvider)) ||
      (!all && !identical(preview, ref.read(effectiveConfigProvider).value))) {
    showSettingsMessage(
      t('订阅或设置已更新，请重新编辑', 'Profile or settings changed. Please edit again.'),
    );
    return;
  }
  var next = before;
  if (!all && scope != null) {
    final paths = [
      for (final key in changes.keys)
        if (before.hasYamlPatchPath(scope, key.split('.'))) key.split('.'),
    ];
    if (paths.isNotEmpty) {
      final confirmed = await confirmOverrideAction(
        context,
        t('解除高级覆写控制', 'Release YAML override'),
        t(
          '该设置当前由高级覆写 YAML 控制，是否从高级覆写中移除此项并应用当前修改？（其余高级覆写内容将保留）',
          'This setting is currently controlled by the YAML patch. Remove it from the YAML patch and apply this change? (Other YAML patch entries will be kept.)',
        ),
      );
      if (!confirmed || !context.mounted) return;
      if (ref.read(currentProfileProvider)?.id != id ||
          ref.read(effectiveConfigProvider).value?.scopeKey != scope ||
          !identical(ref.read(configOverridesProvider), before) ||
          !identical(ref.read(effectiveConfigProvider).value, preview)) {
        showSettingsMessage(
          t(
            '订阅或设置已更新，请重新编辑',
            'Profile or settings changed. Please edit again.',
          ),
        );
        return;
      }
      try {
        for (final path in paths) {
          next = next.withoutYamlPatchPath(scope, path);
        }
      } catch (_) {
        showSettingsMessage(
          t(
            '无法安全移除此项，请在「订阅 → 覆写 → 高级 YAML 覆写」中手动编辑',
            'Could not remove this entry safely. Edit it manually in Profiles → Overrides → YAML patch.',
          ),
        );
        return;
      }
    }
  }
  for (final entry in changes.entries) {
    final key = entry.key;
    final value = entry.value;
    final path = key.split('.');
    final original = all
        ? _sharedBaseline(shared, key, value)
        : inherited?.field<dynamic>(path).configuredValue;
    final clear =
        value == null ||
        // DNS selectors can explicitly choose "follow" (null).
        // A forced value must survive a later subscription or shared change.
        (!explicitDnsChoices.contains(key) &&
            const DeepCollectionEquality().equals(original, value)) ||
        (!all &&
            original == null &&
            ((value is List && value.isEmpty) ||
                (value is Map && value.isEmpty)));
    // A YAML-only reset may already have pruned the entire local entry.
    if (clear &&
        scope != null &&
        next.profiles[scope]?.fields.containsKey(key) != true) {
      continue;
    }
    final updated = clear
        ? next.clearField(key, scope: scope)
        : next.setField(key, value, scope: scope);
    if (identical(updated, next)) {
      globalState.showNotifier(
        all && sharedDnsServerKeys.contains(key)
            ? sharedPrivateDnsMessage(context)
            : settingsText(
                context,
                '请检查共用设置的格式，地址不能包含账号或密钥',
                'Check the shared setting format; endpoints cannot include credentials or tokens',
              ),
      );
      return;
    }
    next = updated;
  }
  if (next == before) return;
  if (!all) {
    try {
      final owner = await ref.refresh(overrideScopeProvider.future);
      if (!context.mounted) return;
      final latest = ref.read(effectiveConfigProvider);
      if (owner != scope ||
          ref.read(currentProfileProvider)?.id != id ||
          latest.isLoading ||
          latest.hasError ||
          !identical(latest.value, preview) ||
          !identical(before, ref.read(configOverridesProvider))) {
        showSettingsMessage(
          t(
            '订阅或设置已更新，请重新编辑',
            'Profile or settings changed. Please edit again.',
          ),
        );
        return;
      }
    } catch (_) {
      if (context.mounted) {
        showSettingsMessage(
          t('无法核对订阅，请重新编辑', 'Could not verify profile. Please edit again.'),
        );
      }
      return;
    }
  }
  ref.read(configOverridesProvider.notifier).value = next;
}
