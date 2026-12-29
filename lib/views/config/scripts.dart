import 'dart:io';
import 'package:fl_clash/database/database.dart'
    show database, ScriptsCompanionExt;
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:fl_clash/views/config/advanced_renewal.dart';
import 'package:fl_clash/views/profiles/overwrite/custom/widgets.dart';
import 'package:fl_clash/views/profiles/overwrite/renewal.dart';
import 'package:fl_clash/widgets/selection_check.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// A binding remains valid when a profile temporarily uses a different mode.
bool scriptIsReferenced(Iterable<Profile> profiles, int id) =>
    profiles.any((profile) => profile.scriptId == id);

class ScriptsView extends ConsumerStatefulWidget {
  const ScriptsView({
    super.key,
    required this.profileId,
    this.onScriptContentChanged,
    this.scriptError,
    this.onDismissError,
  });
  final int? profileId;
  final VoidCallback? onScriptContentChanged;
  final String? scriptError;
  final VoidCallback? onDismissError;

  @override
  ConsumerState<ScriptsView> createState() => _ScriptsViewState();
}

class _ScriptsViewState extends ConsumerState<ScriptsView> {
  Future<void> _handleDelScript(int id) async {
    final appLocalizations = context.appLocalizations;
    final res = await globalState.showMessage(
      danger: true,
      confirmText: appLocalizations.delete,
      message: TextSpan(
        text: appLocalizations.deleteTip(appLocalizations.script),
      ),
    );
    if (res != true || !mounted) return;
    final blocked = settingsText(
      context,
      '仍有订阅绑定此脚本，请先解除绑定',
      'Unbind this script from all profiles first',
    );
    final failure = settingsText(
      context,
      '无法删除脚本，请重试',
      'Could not delete script. Try again.',
    );
    try {
      // Check both pending bindings and persisted rows after confirmation.
      final deleted = await database.transaction(() async {
        final profiles = await database.profilesDao.query().get();
        if (!mounted ||
            scriptIsReferenced(profiles, id) ||
            scriptIsReferenced(ref.read(profilesProvider), id)) {
          return false;
        }
        await (database.delete(
          database.scripts,
        )..where((row) => row.id.equals(id))).go();
        return true;
      });
      if (!deleted) {
        if (mounted) showSettingsMessage(blocked);
        return;
      }

      await _clearEffect(id);
    } catch (_) {
      if (mounted) showSettingsMessage(failure);
    }
  }

  Future<void> _clearEffect(int id) async {
    final path = await appPath.getScriptPath(id.toString());
    await File(path).safeDelete();
  }

  bool _saving = false;

  Future<void> _handleEditorSave(
    BuildContext editor,
    String title,
    String content, {
    Script? script,
  }) async {
    if (_saving || !mounted || !editor.mounted) return;
    _saving = true;
    try {
      await _save(editor, title.trim(), content, script: script);
    } catch (_) {
      if (mounted) {
        showSettingsMessage(
          settingsText(
            context,
            '脚本保存失败，草稿已保留',
            'Save failed. Your draft is still open.',
          ),
        );
      }
    } finally {
      _saving = false;
    }
  }

  Future<void> _save(
    BuildContext editor,
    String title,
    String content, {
    Script? script,
  }) async {
    final appLocalizations = context.appLocalizations;
    Script newScript =
        (script?.copyWith(label: title) ?? Script.create(label: title));
    if (newScript.label.isEmpty) {
      final res = await globalState.showCommonDialog<String>(
        child: InputDialog(
          title: appLocalizations.save,
          value: '',
          hintText: appLocalizations.pleaseEnterScriptName,
          validator: (value) {
            if (value == null || value.isEmpty) {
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
      if (!mounted || !editor.mounted || res == null || res.trim().isEmpty) {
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
    if (!mounted) return;
    final original = await script?.content;
    final changed = script != null && original != content;
    if (!mounted || !editor.mounted) return;
    if (script != null && !changed && script.label == newScript.label) {
      Navigator.of(editor).pop();
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    // The script stream publishes after commit. Keep the editor open and
    // restore the old file if committing the metadata fails.
    var wroteFile = false;
    try {
      await database.transaction(() async {
        final saved = await database.scriptsDao
            .get(newScript.id)
            .getSingleOrNull();
        if (saved != script) throw StateError('Script changed during editing');
        if (script == null || changed) {
          wroteFile = true;
          newScript = await newScript.save(content);
        }
        await database
            .into(database.scripts)
            .insertOnConflictUpdate(newScript.toCompanion());
      });
    } catch (_) {
      if (wroteFile) {
        if (original == null) {
          await _clearEffect(newScript.id);
        } else {
          await newScript.save(original);
        }
      }
      rethrow;
    }
    if (!mounted) return;
    final active = container.read(currentProfileProvider);
    if (changed && active != null && active.scriptId == newScript.id) {
      if (widget.onScriptContentChanged != null) {
        widget.onScriptContentChanged!();
      } else {
        container
            .read(settingsApplyProvider.notifier)
            .savedEdit(active.id, () async {});
      }
    }
    if (editor.mounted && ModalRoute.of(editor)?.isCurrent == true) {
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
      message: TextSpan(text: appLocalizations.saveChanges),
    );
    if (res == true && mounted && editor.mounted) {
      await _handleEditorSave(editor, title, content, script: script);
    } else {
      return true;
    }
    return false;
  }

  void _handleToEditor([int? id]) async {
    final script = await ref.read(scriptProvider(id).future);
    final title = script?.label ?? '';
    final raw = (await script?.content) ?? scriptTemplate;
    if (!mounted) {
      return;
    }
    BaseNavigator.push(
      context,
      EditorPage(
        titleEditable: true,
        title: title,
        supportRemoteDownload: true,
        onSave: (context, title, content) {
          return _handleEditorSave(context, title, content, script: script);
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
    final id = widget.profileId;
    final profile = id == null ? null : ref.watch(profileProvider(id));
    final scripts = ref.watch(scriptsProvider).value ?? [];
    final boundId = profile?.scriptId;
    final boundScript = boundId == null
        ? null
        : scripts.where((script) => script.id == boundId).firstOrNull;
    final missingScript = profile != null && boundId != null && boundScript == null;
    final subtitle = id == null
        ? overwriteCopy(
            context,
            '可选 · 在附加规则前执行',
            'Optional · Runs before added rules',
          )
        : boundScript != null
        ? overwriteCopy(
            context,
            '当前绑定：${boundScript.label} · 先于附加规则执行',
            'Bound: ${boundScript.label} · Runs before added rules',
          )
        : missingScript
        ? overwriteCopy(
            context,
            '绑定的脚本不存在，请重新选择或解绑',
            'Bound script is missing. Reselect or unbind.',
          )
        : overwriteCopy(
            context,
            '未启用 · 可选，先于附加规则执行',
            'Off · Optional, runs before added rules',
          );
    final surge = SurgeTheme.of(context);
    final error = widget.scriptError;
    return SliverMainAxisGroup(
      slivers: [
        if (error != null && error.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: SurgeActionCard(
                variant: SurgeActionCardVariant.tonal,
                destructive: true,
                padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: SlIcon(
                        SurgeIcons.errorOutline,
                        size: 18,
                        color: surge.red,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        error,
                        style: context.typography.supporting.copyWith(
                          color: surge.red,
                        ),
                      ),
                    ),
                    if (widget.onDismissError != null)
                      IconButton(
                        tooltip: MaterialLocalizations.of(context)
                            .closeButtonTooltip,
                        onPressed: widget.onDismissError,
                        icon: SlIcon(
                          SurgeIcons.close,
                          size: 18,
                          color: surge.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: OverwriteLibraryHeader(
            icon: SurgeIcons.code,
            count: scripts.isEmpty ? 1 : scripts.length,
            label: overwriteCopy(context, '覆写脚本库', 'Override scripts'),
            subtitle: subtitle,
            actions: [
              if (profile != null && boundId != null)
                OverwriteTextButton(
                  label: overwriteCopy(context, '解绑', 'Unbind'),
                  onPressed: () {
                    ref.read(profilesProvider.notifier).updateProfile(
                      profile.id,
                      (state) =>
                          state.url == profile.url && state.scriptId == boundId
                          ? state.copyWith(scriptId: null)
                          : state,
                    );
                  },
                ),
              OverwriteIconButton(
                icon: SurgeIcons.add,
                onPressed: _handleToEditor,
              ),
            ],
          ),
        ),
        if (scripts.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverToBoxAdapter(
              child: AdvancedListRow(
                index: 1,
                count: 2,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Text(
                    overwriteCopy(
                      context,
                      '暂无脚本，点击右上角 + 新建',
                      'No scripts yet. Tap + to create one.',
                    ),
                    style: context.typography.supporting.copyWith(
                      color: surge.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.builder(
              itemCount: scripts.length,
              itemBuilder: (_, index) {
                final script = scripts[index];
                final bound = profile?.scriptId == script.id;
                return ScriptSummaryRow(
                  key: ValueKey(script.id),
                  script: script,
                  index: index,
                  count: scripts.length,
                  current: bound,
                  selected: bound,
                  onSelect: profile == null
                      ? null
                      : () {
                          ref.read(profilesProvider.notifier).updateProfile(
                            profile.id,
                            (state) {
                              if (state.url != profile.url ||
                                  state.scriptId != profile.scriptId) {
                                return state;
                              }
                              return state.copyWith(
                                scriptId: bound ? null : script.id,
                              );
                            },
                          );
                        },
                  onEdit: () => _handleToEditor(script.id),
                  onDelete: () => _handleDelScript(script.id),
                );
              },
            ),
          ),
      ],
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
    this.onDelete,
  });
  final Script script;
  final int index;
  final int count;
  final bool current;
  final bool selected;
  final VoidCallback? onSelect;
  final VoidCallback? onDelete;
  final VoidCallback onEdit;
  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final labels = context.appLocalizations;
    return AdvancedListRow(
      index: index + 1,
      count: count + 1,
      selected: selected,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              checked: onSelect == null ? null : selected,
              child: SurgePressable(
                scaleFeedback: false,
                onTap: onSelect ?? onEdit,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 0, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          script.label,
                          style: context.typography.toolTileTitle.copyWith(
                            color: surge.textPrimary,
                          ),
                        ),
                      ),
                      if (onSelect != null) ...[
                        const SizedBox(width: 6),
                        if (onDelete == null && current)
                          Text(labels.currentlyUsed),
                        if (selected)
                          SelectionCheck(color: surge.semantic.palette.check)
                        else
                          Text(
                            overwriteCopy(context, '绑定', 'Bind'),
                            style: context.typography.controlLabel.copyWith(
                              color: surge.selectionInk(surge.card),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          Tooltip(
            message: labels.edit,
            child: SurgePressable(
              semanticLabel: labels.edit,
              onTap: onEdit,
              child: SizedBox.square(
                dimension: 44,
                child: Center(
                  child: SlIcon(
                    SurgeIcons.edit,
                    size: 18,
                    color: surge.textSecondary,
                  ),
                ),
              ),
            ),
          ),
          if (onDelete != null)
            Tooltip(
              message: labels.delete,
              child: SurgePressable(
                semanticLabel: labels.delete,
                onTap: onDelete,
                child: SizedBox.square(
                  dimension: 44,
                  child: Center(
                    child: SlIcon(
                      SurgeIcons.delete,
                      size: 18,
                      color: surge.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
