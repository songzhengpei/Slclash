import 'dart:math';

import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const useR50 = kProfileMode && bool.fromEnvironment('SLCLASH_R50');

class CommonDialog extends ConsumerWidget {
  final bool renewal;
  final String title;
  final Widget? child;
  final List<Widget>? actions;
  final EdgeInsets? padding;
  final bool overrideScroll;
  final Color? backgroundColor;

  const CommonDialog({
    super.key,
    required this.title,
    this.renewal = useR50,
    this.actions,
    this.child,
    this.padding,
    this.overrideScroll = false,
    this.backgroundColor,
  });

  @override
  Widget build(BuildContext context, ref) {
    if (renewal) {
      final surge = SurgeTheme.of(context);
      final heading = Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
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
      );
      final content = Padding(
        padding:
            padding ??
            EdgeInsets.fromLTRB(
              20,
              0,
              20,
              actions?.isNotEmpty == true ? 4 : 18,
            ),
        child: child,
      );
      final footer = actions?.isNotEmpty == true
          ? Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: 10,
                overflowSpacing: 6,
                children: actions!,
              ),
            )
          : null;
      // The route owns background filtering. Reserve only the available space
      // after Dialog has animated the keyboard insets.
      return Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        constraints: const BoxConstraints(
          minWidth: 0,
          maxWidth: 396,
          maxHeight: 620,
        ),
        backgroundColor: backgroundColor ?? surge.card,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: surge.separator.withValues(alpha: .72),
            width: surge.spacing.hairline,
          ),
        ),
        child: LayoutBuilder(
          builder: (context, bounds) {
            final compact =
                !overrideScroll &&
                (bounds.maxHeight < 280 ||
                    MediaQuery.textScalerOf(context).scale(1) > 1.55 ||
                    title.length > 36);
            return SizedBox(
              width: double.infinity,
              child: compact
                  ? SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [heading, content, ?footer],
                      ),
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        heading,
                        Flexible(
                          child: overrideScroll
                              ? content
                              : SingleChildScrollView(child: content),
                        ),
                        ?footer,
                      ],
                    ),
            );
          },
        ),
      );
    }
    final size = ref.watch(viewSizeProvider);
    final surge = SurgeTheme.of(context);
    return AlertDialog(
      title: Text(
        title,
        textAlign: TextAlign.center,
        style: context.typography.dialogTitle.copyWith(
          color: surge.textPrimary,
        ),
      ),
      actions: actions,
      contentPadding: padding,
      backgroundColor: backgroundColor ?? surge.card,
      surfaceTintColor: Colors.transparent,
      content: Container(
        constraints: BoxConstraints(
          maxHeight: min(size.height - 40, 500),
          maxWidth: 300,
        ),
        width: size.width - 40,
        child: !overrideScroll ? SingleChildScrollView(child: child) : child,
      ),
    );
  }
}

class CommonModal extends ConsumerWidget {
  final Widget? child;

  const CommonModal({super.key, this.child});

  @override
  Widget build(BuildContext context, ref) {
    final size = ref.watch(viewSizeProvider);
    final surge = SurgeTheme.of(context);
    return Center(
      child: Container(
        width: size.width * 0.85,
        height: size.height * 0.85,
        decoration: BoxDecoration(
          color: surge.card,
          borderRadius: BorderRadius.circular(12),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

class DialogActions extends StatelessWidget {
  const DialogActions({
    super.key,
    required this.confirm,
    required this.onConfirm,
    this.cancel,
    this.onCancel,
    this.danger = false,
  });
  final String confirm;
  final String? cancel;
  final VoidCallback? onConfirm;
  final VoidCallback? onCancel;
  final bool danger;
  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final labelStyle = context.typography.controlLabel;
    Widget button(String text, VoidCallback? onTap, bool primary) {
      final color = primary ? (danger ? surge.red : surge.primary) : surge.fill;
      final ink = primary
          ? (danger
                ? (color.computeLuminance() > .179
                      ? Colors.black
                      : Colors.white)
                : surge.onPrimary)
          : surge.textPrimary;
      return FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 46),
          backgroundColor: color,
          foregroundColor: ink,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          textStyle: labelStyle,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: Text(text, textAlign: TextAlign.center),
      );
    }

    return LayoutBuilder(
      builder: (context, bounds) {
        final submit = button(confirm, onConfirm, true);
        if (cancel == null) {
          return SizedBox(width: double.infinity, child: submit);
        }
        final dismiss = button(cancel!, onCancel, false);
        final stack = [cancel!, confirm].any((label) {
          final p = TextPainter(
            text: TextSpan(text: label, style: labelStyle),
            textScaler: MediaQuery.textScalerOf(context),
            textDirection: Directionality.of(context),
          )..layout();
          final wide = p.width + 28 > (bounds.maxWidth - 10) / 2;
          p.dispose();
          return wide;
        });
        if (stack) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [dismiss, submit],
          );
        }
        return Row(
          spacing: 10,
          children: [
            Expanded(child: dismiss),
            Expanded(child: submit),
          ],
        );
      },
    );
  }
}

class MessageDialog extends StatelessWidget {
  const MessageDialog({
    super.key,
    required this.title,
    required this.message,
    required this.confirm,
    this.cancel,
    this.danger = false,
  });
  final String title;
  final InlineSpan message;
  final String confirm;
  final String? cancel;
  final bool danger;
  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return CommonDialog(
      renewal: true,
      title: title,
      actions: [
        DialogActions(
          confirm: confirm,
          cancel: cancel,
          danger: danger,
          onCancel: () => Navigator.of(context).pop(false),
          onConfirm: () => Navigator.of(context).pop(true),
        ),
      ],
      child: SelectableText.rich(
        TextSpan(
          style: context.typography.body.copyWith(color: surge.textPrimary),
          children: [message],
        ),
      ),
    );
  }
}
