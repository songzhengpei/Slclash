part of 'input.dart';

class _EditableEntry extends StatelessWidget {
  const _EditableEntry({
    super.key,
    required this.selectionLabel,
    required this.index,
    required this.length,
    required this.title,
    required this.subtitle,
    required this.leading,
    required this.selected,
    required this.onSelect,
    required this.onTap,
  });
  final int index;
  final int length;
  final String selectionLabel;
  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final radius = Radius.circular(surge.radii.list);
    return ReorderableDelayedDragStartListener(
      index: index,
      child: ClipRRect(
        borderRadius: BorderRadius.vertical(
          top: index == 0 ? radius : Radius.zero,
          bottom: index == length - 1 ? radius : Radius.zero,
        ),
        child: ColoredBox(
          color: surge.card,
          child: Column(
            children: [
              if (index > 0)
                Divider(
                  height: surge.spacing.hairline,
                  thickness: surge.spacing.hairline,
                  indent: 44,
                  color: surge.separator,
                ),
              SurgePressable(
                onTap: onTap,
                scaleFeedback: false,
                child: Container(
                  color: selected ? surge.selectedFill : null,
                  constraints: const BoxConstraints(minHeight: 56),
                  child: Row(
                    children: [
                      ReorderableDragStartListener(
                        index: index,
                        child: SizedBox(
                          width: 44,
                          height: 48,
                          child: SlIcon(
                            SurgeIcons.reorderGrip,
                            size: 18,
                            color: surge.textSecondary,
                          ),
                        ),
                      ),
                      if (leading != null) ...[
                        leading!,
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              DefaultTextStyle.merge(
                                style: context.typography.toolTileTitle
                                    .copyWith(color: surge.textPrimary),
                                child: title,
                              ),
                              if (subtitle != null) ...[
                                const SizedBox(height: 5),
                                DefaultTextStyle.merge(
                                  style: context.typography.itemLabel.copyWith(
                                    color: surge.textSecondary,
                                  ),
                                  child: subtitle!,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      Semantics(
                        checked: selected,
                        label: selectionLabel,
                        child: SizedBox.square(
                          dimension: 48,
                          child: IconButton(
                            onPressed: onSelect,
                            icon: SurgeSelectIndicator(
                              selected: selected,
                              size: 21,
                              iconSize: 14,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AddDialog extends StatefulWidget {
  final String title;
  final AutovalidateMode autovalidateMode;
  final Field? keyField;
  final Field valueField;
  final String? keyHint;
  final String? valueHint;
  final bool showFieldLabels;

  const AddDialog({
    super.key,

    this.autovalidateMode = AutovalidateMode.onUserInteraction,
    required this.title,
    this.keyField,
    required this.valueField,
    this.keyHint,
    this.valueHint,
    this.showFieldLabels = true,
  });

  @override
  State<AddDialog> createState() => _AddDialogState();
}

class _AddDialogState extends State<AddDialog> {
  TextEditingController? _keyController;
  late TextEditingController _valueController;
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  Field? get keyField => widget.keyField;

  Field get valueField => widget.valueField;

  @override
  void initState() {
    super.initState();
    if (keyField != null) {
      _keyController = TextEditingController(text: keyField!.value);
    }
    _valueController = TextEditingController(text: valueField.value);
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    if (keyField != null) {
      Navigator.of(context).pop<MapEntry<String, String>>(
        MapEntry(_keyController!.text, _valueController.text),
      );
    } else {
      Navigator.of(context).pop<String>(_valueController.text);
    }
  }

  @override
  void dispose() {
    _keyController?.dispose();
    _valueController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final showValueLabel =
        widget.showFieldLabels && keyField != null ||
        widget.showFieldLabels &&
            (valueField.label != appLocalizations.value ||
                (widget.valueHint != null &&
                    widget.valueHint != valueField.label));
    final valueHintText = showValueLabel
        ? widget.valueHint
        : widget.valueHint ?? valueField.label;
    final showKeyLabel = widget.showFieldLabels;
    final keyHintText = showKeyLabel ? null : widget.keyHint ?? keyField?.label;

    Widget buildValueField() {
      return TextFormField(
        maxLines: 3,
        minLines: 1,
        keyboardType: TextInputType.text,
        controller: _valueController,
        decoration: _dialogDecoration(context, hintText: valueHintText),
        onFieldSubmitted: (_) {
          _submit();
        },
        validator: (String? value) {
          String? res;
          if (valueField.validator != null) {
            res = valueField.validator!(value);
          }
          if (res != null) {
            return res;
          }
          if (value == null || value.isEmpty) {
            return appLocalizations.emptyTip(appLocalizations.value);
          }
          return null;
        },
      );
    }

    return CommonDialog(
      wide: true,
      actions: [
        DialogActions(
          cancel: appLocalizations.cancel,
          confirm: appLocalizations.confirm,
          onCancel: () => Navigator.of(context).pop(),
          onConfirm: _submit,
        ),
      ],
      title: widget.title,
      child: Form(
        autovalidateMode: widget.autovalidateMode,
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 18,
          children: [
            if (keyField != null)
              if (showKeyLabel)
                SurgeField(
                  label: keyField!.label,
                  child: _AddDialogTextField(
                    controller: _keyController!,

                    hintText: keyHintText,
                    onSubmit: _submit,
                    validator: (String? value) {
                      String? res;
                      if (keyField!.validator != null) {
                        res = keyField!.validator!(value);
                      }
                      if (res != null) {
                        return res;
                      }
                      if (value == null || value.isEmpty) {
                        return appLocalizations.emptyTip(appLocalizations.key);
                      }
                      return null;
                    },
                  ),
                )
              else
                _AddDialogTextField(
                  controller: _keyController!,

                  hintText: keyHintText,
                  onSubmit: _submit,
                  validator: (String? value) {
                    String? res;
                    if (keyField!.validator != null) {
                      res = keyField!.validator!(value);
                    }
                    if (res != null) {
                      return res;
                    }
                    if (value == null || value.isEmpty) {
                      return appLocalizations.emptyTip(appLocalizations.key);
                    }
                    return null;
                  },
                ),
            if (showValueLabel)
              SurgeField(label: valueField.label, child: buildValueField())
            else
              buildValueField(),
          ],
        ),
      ),
    );
  }
}

class _AddDialogTextField extends StatelessWidget {
  const _AddDialogTextField({
    required this.controller,

    required this.onSubmit,
    required this.validator,
    this.hintText,
  });

  final TextEditingController controller;
  final VoidCallback onSubmit;
  final FormFieldValidator<String> validator;
  final String? hintText;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      maxLines: 3,
      minLines: 1,
      controller: controller,
      decoration: _dialogDecoration(context, hintText: hintText),
      onFieldSubmitted: (_) {
        onSubmit();
      },
      validator: validator,
    );
  }
}

class NoInputBorder extends InputBorder {
  const NoInputBorder() : super(borderSide: BorderSide.none);

  @override
  NoInputBorder copyWith({BorderSide? borderSide}) => const NoInputBorder();

  @override
  bool get isOutline => false;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  NoInputBorder scale(double t) => const NoInputBorder();

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) {
    return Path()..addRect(rect);
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    return Path()..addRect(rect);
  }

  @override
  void paintInterior(
    Canvas canvas,
    Rect rect,
    Paint paint, {
    TextDirection? textDirection,
  }) {
    canvas.drawRect(rect, paint);
  }

  @override
  bool get preferPaintInterior => true;

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0.0,
    double gapPercentage = 0.0,
    TextDirection? textDirection,
  }) {}
}

InputDecoration _dialogDecoration(
  BuildContext context, {

  String? hintText,
  String? suffixText,
}) {
  final base = surgeInputDecoration(
    context,
    hintText: hintText,
    suffixText: suffixText,
  );

  final surge = SurgeTheme.of(context);
  final radius = BorderRadius.circular(15);
  OutlineInputBorder edge(Color color, double width) => OutlineInputBorder(
    borderRadius: radius,
    borderSide: BorderSide(color: color, width: width),
  );
  final error = edge(surge.red, 1.25);
  return base.copyWith(
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    fillColor: CommonDialog.fieldFill(context),
    enabledBorder: edge(
      surge.textPrimary.withValues(alpha: .14),
      surge.spacing.hairline,
    ),
    focusedBorder: edge(surge.primary.withValues(alpha: .75), 1.25),
    errorBorder: error,
    focusedErrorBorder: error,
    errorMaxLines: 5,
    hintStyle: base.hintStyle?.copyWith(color: surge.textSecondary),
  );
}
