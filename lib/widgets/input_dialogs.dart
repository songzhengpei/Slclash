part of 'input.dart';

class OptionsDialog<T> extends StatelessWidget {
  final String title;
  final List<T> options;
  final T value;
  final String Function(T value) textBuilder;

  final bool grouped;

  final Color? backgroundColor;

  const OptionsDialog({
    this.backgroundColor,
    super.key,
    this.grouped = true,
    required this.title,
    required this.options,
    required this.textBuilder,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    if (grouped) {
      final surge = SurgeTheme.of(context);
      return CommonDialog(
        backgroundColor: backgroundColor,
        title: title,
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final option in options)
              Builder(
                builder: (context) {
                  final selected = value == option;
                  if (selected) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (context.mounted) {
                        Scrollable.ensureVisible(context, alignment: .5);
                      }
                    });
                  }
                  final radius = BorderRadius.circular(15);
                  return Semantics(
                    selected: selected,
                    inMutuallyExclusiveGroup: true,
                    child: Material(
                      color: selected
                          ? surge.primary.withValues(alpha: .09)
                          : Colors.transparent,
                      borderRadius: radius,
                      child: InkWell(
                        borderRadius: radius,
                        onTap: () => Navigator.of(context).pop(option),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 48),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            textBuilder(option),
                            style:
                                (selected
                                        ? context.typography.selectedRowTitle
                                        : context.typography.body)
                                    .copyWith(color: surge.textPrimary),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      );
    }
    return CommonDialog(
      title: title,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
      child: RadioGroup(
        onChanged: (value) {
          Navigator.of(context).pop(value);
        },
        groupValue: value,
        child: Wrap(
          children: [
            for (final option in options)
              Builder(
                builder: (context) {
                  if (value == option) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      Scrollable.ensureVisible(context);
                    });
                  }
                  return ListItem.radio(
                    delegate: RadioDelegate(
                      value: option,
                      onTab: () {
                        Navigator.of(context).pop(option);
                      },
                    ),
                    title: Text(textBuilder(option)),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class CommonCheckBox extends StatelessWidget {
  final bool? value;
  final ValueChanged<bool?>? onChanged;
  final bool isCircle;

  const CommonCheckBox({
    required this.value,
    required this.onChanged,
    this.isCircle = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Checkbox(
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      shape: isCircle ? const CircleBorder() : null,
      value: value,
      onChanged: onChanged,
    );
  }
}

class InputDialog extends StatefulWidget {
  final String title;
  final String value;
  final String? suffixText;
  final String? labelText;
  final String? resetValue;
  final String? hintText;
  final FormFieldValidator<String>? validator;
  final AutovalidateMode? autovalidateMode;
  final bool? obscureText;
  final int? maxLength;

  const InputDialog({
    super.key,

    required this.title,
    required this.value,
    this.suffixText,
    this.resetValue,
    this.hintText,
    this.validator,
    this.obscureText,
    this.labelText,
    this.maxLength,
    this.autovalidateMode = AutovalidateMode.onUserInteraction,
  });

  @override
  State<InputDialog> createState() => _InputDialogState();
}

class _InputDialogState extends State<InputDialog> {
  final _formKey = GlobalKey<FormState>();

  late TextEditingController _textController;

  String get value => widget.value;

  String get title => widget.title;

  String? get suffixText => widget.suffixText;

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController(text: value);
  }

  Future<void> _handleUpdate() async {
    if (_formKey.currentState?.validate() == false) return;
    final text = _textController.value.text;
    Navigator.of(context).pop<String>(text);
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final labelText = widget.labelText;
    final fieldHintText = labelText != null
        ? (widget.hintText == labelText ? null : widget.hintText)
        : widget.hintText ?? title;
    Widget buildTextField() {
      return TextFormField(
        maxLength: widget.maxLength,
        obscureText: widget.obscureText ?? false,
        keyboardType: TextInputType.url,
        maxLines: widget.obscureText == true ? 1 : 5,
        minLines: 1,
        controller: _textController,
        onFieldSubmitted: (_) {
          _handleUpdate();
        },
        decoration: _dialogDecoration(
          context,

          suffixText: suffixText,
          hintText: fieldHintText,
        ),
        validator: widget.validator,
      );
    }

    return CommonDialog(
      wide: true,
      actions: [
        DialogActions(
          cancel: appLocalizations.cancel,
          confirm: appLocalizations.submit,
          onCancel: () => Navigator.of(context).pop(),
          onConfirm: _handleUpdate,
        ),
      ],
      title: title,
      child: Form(
        autovalidateMode: widget.autovalidateMode,
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 18,
          children: [
            if (labelText != null && labelText.isNotEmpty)
              SurgeField(label: labelText, child: buildTextField())
            else
              buildTextField(),
          ],
        ),
      ),
    );
  }
}
