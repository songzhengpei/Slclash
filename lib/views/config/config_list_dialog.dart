part of 'config_dialogs.dart';

class ConfigListDialog extends StatefulWidget {
  const ConfigListDialog({
    super.key,
    required this.title,
    required this.values,
    required this.onSave,
    required this.validate,
    this.resetLabel = '恢复原值',
    this.onReset,
    this.resetInTitle = false,
    this.normalize,
    this.allowEmpty = true,
    this.addLabel = '添加地址',
    this.sectionLabel,
    this.header,
    this.footer,
    this.beforeSave,
  });
  final String title, resetLabel, addLabel;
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

  bool apply() {
    final value = widget.normalize?.call(input.text) ?? input.text.trim();
    setState(() => error = value.isEmpty ? '请填写内容' : widget.validate(value));
    if (error != null) return false;
    if (widget.normalize != null &&
        items.indexed.any((e) => e.$1 != editing && e.$2 == value)) {
      setState(() => error = '当前已存在');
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
      setState(() => error = '请至少添加一个地址');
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
    final label = editing == null
        ? widget.addLabel
        : widget.addLabel.replaceFirst('添加', '编辑');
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
          tooltip: editing == null ? '添加' : '完成编辑',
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
              tooltip: widget.resetLabel,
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
        resetLabel: widget.resetLabel,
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
