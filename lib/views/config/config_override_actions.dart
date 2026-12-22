import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'yaml_override_actions.dart';

const privateDnsMessage = '含个人路径、参数或认证信息的 DNS 仅支持在当前订阅中设置';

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

/// The shared preview supplies the value to follow when a local edit is undone.
Future<void> editConfigOverrides(
  WidgetRef ref,
  int? id,
  bool all,
  String? scope,
  Map<String, dynamic> changes,
) async {
  final context = ref.context;
  if (!context.mounted || (!all && id == null)) return;
  EffectiveConfig? inherited;
  if (!all && id != null) {
    try {
      if (changes.values.any((v) => v != null)) {
        // Without local edits the actual preview already is the inherited one.
        final hasLocal = ref.read(configOverridesProvider).profiles.containsKey(scope);
        inherited = await ref.read(
          (hasLocal ? sharedEffectiveConfigProvider : effectiveConfigProvider).future,
        );
        if (!context.mounted) return;
        if (inherited == null || inherited.scopeKey != scope) {
          globalState.showNotifier('订阅已更新，请重新编辑');
          return;
        }
      }
      scope ??= profileScopeKey(id, await captureProfileOwner(await appPath.homeDirPath, id));
    } catch (_) {
      if (context.mounted) globalState.showNotifier('无法保存，请稍后重试');
      return;
    }
  }
  if (!context.mounted || ref.read(currentProfileProvider)?.id != id) return;
  if (scope != null && !scope.startsWith('$id:')) return;
  final current = all ? null : ref.read(effectiveConfigProvider).value?.scopeKey;
  if (!all && current != null && current != scope) {
    globalState.showNotifier('订阅已更新，请重新编辑');
    return;
  }
  final before = ref.read(configOverridesProvider);
  var next = before;
  if (!all && scope != null) {
    final paths = [
      for (final key in changes.keys)
        if (before.hasYamlPatchPath(scope, key.split('.'))) key.split('.'),
    ];
    if (paths.isNotEmpty) {
      final confirmed = await confirmOverrideAction(
        context,
        '解除高级覆写控制',
        '该设置当前由高级覆写 YAML 控制，是否从高级覆写中移除此项并应用当前修改？（其余高级覆写内容将保留）',
      );
      if (!confirmed || !context.mounted) return;
      if (ref.read(currentProfileProvider)?.id != id ||
          ref.read(effectiveConfigProvider).value?.scopeKey != scope ||
          ref.read(configOverridesProvider) != before) {
        showSettingsMessage('订阅或设置已更新，请重新编辑');
        return;
      }
      try {
        for (final path in paths) {
          next = next.withoutYamlPatchPath(scope, path);
        }
      } catch (_) {
        showSettingsMessage('无法安全移除此项，请在「配置 YAML → 高级覆写」中手动编辑');
        return;
      }
    }
  }
  for (final entry in changes.entries) {
    final key = entry.key;
    final value = entry.value;
    final path = key.split('.');
    final original = switch (value) {
      List() => inherited?.field<List<String>>(path).configuredValue,
      Map() => inherited?.field<Map<String, dynamic>>(path).configuredValue,
      _ => inherited?.field<dynamic>(path).configuredValue,
    };
    final clear = value == null || (!all && const DeepCollectionEquality().equals(original, value));
    final updated = clear ? next.clearField(key, scope: scope) : next.setField(key, value, scope: scope);
    if (identical(updated, next)) {
      globalState.showNotifier(
        all && sharedDnsServerKeys.contains(key) ? privateDnsMessage : '请检查共用设置的格式，地址不能包含账号或密钥',
      );
      return;
    }
    next = updated;
  }
  ref.read(configOverridesProvider.notifier).value = next;
}
