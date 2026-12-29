import 'dart:math';

import 'package:fl_clash/pages/editor.dart' show ContextMenuControllerImpl;
import 'package:fl_clash/services/mihomo_config/yaml_diff.dart';
import 'package:fl_clash/theme/typography/config_typography.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:re_editor/re_editor.dart';
import 'package:re_highlight/languages/yaml.dart';
import 'package:re_highlight/styles/atom-one-dark.dart';
import 'package:re_highlight/styles/atom-one-light.dart';

/// Tracks two-finger pinch gestures without interfering with single-finger
/// scrolling or text selection inside editors and diff lists.
class YamlPinchZoomSurface extends StatefulWidget {
  const YamlPinchZoomSurface({
    super.key,
    required this.zoom,
    required this.onZoomChanged,
    required this.child,
  });

  final double zoom;
  final ValueChanged<double>? onZoomChanged;
  final Widget child;

  @override
  State<YamlPinchZoomSurface> createState() => _YamlPinchZoomSurfaceState();
}

class _YamlPinchZoomSurfaceState extends State<YamlPinchZoomSurface> {
  final _pointers = <int, Offset>{};
  double? _startDistance;
  double _startZoom = 1.0;

  double? _span() {
    if (_pointers.length < 2) return null;
    final iter = _pointers.values.iterator;
    iter.moveNext();
    final a = iter.current;
    iter.moveNext();
    final b = iter.current;
    return (a - b).distance;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onZoomChanged == null) return widget.child;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        _pointers[event.pointer] = event.position;
        if (_pointers.length == 2) {
          _startDistance = _span();
          _startZoom = widget.zoom;
        }
      },
      onPointerMove: (event) {
        if (!_pointers.containsKey(event.pointer)) return;
        _pointers[event.pointer] = event.position;
        if (_pointers.length == 2 &&
            _startDistance != null &&
            _startDistance! > 12) {
          final current = _span();
          if (current == null) return;
          final next = clampYamlZoom(_startZoom * (current / _startDistance!));
          if ((next - widget.zoom).abs() >= 0.02) {
            widget.onZoomChanged!(next);
          }
        }
      },
      onPointerUp: (event) {
        _pointers.remove(event.pointer);
        if (_pointers.length < 2) _startDistance = null;
      },
      onPointerCancel: (event) {
        _pointers.remove(event.pointer);
        if (_pointers.length < 2) _startDistance = null;
      },
      child: widget.child,
    );
  }
}

class YamlViewportBar extends StatelessWidget {
  const YamlViewportBar({
    super.key,
    required this.wordWrap,
    required this.zoom,
    required this.onToggleWrap,
    required this.onZoomOut,
    required this.onZoomIn,
    required this.onResetZoom,
    this.trailing,
  });

  final bool wordWrap;
  final double zoom;
  final VoidCallback onToggleWrap;
  final VoidCallback? onZoomOut;
  final VoidCallback? onZoomIn;
  final VoidCallback onResetZoom;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final pct = '${(zoom * 100).round()}%';
    Widget chip({
      required String label,
      required VoidCallback? onTap,
      bool active = false,
      String? tooltip,
    }) {
      final enabled = onTap != null;
      final bg = active ? surge.selectedFill : surge.fill;
      final fg = !enabled
          ? surge.textSecondary.withValues(alpha: .42)
          : active
          ? surge.selectionInk(bg)
          : surge.textPrimary;
      final button = InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 32, minWidth: 32),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: context.typography.badgeLabel.copyWith(color: fg),
          ),
        ),
      );
      return tooltip == null ? button : Tooltip(message: tooltip, child: button);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 10, 6),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 6,
                children: [
                  chip(
                    label: settingsText(context, '自动换行', 'Wrap'),
                    active: wordWrap,
                    onTap: onToggleWrap,
                  ),
                  chip(
                    label: 'A−',
                    tooltip: settingsText(context, '缩小字号', 'Zoom out'),
                    onTap: onZoomOut,
                  ),
                  chip(
                    label: pct,
                    tooltip: settingsText(context, '恢复默认字号', 'Reset zoom'),
                    active: (zoom - 1.0).abs() > 0.01,
                    onTap: onResetZoom,
                  ),
                  chip(
                    label: 'A+',
                    tooltip: settingsText(context, '放大字号', 'Zoom in'),
                    onTap: onZoomIn,
                  ),
                ],
              ),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 6), trailing!],
        ],
      ),
    );
  }
}

class YamlDiffView extends StatelessWidget {
  const YamlDiffView(
    this.lines, {
    super.key,
    this.wordWrap = true,
    this.zoom = 1.0,
    this.onZoomChanged,
  });
  final List<YamlLine> lines;
  final bool wordWrap;
  final double zoom;
  final ValueChanged<double>? onZoomChanged;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final mono = context.typography.yamlBlockScaled(zoom);
    final marker = context.typography.diffMarkerScaled(zoom);
    final em = MediaQuery.textScalerOf(context).scale(mono.fontSize!);
    final maxLine = lines.fold<int>(
      0,
      (n, r) => max(n, max(r.before ?? 0, r.after ?? 0)),
    );
    final digits = max(2, maxLine.toString().length);
    final column = em * (digits * .67 + .7);
    final longest = lines.fold<int>(
      0,
      (width, line) => max(width, line.text.length),
    );
    final gutter = column * 2 + em * 2.3;

    Widget buildList() => ListView.builder(
      key: ValueKey((lines, wordWrap)),
      padding: const EdgeInsets.only(top: 8, bottom: 28),
      itemCount: lines.length,
      itemBuilder: (context, i) {
        final line = lines[i];
        if (line.hidden > 0) {
          return Container(
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 16),
            color: surge.fill,
            child: Text(
              settingsText(
                context,
                '…  已折叠 ${line.hidden} 行',
                '…  ${line.hidden} lines folded',
              ),
              style: context.typography.supporting.copyWith(
                color: surge.textSecondary,
              ),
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
                alpha: Theme.of(context).brightness == Brightness.dark
                    ? .21
                    : .12,
              ) ??
              Colors.transparent,
          child: Padding(
            padding: EdgeInsets.fromLTRB(0, 3, wordWrap ? 12 : 0, 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                number(line.before),
                number(line.after),
                SizedBox(
                  width: em * 2.3,
                  child: Text(
                    line.sign,
                    textAlign: TextAlign.center,
                    style: marker.copyWith(
                      color: accent == null
                          ? null
                          : Color.lerp(accent, surge.textPrimary, .35),
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    line.text,
                    softWrap: wordWrap,
                    maxLines: wordWrap ? null : 1,
                    style: mono.copyWith(color: surge.textPrimary),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    final body = wordWrap
        ? buildList()
        : LayoutBuilder(
            builder: (context, box) {
              final width = max(box.maxWidth, gutter + em * longest + 16);
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(width: width, child: buildList()),
              );
            },
          );
    return YamlPinchZoomSurface(
      zoom: zoom,
      onZoomChanged: onZoomChanged,
      child: body,
    );
  }
}

class YamlCodePane extends StatefulWidget {
  const YamlCodePane({
    super.key,
    this.text,
    this.draft,
    this.saving = false,
    this.hint,
    this.wordWrap = true,
    this.zoom = 1.0,
    this.onZoomChanged,
  });
  final String? text, hint;
  final CodeLineEditingController? draft;
  final bool saving;
  final bool wordWrap;
  final double zoom;
  final ValueChanged<double>? onZoomChanged;
  @override
  State<YamlCodePane> createState() => _YamlCodePaneState();
}

class _YamlCodePaneState extends State<YamlCodePane> {
  late final controller =
      widget.draft ?? CodeLineEditingController.fromText(widget.text);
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
    final mono = context.typography.configCodeScaled(widget.zoom);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final palette = dark ? atomOneDarkTheme : atomOneLightTheme;
    final editor = YamlPinchZoomSurface(
      zoom: widget.zoom,
      onZoomChanged: widget.onZoomChanged,
      child: CodeEditor(
        controller: controller,
        readOnly: widget.draft == null || widget.saving,
        showCursorWhenReadOnly: false,
        autofocus: false,
        wordWrap: widget.wordWrap,
        padding: const EdgeInsets.fromLTRB(8, 12, 12, 24),
        hint: widget.hint,
        toolbarController: menu,
        findController: search,
        indicatorBuilder: (context, editing, chunk, notifier) =>
            DefaultCodeLineNumber(
              controller: editing,
              notifier: notifier,
              textStyle: mono.copyWith(color: surge.textSecondary),
              focusedTextStyle: mono.copyWith(color: surge.textPrimary),
            ),
        style: context.typography.yamlEditorStyle(
          surge,
          CodeHighlightTheme(
            languages: {'yaml': CodeHighlightThemeMode(mode: langYaml)},
            theme: {
              ...palette,
              'root': TextStyle(color: surge.textPrimary),
              'comment': TextStyle(color: surge.textSecondary),
            },
          ),
          scale: widget.zoom,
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
