import 'dart:math';

import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_glass.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const useR50 = uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R50');

class CommonDialog extends ConsumerWidget {
  final bool wide;

  static Color fieldFill(BuildContext context) => Colors.white.withValues(
    alpha: Theme.of(context).brightness == Brightness.dark ? .09 : .62,
  );

  static BorderSide? secondaryEdge(BuildContext context) =>
      Theme.of(context).brightness == Brightness.light
      ? BorderSide(
          color: SurgeTheme.of(context).textPrimary.withValues(alpha: .14),
          width: .6,
        )
      : null;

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
    this.wide = false,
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
      final dark = Theme.of(context).brightness == Brightness.dark;
      final heading = Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 17),
        child: Semantics(
          namesRoute: true,
          header: true,
          child: Text(
            title,
            textAlign: TextAlign.center,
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
              actions?.isNotEmpty == true ? 0 : 18,
            ),
        child: child,
      );
      final footer = actions?.isNotEmpty == true
          ? Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
              child: OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: 10,
                overflowSpacing: 6,
                children: actions!,
              ),
            )
          : null;
      // Let the focused field see the final viewport during keyboard resize.
      return Dialog(
        insetAnimationDuration:
            wide && MediaQuery.viewInsetsOf(context).bottom > 0
            ? Duration.zero
            : const Duration(milliseconds: 100),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        constraints: BoxConstraints(
          minWidth: 0,
          maxWidth: wide || overrideScroll ? 324 : 312,
          maxHeight: 620,
        ),
        backgroundColor:
            backgroundColor ??
            SurgeGlass.neutral(surge.card).withValues(alpha: dark ? .78 : .76),
        elevation: 10,
        shadowColor: Colors.black.withValues(alpha: dark ? .34 : .17),
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: Colors.white.withValues(alpha: dark ? .22 : .82),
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
          side: primary ? null : CommonDialog.secondaryEdge(context),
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
    this.wide = false,
    required this.title,
    required this.message,
    required this.confirm,
    this.cancel,
    this.danger = false,
  });
  final bool wide;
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
      wide: wide,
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
