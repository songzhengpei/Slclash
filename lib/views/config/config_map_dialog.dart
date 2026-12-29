part of 'config_dialogs.dart';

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
    this.resetLabel,
    this.onReset,
  });
  final String title, keyLabel, valueLabel;
  final String? resetLabel;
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

  String display(dynamic value, String separator) =>
      value is List ? value.join(separator) : value?.toString() ?? '';

  List<String> lines(String text) =>
      text.split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

  String _t(String zh, String en) => settingsText(context, zh, en);

  String? checkKey(String key, int? index) {
    if (key.isEmpty) return _t('请填写${widget.keyLabel}', 'Enter ${widget.keyLabel}');
    if ((index == null || entries[index].key != key) &&
        entries.any((e) => e.key == key)) {
      return _t('请勿重复填写', 'Duplicate entry');
    }
    return widget.validateKey?.call(key);
  }

  String? checkValues(String text) {
    final items = lines(text);
    if (items.isEmpty) {
      return _t('请填写${widget.valueLabel}', 'Enter ${widget.valueLabel}');
    }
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
            final value =
                original != null && text == display(original.value, '\n')
                ? original.value
                : original?.value is List || items.length > 1
                ? items
                : items.single;
            final entry = MapEntry(key, value);
            if (index == null) {
              setState(() => entries.add(entry));
            } else {
              setState(() => entries[index] = entry);
            }
            Navigator.pop(dialog);
          }

          final decoration = surgeInputDecoration(
            dialog,
            dialogGlass: true,
          ).copyWith(errorMaxLines: 4);
          return CommonDialog(
            title: index == null
                ? _t('添加规则', 'Add rule')
                : _t('编辑规则', 'Edit rule'),
            actions: configDialogActions(
              dialog,
              confirm: _t('确定', 'OK'),
              onSave: submit,
            ),
            child: Form(
              key: form,
              autovalidateMode: validate
                  ? AutovalidateMode.always
                  : AutovalidateMode.disabled,
              child: Column(
                spacing: 14,
                children: [
                  SurgeField(
                    label: widget.keyLabel,
                    child: TextFormField(
                      initialValue: key,
                      autocorrect: false,
                      decoration: decoration,
                      onChanged: (v) => key = v.trim(),
                      validator: (v) => checkKey(v!.trim(), index),
                    ),
                  ),
                  SurgeField(
                    label: widget.valueLabel,
                    child: TextFormField(
                      initialValue: text,
                      autocorrect: false,
                      maxLines: 4,
                      minLines: 1,
                      decoration: decoration,
                      onChanged: (v) => text = v,
                      validator: (v) => checkValues(v!),
                    ),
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
      if (checkKey(entry.key, i) != null ||
          checkValues(display(entry.value, '\n')) != null) {
        return edit(i, true);
      }
    }
    Navigator.pop(context);
    widget.onSave(Map.fromEntries(entries));
  }

  @override
  Widget build(BuildContext context) => ConfigAddDialog(
    onAdd: edit,
    addLabel: _t('添加规则', 'Add rule'),
    title: widget.title,
    resetAction: configDialogResetAction(
      context,
      resetLabel: widget.resetLabel,
      onReset: widget.onReset,
    ),
    actions: configDialogActions(context, onSave: save),
    child: Column(
      spacing: 8,
      children: [
        if (entries.isNotEmpty)
          _entries(
            context,
            entries.length,
            title: (i) => entries[i].key,
            detail: (i) => display(entries[i].value, _t('、', ', ')),
            edit: edit,
            remove: (i) => setState(() => entries.removeAt(i)),
          ),
      ],
    ),
  );
}
