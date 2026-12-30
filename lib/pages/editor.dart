import 'dart:convert';

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/typography/config_typography.dart';
import 'package:fl_clash/views/config/yaml_studio_views.dart'
    show YamlPinchZoomSurface, YamlViewportBar;
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_management_toolbar.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:re_editor/re_editor.dart';
import 'package:re_highlight/languages/javascript.dart';
import 'package:re_highlight/languages/json.dart';
import 'package:re_highlight/languages/yaml.dart';
import 'package:re_highlight/styles/atom-one-dark.dart';
import 'package:re_highlight/styles/atom-one-light.dart';

part 'profile_preview_editor.dart';
part 'editor_search.dart';
part 'editor_menu.dart';

class EditorPage extends ConsumerStatefulWidget {
  final String title;
  final String? content;
  final List<Language> languages;
  final bool supportRemoteDownload;
  final bool titleEditable;
  final bool textActions;
  final bool profilePreview;
  final String? previewError;
  final VoidCallback? onPreviewRetry;
  final Function(BuildContext context, String title, String content)? onSave;
  final Future<bool> Function(
    BuildContext context,
    String title,
    String content,
  )?
  onPop;

  const EditorPage({
    super.key,

    required this.title,
    required this.content,
    this.titleEditable = false,
    this.textActions = false,
    this.profilePreview = false,
    this.previewError,

    this.onPreviewRetry,
    this.onSave,
    this.onPop,
    this.supportRemoteDownload = false,
    this.languages = const [Language.yaml],
  });

  @override
  ConsumerState<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends ConsumerState<EditorPage> {
  late CodeLineEditingController _controller;
  late CodeFindController _findController;
  late TextEditingController _titleController;
  late FocusNode _focusNode;
  late bool readOnly = false;
  bool _saving = false;
  bool _wordWrap = true;
  double _zoom = 1.0;
  late final SelectionToolbarController _toolbarController;

  void _setZoom(double next) {
    final clamped = clampYamlZoom(next);
    if ((clamped - _zoom).abs() >= 0.005) {
      setState(() => _zoom = clamped);
    }
  }

  @override
  void initState() {
    super.initState();
    readOnly = widget.onSave == null;
    _toolbarController = ContextMenuControllerImpl(readOnly);
    _focusNode = FocusNode();
    _controller = CodeLineEditingController.fromText(widget.content);
    _findController = CodeFindController(_controller);
    _titleController = TextEditingController(text: widget.title);
    _focusNode.onKeyEvent = ((_, event) {
      final keys = HardwareKeyboard.instance.logicalKeysPressed;
      final key = event.logicalKey;
      if (!keys.contains(key)) {
        return KeyEventResult.ignored;
      }
      if (key == LogicalKeyboardKey.arrowUp) {
        _controller.moveCursor(AxisDirection.up);
        return KeyEventResult.handled;
      } else if (key == LogicalKeyboardKey.arrowDown) {
        _controller.moveCursor(AxisDirection.down);
        return KeyEventResult.handled;
      } else if (key == LogicalKeyboardKey.arrowLeft) {
        _controller.selection.endIndex;
        _controller.moveCursor(AxisDirection.left);
        return KeyEventResult.handled;
      } else if (key == LogicalKeyboardKey.arrowRight) {
        _controller.moveCursor(AxisDirection.right);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    });
  }

  @override
  void didUpdateWidget(covariant oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final content = widget.content;
      if (content != null && oldWidget.content != content) {
        _controller.text = content;
        _controller.clearHistory();
      }
    });
  }

  @override
  void dispose() {
    _toolbarController.hide(context);
    _findController.dispose();
    _controller.dispose();
    _titleController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _handleSearch() {
    _findController.findMode();
  }

  Future<void> _handleImportFormFile() async {
    final res = await globalState.safeRun<String?>(() async {
      final file = await picker.pickerFile();
      if (file == null) {
        return null;
      }
      return utf8.decode(file.bytes?.toList() ?? []);
    }, title: context.appLocalizations.importFile, silence: false);
    if (!mounted || res == null) return;
    _controller.text = res;
  }

  Future<void> _handleImportFormUrl() async {
    final appLocalizations = context.appLocalizations;
    final url = await globalState.showCommonDialog<String>(
      child: InputDialog(
        title: appLocalizations.import,
        value: '',
        labelText: appLocalizations.url,
        validator: (value) {
          final trimmed = value?.trim();
          if (trimmed == null || trimmed.isEmpty) {
            return appLocalizations.emptyTip(appLocalizations.value);
          }
          if (!trimmed.isUrl) {
            return appLocalizations.urlTip(appLocalizations.value);
          }
          return null;
        },
      ),
    );
    final trimmedUrl = url?.trim();
    if (trimmedUrl == null || trimmedUrl.isEmpty) {
      return;
    }
    final res = await globalState.safeRun<String?>(() async {
      final response = await request.getTextResponseForUrl(trimmedUrl);
      return response.data ?? '';
    }, title: appLocalizations.importUrl, silence: false);
    if (!mounted || res == null) return;
    _controller.text = res;
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final isMobileView = ref.watch(isMobileViewProvider);
    final preview = widget.profilePreview && readOnly;
    final writing = !readOnly;
    final styled = preview || writing;
    final surge = SurgeTheme.of(context);
    final mono = preview
        ? context.typography.configCodeScaled(_zoom)
        : context.typography.technical;
    final codeEditor = CodeEditor(
      readOnly: readOnly || _saving,
      autofocus: false,
      showCursorWhenReadOnly: false,
      wordWrap: preview ? _wordWrap : false,
      findController: _findController,
      findBuilder: preview
          ? null
          : writing
          ? (context, controller, _) => _WriteFind(controller)
          : (context, controller, readOnly) => FindPanel(
              controller: controller,
              readOnly: readOnly,
              isMobileView: isMobileView,
            ),
      padding: styled
          ? const EdgeInsets.fromLTRB(0, 10, 10, 16)
          : const EdgeInsets.only(right: 16),
      autocompleteSymbols: true,
      focusNode: _focusNode,
      scrollbarBuilder: (context, child, details) {
        return CommonScrollBar(controller: details.controller, child: child);
      },
      toolbarController: _toolbarController,
      indicatorBuilder:
          (context, editingController, chunkController, notifier) {
            return Row(
              children: [
                DefaultCodeLineNumber(
                  controller: editingController,
                  notifier: notifier,
                  textStyle: styled
                      ? mono.copyWith(color: surge.textSecondary)
                      : null,
                  focusedTextStyle: styled
                      ? mono.copyWith(color: surge.textPrimary)
                      : null,
                ),
                DefaultCodeChunkIndicator(
                  width: 20,
                  controller: chunkController,
                  notifier: notifier,
                ),
              ],
            );
          },
      shortcutsActivatorsBuilder: const DefaultCodeShortcutsActivatorsBuilder(),
      controller: _controller,
      style: CodeEditorStyle(
        fontSize: mono.fontSize,
        fontFamily: mono.fontFamily,
        textColor: styled ? surge.textPrimary : null,
        backgroundColor: styled ? surge.card : null,
        chunkIndicatorColor: styled ? surge.textSecondary : null,
        highlightColor: styled ? surge.primary.withValues(alpha: .18) : null,
        codeTheme: CodeHighlightTheme(
          languages: {
            if (widget.languages.contains(Language.yaml))
              'yaml': CodeHighlightThemeMode(mode: langYaml),
            if (widget.languages.contains(Language.javaScript))
              'javascript': CodeHighlightThemeMode(mode: langJavascript),
            if (widget.languages.contains(Language.json))
              'json': CodeHighlightThemeMode(mode: langJson),
          },
          theme: styled ? _previewSyntax(context) : atomOneLightTheme,
        ),
      ),
    );
    if (preview) {
      return _ProfilePreviewEditor(
        title: widget.title,
        content: widget.content,
        error: widget.previewError,
        retry: widget.onPreviewRetry,
        controller: _findController,
        wordWrap: _wordWrap,
        zoom: _zoom,
        onToggleWrap: () => setState(() => _wordWrap = !_wordWrap),
        onZoomChanged: _setZoom,
        editor: YamlPinchZoomSurface(
          zoom: _zoom,
          onZoomChanged: _setZoom,
          child: codeEditor,
        ),
      );
    }
    return CommonPopScope(
      onPop: (context) async {
        if (widget.onPop == null) {
          return true;
        }
        final res = await widget.onPop!(
          context,
          _titleController.text,
          _controller.text,
        );
        if (res && context.mounted) {
          return true;
        }
        return false;
      },
      child: CommonScaffold(
        appBar: AppBar(
          backgroundColor: writing ? surge.background : null,
          titleSpacing: writing ? 4 : null,
          bottom: writing
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(1),
                  child: Divider(
                    height: 1,
                    thickness: surge.spacing.hairline,
                    color: surge.separator,
                  ),
                )
              : null,
          title: widget.textActions
              ? Text(widget.title, style: context.typography.appBarTitle)
              : TextField(
                  maxLength: 20,
                  enabled: widget.titleEditable,
                  controller: _titleController,
                  decoration: InputDecoration(
                    border: const NoInputBorder(),
                    counter: const SizedBox(),
                    hintText: appLocalizations.unnamed,
                  ),
                  style: writing
                      ? context.typography.appBarTitle.copyWith(
                          color: surge.textPrimary,
                        )
                      : context.textTheme.titleLarge,
                  autofocus: false,
                ),
          actions: [
            ValueListenableBuilder(
              valueListenable: _controller,
              builder: (_, _, _) {
                return ValueListenableBuilder(
                  valueListenable: _titleController,
                  builder: (_, _, _) {
                    final dirty =
                        !readOnly &&
                        (_controller.text != widget.content ||
                            _titleController.text != widget.title);
                    if (widget.textActions && !readOnly) {
                      Future<void> submit() async {
                        if (_saving) return;
                        setState(() => _saving = true);
                        try {
                          await widget.onSave!(
                            context,
                            widget.title,
                            _controller.text,
                          );
                        } finally {
                          if (mounted) setState(() => _saving = false);
                        }
                      }

                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton(
                            onPressed: _saving ? null : _handleSearch,
                            child: Text(settingsText(context, '查找', 'Find')),
                          ),
                          TextButton(
                            onPressed: dirty && !_saving ? submit : null,
                            child: Text(
                              _saving
                                  ? settingsText(context, '校验中', 'Validating')
                                  : appLocalizations.save,
                            ),
                          ),
                        ],
                      );
                    }
                    final save = SlAppBarIconAction(
                      icon: SurgeIcons.save,
                      tooltip: appLocalizations.save,
                      onPressed: dirty
                          ? () => widget.onSave!(
                              context,
                              _titleController.text,
                              _controller.text,
                            )
                          : null,
                    );
                    return SlAppBarActionsRenderer(
                      softOs: writing,
                      actions: [
                        if (writing)
                          SlAppBarActionGroup(
                            actions: [
                              SlAppBarIconAction(
                                icon: SurgeIcons.search,
                                tooltip: appLocalizations.search,
                                onPressed: _handleSearch,
                              ),
                              save,
                            ],
                          ),
                        SlAppBarOverflowAction(
                          tooltip: appLocalizations.more,
                          popup: CommonPopupMenu(
                            items: [
                              if (!writing)
                                PopupMenuItemData(
                                  icon: SurgeIcons.search,
                                  label: appLocalizations.search,
                                  onPressed: _handleSearch,
                                ),
                              PopupMenuItemData(
                                icon: SurgeIcons.undo,
                                label: appLocalizations.undo,
                                onPressed: _controller.canUndo
                                    ? _controller.undo
                                    : null,
                              ),
                              PopupMenuItemData(
                                icon: SurgeIcons.redo,
                                label: appLocalizations.redo,
                                onPressed: _controller.canRedo
                                    ? _controller.redo
                                    : null,
                              ),
                              if (widget.supportRemoteDownload && !readOnly)
                                PopupMenuItemData(
                                  icon: SurgeIcons.arrowDown,
                                  label: appLocalizations.externalFetch,
                                  subItems: [
                                    PopupMenuItemData(
                                      label: appLocalizations.importUrl,
                                      onPressed: _handleImportFormUrl,
                                    ),
                                    PopupMenuItemData(
                                      label: appLocalizations.importFile,
                                      onPressed: _handleImportFormFile,
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ],
        ),
        body: Stack(
          children: [
            codeEditor,
            FadeBox(
              child: widget.content == null
                  ? Container(
                      color: context.colorScheme.surface,
                      alignment: Alignment.center,
                      child: const SizedBox.square(
                        dimension: 200,
                        child: CommonCircleLoading(),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}
