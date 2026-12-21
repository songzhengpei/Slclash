import 'dart:io';

import 'package:fl_clash/database/database.dart' as storage;

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:fl_clash/views/config/advanced_renewal.dart';
import 'package:fl_clash/views/tool_detail.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Replace the script only after the new copy has been fully written. Keep
/// the old bytes until Drift has acknowledged the matching row.
Future<void> commitScriptEdit({
  required File target,
  required String? original,
  required String content,
  required Future<void> Function() persist,
}) async {
  await target.parent.create(recursive: true);
  final temp = await target.parent.createTemp('.edit-');
  final staged = File('${temp.path}/next');
  final backup = File('${temp.path}/previous');
  var keepBackup = false;
  try {
    await staged.writeAsString(content, flush: true);
    final exists = await target.exists();
    final current = exists ? await target.readAsString() : null;
    if (current != original) throw StateError('Script changed during edit');
    if (exists) await target.copy(backup.path);
    await staged.rename(target.path);
    try {
      await persist();
    } catch (_) {
      if (await target.readAsString() == content) {
        if (exists) {
          keepBackup = true;
          await backup.rename(target.path);
          keepBackup = false;
        } else {
          await target.delete();
        }
      }
      rethrow;
    }
  } finally {
    if (!keepBackup) {
      try {
        await temp.delete(recursive: true);
      } on FileSystemException {
        // Do not turn a completed commit into a failed save on cleanup.
      }
    }
  }
}

class ScriptsView extends ConsumerStatefulWidget {
  const ScriptsView({super.key});

  @override
  ConsumerState<ScriptsView> createState() => _ScriptsViewState();
}

class _ScriptsViewState extends ConsumerState<ScriptsView> {
  final _key = utils.id;
  bool _saving = false;
  bool _opening = false;

  void _showFailure() {
    if (!mounted) return;
    context.showNotifier(
      Localizations.localeOf(context).languageCode == 'zh'
          ? '脚本读写失败或内容已改变，请重试'
          : 'The script changed or could not be read or saved. Try again.',
    );
  }

  Future<void> _handleDelScript(int id) async {
    final original = ref
        .read(scriptsProvider)
        .unwrapPrevious()
        .asData
        ?.value
        .get(id);
    if (original == null) return;
    final appLocalizations = context.appLocalizations;
    final res = await globalState.showMessage(
      danger: true,
      confirmText: useR50 ? appLocalizations.delete : null,
      message: TextSpan(
        text: appLocalizations.deleteTip(appLocalizations.script),
      ),
    );
    if (!mounted || res != true) return;
    if (ref.read(itemProvider(_key)) != id ||
        ref.read(scriptsProvider).unwrapPrevious().asData?.value.get(id) !=
            original) {
      _showFailure();
      return;
    }
    try {
      final removed = await storage.database.transaction(() async {
        final latest = await storage.database.scriptsDao
            .get(id)
            .getSingleOrNull();
        if (latest != original) throw StateError('Script changed');
        if ((await storage.database.profilesDao.query().get()).any(
          (profile) => profile.scriptId == id,
        )) {
          if (mounted) {
            context.showNotifier(
              Localizations.localeOf(context).languageCode == 'zh'
                  ? '有订阅正在使用这个脚本，请先在订阅覆写中取消选择'
                  : 'Deselect this script in the profiles using it first.',
            );
          }
          return false;
        }
        return await storage.database.scripts.remove(
              (row) => row.id.equals(id),
            ) ==
            1;
      });
      if (!removed) return;
      if (mounted) ref.read(itemProvider(_key).notifier).value = null;
      await _clearEffect(id);
    } catch (_) {
      _showFailure();
    }
  }

  Future<void> _clearEffect(int id) async {
    final path = await appPath.getScriptPath(id.toString());
    await File(path).safeDelete();
  }

  void _handleSelected(int id) {
    ref.read(itemProvider(_key).notifier).update((value) {
      if (value == id) {
        return null;
      }
      return id;
    });
  }

  Widget _buildContent(List<Script> scripts, int? selectedScriptId) {
    if (useR46) {
      if (scripts.isEmpty) {
        return AdvancedEmpty(
          symbol: ToolSymbol.code,
          label: settingsText(
            context,
            '还没有脚本，点右上角添加',
            'No scripts. Tap + to add one.',
          ),
        );
      }
      final currentId = ref.watch(
        currentProfileProvider.select(
          (profile) => profile?.overwriteType == OverwriteType.script
              ? profile?.scriptId
              : null,
        ),
      );
      return ListView.builder(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          32 + MediaQuery.paddingOf(context).bottom,
        ),
        itemCount: scripts.length,
        itemBuilder: (_, index) {
          final script = scripts[index];
          return ScriptSummaryRow(
            key: ValueKey(script.id),
            index: index,
            count: scripts.length,
            script: script,
            selected: script.id == selectedScriptId,
            current: script.id == currentId,
            onSelect: () => _handleSelected(script.id),
            onEdit: () => _handleToEditor(script.id),
          );
        },
      );
    }
    if (scripts.isEmpty) {
      return NullStatus(
        illustration: const ScriptEmptyIllustration(),
        label: settingsText(
            context,
            '还没有脚本，点右上角添加',
            'No scripts. Tap + to add one.',
          ),
      );
    }
    return ColoredBox(
      color: SurgeTheme.of(context).background,
      child: ListView(
        padding: EdgeInsets.only(
          top: 12,
          bottom: 32 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          SurgeSection(
            showDividers: true,
            children: [
              for (final script in scripts)
                ListItem(
                  onTap: () {
                    _handleSelected(script.id);
                  },
                  title: Text(
                    script.label,
                    style: context.textTheme.bodyLarge,
                    maxLines: 3,
                  ),
                  trailing: CommonCheckBox(
                    value: selectedScriptId == script.id,
                    isCircle: true,
                    onChanged: (_) {
                      _handleSelected(script.id);
                    },
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _handleEditorSave(
    BuildContext editor,
    String title,
    String content, {
    required String raw,
    Script? script,
  }) async {
    if (_saving) return;
    _saving = true;
    try {
      await _save(editor, title.trim(), content, raw, script);
    } catch (_) {
      _showFailure();
    } finally {
      _saving = false;
    }
  }

  Future<void> _save(
    BuildContext editor,
    String title,
    String content,
    String raw,
    Script? script,
  ) async {
    final appLocalizations = context.appLocalizations;
    Script newScript =
        (script?.copyWith(label: title) ?? Script.create(label: title));
    if (newScript.label.isEmpty) {
      final res = await globalState.showCommonDialog<String>(
        child: InputDialog(
          title: settingsText(context, '输入脚本名称', 'Name the script'),
          value: '',
          hintText: appLocalizations.pleaseEnterScriptName,
          validator: (value) {
            if (value == null || value.trim().isEmpty) {
              return appLocalizations.emptyTip(appLocalizations.name);
            }
            if (value != script?.label) {
              final isExits = ref.read(scriptsProvider.notifier).isExits(value);
              if (isExits) {
                return appLocalizations.existsTip(appLocalizations.name);
              }
            }
            return null;
          },
        ),
      );
      if (!mounted || res == null || res.trim().isEmpty) {
        return;
      }
      newScript = newScript.copyWith(label: res.trim());
    }
    if (newScript.label != script?.label) {
      final isExits = ref
          .read(scriptsProvider.notifier)
          .isExits(newScript.label);
      if (isExits) {
        globalState.showMessage(
          message: TextSpan(
            text: appLocalizations.existsTip(appLocalizations.name),
          ),
        );
        return;
      }
    }
    // A cancelled name prompt or duplicate label must not mutate the script.
    if (!mounted || !editor.mounted) return;
    final target = File(await newScript.path);
    if (!mounted || !editor.mounted || ModalRoute.isCurrentOf(editor) != true) {
      return;
    }
    await commitScriptEdit(
      target: target,
      original: script == null ? null : raw,
      content: content,
      persist: () => storage.database.transaction(() async {
        final rows = await storage.database.scriptsDao.query().get();
        if (rows.get(newScript.id) != script ||
            rows.any(
              (row) =>
                  row.id != newScript.id && row.label.trim() == newScript.label,
            )) {
          throw StateError('Stale or duplicate script');
        }
        await storage.database.scripts.put(
          newScript.copyWith(lastUpdateTime: DateTime.now()).toCompanion(),
        );
      }),
    );
    if (editor.mounted && ModalRoute.isCurrentOf(editor) == true) {
      Navigator.of(editor).pop();
    }
  }

  Future<bool> _handleEditorPop(
    BuildContext editor,
    String title,
    String content,
    String raw, {
    Script? script,
  }) async {
    final appLocalizations = context.appLocalizations;
    if (_saving) return false;
    if (content == raw && title == (script?.label ?? '')) {
      return true;
    }
    final res = await globalState.showMessage(
      title: settingsText(context, '保存脚本修改？', 'Save script changes?'),
      confirmText: appLocalizations.save,
      message: TextSpan(
        text: settingsText(
          context,
          '放弃后将丢失未保存的修改。',
          'If you discard, your unsaved changes will be lost.',
        ),
      ),
      cancelText: Localizations.localeOf(context).languageCode == 'zh'
          ? '放弃修改'
          : 'Discard',
    );
    if (res == true && mounted && editor.mounted) {
      await _handleEditorSave(editor, title, content, raw: raw, script: script);
    } else {
      return res == false;
    }
    return false;
  }

  Future<void> _handleToEditor([int? id]) async {
    if (_opening) return;
    final route = ModalRoute.of(context);
    _opening = true;
    final Script? script;
    final String raw;
    try {
      script = await ref.read(scriptProvider(id).future);
      if (!mounted || route?.isCurrent != true) return;
      if (id != null && script == null) throw StateError('Missing script');
      raw = script == null ? scriptTemplate : (await script.content)!;
      if (!mounted || route?.isCurrent != true) return;
      if (id != null &&
          ref.read(scriptsProvider).unwrapPrevious().asData?.value.get(id) !=
              script) {
        throw StateError('Script changed');
      }
    } catch (_) {
      if (route?.isCurrent == true) _showFailure();
      return;
    } finally {
      _opening = false;
    }
    final title = script?.label ?? '';
    BaseNavigator.push(
      context,
      EditorPage(
        titleEditable: true,
        title: title,
        supportRemoteDownload: true,
        onSave: (context, title, content) {
          return _handleEditorSave(
            context,
            title,
            content,
            raw: raw,
            script: script,
          );
        },
        onPop: (context, title, content) {
          return _handleEditorPop(context, title, content, raw, script: script);
        },
        languages: const [Language.javaScript],
        content: raw,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    // A restored database may reuse an ID while this page or its delete
    // prompt is still open. Never transfer selection to that replacement.
    ref.listen(scriptsProvider, (before, after) {
      final id = ref.read(itemProvider(_key));
      if (id is! int) return;
      final next = after.unwrapPrevious().asData?.value.get(id);
      if (next == null || before?.value?.get(id) != next) {
        ref.read(itemProvider(_key).notifier).value = null;
      }
    });
    final scripts = ref.watch(scriptsProvider).value ?? [];
    final selectedScriptId = ref.watch(itemProvider(_key));
    return CommonPopScope(
      onPop: (_) {
        if (selectedScriptId != null) {
          ref.read(itemProvider(_key).notifier).value = null;
          return false;
        }
        Navigator.of(context).pop();
        return false;
      },
      child: CommonScaffold(
        backgroundColor: useR46 ? SurgeTheme.of(context).background : null,
        appBarActions: [
          if (selectedScriptId != null)
            SlAppBarIconAction(
              icon: SurgeIcons.delete,
              tooltip: appLocalizations.delete,
              onPressed: () {
                _handleDelScript(selectedScriptId);
              },
              tone: SlAppBarActionTone.destructive,
            ),
          SlAppBarIconAction(
            icon: selectedScriptId != null ? SurgeIcons.edit : SurgeIcons.add,
            tooltip: selectedScriptId != null
                ? appLocalizations.edit
                : appLocalizations.add,
            onPressed: () {
              if (selectedScriptId != null) {
                _handleToEditor(selectedScriptId);
              } else {
                _handleToEditor();
              }
            },
          ),
        ],
        body: _buildContent(scripts, selectedScriptId),
        title: appLocalizations.script,
      ),
    );
  }
}

class ScriptSummaryRow extends StatelessWidget {
  const ScriptSummaryRow({
    super.key,
    required this.script,
    required this.index,
    required this.count,
    required this.current,
    required this.selected,
    required this.onSelect,
    required this.onEdit,
  });
  final Script script;
  final int index;
  final int count;
  final bool current;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onEdit;
  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return AdvancedListRow(
      index: index,
      count: count,
      selected: selected,
      indent: 48,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              checked: selected,
              child: SurgePressable(
                scaleFeedback: false,
                onTap: onSelect,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 0, 12),
                  child: Row(
                    children: [
                      const ToolSymbolIcon(ToolSymbol.code),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              script.label,
                              style: context.typography.toolTileTitle.copyWith(
                                color: surge.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Wrap(
                              spacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (current)
                                  Text(
                                    context.appLocalizations.currentlyUsed,
                                    style: context.typography.itemLabel
                                        .copyWith(color: surge.textPrimary),
                                  ),
                                Text(
                                  script.lastUpdateTime.getLastUpdateTimeDesc(
                                    context,
                                  ),
                                  style: context.typography.supporting.copyWith(
                                    color: surge.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      SurgeSelectIndicator(
                        selected: selected,
                        size: 21,
                        iconSize: 14,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: context.appLocalizations.edit,
            onPressed: onEdit,
            icon: SlIcon(SurgeIcons.edit, size: 18, color: surge.textSecondary),
          ),
        ],
      ),
    );
  }
}
