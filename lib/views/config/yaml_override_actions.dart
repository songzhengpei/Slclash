import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/override_scope.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/services/mihomo_config/source_config.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:fl_clash/services/profile_source_mutation.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/services/mihomo_config/yaml_diff.dart';
import 'package:flutter/foundation.dart' show compute;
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

typedef StudioData = ({String source, String effective, String patch, YamlDiff diff});

StudioData _prepare((String, String, String) texts) {
  final source = maskAuthenticationYaml(texts.$1);
  final effective = maskAuthenticationYaml(texts.$2);
  final patch = maskAuthenticationYaml(texts.$3);
  final diff = diffYaml(source, effective);
  // Compute folds before returning to the UI isolate.
  diff.onlyChanges;
  return (source: source, effective: effective, patch: patch, diff: diff);
}

class YamlStudioProblem implements Exception {
  const YamlStudioProblem(this.message);
  final String message;
}

/// One editing session bound to the original profile lifetime. Never publish
/// a candidate until the kernel and owner checks have both completed.
class YamlStudioSession {
  YamlStudioSession(
    this.ref,
    this.profile,
    this.scope, {
    this.requireActiveProfile = true,
  });
  final WidgetRef ref;
  final Profile profile;
  final bool requireActiveProfile;
  String? scope;
  String _initial = '';
  ConfigOverrides? snapshot;

  bool get current =>
      ref.context.mounted &&
      (requireActiveProfile
          ? ref.read(currentProfileProvider) == profile
          : ref.read(profileProvider(profile.id)) == profile);

  bool get _isZh =>
      ref.context.mounted &&
      ref.context
              .findAncestorWidgetOfExactType<Localizations>()
              ?.locale
              .languageCode ==
          'zh';

  Future<StudioData> _read(ConfigOverrides before, ConfigOverrides next, {required bool saving}) async {
    final context = ref.context;
    final isZh = _isZh;
    final docs = ref.read(yamlDocumentsProvider);
    final id = profile.id;
    final source = await docs.source(id, scope);
    if (!current) throw const _Changed();
    final result = await docs.compose(id, next);
    if (result.scopeKey != scope || !current) throw const _Changed();
    if (saving) {
      bool accepted;
      try {
        accepted = await docs.validate(result.yaml);
      } catch (_) {
        accepted = false;
      }
      if (!accepted) {
        throw YamlStudioProblem(
          isZh
              ? '内核未通过校验，请检查字段取值和代理组引用。'
              : 'Core validation failed. Check field values and proxy group references.',
        );
      }
    }
    final patch = next.profiles[scope]?.yamlPatch ?? '';
    final texts = (source, result.yaml, patch);
    final data = source.length + result.yaml.length + patch.length > 32000 || source.split('\n').length > 300
        ? await compute(_prepare, texts)
        : _prepare(texts);
    if (!current ||
        await docs.scopeFor(id) != scope ||
        !current ||
        ref.read(configOverridesProvider) != before) {
      throw const _Changed();
    }
    if (!context.mounted || (saving && ModalRoute.isCurrentOf(context) == false)) throw const _Changed();
    _initial = patch;
    snapshot = next;
    if (saving && next != before) ref.read(configOverridesProvider.notifier).value = next;
    return data;
  }

  Future<StudioData> load() {
    final before = ref.read(configOverridesProvider);
    return _read(before, before, saving: false);
  }

  Future<StudioData> save(String text) async {
    final isZh = _isZh;
    String t(String zh, String en) => isZh ? zh : en;
    String problem = t(
      '请检查 YAML 缩进，顶层需要使用“键: 值”格式。',
      'Check YAML indentation. Top-level entries must use "key: value" mappings.',
    );
    try {
      final String draft;
      try {
        draft = restoreAuthenticationYaml(text, _initial);
      } on YamlException {
        rethrow;
      } on FormatException {
        throw YamlStudioProblem(
          t(
            '认证账号和节点凭据需保留原位的占位符，不能用别名引用。更换节点时请重新填写凭据。',
            'Keep credential placeholders in place without YAML aliases. Re-enter credentials when replacing a proxy.',
          ),
        );
      }
      if (draft.trim().isNotEmpty) parseMihomoSourceConfig(draft);
      if (!current) throw const _Changed();
      final before = ref.read(configOverridesProvider);
      if ((before.profiles[scope]?.yamlPatch ?? '') != _initial) throw const _Changed();
      problem = t(
        '无法读取当前订阅，请确认订阅可用后重试。',
        'Could not read the current profile. Verify it is available and try again.',
      );
      final docs = ref.read(yamlDocumentsProvider);
      final id = profile.id;
      if (await docs.scopeFor(id) != scope || !current) throw const _Changed();
      if (scope == null && draft.trim().isNotEmpty) {
        final target = await docs.createScope(id);
        if (!current || !target.startsWith('$id:') || before.profiles.containsKey(target)) {
          throw const _Changed();
        }
        scope = target;
        ref.invalidate(overrideScopeProvider);
      }
      final next = scope == null ? before : before.setYamlPatch(scope!, draft);
      problem = t(
        '无法合并到当前订阅，请检查字段名称、类型和取值。',
        'Could not merge into the current profile. Check field names, types, and values.',
      );
      return await _read(before, next, saving: true);
    } on YamlStudioProblem {
      rethrow;
    } on YamlException catch (error) {
      final point = error.span?.start;
      if (point != null) {
        problem = t(
          '第 ${point.line + 1} 行、第 ${point.column + 1} 列附近有语法错误，请检查缩进和标点。',
          'Syntax error near line ${point.line + 1}, column ${point.column + 1}. Check indentation and punctuation.',
        );
      }
    } on _Changed {
      problem = t(
        '订阅或设置已更新，请重新打开编辑器。',
        'Profile or settings changed. Reopen the editor.',
      );
    } catch (_) {
      // Never echo config excerpts, addresses or validator output.
    }
    throw YamlStudioProblem(problem);
  }
}
