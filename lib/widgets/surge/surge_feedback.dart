import 'package:fl_clash/common/icons.dart';
import 'package:fl_clash/theme/typography/type_scale.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:flutter/material.dart';

import 'surge_theme_extension.dart';

enum SurgeFeedbackTone { info, success, error }

class SurgeFeedback extends StatelessWidget {
  const SurgeFeedback({
    super.key,
    required this.message,
    this.tone = SurgeFeedbackTone.info,
    this.action,
    this.maxLines,
    this.compact = false,
  });

  final String message;
  final SurgeFeedbackTone tone;
  final Widget? action;
  final int? maxLines;
  final bool compact;

  // Balance only an unusually short second line when the action is below.
  // Reflow the original text so shaping, punctuation and semantics stay intact.
  Widget _stackedLabel(
    BuildContext context,
    Widget label,
    TextStyle style,
    double width,
  ) {
    if (tone != SurgeFeedbackTone.info || maxLines == 1 || width <= 0) {
      return label;
    }
    final painter = TextPainter(
      text: TextSpan(text: message, style: style),
      textDirection: Directionality.of(context),
      locale: Localizations.maybeLocaleOf(context),
      maxLines: 2,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: width);
    try {
      final lines = painter.computeLineMetrics();
      if (painter.didExceedMaxLines ||
          lines.length != 2 ||
          lines.first.hardBreak ||
          lines.last.width >= lines.first.width / 2) {
        return label;
      }
      var lower = (lines.first.width + lines.last.width) / 2;
      var upper = width;
      for (var i = 0; i < 6 && upper - lower > 1; i++) {
        final mid = (lower + upper) / 2;
        painter.layout(maxWidth: mid);
        if (painter.didExceedMaxLines) {
          lower = mid;
        } else {
          upper = mid;
        }
      }
      return Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: upper),
          child: label,
        ),
      );
    } finally {
      painter.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final surge = theme.extension<SurgeTheme>();
    final ink = surge?.textPrimary ?? theme.colorScheme.onSurface;
    final base =
        surge?.elevatedCard ??
        (dark ? const Color(0xff2b2b2a) : const Color(0xfffcfcfa));
    final narrow =
        compact &&
        MediaQuery.sizeOf(context).width <= 360 &&
        message.length > 11;
    final style =
        (narrow
                ? SlclashTypeScale.compactDescription
                : SlclashTypeScale.itemLabel)
            .copyWith(color: ink);
    final text = Text(
      message,
      style: style,
      textAlign: compact ? TextAlign.center : null,
      maxLines: compact ? 1 : maxLines,
      overflow: compact || maxLines != null ? TextOverflow.ellipsis : null,
      textScaler: compact
          ? MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15)
          : null,
    );
    final lineHeight =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;
    final label = tone == SurgeFeedbackTone.info
        ? text
        : Stack(
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 28),
                child: text,
              ),
              PositionedDirectional(
                start: 0,
                top: 0,
                bottom: 0,
                width: 19,
                child: LayoutBuilder(
                  builder: (context, bounds) {
                    // Text has already set the stack height. Allow for line rounding.
                    final long = bounds.maxHeight > lineHeight * 2.5;
                    return Align(
                      alignment: long ? Alignment.topCenter : Alignment.center,
                      child: SizedBox(
                        height: lineHeight,
                        child: Center(
                          child: SlIcon(
                            tone == SurgeFeedbackTone.success
                                ? SurgeIcons.successOutline
                                : SurgeIcons.errorOutline,
                            size: 19,
                            renewal: true,
                            color: tone == SurgeFeedbackTone.success
                                ? surge?.green ??
                                      (dark
                                          ? const Color(0xff51b969)
                                          : const Color(0xff237a3b))
                                : surge?.red ?? theme.colorScheme.error,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
    final messageStyle = theme.textTheme.bodyMedium!.merge(style);
    final actionStyle = theme.textTheme.bodyMedium!
        .merge(SlclashTypeScale.sheetRowTitle)
        .copyWith(color: surge?.primary ?? theme.colorScheme.primary);
    final button = action == null
        ? null
        : TextButtonTheme(
            data: TextButtonThemeData(
              style: TextButton.styleFrom(
                foregroundColor: surge?.primary ?? theme.colorScheme.primary,
                textStyle: actionStyle,
                alignment: Alignment.center,
                minimumSize: const Size(64, kMinInteractiveDimension),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
            ),
            child: action!,
          );
    return Material(
      type: MaterialType.transparency,
      child: Container(
        constraints: compact
            ? const BoxConstraints(maxWidth: 500, minHeight: 36, maxHeight: 40)
            : const BoxConstraints(maxWidth: 500, minHeight: 46),
        padding: compact
            // Keep long notices clear of toolbar actions on narrow phones.
            ? EdgeInsets.symmetric(
                horizontal: narrow && button == null ? 6 : 14,
                vertical: 7,
              )
            : button == null
            ? const EdgeInsets.symmetric(horizontal: 16, vertical: 12)
            : const EdgeInsets.fromLTRB(16, 6, 6, 6),
        decoration: BoxDecoration(
          color: base.withValues(alpha: 1),
          borderRadius: BorderRadius.circular(compact ? 20 : 18),
          border: Border.all(
            color: ink.withValues(alpha: dark ? .16 : .12),
            width: .7,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? .19 : .08),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: button == null
            ? label
            : compact
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: label),
                  const SizedBox(width: 8),
                  Flexible(child: button),
                ],
              )
            : LayoutBuilder(
                builder: (context, bounds) {
                  final scaler = MediaQuery.textScalerOf(context);
                  double lineWidth(String value, TextStyle font) {
                    final painter = TextPainter(
                      text: TextSpan(text: value, style: font),
                      textDirection: Directionality.of(context),
                      locale: Localizations.maybeLocaleOf(context),
                      maxLines: 1,
                      textScaler: scaler,
                    )..layout();
                    final width = painter.didExceedMaxLines
                        ? double.infinity
                        : painter.width;
                    painter.dispose();
                    return width;
                  }

                  final maxButtonWidth = bounds.maxWidth * .4;
                  final actionText = switch (action) {
                    TextButton(child: Text(:final data)) => data,
                    _ => null,
                  };
                  final buttonWidth = actionText == null
                      ? maxButtonWidth
                      : (lineWidth(actionText, actionStyle) + 20).clamp(
                          64.0,
                          double.infinity,
                        );
                  if (bounds.maxWidth < 270 ||
                      scaler.scale(1) > 1.35 ||
                      buttonWidth > maxButtonWidth) {
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 6, right: 10),
                          child: _stackedLabel(
                            context,
                            label,
                            messageStyle,
                            bounds.maxWidth - 10,
                          ),
                        ),
                        button,
                      ],
                    );
                  }
                  // Match actual alphabetic baselines for a single line only.
                  // Wrapped messages stay centered against the whole button.
                  final singleLine =
                      tone == SurgeFeedbackTone.info &&
                      lineWidth(message, messageStyle) + buttonWidth + 8 <=
                          bounds.maxWidth;
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: singleLine
                        ? CrossAxisAlignment.baseline
                        : CrossAxisAlignment.center,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Flexible(child: label),
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: maxButtonWidth),
                        child: button,
                      ),
                    ],
                  );
                },
              ),
      ),
    );
  }
}

// Use a page-local messenger so pending messages never follow a popped route.
void showPageFeedback(
  BuildContext context,
  ScaffoldMessengerState messenger, {
  required String message,
  required SurgeFeedbackTone tone,
  required bool renewal,
}) {
  final duration = Duration(seconds: tone == SurgeFeedbackTone.success ? 2 : 5);
  messenger.removeCurrentSnackBar();
  messenger.showSnackBar(
    renewal
        ? SnackBar(
            duration: duration,
            elevation: 0,
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.transparent,
            padding: EdgeInsets.zero,
            clipBehavior: Clip.none,
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            content: Theme(
              data: Theme.of(context),
              child: Center(
                heightFactor: 1,
                child: SurgeFeedback(message: message, tone: tone),
              ),
            ),
          )
        : SnackBar(content: Text(message), duration: duration),
    snackBarAnimationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
  );
}
