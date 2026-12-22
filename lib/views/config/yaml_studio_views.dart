import 'dart:math';

import 'package:fl_clash/pages/editor.dart' show ContextMenuControllerImpl;
import 'package:fl_clash/services/mihomo_config/yaml_diff.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:re_editor/re_editor.dart';
import 'package:re_highlight/languages/yaml.dart';
import 'package:re_highlight/styles/atom-one-dark.dart';
import 'package:re_highlight/styles/atom-one-light.dart';

class YamlDiffView extends StatelessWidget {
  const YamlDiffView(this.lines, {super.key});
  final List<YamlLine> lines;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final mono = context.typography.technical.copyWith(fontFamily: 'monospace', height: 1.55);
    final em = MediaQuery.textScalerOf(context).scale(mono.fontSize!);
    final maxLine = lines.fold<int>(0, (n, r) => max(n, max(r.before ?? 0, r.after ?? 0)));
    final digits = max(2, maxLine.toString().length);
    final column = em * (digits * .67 + .7);
    final longest = lines.fold<int>(0, (width, line) => max(width, line.text.length));
    final gutter = column * 2 + em * 2.3;
    return LayoutBuilder(
      builder: (context, box) {
        final width = max(box.maxWidth, gutter + em * longest + 16);
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: width,
            child: ListView.builder(
              key: ValueKey(lines),
              padding: const EdgeInsets.only(top: 8, bottom: 28),
              itemCount: lines.length,
              itemBuilder: (context, i) {
                final line = lines[i];
                if (line.hidden > 0) {
                  return Container(
                    padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 16),
                    color: surge.fill,
                    child: Text(
                      settingsText(context, '…  已折叠 ${line.hidden} 行', '…  ${line.hidden} lines folded'),
                      style: context.typography.supporting.copyWith(color: surge.textSecondary),
                    ),
                  );
                }
                final accent = switch (line.change) {
                  YamlChange.added => surge.green,
                  YamlChange.removed => surge.red,
                  _ => null,
                };
                Widget number(int? value) => SizedBox(
                  width: column,
                  child: Text(
                    value?.toString() ?? '',
                    textAlign: TextAlign.end,
                    style: mono.copyWith(color: surge.textSecondary),
                  ),
                );
                return ColoredBox(
                  color:
                      accent?.withValues(
                        alpha: Theme.of(context).brightness == Brightness.dark ? .21 : .12,
                      ) ??
                      Colors.transparent,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        number(line.before),
                        number(line.after),
                        SizedBox(
                          width: em * 2.3,
                          child: Text(
                            line.sign,
                            textAlign: TextAlign.center,
                            style: mono.copyWith(
                              color: accent == null ? null : Color.lerp(accent, surge.textPrimary, .35),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            line.text,
                            softWrap: false,
                            maxLines: 1,
                            style: mono.copyWith(color: surge.textPrimary),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class YamlCodePane extends StatefulWidget {
  const YamlCodePane({super.key, this.text, this.draft, this.saving = false, this.hint});
  final String? text, hint;
  final CodeLineEditingController? draft;
  final bool saving;
  @override
  State<YamlCodePane> createState() => _YamlCodePaneState();
}

class _YamlCodePaneState extends State<YamlCodePane> {
  late final controller = widget.draft ?? CodeLineEditingController.fromText(widget.text);
  late final search = CodeFindController(controller);
  late final menu = ContextMenuControllerImpl(widget.draft == null);

  @override
  void dispose() {
    menu.hide(context);
    search.dispose();
    if (widget.draft == null) controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final mono = context.typography.technical.copyWith(fontFamily: 'monospace');
    final dark = Theme.of(context).brightness == Brightness.dark;
    final palette = dark ? atomOneDarkTheme : atomOneLightTheme;
    final editor = CodeEditor(
      controller: controller,
      readOnly: widget.draft == null || widget.saving,
      showCursorWhenReadOnly: false,
      autofocus: false,
      wordWrap: false,
      padding: const EdgeInsets.fromLTRB(8, 12, 12, 24),
      hint: widget.hint,
      toolbarController: menu,
      findController: search,
      indicatorBuilder: (context, editing, chunk, notifier) => DefaultCodeLineNumber(
        controller: editing,
        notifier: notifier,
        textStyle: mono.copyWith(color: surge.textSecondary),
        focusedTextStyle: mono.copyWith(color: surge.textPrimary),
      ),
      style: CodeEditorStyle(
        fontFamily: mono.fontFamily,
        fontFamilyFallback: [
          if (context.typography.rowTitle.fontFamily case final String family) family,
          'sans-serif',
        ],
        fontSize: mono.fontSize,
        textColor: surge.textPrimary,
        backgroundColor: surge.card,
        hintTextColor: surge.textSecondary,
        highlightColor: surge.primary.withValues(alpha: .18),
        codeTheme: CodeHighlightTheme(
          languages: {'yaml': CodeHighlightThemeMode(mode: langYaml)},
          theme: {
            ...palette,
            'root': TextStyle(color: surge.textPrimary),
            'comment': TextStyle(color: surge.textSecondary),
          },
        ),
      ),
    );
    if (widget.draft != null) return editor;
    final label = MaterialLocalizations.of(context).searchFieldLabel;
    return Column(
      children: [
        ValueListenableBuilder(
          valueListenable: search,
          builder: (context, value, _) {
            final result = value?.result;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  if (value == null)
                    Expanded(
                      child: TextButton.icon(
                        onPressed: search.findMode,
                        icon: const SlIcon(SurgeIcons.search, size: 18),
                        label: Text(label),
                      ),
                    )
                  else ...[
                    Expanded(
                      child: TextField(
                        autofocus: true,
                        controller: search.findInputController,
                        focusNode: search.findInputFocusNode,
                        decoration: InputDecoration(hintText: label, isDense: true, border: InputBorder.none),
                        onSubmitted: (_) {
                          if (result != null) search.nextMatch();
                        },
                      ),
                    ),
                    Text(
                      result == null ? '0/0' : '${result.index + 1}/${result.matches.length}',
                      style: context.typography.supporting,
                    ),
                    IconButton(
                      onPressed: result == null ? null : search.previousMatch,
                      icon: const SlIcon(SurgeIcons.arrowUp, size: 18),
                    ),
                    IconButton(
                      onPressed: result == null ? null : search.nextMatch,
                      icon: const SlIcon(SurgeIcons.arrowDown, size: 18),
                    ),
                    IconButton(
                      onPressed: search.close,
                      tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                      icon: const SlIcon(SurgeIcons.close, size: 18),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
        Expanded(child: editor),
      ],
    );
  }
}
