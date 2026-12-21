import 'dart:convert';

import 'package:fl_clash/common/ui_renewal.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/editor_renewal.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_management_toolbar.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart' show settingsText;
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

typedef EditingValueChangeBuilder = Widget Function(CodeLineEditingValue value);
typedef TextEditingValueChangeBuilder = Widget Function(TextEditingValue value);

class EditorPage extends ConsumerStatefulWidget {
  final bool renewal;
  final String title;
  final String? content;
  final List<Language> languages;
  final bool supportRemoteDownload;
  final bool titleEditable;
  final bool profilePreview;
  final bool previewStatusRenewal;
  final VoidCallback? onPreviewRetry;
  final Widget? previewHeader;
  final Future<String> Function(String)? validateProfile;
  final Function(BuildContext context, String title, String content)? onSave;
  final Future<bool> Function(
    BuildContext context,
    String title,
    String content,
  )?
  onPop;

  const EditorPage({
    super.key,
    this.renewal = useR48,
    required this.title,
    required this.content,
    this.titleEditable = false,
    this.profilePreview = false,
    this.previewStatusRenewal = useR54,
    this.onPreviewRetry,
    this.previewHeader,
    this.validateProfile,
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
  bool _validatingProfile = false;
  late bool readOnly = false;
  late final SelectionToolbarController _toolbarController;

  Future<void> _saveProfile() async {
    if (_validatingProfile) return;
    final data = _controller.text;
    _validatingProfile = true;
    var valid = false;
    try {
      valid = (await widget.validateProfile!(data)).isEmpty;
    } catch (_) {
      // Core errors may contain source lines and credentials.
    } finally {
      _validatingProfile = false;
    }
    if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
    final changed = _controller.text != data;
    if (!changed && valid) {
      Navigator.of(context).pop(data);
      return;
    }
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    await globalState.showMessage(
      context: context,
      cancelable: false,
      message: TextSpan(
        text: changed
            ? (zh
                  ? '校验期间内容已变更，请再次保存'
                  : 'The profile changed during validation. Save again.')
            : (zh
                  ? '配置校验失败，请检查 YAML 格式和引用后重试'
                  : 'Validation failed. Check the YAML syntax and references.'),
      ),
    );
  }

  Future<bool> _leaveProfile() async {
    if (_validatingProfile) return false;
    final content = _controller.text;
    if (content == widget.content) return true;
    final res = await globalState.showMessage(
      context: context,
      title: widget.title,
      cancelText: Localizations.localeOf(context).languageCode == 'zh'
          ? '放弃修改'
          : 'Discard',
      confirmText: context.appLocalizations.save,
      message: TextSpan(
        text: settingsText(
          context,
          '保存配置修改？',
          'Save changes to this configuration?',
        ),
      ),
    );
    if (!mounted || _controller.text != content) return false;
    if (res == true) await _saveProfile();
    return res == false;
  }

  @override
  void initState() {
    super.initState();
    readOnly = widget.onSave == null && widget.validateProfile == null;
    _toolbarController = ContextMenuControllerImpl(readOnly);
    _focusNode = FocusNode();
    _controller = CodeLineEditingController.fromText(widget.content);
    _findController = CodeFindController(_controller);
    _titleController = TextEditingController(text: widget.title);
    if (system.isDesktop) {
      return;
    }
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

  int _importRequest = 0;

  Future<void> _importDraft(Future<String?> Function() load) async {
    final request = ++_importRequest;
    final original = _controller.text;
    try {
      final text = await load();
      if (!mounted || request != _importRequest || text == null) return;
      if (text.isEmpty || _controller.text != original) {
        throw const FormatException();
      }
      _controller.text = text;
    } catch (_) {
      if (!mounted || request != _importRequest) return;
      globalState.showNotifier(
        Localizations.localeOf(context).languageCode == 'zh'
            ? '导入未完成，已保留当前内容'
            : 'Import failed. The current text was kept.',
      );
    }
  }

  Future<void> _handleImportFormFile() => _importDraft(() async {
    final file = await picker.pickerFile();
    if (file == null) return null;
    return utf8.decode(file.bytes ?? const []);
  });

  Future<void> _handleImportFormUrl() async {
    final appLocalizations = context.appLocalizations;
    final url = await globalState.showCommonDialog(
      child: InputDialog(
        title: settingsText(context, '导入并替换内容', 'Import and replace text'),
        value: '',
        labelText: appLocalizations.url,
        validator: (value) {
          if (value == null || value.isEmpty) {
            return settingsText(context, '请输入网址', 'Enter a URL');
          }
          if (!value.isUrl) {
            return settingsText(context, '请输入有效网址', 'Enter a valid URL');
          }
          return null;
        },
      ),
    );
    if (url == null || !mounted) return;
    await _importDraft(
      () async => (await request.getTextResponseForUrl(url)).data,
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final isMobileView = ref.watch(isMobileViewProvider);
    final preview = widget.profilePreview && readOnly;
    final writing = widget.renewal && !readOnly;
    final styled = preview || writing;
    final surge = SurgeTheme.of(context);
    final mono = context.typography.technical;
    final codeEditor = CodeEditor(
      readOnly: readOnly,
      autofocus: false,
      showCursorWhenReadOnly: false,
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
        retry: widget.onPreviewRetry,
        header: widget.previewHeader,
        statusRenewal: widget.previewStatusRenewal,
        controller: _findController,
        editor: codeEditor,
      );
    }
    return CommonPopScope(
      onPop: (context) async {
        if (_findController.value != null) {
          _findController.findInputFocusNode.unfocus();
          _findController.replaceInputFocusNode.unfocus();
          _findController.close();
          return false;
        }
        if (widget.validateProfile != null) return _leaveProfile();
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
          title: TextField(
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
                    final save = SlAppBarIconAction(
                      icon: SurgeIcons.save,
                      tooltip: appLocalizations.save,
                      onPressed: !dirty
                          ? null
                          : widget.validateProfile != null
                          ? _saveProfile
                          : () => widget.onSave!(
                              context,
                              _titleController.text,
                              _controller.text,
                            ),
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
                          )
                        else if (!readOnly)
                          save,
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
                                  label: settingsText(
                                    context,
                                    '导入并替换内容',
                                    'Import and replace text',
                                  ),
                                  subItems: [
                                    PopupMenuItemData(
                                      label: settingsText(
                                        context,
                                        '从网址导入',
                                        'Import from URL',
                                      ),
                                      onPressed: _handleImportFormUrl,
                                    ),
                                    PopupMenuItemData(
                                      label: settingsText(
                                        context,
                                        '从文件导入',
                                        'Import from file',
                                      ),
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

class _WriteFind extends StatelessWidget implements PreferredSizeWidget {
  const _WriteFind(this.controller);
  final CodeFindController controller;
  @override
  Size get preferredSize => Size.fromHeight(
    controller.value == null
        ? 0
        : controller.value!.replaceMode
        ? 144
        : 96,
  );

  @override
  Widget build(BuildContext context) {
    final value = controller.value;
    if (value == null) return const SizedBox.shrink();
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final surge = SurgeTheme.of(context);
    final result = value.result;
    Widget field(bool replace) => Expanded(
      child: TextField(
        controller: replace
            ? controller.replaceInputController
            : controller.findInputController,
        focusNode: replace
            ? controller.replaceInputFocusNode
            : controller.findInputFocusNode,
        style: context.typography.itemLabel,
        decoration: InputDecoration(
          isDense: true,
          border: InputBorder.none,
          hintText: replace
              ? (zh ? '替换为' : 'Replace with')
              : context.appLocalizations.search,
        ),
        onSubmitted: (_) {
          if (result != null) controller.nextMatch();
          controller.findInputFocusNode.requestFocus();
        },
      ),
    );
    Widget button(
      IconData icon,
      String label,
      VoidCallback? action, {
      bool active = false,
    }) => IconButton(
      tooltip: label,
      icon: SlIcon(icon, size: 20),
      onPressed: action,
      style: IconButton.styleFrom(
        backgroundColor: active ? surge.selectedFill : null,
      ),
    );
    return Material(
      color: surge.background,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 48,
              child: Row(
                children: [
                  field(false),
                  button(
                    SurgeIcons.textFields,
                    zh ? '区分大小写' : 'Match case',
                    controller.toggleCaseSensitive,
                    active: value.option.caseSensitive,
                  ),
                  button(
                    SurgeIcons.dataObject,
                    zh ? '正则表达式' : 'Regular expression',
                    controller.toggleRegex,
                    active: value.option.regex,
                  ),
                  button(
                    SurgeIcons.close,
                    MaterialLocalizations.of(context).closeButtonTooltip,
                    controller.close,
                  ),
                ],
              ),
            ),
            if (value.replaceMode)
              SizedBox(
                height: 48,
                child: Row(
                  children: [
                    field(true),
                    button(
                      SurgeIcons.findReplace,
                      zh ? '替换当前' : 'Replace',
                      result == null ? null : controller.replaceMatch,
                    ),
                    button(
                      SurgeIcons.libraryOutline,
                      zh ? '全部替换' : 'Replace all',
                      result == null ? null : controller.replaceAllMatches,
                    ),
                  ],
                ),
              ),
            SizedBox(
              height: 48,
              child: Row(
                children: [
                  button(
                    value.replaceMode
                        ? SurgeIcons.expandLess
                        : SurgeIcons.expandMore,
                    value.replaceMode
                        ? (zh ? '收起替换' : 'Hide replace')
                        : (zh ? '展开替换' : 'Show replace'),
                    controller.toggleMode,
                  ),
                  Expanded(
                    child: Text(
                      result == null
                          ? (controller.findInputController.text.isEmpty
                                ? ''
                                : settingsText(context, '无匹配', 'No matches'))
                          : '${result.index + 1}/${result.matches.length}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.typography.supporting.copyWith(
                        color: surge.textSecondary,
                      ),
                    ),
                  ),
                  button(
                    SurgeIcons.arrowUp,
                    zh ? '上一个' : 'Previous',
                    result == null ? null : controller.previousMatch,
                  ),
                  button(
                    SurgeIcons.arrowDown,
                    zh ? '下一个' : 'Next',
                    result == null ? null : controller.nextMatch,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const double _kDefaultFindPanelHeight = 52;

class FindPanel extends StatelessWidget implements PreferredSizeWidget {
  final CodeFindController controller;
  final bool readOnly;
  final bool isMobileView;
  final double height;

  const FindPanel({
    super.key,
    required this.controller,
    required this.readOnly,
    required this.isMobileView,
  }) : height =
           (isMobileView
               ? _kDefaultFindPanelHeight * 2
               : _kDefaultFindPanelHeight) +
           8;

  @override
  Size get preferredSize =>
      Size(double.infinity, controller.value == null ? 0 : height);

  @override
  Widget build(BuildContext context) {
    if (controller.value == null) {
      return const SizedBox(width: 0, height: 0);
    }
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      margin: const EdgeInsets.only(bottom: 8),
      color: context.colorScheme.surface,
      alignment: Alignment.centerLeft,
      height: height,
      child: _buildFindInputView(context),
    );
  }

  Widget _buildFindInputView(BuildContext context) {
    final CodeFindValue value = controller.value!;
    final String result;
    if (value.result == null) {
      result = controller.findInputController.text.isEmpty
          ? ''
          : settingsText(context, '无匹配', 'No matches');
    } else {
      result = '${value.result!.index + 1}/${value.result!.matches.length}';
    }
    final bar = CommonMinIconButtonTheme(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (!isMobileView) ...[
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: _buildFindInput(context, value),
            ),
            const SizedBox(width: 12),
          ],
          Text(result, style: context.textTheme.bodyMedium),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              spacing: 2,
              children: [
                _buildIconButton(
                  onPressed: value.result == null
                      ? null
                      : () {
                          controller.previousMatch();
                        },
                  icon: SurgeIcons.arrowUp,
                ),
                _buildIconButton(
                  onPressed: value.result == null
                      ? null
                      : () {
                          controller.nextMatch();
                        },
                  icon: SurgeIcons.arrowDown,
                ),
                const SizedBox(width: 2),
                IconButton.filledTonal(
                  onPressed: controller.close,
                  icon: const SlIcon(
                    SurgeIcons.close,
                    size: SurgeIconSize.inline,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (isMobileView) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          bar,
          const SizedBox(height: 12),
          _buildFindInput(context, value),
        ],
      );
    }
    return bar;
  }

  Widget _buildFindInput(BuildContext context, CodeFindValue value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      spacing: 8,
      children: [
        Flexible(
          child: _buildTextField(
            context: context,
            onSubmitted: () {
              if (value.result == null) {
                return;
              }
              controller.nextMatch();
              controller.findInputFocusNode.requestFocus();
            },
            controller: controller.findInputController,
            focusNode: controller.findInputFocusNode,
          ),
        ),
        _buildCheckText(
          context: context,
          text: 'Aa',
          isSelected: value.option.caseSensitive,
          onPressed: () {
            controller.toggleCaseSensitive();
          },
        ),
        _buildCheckText(
          context: context,
          text: '.*',
          isSelected: value.option.regex,
          onPressed: () {
            controller.toggleRegex();
          },
        ),
        const SizedBox(width: 4),
      ],
    );
  }

  Widget _buildTextField({
    required BuildContext context,
    required TextEditingController controller,
    required FocusNode focusNode,
    required VoidCallback onSubmitted,
  }) {
    return SizedBox(
      height: globalState.measure.bodyMediumHeight + 8 * 2,
      child: TextField(
        maxLines: 1,
        focusNode: focusNode,
        style: context.textTheme.bodyMedium,
        decoration: surgeInputDecoration(
          context,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        ),
        onSubmitted: (_) {
          onSubmitted();
        },
        controller: controller,
      ),
    );
  }

  Widget _buildCheckText({
    required BuildContext context,
    required String text,
    required bool isSelected,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      width: 28,
      height: 28,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: isSelected
            ? IconButton.filledTonal(
                onPressed: onPressed,
                padding: const EdgeInsets.all(2),
                icon: Text(text, style: context.textTheme.bodySmall),
              )
            : IconButton(
                onPressed: onPressed,
                padding: const EdgeInsets.all(2),
                icon: Text(text, style: context.textTheme.bodySmall),
              ),
      ),
    );
  }

  Widget _buildIconButton({required IconData icon, VoidCallback? onPressed}) {
    return IconButton(onPressed: onPressed, icon: SlIcon(icon, size: 16));
  }
}

class ContextMenuControllerImpl implements SelectionToolbarController {
  OverlayEntry? _overlayEntry;
  bool _isFirstRender = true;
  bool readOnly = false;

  ContextMenuControllerImpl(this.readOnly);

  void _removeOverLayEntry() {
    _overlayEntry?.remove();
    _overlayEntry = null;
    _isFirstRender = true;
  }

  @override
  void hide(BuildContext context) {
    _removeOverLayEntry();
  }

  @override
  void show({
    required context,
    required controller,
    required anchors,
    renderRect,
    required layerLink,
    required ValueNotifier<bool> visibility,
  }) {
    _removeOverLayEntry();
    _overlayEntry ??= OverlayEntry(
      builder: (context) => CodeEditorTapRegion(
        child: ValueListenableBuilder(
          valueListenable: controller,
          builder: (context, _, child) {
            final appLocalizations = context.appLocalizations;
            final isNotEmpty = controller.selectedText.isNotEmpty;
            final isAllSelected = controller.isAllSelected;
            final hasSelected = controller.selectedText.isNotEmpty;
            final List<PopupMenuItemData> menus = [
              if (isNotEmpty)
                PopupMenuItemData(
                  label: appLocalizations.copy,
                  onPressed: controller.copy,
                ),
              if (!readOnly)
                PopupMenuItemData(
                  label: appLocalizations.paste,
                  onPressed: controller.paste,
                ),
              if (isNotEmpty && !readOnly)
                PopupMenuItemData(
                  label: appLocalizations.cut,
                  onPressed: controller.cut,
                ),
              if (hasSelected && !isAllSelected)
                PopupMenuItemData(
                  label: appLocalizations.selectAll,
                  onPressed: controller.selectAll,
                ),
            ];
            if (_isFirstRender) {
              _isFirstRender = false;
            } else if (controller.selectedText.isEmpty) {
              _removeOverLayEntry();
            }
            if (menus.isEmpty) {
              _removeOverLayEntry();
              return const SizedBox();
            }
            return TextSelectionToolbar(
              anchorAbove: anchors.primaryAnchor,
              anchorBelow: anchors.secondaryAnchor ?? Offset.zero,
              children: menus.asMap().entries.map((
                MapEntry<int, PopupMenuItemData> entry,
              ) {
                return TextSelectionToolbarTextButton(
                  padding: TextSelectionToolbarTextButton.getPadding(
                    entry.key,
                    menus.length,
                  ),
                  alignment: AlignmentDirectional.centerStart,
                  onPressed: () {
                    if (entry.value.onPressed == null) {
                      return;
                    }
                    entry.value.onPressed!();
                    _removeOverLayEntry();
                  },
                  child: Text(entry.value.label),
                );
              }).toList(),
            );
          },
        ),
      ),
    );
    Overlay.of(context).insert(_overlayEntry!);
  }
}

class _ImportOptionsDialog extends StatefulWidget {
  const _ImportOptionsDialog();

  @override
  State<_ImportOptionsDialog> createState() => _ImportOptionsDialogState();
}

class _ImportOptionsDialogState extends State<_ImportOptionsDialog> {
  void _handleOnTab(ImportOption value) {
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return CommonDialog(
      title: settingsText(context, '导入并替换内容', 'Import and replace text'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
      child: Wrap(
        children: [
          ListItem(
            onTap: () {
              _handleOnTab(ImportOption.url);
            },
            title: Text(settingsText(context, '从网址导入', 'Import from URL')),
          ),
          ListItem(
            onTap: () {
              _handleOnTab(ImportOption.file);
            },
            title: Text(settingsText(context, '从文件导入', 'Import from file')),
          ),
        ],
      ),
    );
  }
}
