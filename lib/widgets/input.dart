import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';

import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/app_bar/sl_app_bar_action.dart';
import 'package:fl_clash/widgets/dialog.dart';

import 'package:fl_clash/widgets/null_status.dart';
import 'package:fl_clash/widgets/pop_scope.dart';
import 'package:fl_clash/widgets/scaffold.dart';
import 'package:fl_clash/widgets/sheet_glass_controls.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';

import 'effect.dart';
import 'list.dart';

part 'input_dialogs.dart';
part 'entry_editors.dart';
part 'entry_fields.dart';

InputDecoration surgeInputDecoration(
  BuildContext context, {
  String? labelText,
  String? hintText,
  String? suffixText,
  String? helperText,
  Widget? prefixIcon,
  Widget? suffixIcon,
  EdgeInsetsGeometry? contentPadding,
  bool useFloatingLabel = false,
  bool dialogGlass = false,
}) {
  final surge = SurgeTheme.of(context);
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final fillColor = dialogGlass
      ? CommonDialog.fieldFill(context)
      : isDark
      ? Color.lerp(surge.fill, surge.card, 0.10)!
      : surge.fill;
  final borderSide = BorderSide(
    color: isDark
        ? surge.separator.withValues(alpha: 0.36)
        : surge.separator.withValues(alpha: 0.82),
    width: 0.7,
  );
  final radius = BorderRadius.circular(surge.radii.card);
  final border = OutlineInputBorder(
    borderRadius: radius,
    borderSide: borderSide,
  );
  final focusedBorder = OutlineInputBorder(
    borderRadius: radius,
    borderSide: BorderSide(
      color: surge.primary.withValues(alpha: 0.42),
      width: 1.2,
    ),
  );
  final errorBorder = OutlineInputBorder(
    borderRadius: radius,
    borderSide: BorderSide(
      color: surge.red.withValues(alpha: 0.72),
      width: 1.2,
    ),
  );
  final hintStyle = context.typography.body.copyWith(
    color: surge.textSecondary.withValues(alpha: 0.68),
  );

  final input = InputDecoration(
    filled: true,
    fillColor: fillColor,
    border: border,
    enabledBorder: border,
    disabledBorder: border,
    focusedBorder: focusedBorder,
    errorBorder: errorBorder,
    focusedErrorBorder: errorBorder,
    isDense: true,
    contentPadding:
        contentPadding ??
        const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
    hintText: hintText ?? (useFloatingLabel ? null : labelText),
    labelText: useFloatingLabel ? labelText : null,
    hintStyle: hintStyle,
    labelStyle: hintStyle,
    floatingLabelStyle: context.typography.supporting.copyWith(
      color: surge.primary,
    ),
    errorStyle: context.typography.supporting.copyWith(color: surge.red),
    helperText: helperText,
    helperStyle: context.typography.supporting.copyWith(
      color: surge.textSecondary,
    ),
    prefixIcon: prefixIcon,
    prefixIconColor: surge.textSecondary,
    suffixIcon: suffixIcon,
    suffixIconColor: surge.textSecondary,
    suffixText: suffixText,
  );
  return sheetGlassInput(context, input);
}

class SurgeDialogActionButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool primary;

  const SurgeDialogActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.primary = false,
  });

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final background = primary
        ? (onPressed == null
              ? surge.primary.withValues(alpha: 0.24)
              : surge.primary)
        : Color.alphaBlend(
            surge.textPrimary.withValues(
              alpha: surge.brightness == Brightness.dark ? .22 : .135,
            ),
            surge.card,
          );
    final foreground = primary
        ? surge.onPrimary.withValues(alpha: onPressed == null ? 0.62 : 1)
        : surge
              .readableInk(surge.textPrimary, background, minimum: 5.5)
              .withValues(alpha: onPressed == null ? 0.42 : 1);
    return Expanded(
      child: SizedBox(
        height: 45,
        child: FilledButton(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            elevation: 0,
            minimumSize: const Size.fromHeight(45),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            backgroundColor: background,
            side: primary
                ? null
                : BorderSide(
                    color: surge.textPrimary.withValues(alpha: .18),
                    width: surge.spacing.hairline,
                  ),
            foregroundColor: foreground,
            disabledBackgroundColor: background,
            disabledForegroundColor: foreground,
            textStyle: context.typography.controlLabel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(surge.radii.card),
            ),
          ),
          child: Text(label, maxLines: 2, textAlign: TextAlign.center),
        ),
      ),
    );
  }
}

class SurgeDialogActionRow extends StatelessWidget {
  final String cancelLabel;
  final String submitLabel;
  final VoidCallback onCancel;
  final VoidCallback? onSubmit;

  const SurgeDialogActionRow({
    super.key,
    required this.cancelLabel,
    required this.submitLabel,
    required this.onCancel,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SurgeDialogActionButton(label: cancelLabel, onPressed: onCancel),
        const SizedBox(width: 14),
        SurgeDialogActionButton(
          label: submitLabel,
          onPressed: onSubmit,
          primary: true,
        ),
      ],
    );
  }
}

class SurgeField extends StatelessWidget {
  const SurgeField({
    super.key,
    required this.label,
    required this.child,
    this.helperText,
  });

  final String label;
  final Widget child;
  final String? helperText;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelColor = isDark
        ? surge.textSecondary
        : Color.lerp(surge.textSecondary, surge.textPrimary, 0.22)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 7),
          child: Text(
            label,
            style: context.typography.controlLabel.copyWith(color: labelColor),
          ),
        ),
        child,
        if (helperText != null) ...[
          const SizedBox(height: 7),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Text(
              helperText!,
              style: context.typography.supporting.copyWith(
                color: surge.textSecondary,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class SurgeToggleFieldRow extends StatelessWidget {
  const SurgeToggleFieldRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fillColor = isDark
        ? Color.lerp(surge.fill, surge.card, 0.10)!
        : surge.fill;
    final radius = BorderRadius.circular(surge.radii.card);
    final border = Border.all(
      color: isDark
          ? surge.separator.withValues(alpha: 0.36)
          : surge.separator.withValues(alpha: 0.82),
      width: 0.7,
    );
    final glass = sheetGlassDecoration(
      context,
      radius: radius,
      borderWidth: 0.7,
    );
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          onChanged(!value);
        },
        borderRadius: radius,
        child: AnimatedContainer(
          duration: SurgeMotion.state,
          curve: SurgeMotion.stateCurve,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          decoration:
              glass ??
              BoxDecoration(
                color: fillColor,
                borderRadius: radius,
                border: border,
              ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: context.typography.rowTitle.copyWith(
                        color: surge.textPrimary,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.typography.supporting.copyWith(
                          color: surge.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              SurgeSwitch(
                value: value,
                onChanged: onChanged,
                glass: glass != null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SurgeInlineTextFormField extends StatelessWidget {
  final TextEditingController? controller;
  final String? initialValue;
  final String? hintText;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onFieldSubmitted;
  final TextInputAction? textInputAction;
  final int maxLines;
  final double maxWidth;

  const SurgeInlineTextFormField({
    super.key,
    this.controller,
    this.initialValue,
    this.hintText,
    this.keyboardType,
    this.inputFormatters,
    this.onChanged,
    this.onFieldSubmitted,
    this.textInputAction,
    this.maxLines = 1,
    this.maxWidth = 240,
  });

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final radius = BorderRadius.circular(surge.radii.smallCard);
    final border = OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide.none,
    );
    final focusedBorder = OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(
        color: surge.primary.withValues(alpha: 0.38),
        width: 1,
      ),
    );
    return ConstrainedBox(
      constraints: BoxConstraints(minWidth: 96, maxWidth: maxWidth),
      child: SizedBox(
        height: 36,
        child: TextFormField(
          controller: controller,
          initialValue: controller == null ? initialValue : null,
          keyboardType: keyboardType,
          inputFormatters: inputFormatters,
          onChanged: onChanged,
          onFieldSubmitted: onFieldSubmitted,
          textInputAction: textInputAction,
          textAlign: TextAlign.end,
          maxLines: maxLines,
          minLines: 1,
          style: context.typography.body.copyWith(color: surge.textPrimary),
          decoration: InputDecoration(
            filled: true,
            fillColor: surge.fill.withValues(alpha: 0.72),
            hoverColor: Colors.transparent,
            border: border,
            enabledBorder: border,
            disabledBorder: border,
            focusedBorder: focusedBorder,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 8,
            ),
            hintText: hintText,
            hintStyle: context.typography.body.copyWith(
              color: surge.textSecondary.withValues(alpha: 0.72),
            ),
          ),
        ),
      ),
    );
  }
}
