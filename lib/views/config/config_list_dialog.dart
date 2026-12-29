part of 'config_dialogs.dart';

class ConfigListDialog extends StatefulWidget {
  const ConfigListDialog({
    super.key,
    required this.title,
    required this.values,
    required this.onSave,
    required this.validate,
    this.resetLabel,
    this.onReset,
    this.resetInTitle = false,
    this.normalize,
    this.allowEmpty = true,
    this.addLabel,
    this.sectionLabel,
    this.header,
    this.footer,
    this.beforeSave,
  });
  final String title;
  final String? resetLabel, addLabel;
  final List<String> values;
  final ValueChanged<List<String>> onSave;
  final String? Function(String) validate;
  final VoidCallback? onReset;
  final bool resetInTitle;
  final String Function(String)? normalize;
  final bool allowEmpty;
  final String? sectionLabel;
  final Widget? header;
  final Widget Function(List<String>)? footer;
  final bool Function()? beforeSave;

  @override
  State<ConfigListDialog> createState() => _ConfigListDialogState();
}

class _ConfigListDialogState extends State<ConfigListDialog> {
  late final items = [...widget.values];
  final input = TextEditingController();
  final focus = FocusNode();
  int? editing;
  String? error;

  @override
  void dispose() {
    input.dispose();
    focus.dispose();
    super.dispose();
  }

  void clear() {
    editing = null;
    error = null;
    input.clear();
  }

  String _t(String zh, String en) => settingsText(context, zh, en);

  bool apply() {
    final value = widget.normalize?.call(input.text) ?? input.text.trim();
    setState(
      () => error = value.isEmpty
          ? _t('请填写内容', 'Enter a value')
          : widget.validate(value),
    );
    if (error != null) return false;
    if (widget.normalize != null &&
        items.indexed.any((e) => e.$1 != editing && e.$2 == value)) {
      setState(() => error = _t('当前已存在', 'Already exists'));
      return false;
    }
    if (editing == null) {
      items.add(value);
    } else {
      items[editing!] = value;
    }
    clear();
    return true;
  }

  void edit(int i) {
    if (editing == i) return focus.requestFocus();
    if ((input.text.isNotEmpty || editing != null) && !apply()) return;
    setState(() {
      editing = i;
      error = null;
      input.text = items[i];
      input.selection = TextSelection(
        baseOffset: 0,
        extentOffset: items[i].length,
      );
    });
    focus.requestFocus();
  }

  void remove(int i) => setState(() {
    items.removeAt(i);
    if (editing == i) clear();
    if (editing != null && editing! > i) editing = editing! - 1;
    error = null;
  });

  void save() {
    if ((input.text.trim().isNotEmpty || editing != null) && !apply()) return;
    if (!widget.allowEmpty && items.isEmpty) {
      setState(() => error = _t('请至少添加一个地址', 'Add at least one address'));
      return;
    }
    // New and edited values passed apply(). Leave legacy networks untouched.
    if (widget.normalize == null) {
      for (final (i, item) in items.indexed) {
        final message = widget.validate(item);
        if (message == null) continue;
        edit(i);
        setState(() => error = message);
        return;
      }
    }
    if (widget.beforeSave?.call() == false) return;
    Navigator.pop(context);
    widget.onSave(items);
  }

  @override
  Widget build(BuildContext context) {
    final addLabel = widget.addLabel ?? _t('添加地址', 'Add address');
    final resetLabel = widget.resetLabel ?? _t('恢复订阅默认', 'Reset');
    final label = editing == null
        ? addLabel
        : addLabel == '添加'
        ? '编辑'
        : addLabel.startsWith('添加')
        ? addLabel.replaceFirst('添加', '编辑')
        : addLabel.startsWith('Add ')
        ? addLabel.replaceFirst('Add ', 'Edit ')
        : _t('编辑 $addLabel', 'Edit $addLabel');
    final list = items.isEmpty
        ? null
        : _entries(
            context,
            items.length,
            title: items.elementAt,
            edit: edit,
            remove: remove,
            selected: editing,
          );
    final field = TextField(
      controller: input,
      focusNode: focus,
      autocorrect: false,
      enableSuggestions: false,
      onSubmitted: (_) => apply(),
      onChanged: error == null ? null : (_) => setState(() => error = null),
      style: _code(context),
      decoration: surgeInputDecoration(
        context,
        dialogGlass: true,
        suffixIcon: IconButton(
          tooltip: editing == null ? _t('添加', 'Add') : _t('完成编辑', 'Done'),
          icon: SlIcon(
            editing == null ? SurgeIcons.add : SurgeIcons.confirm,
            color: SurgeTheme.of(context).primary,
          ),
          onPressed: apply,
        ),
      ).copyWith(hintText: label, errorText: error, errorMaxLines: 4),
    );
    return CommonDialog(
      title: widget.title,
      titleAction: widget.resetInTitle && widget.onReset != null
          ? SlAppBarIconButton(
              icon: SurgeIcons.undo,
              tooltip: resetLabel,
              onPressed: () {
                Navigator.pop(context);
                widget.onReset!();
              },
            )
          : null,
      actions: configDialogActions(
        context,
        onSave: save,
        onReset: widget.resetInTitle ? null : widget.onReset,
        resetLabel: resetLabel,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          ?widget.header,
          if (widget.sectionLabel != null)
            Text(widget.sectionLabel!, style: context.typography.controlLabel),
          ?list,
          field,
          ?widget.footer?.call(items),
        ],
      ),
    );
  }
}
