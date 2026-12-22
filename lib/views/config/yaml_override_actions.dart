import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/override_scope.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/services/mihomo_config/source_config.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:fl_clash/services/profile_source_mutation.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yaml/yaml.dart';

import 'authentication_mask.dart';
import 'config_dialogs.dart';

final yamlDocumentsProvider = Provider((ref) => YamlDocuments(ref));

/// Keep source reads and candidate validation separate from settings writes.
class YamlDocuments {
  YamlDocuments(this._ref);
  final Ref _ref;

  Future<String> source(int id, String? scope) async {
    final home = await appPath.homeDirPath;
    return profileSourceMutationOwner.readCommitted(id, () async {
      await requireSettledProfileSource(home, id);
      final owner = await readProfileOwner(home, id);
      if ((owner == null ? null : profileScopeKey(id, owner)) != scope) {
        throw const _Changed();
      }
      return File(await appPath.getProfilePath('$id')).readAsString();
    });
  }

  Future<String> createScope(int id) async =>
      profileScopeKey(id, await captureProfileOwner(await appPath.homeDirPath, id));

  Future<String?> scopeFor(int id) => readOverrideScope(id);

  Future<EffectiveConfig> compose(int id, ConfigOverrides overrides) async {
    final settings = _ref.read(configProvider).copyWith(configOverrides: overrides);
    final setup = await _ref.read(setupStateProvider(id).future);
    EffectiveConfig? result;
    // getProfile -> makeRealProfileTask -> synthesizeEffectiveConfig. Include
    // script output and attached rules, just as for a running settings change.
    await _ref
        .read(setupActionProvider.notifier)
        .getProfile(
          setupState: setup,
          patchConfig: settings.patchClashConfig.copyWith.tun(enable: false),
          settingsSnapshot: settings,
          preview: true,
          onEffective: (value) => result = value,
        );
    return result!;
  }

  Future<bool> validate(String yaml) async =>
      !coreController.isCompleted || (await coreController.validateConfigWithData(yaml)).isEmpty;
}

class _Changed implements Exception {
  const _Changed();
}

Future<bool> confirmOverrideAction(BuildContext context, String label, String message) async =>
    await globalState.showCommonDialog<bool>(
      context: context,
      child: Builder(
        builder: (dialog) => CommonDialog(
          title: label,
          actions: configDialogActions(dialog, confirm: label, onSave: () => Navigator.pop(dialog, true)),
          child: Text(message),
        ),
      ),
    ) ==
    true;

class YamlOverrideActions {
  YamlOverrideActions(this.ref, this.profile, this.scope);
  final WidgetRef ref;
  final Profile profile;
  final String? scope;

  bool get _current => ref.context.mounted && ref.read(currentProfileProvider) == profile;

  Future<void> view({required bool original}) async {
    final context = ref.context;
    final docs = ref.read(yamlDocumentsProvider);
    try {
      final before = ref.read(configOverridesProvider);
      final String text;
      if (original) {
        text = await docs.source(profile.id, scope);
      } else {
        final result = await docs.compose(profile.id, before);
        if (result.scopeKey != scope) throw const _Changed();
        text = result.yaml;
      }
      if (!context.mounted || ModalRoute.isCurrentOf(context) == false) return;
      if (!_current || ref.read(configOverridesProvider) != before) throw const _Changed();
      final visible = maskAuthenticationYaml(text);
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) =>
              EditorPage(title: original ? '订阅原文' : '最终生效 YAML', content: visible, profilePreview: true),
        ),
      );
    } catch (_) {
      if (context.mounted) globalState.showNotifier('无法读取配置，请检查订阅后重试');
    }
  }

  Future<void> edit() async {
    final initial = ref.read(configOverridesProvider).profiles[scope]?.yamlPatch ?? '';
    final String visible;
    try {
      visible = maskAuthenticationYaml(initial);
    } catch (_) {
      globalState.showNotifier('无法安全显示认证信息，请检查覆写 YAML');
      return;
    }
    await Navigator.push<void>(
      ref.context,
      MaterialPageRoute(
        builder: (_) => EditorPage(
          title: '覆写 YAML',
          textActions: true,
          content: visible,
          onPop: (context, _, draft) async =>
              draft == visible || await confirmOverrideAction(context, '放弃修改', '覆写 YAML 尚未保存，要放弃这次修改吗？'),
          onSave: (context, _, draft) => _save(context, initial, draft),
        ),
      ),
    );
  }

  Future<void> _save(BuildContext editor, String initial, String draft) async {
    String problem = '请检查 YAML 缩进，顶层需要使用“键: 值”格式。';
    try {
      draft = restoreAuthenticationYaml(draft, initial);
      final empty = draft.trim().isEmpty;
      if (!empty) parseMihomoSourceConfig(draft);
      if (!_current) throw const _Changed();
      final docs = ref.read(yamlDocumentsProvider);
      final before = ref.read(configOverridesProvider);
      if ((before.profiles[scope]?.yamlPatch ?? '') != initial) throw const _Changed();
      problem = '无法读取当前订阅，请确认订阅可用后重试。';
      if (scope == null && empty) {
        Navigator.pop(editor);
        return;
      }
      final target = scope ?? await docs.createScope(profile.id);
      if (!_current) throw const _Changed();
      if (scope == null) ref.invalidate(overrideScopeProvider);
      if (!target.startsWith('${profile.id}:') || (scope == null && before.profiles.containsKey(target))) {
        throw const _Changed();
      }
      final candidate = before.setYamlPatch(target, draft);
      if (!empty) {
        problem = '无法合并到当前订阅，请检查字段名称、类型和取值。';
        final result = await docs.compose(profile.id, candidate);
        if (result.scopeKey != target) throw const _Changed();
        problem = '内核未通过校验，请检查字段取值和代理组引用。';
        if (!await docs.validate(result.yaml)) throw const FormatException();
      }
      final current = await docs.scopeFor(profile.id);
      if (!editor.mounted || ModalRoute.isCurrentOf(editor) == false) return;
      if (!_current || current != target || ref.read(configOverridesProvider) != before) {
        throw const _Changed();
      }
      ref.read(configOverridesProvider.notifier).value = candidate;
      Navigator.pop(editor);
      return;
    } on YamlException catch (error) {
      final point = error.span?.start;
      if (point != null) problem = '第 ${point.line + 1} 行、第 ${point.column + 1} 列附近有语法错误，请检查缩进和标点。';
    } on _Changed {
      problem = '订阅或设置已更新，请重新打开编辑器。';
    } catch (_) {
      // Never echo source excerpts, URLs or validator output into a dialog.
    }
    if (!editor.mounted || ModalRoute.isCurrentOf(editor) == false) return;
    await globalState.showCommonDialog<void>(
      context: editor,
      child: Builder(
        builder: (dialog) => CommonDialog(
          title: '覆写未保存',
          actions: configDialogActions(dialog, confirm: '继续编辑'),
          child: Text(problem),
        ),
      ),
    );
  }
}
