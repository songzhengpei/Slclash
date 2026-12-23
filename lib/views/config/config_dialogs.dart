import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/typography/config_typography.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/input.dart'
    show
        surgeInputDecoration,
        SurgeDialogActionRow,
        SurgeDialogActionButton,
        SurgeField;
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_glass.dart';
import 'package:flutter/material.dart';

List<Widget> configDialogActions(
  BuildContext context, {
  String resetLabel = '恢复原值',
  VoidCallback? onReset,
  String? confirm,
  VoidCallback? onSave,
}) {
  void close() => Navigator.pop(context);
  final theme = Theme.of(context);
  final surge = SurgeTheme.of(context);
  // The original secondary fill almost disappears against frosted glass.
  final colors = surge.copyWith(
    fill: Color.lerp(surge.card, surge.textPrimary, .23),
  );
  final extensions = theme.extensions.values.where((e) => e is! SurgeTheme);
  final cancel = MaterialLocalizations.of(context).cancelButtonLabel;
  final closeButton = SurgeDialogActionButton(
    label: confirm ?? cancel,
    onPressed: close,
    primary: confirm != null,
  );
  final submit = confirm ?? '保存';
  final bar = onSave == null
      ? Row(children: [closeButton])
      : Builder(
          builder: (context) {
            final width = (MediaQuery.sizeOf(context).width - 96).clamp(0, 276);
            final longest = [cancel, submit]
                .map(
                  (label) => TextPainter.computeWidth(
                    text: TextSpan(
                      text: label,
                      style: context.typography.controlLabel,
                    ),
                    textDirection: Directionality.of(context),
                    textScaler: MediaQuery.textScalerOf(context),
                  ),
                )
                .reduce((a, b) => a > b ? a : b);
            if (longest * 2 + 64 <= width) {
              return SurgeDialogActionRow(
                cancelLabel: cancel,
                onCancel: close,
                submitLabel: submit,
                onSubmit: onSave,
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                Row(
                  children: [
                    SurgeDialogActionButton(label: cancel, onPressed: close),
                  ],
                ),
                Row(
                  children: [
                    SurgeDialogActionButton(
                      label: submit,
                      onPressed: onSave,
                      primary: true,
                    ),
                  ],
                ),
              ],
            );
          },
        );
  void reset() {
    close();
    onReset?.call();
  }

  return [
    Theme(
      data: theme.copyWith(extensions: [...extensions, colors]),
      child: SizedBox(
        width: 300,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            if (onReset != null)
              TextButton(onPressed: reset, child: Text(resetLabel)),
            bar,
          ],
        ),
      ),
    ),
  ];
}

class ConfigAddDialog extends StatelessWidget {
  const ConfigAddDialog({
    super.key,
    required this.title,
    required this.onAdd,
    required this.addLabel,
    required this.actions,
    required this.child,
  });
  final String title, addLabel;
  final VoidCallback onAdd;
  final List<Widget> actions;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      constraints: const BoxConstraints(
        minWidth: 0,
        maxWidth: 324,
        maxHeight: 620,
      ),
      backgroundColor: SurgeGlass.neutral(surge.card).withValues(alpha: .8),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: surge.separator, width: surge.spacing.hairline),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    namesRoute: true,
                    header: true,
                    child: Text(
                      title,
                      style: context.typography.dialogTitle.copyWith(
                        color: surge.textPrimary,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: onAdd,
                  tooltip: addLabel,
                  icon: SlIcon(
                    SurgeIcons.add,
                    color: surge.selectionInk(surge.card),
                  ),
                ),
              ],
            ),
            child,
            ...actions,
          ],
        ),
      ),
    );
  }
}

class ConfigOptionDialog<T> extends StatefulWidget {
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
  State<ConfigOptionDialog<T>> createState() => _ConfigOptionDialogState<T>();
}

class _ConfigOptionDialogState<T> extends State<ConfigOptionDialog<T>> {
  final _selected = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _selected.currentContext;
      if (target != null) Scrollable.ensureVisible(target, alignment: .5);
    });
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final index = widget.options.indexWhere((o) => o.$3 == widget.selected);
    final highlight = Color.alphaBlend(
      surge
          .selectionInk(surge.card)
          .withValues(alpha: surge.brightness == Brightness.dark ? .23 : .13),
      surge.card,
    );
    final mark = surge.readableInk(surge.semantic.palette.check, highlight);
    const radius = BorderRadius.all(Radius.circular(14));
    return CommonDialog(
      title: widget.title,
      renewal: true,
      actions: configDialogActions(
        context,
        resetLabel: widget.resetLabel,
        onReset: widget.onReset,
      ),
      child: SurgeListSurface(
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, (label, detail, value))
                  in widget.options.indexed) ...[
                if (i > 0) const SizedBox(height: 2),
                Semantics(
                  key: i == index ? _selected : null,
                  selected: i == index,
                  inMutuallyExclusiveGroup: true,
                  child: SurgePressable(
                    compact: true,
                    borderRadius: radius,
                    onTap: () {
                      Navigator.pop(context);
                      widget.onSelect(value);
                    },
                    child: ClipRRect(
                      borderRadius: radius,
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 50),
                        color: i == index ? highlight : null,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 2,
                                children: [
                                  Text(
                                    label,
                                    style:
                                        (i == index
                                                ? context.typography.cardTitle
                                                : context.typography.rowTitle)
                                            .copyWith(
                                              color: i == index
                                                  ? surge.selectionInk(
                                                      highlight,
                                                    )
                                                  : surge.textPrimary,
                                            ),
                                  ),
                                  if (detail.trim().isNotEmpty &&
                                      detail != label)
                                    Text(
                                      detail,
                                      style: context.typography.supporting
                                          .copyWith(
                                            color: surge.readableInk(
                                              surge.textSecondary,
                                              i == index
                                                  ? highlight
                                                  : surge.card,
                                            ),
                                          ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            SizedBox.square(
                              dimension: 22,
                              child: i != index
                                  ? null
                                  : DecoratedBox(
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: mark,
                                      ),
                                      child: Center(
                                        child: SlIcon(
                                          SurgeIcons.confirm,
                                          color: surge.readableInk(
                                            highlight,
                                            mark,
                                          ),
                                          size: 15,
                                        ),
                                      ),
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

TextStyle _code(BuildContext context) => context.typography.configCode.copyWith(
  color: SurgeTheme.of(context).textPrimary,
);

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
        separatorBuilder: (_, _) =>
            Divider(height: 1, indent: 12, color: surge.separator),
        itemBuilder: (_, i) => ListTile(
          dense: true,
          minTileHeight: 48,
          contentPadding: const EdgeInsets.only(left: 12),
          horizontalTitleGap: 0,
          selected: selected == i,
          selectedTileColor: surge.selectedFill,
          onTap: () => edit(i),
          title: Text(
            title(i),
            style: _code(context),
            maxLines: detail == null ? null : 1,
            overflow: detail == null
                ? TextOverflow.visible
                : TextOverflow.ellipsis,
          ),
          subtitle: detail == null
              ? null
              : Text(
                  detail(i),
                  style: context.typography.supporting.copyWith(
                    color: surge.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
          trailing: IconButton(
            tooltip: '删除',
            onPressed: () => remove(i),
            icon: SlIcon(
              SurgeIcons.close,
              size: 18,
              color: surge.textSecondary,
            ),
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
        dialogGlass: useR50,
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
      actions: configDialogActions(
        context,
        onSave: save,
        onReset: widget.onReset,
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

  String display(dynamic value, String separator) =>
      value is List ? value.join(separator) : value?.toString() ?? '';

  List<String> lines(String text) =>
      text.split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

  String? checkKey(String key, int? index) {
    if (key.isEmpty) return '请填写${widget.keyLabel}';
    if ((index == null || entries[index].key != key) &&
        entries.any((e) => e.key == key)) {
      return '请勿重复填写';
    }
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
            dialogGlass: useR50,
          ).copyWith(errorMaxLines: 4);
          return CommonDialog(
            title: index == null ? '添加规则' : '编辑规则',
            actions: configDialogActions(dialog, confirm: '确定', onSave: submit),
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
    addLabel: '添加规则',
    title: widget.title,
    actions: configDialogActions(
      context,
      onSave: save,
      onReset: widget.onReset,
      resetLabel: widget.resetLabel,
    ),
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
    actions: configDialogActions(context, confirm: '关闭'),
    child: SelectableText(
      yaml,
      style: context.typography.yamlBlock.copyWith(
        color: SurgeTheme.of(context).textPrimary,
      ),
    ),
  );
}
