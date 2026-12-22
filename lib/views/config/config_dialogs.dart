import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/input.dart' show surgeInputDecoration, SurgeDialogActionRow, SurgeDialogActionButton;
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';

List<Widget> _actions(
  BuildContext context, {
  String resetLabel = '恢复原值',
  VoidCallback? onReset,
  String confirm = '保存',
  VoidCallback? onSave,
}) {
  void close() => Navigator.pop(context);
  return [
    if (onReset != null)
      TextButton(
        onPressed: () {
          close();
          onReset();
        },
        child: Text(resetLabel),
      ),
    SizedBox(
      // The non-renewal AlertDialog measures intrinsic width before layout.
      width: 300,
      child: onSave == null
          ? Row(
              children: [SurgeDialogActionButton(label: confirm, onPressed: close, primary: confirm != '取消')],
            )
          : SurgeDialogActionRow(cancelLabel: '取消', onCancel: close, submitLabel: confirm, onSubmit: onSave),
    ),
  ];
}

class ConfigOptionDialog<T> extends StatelessWidget {
  const ConfigOptionDialog({
    super.key,
    required this.title,
    required this.options,
    required this.onSelect,
    this.selected,
    this.resetLabel = '恢复原值',
    this.onReset,
  });

  final String title, resetLabel;
  final List<(String, String, T)> options;
  final T? selected;
  final ValueChanged<T> onSelect;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return CommonDialog(
      title: title,
      actions: _actions(context, confirm: '取消', resetLabel: resetLabel, onReset: onReset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          for (final (label, detail, value) in options)
            SurgeCard(
              shadow: false,
              padding: EdgeInsets.zero,
              child: ListTile(
                selected: selected == value,
                selectedTileColor: surge.selectedFill,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                title: Text(label, style: context.typography.rowTitle.copyWith(color: surge.textPrimary)),
                subtitle: Text(detail, style: context.typography.supporting.copyWith(color: surge.textSecondary)),
                trailing: selected == value ? SlIcon(SurgeIcons.confirm, color: surge.primary, size: 20) : null,
                onTap: () {
                  Navigator.pop(context);
                  onSelect(value);
                },
              ),
            ),
        ],
      ),
    );
  }
}

TextStyle _code(BuildContext context) =>
    context.typography.technical.copyWith(fontFamily: 'monospace', color: SurgeTheme.of(context).textPrimary);

Widget _entries(
  BuildContext context,
  int count, {
  required String Function(int) title,
  String Function(int)? detail,
  required ValueChanged<int> edit,
  required ValueChanged<int> remove,
  int? selected,
}) {
  final surge = SurgeTheme.of(context);
  return SurgeListSurface(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 250),
      child: ListView.separated(
        primary: false,
        padding: EdgeInsets.zero,
        shrinkWrap: true,
        itemCount: count,
        separatorBuilder: (_, _) => Divider(height: 1, indent: 14, color: surge.separator),
        itemBuilder: (_, i) => ListTile(
          dense: true,
          minTileHeight: 48,
          contentPadding: const EdgeInsets.only(left: 14),
          horizontalTitleGap: 4,
          selected: selected == i,
          selectedTileColor: surge.selectedFill,
          onTap: () => edit(i),
          title: Text(
            title(i),
            style: _code(context),
            maxLines: detail == null ? null : 1,
            overflow: detail == null ? TextOverflow.visible : TextOverflow.ellipsis,
          ),
          subtitle: detail == null
              ? null
              : Text(
                  detail(i),
                  style: context.typography.supporting.copyWith(color: surge.textSecondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
          trailing: IconButton(
            tooltip: '删除',
            onPressed: () => remove(i),
            icon: SlIcon(SurgeIcons.close, size: 18, color: surge.textSecondary),
          ),
        ),
      ),
    ),
  );
}

class ConfigListDialog extends StatefulWidget {
  const ConfigListDialog({
    super.key,
    required this.title,
    required this.values,
    required this.onSave,
    required this.validate,
    this.resetLabel = '恢复原值',
    this.onReset,
    this.allowEmpty = true,
    this.hint,
    this.addLabel = '添加地址',
    this.header,
    this.footer,
    this.beforeSave,
  });
  final String title, resetLabel, addLabel;
  final List<String> values;
  final ValueChanged<List<String>> onSave;
  final String? Function(String) validate;
  final VoidCallback? onReset;
  final bool allowEmpty;
  final String? hint;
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
    final value = input.text.trim();
    setState(() => error = value.isEmpty ? '请填写内容' : widget.validate(value));
    if (error != null) return false;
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
      input.selection = TextSelection(baseOffset: 0, extentOffset: items[i].length);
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
    for (final (i, item) in items.indexed) {
      final message = widget.validate(item);
      if (message == null) continue;
      edit(i);
      setState(() => error = message);
      return;
    }
    if (widget.beforeSave?.call() == false) return;
    Navigator.pop(context);
    widget.onSave(items);
  }

  @override
  Widget build(BuildContext context) => CommonDialog(
    title: widget.title,
    actions: _actions(context, onSave: save, onReset: widget.onReset, resetLabel: widget.resetLabel),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        ?widget.header,
        if (items.isNotEmpty)
          _entries(context, items.length, title: items.elementAt, edit: edit, remove: remove, selected: editing),
        TextField(
          controller: input,
          focusNode: focus,
          autocorrect: false,
          enableSuggestions: false,
          onSubmitted: (_) => apply(),
          onChanged: (_) {
            if (error != null) setState(() => error = null);
          },
          style: _code(context),
          decoration: surgeInputDecoration(
            context,
            dialogGlass: useR50,
            hintText: widget.addLabel,
            suffixIcon: IconButton(
              tooltip: editing == null ? '添加' : '完成编辑',
              icon: SlIcon(editing == null ? SurgeIcons.add : SurgeIcons.confirm, color: SurgeTheme.of(context).primary),
              onPressed: apply,
            ),
          ).copyWith(errorText: error, errorMaxLines: 4),
        ),
        if (widget.hint != null)
          Text(widget.hint!, style: context.typography.supporting.copyWith(color: SurgeTheme.of(context).textSecondary)),
        ?widget.footer?.call(items),
      ],
    ),
  );
}

class ConfigMapDialog extends StatefulWidget {
  const ConfigMapDialog({
    super.key,
    required this.title,
    required this.values,
    required this.onSave,
    required this.validate,
    required this.keyLabel,
    required this.valueLabel,
    this.validateKey,
    this.validateValues,
    this.resetLabel = '恢复原值',
    this.onReset,
  });
  final String title, keyLabel, valueLabel, resetLabel;
  final Map<String, dynamic> values;
  final ValueChanged<Map<String, dynamic>> onSave;
  final String? Function(String) validate;
  final String? Function(String)? validateKey;
  final String? Function(List<String>)? validateValues;
  final VoidCallback? onReset;

  @override
  State<ConfigMapDialog> createState() => _ConfigMapDialogState();
}

class _ConfigMapDialogState extends State<ConfigMapDialog> {
  late final entries = <MapEntry<String, dynamic>>[...widget.values.entries];

  String display(dynamic value, String separator) => value is List ? value.join(separator) : value?.toString() ?? '';

  List<String> lines(String text) => text.split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

  String? checkKey(String key, int? index) {
    if (key.isEmpty) return '请填写${widget.keyLabel}';
    if ((index == null || entries[index].key != key) && entries.any((e) => e.key == key)) return '请勿重复填写';
    return widget.validateKey?.call(key);
  }

  String? checkValues(String text) {
    final items = lines(text);
    if (items.isEmpty) return '请填写${widget.valueLabel}';
    for (final item in items) {
      final error = widget.validate(item);
      if (error != null) return error;
    }
    return widget.validateValues?.call(items);
  }

  void edit([int? index, bool validate = false]) {
    final form = GlobalKey<FormState>();
    final original = index == null ? null : entries[index];
    var key = original?.key ?? '';
    var text = display(original?.value, '\n');
    globalState.showCommonDialog<void>(
      context: context,
      child: Builder(
        builder: (dialog) {
          void submit() {
            if (!form.currentState!.validate()) return;
            final items = lines(text);
            final value = original != null && text == display(original.value, '\n')
                ? original.value
                : original?.value is List || items.length > 1
                ? items
                : items.single;
            final entry = MapEntry(key, value);
            setState(() {
              if (index == null) {
                entries.add(entry);
              } else {
                entries[index] = entry;
              }
            });
            Navigator.pop(dialog);
          }

          return CommonDialog(
            title: index == null ? '添加规则' : '编辑规则',
            actions: _actions(dialog, confirm: '确定', onSave: submit),
            child: Form(
              key: form,
              autovalidateMode: validate ? AutovalidateMode.always : AutovalidateMode.disabled,
              child: Column(
                spacing: 14,
                children: [
                  TextFormField(
                    initialValue: key,
                    autocorrect: false,
                    decoration: surgeInputDecoration(
                      dialog,
                      dialogGlass: useR50,
                      labelText: widget.keyLabel,
                      useFloatingLabel: true,
                    ).copyWith(errorMaxLines: 4),
                    onChanged: (v) => key = v.trim(),
                    validator: (v) => checkKey(v!.trim(), index),
                  ),
                  TextFormField(
                    initialValue: text,
                    autocorrect: false,
                    maxLines: 4,
                    minLines: 1,
                    decoration: surgeInputDecoration(
                      dialog,
                      dialogGlass: useR50,
                      labelText: widget.valueLabel,
                      helperText: '多个值请分行填写',
                      useFloatingLabel: true,
                    ).copyWith(errorMaxLines: 4),
                    onChanged: (v) => text = v,
                    validator: (v) => checkValues(v!),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void save() {
    for (final (i, entry) in entries.indexed) {
      if (checkKey(entry.key, i) != null || checkValues(display(entry.value, '\n')) != null) return edit(i, true);
    }
    Navigator.pop(context);
    widget.onSave(Map.fromEntries(entries));
  }

  @override
  Widget build(BuildContext context) => CommonDialog(
    title: widget.title,
    actions: _actions(context, onSave: save, onReset: widget.onReset, resetLabel: widget.resetLabel),
    child: Column(
      spacing: 8,
      children: [
        if (entries.isNotEmpty)
          _entries(
            context,
            entries.length,
            title: (i) => entries[i].key,
            detail: (i) => display(entries[i].value, '、'),
            edit: edit,
            remove: (i) => setState(() => entries.removeAt(i)),
          ),
        TextButton.icon(onPressed: edit, icon: const SlIcon(SurgeIcons.add), label: const Text('添加规则')),
      ],
    ),
  );
}

class ConfigYamlDialog extends StatelessWidget {
  const ConfigYamlDialog({super.key, required this.yaml});
  final String yaml;

  @override
  Widget build(BuildContext context) => CommonDialog(
    title: '生效 YAML',
    wide: true,
    actions: _actions(context, confirm: '关闭'),
    child: SelectableText(yaml, style: _code(context).copyWith(height: 1.55)),
  );
}
