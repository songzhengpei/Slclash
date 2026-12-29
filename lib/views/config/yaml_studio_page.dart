import 'package:fl_clash/common/javascript.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/settings/settings_apply_queue.dart';
import 'package:fl_clash/services/mihomo_config/yaml_diff.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/typography/config_typography.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:re_editor/re_editor.dart';

import 'config_dialogs.dart';
import 'yaml_override_actions.dart';
import 'yaml_studio_views.dart';

enum _Tab { diff, config, edit }

class YamlStudioPage extends ConsumerStatefulWidget {
  const YamlStudioPage({
    super.key,
    required this.profile,
    required this.scope,
    this.embedded = false,
    this.requireActiveProfile = true,
    this.onDirtyChanged,
  });
  final Profile profile;
  final String? scope;
  final bool embedded;
  final bool requireActiveProfile;
  final ValueChanged<bool>? onDirtyChanged;

  @override
  ConsumerState<YamlStudioPage> createState() => _YamlStudioPageState();
}

class _YamlStudioPageState extends ConsumerState<YamlStudioPage> {
  late final session = YamlStudioSession(
    ref,
    widget.profile,
    widget.scope,
    requireActiveProfile: widget.requireActiveProfile,
  );
  final draft = CodeLineEditingController();
  final dirty = ValueNotifier(false);
  _Tab tab = _Tab.diff;
  bool onlyChanges = true, original = false, saving = false, failed = false;
  bool wordWrap = true;
  double zoom = 1.0;
  String? loadError;
  StudioData? data;
  String saved = '';
  int generation = 0;
  String t(String zh, String en) => settingsText(context, zh, en);

  void _setZoom(double next) {
    final clamped = clampYamlZoom(next);
    if ((clamped - zoom).abs() >= 0.005) {
      setState(() => zoom = clamped);
    }
  }

  void _syncDirty() {
    final next = draft.text != saved;
    if (dirty.value != next) {
      dirty.value = next;
      widget.onDirtyChanged?.call(next);
    }
  }

  @override
  void initState() {
    super.initState();
    draft.addListener(_syncDirty);
    _load();
  }

  @override
  void dispose() {
    draft.dispose();
    dirty.dispose();
    super.dispose();
  }

  void _display(StudioData next, {bool preserveDraft = false}) {
    if (!preserveDraft) {
      if (draft.text != next.patch) draft.text = next.patch;
      draft.clearHistory();
    }
    saved = preserveDraft ? next.patch : draft.text;
    _syncDirty();
    setState(() {
      data = next;
      failed = false;
      loadError = null;
    });
  }

  Future<void> _load() async {
    final request = ++generation;
    if (failed) {
      setState(() {
        failed = false;
        loadError = null;
      });
    }
    try {
      final next = await session.load();
      if (!mounted || request != generation) return;
      _display(next, preserveDraft: draft.text != saved);
    } catch (error) {
      if (mounted && request == generation) {
        setState(() {
          failed = true;
          loadError = formatScriptError(error);
        });
      }
    }
  }

  Future<void> _save() async {
    if (saving || draft.text == saved) return;
    setState(() => saving = true);
    generation++;
    try {
      final result = await session.save(draft.text);
      if (!mounted) return;
      _display(result);
      // Don't replace the queue's immediate deferred message when stopped.
      if (!ref.exists(settingsApplyProvider) ||
          ref.read(settingsApplyProvider).phase == SettingsApplyPhase.pending) {
        showSettingsMessage(t('已保存至当前订阅', 'Saved to current profile'));
      }
    } on YamlStudioProblem catch (problem) {
      if (!mounted) return;
      await globalState.showCommonDialog<void>(
        context: context,
        child: Builder(
          builder: (dialog) => CommonDialog(
            title: t('覆写未保存', 'Override not saved'),
            actions: configDialogActions(dialog, confirm: t('继续编辑', 'Continue editing')),
            child: Text(problem.message),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  List<YamlLine> get rows => onlyChanges ? data!.diff.onlyChanges : data!.diff.lines;

  Future<void> _copy() async {
    final content = tab == _Tab.diff
        ? rows.map((line) => line.hidden == 0 ? '${line.sign} ${line.text}' : '… ${line.hidden} …').join('\n')
        : original
        ? data!.source
        : data!.effective;
    await Clipboard.setData(ClipboardData(text: content));
    if (mounted) showSettingsMessage(t('已复制', 'Copied'));
  }

  Widget _switch<T>(T value, Map<T, String> labels, ValueChanged<T> change, {double height = 50}) =>
      SurgeSegmentedControl<T>(
        value: value,
        height: height,
        items: [for (final e in labels.entries) SurgeSegmentedItem(value: e.key, label: e.value)],
        onChanged: (next) {
          if (saving || next == value) return;
          FocusScope.of(context).unfocus();
          setState(() => change(next));
        },
      );

  Widget _diff(StudioData current) {
    final surge = SurgeTheme.of(context);
    final diff = current.diff;
    final same = diff.added + diff.removed == 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 8,
            children: [
              Text(
                same
                    ? t('生效配置与订阅原文完全一致', 'The two configurations are identical')
                    : t(
                        '新增 ${diff.added} 行 · 移除 ${diff.removed} 行',
                        '+${diff.added} added · −${diff.removed} removed',
                      ),
                style: context.typography.supporting.copyWith(color: surge.textSecondary),
              ),
              SizedBox(
                // Space for both four-character labels at the chosen text scale.
                width: 62 + 8 * MediaQuery.textScalerOf(context).scale(14),
                child: _switch(
                  onlyChanges,
                  {true: t('仅看差异', 'Changes'), false: t('完整对比', 'Full diff')},
                  (value) => onlyChanges = value,
                  height: 40,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ColoredBox(
            color: surge.card,
            child: rows.isEmpty
                ? const SizedBox.expand()
                : YamlDiffView(
                    rows,
                    wordWrap: wordWrap,
                    zoom: zoom,
                    onZoomChanged: _setZoom,
                  ),
          ),
        ),
      ],
    );
  }

  Widget _config(StudioData current) {
    final text = original ? current.source : current.effective;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _switch(
            original,
            {false: t('最终生效', 'Effective'), true: t('订阅原文', 'Source')},
            (value) => original = value,
            height: 44,
          ),
        ),
        Expanded(
          child: YamlCodePane(
            key: ValueKey((original, text)),
            text: text,
            wordWrap: wordWrap,
            zoom: zoom,
            onZoomChanged: _setZoom,
          ),
        ),
      ],
    );
  }

  Widget _edit() {
    final surge = SurgeTheme.of(context);
    final count = session.snapshot?.profiles[session.scope]?.fields.length ?? 0;
    final guide = t(
      '这里只需补充界面未覆盖的 Mihomo 高级字段。各设置页的修改已自动生效，可在「差异对比」查看。',
      'Add other Mihomo fields here. Settings changes apply automatically and appear in Diff.',
    );
    return LayoutBuilder(
      builder: (context, box) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: box.maxHeight * .46),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Text(guide, style: context.typography.supporting.copyWith(color: surge.textSecondary)),
                  if (count > 0)
                    Text(
                      t('当前已通过界面修改 $count 项', '$count settings edited in this profile'),
                      style: context.typography.controlLabel.copyWith(color: surge.textPrimary),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: YamlCodePane(
              draft: draft,
              saving: saving,
              wordWrap: wordWrap,
              zoom: zoom,
              onZoomChanged: _setZoom,
              hint: t(
                '# 示例：补充额外字段\n# profile:\n#   store-fake-ip: true',
                '# Example\n# profile:\n#   store-fake-ip: true',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionButton({required bool ready}) {
    if (!ready) return const SizedBox.shrink();
    if (tab == _Tab.edit) {
      return ValueListenableBuilder(
        valueListenable: dirty,
        builder: (_, value, _) => TextButton(
          onPressed: saving || !value ? null : _save,
          child: Text(saving ? t('保存中', 'Saving') : t('保存', 'Save')),
        ),
      );
    }
    return TextButton(
      onPressed: tab == _Tab.diff && rows.isEmpty ? null : _copy,
      child: Text(t('复制', 'Copy')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = data;
    final surge = SurgeTheme.of(context);
    final active = widget.requireActiveProfile
        ? ref.watch(currentProfileProvider) == widget.profile
        : ref.watch(profileProvider(widget.profile.id)) == widget.profile;
    ref.listen(configOverridesProvider, (_, next) {
      if (!saving && !dirty.value && session.snapshot != null && next != session.snapshot) _load();
    });
    final ready = active && !failed && current != null;
    final content = !active
        ? Center(child: Text(t('订阅已切换，请返回重新打开', 'Profile changed. Reopen this page.')))
        : failed
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  if (loadError != null)
                    Text(
                      loadError!,
                      textAlign: TextAlign.center,
                      style: context.typography.supporting.copyWith(color: surge.red),
                    ),
                  TextButton(
                    onPressed: _load,
                    child: Text(t('无法读取配置，点此重试', 'Unable to read configuration. Retry')),
                  ),
                ],
              ),
            ),
          )
        : current == null
        ? const LinearProgressIndicator()
        : Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  widget.embedded ? 10 : 8,
                  16,
                  widget.embedded ? 4 : 12,
                ),
                child: _switch(tab, {
                  _Tab.diff: t('差异对比', 'Diff'),
                  _Tab.config: t('生效配置', 'Config'),
                  _Tab.edit: t('高级覆写', 'Overrides'),
                }, (value) => tab = value),
              ),
              if (ready)
                YamlViewportBar(
                  wordWrap: wordWrap,
                  zoom: zoom,
                  onToggleWrap: () => setState(() => wordWrap = !wordWrap),
                  onZoomOut: zoom <= minYamlZoom + 0.01
                      ? null
                      : () => _setZoom(zoom - 0.15),
                  onZoomIn: zoom >= maxYamlZoom - 0.01
                      ? null
                      : () => _setZoom(zoom + 0.15),
                  onResetZoom: () => _setZoom(1.0),
                  trailing: widget.embedded ? _actionButton(ready: ready) : null,
                ),
              Expanded(
                child: switch (tab) {
                  _Tab.diff => _diff(current),
                  _Tab.config => _config(current),
                  _Tab.edit => _edit(),
                },
              ),
            ],
          );
    if (widget.embedded) return content;
    return CommonPopScope(
      onPop: (context) async {
        if (saving) return false;
        return draft.text == saved ||
            await confirmOverrideAction(
              context,
              t('放弃修改', 'Discard changes'),
              t('覆写 YAML 尚未保存，要放弃这次修改吗？', 'Discard unsaved YAML changes?'),
            );
      },
      child: CommonScaffold(
        backgroundColor: surge.background,
        appBar: AppBar(
          centerTitle: false,
          titleSpacing: 4,
          leading: SlAppBarIconButton(
            icon: SurgeIcons.back,
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: () => Navigator.maybePop(context),
          ),
          title: Text(t('配置 YAML', 'Config YAML'), style: context.typography.appBarTitle),
          actions: [
            if (ready) _actionButton(ready: ready),
            const SizedBox(width: 6),
          ],
        ),
        body: content,
      ),
    );
  }
}
