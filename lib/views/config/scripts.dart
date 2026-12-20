import 'dart:io';

import 'package:fl_clash/widgets/sl_icon.dart';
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

class ScriptsView extends ConsumerStatefulWidget {
  const ScriptsView({super.key});

  @override
  ConsumerState<ScriptsView> createState() => _ScriptsViewState();
}

class _ScriptsViewState extends ConsumerState<ScriptsView> {
  final _key = utils.id;

  Future<void> _handleDelScript(int id) async {
    final appLocalizations = context.appLocalizations;
    final res = await globalState.showMessage(
      danger: true,
      confirmText: useR50 ? appLocalizations.delete : null,
      message: TextSpan(
        text: appLocalizations.deleteTip(appLocalizations.script),
      ),
    );
    if (res != true) {
      return;
    }
    ref.read(scriptsProvider.notifier).del(id);
    ref.read(itemProvider(_key).notifier).value = null;
    _clearEffect(id);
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
    final appLocalizations = context.appLocalizations;
    if (useR46) {
      if (scripts.isEmpty) {
        return AdvancedEmpty(
          symbol: ToolSymbol.code,
          label: appLocalizations.nullTip(appLocalizations.script),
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
        label: appLocalizations.nullTip(appLocalizations.script),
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
    BuildContext _,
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
      if (res == null || res.isEmpty) {
        return;
      }
      newScript = newScript.copyWith(label: res);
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
    if (!mounted) return;
    final saved = await globalState.safeRun<Script>(() => newScript.save(content));
    if (!mounted || saved == null) return;
    ref.read(scriptsProvider.notifier).put(saved);
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<bool> _handleEditorPop(
    BuildContext _,
    String title,
    String content,
    String raw, {
    Script? script,
  }) async {
    final appLocalizations = context.appLocalizations;
    if (content == raw && title == (script?.label ?? '')) {
      return true;
    }
    final res = await globalState.showMessage(
      message: TextSpan(text: appLocalizations.saveChanges),
      cancelText: Localizations.localeOf(context).languageCode == 'zh' ? '放弃修改' : 'Discard',
    );
    if (res == true && mounted) {
      await _handleEditorSave(context, title, content, script: script);
    } else {
      return res == false;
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
          _handleEditorSave(context, title, content, script: script);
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
