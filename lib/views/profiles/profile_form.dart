import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/widgets/sheet_glass_scope.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/material.dart';

import 'url_import_decoration.dart';

const bool useR38 = uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R38');

bool validProfileUrl(String value) {
  if (RegExp(r'\s').hasMatch(value)) return false;
  final uri = Uri.tryParse(value);
  return uri != null &&
      (uri.scheme == 'https' || uri.scheme == 'http') &&
      uri.host.isNotEmpty &&
      uri.port > 0 &&
      uri.port <= 65535;
}

// The scheduler adds this duration to the last update DateTime. Guard both
// Duration multiplication overflow and DateTime's upper bound.
int? parseProfileMinutes(String value) {
  final minutes = int.tryParse(value, radix: 10);
  if (minutes == null || minutes <= 0) return null;
  final latest = DateTime.fromMillisecondsSinceEpoch(
    8640000000000000,
    isUtc: true,
  );
  return minutes <= latest.difference(DateTime.now()).inMinutes
      ? minutes
      : null;
}

// The interval field can disappear before its controller is disposed.
Duration profileUpdateDuration({
  required bool enabled,
  required String minutes,
  required Duration fallback,
}) {
  if (!enabled) return fallback;
  final value = parseProfileMinutes(minutes);
  return value == null ? fallback : Duration(minutes: value);
}

class ProfileFormFields extends StatelessWidget {
  const ProfileFormFields({
    super.key,
    required this.label,
    required this.url,
    required this.minutes,
    required this.autoUpdate,
    required this.onUpdateChanged,
    this.onImport,
    this.fileActions,
  });

  final TextEditingController label;
  final TextEditingController? url;
  final TextEditingController minutes;
  final bool autoUpdate;
  final ValueChanged<bool> onUpdateChanged;
  final VoidCallback? onImport;
  final Widget? fileActions;

  @override
  Widget build(BuildContext context) {
    final strings = context.appLocalizations;
    final importing = onImport != null;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SurgeField(
            label: strings.name,
            child: TextFormField(
              controller: label,
              textInputAction: url == null
                  ? TextInputAction.done
                  : TextInputAction.next,
              decoration: urlImportDecoration(
                context,
                hintText: importing ? strings.optional : null,
              ).copyWith(errorMaxLines: 3),
              validator: (value) =>
                  !importing && (value == null || value.trim().isEmpty)
                  ? strings.profileNameNullValidationDesc
                  : null,
            ),
          ),
          if (url != null) ...[
            const SizedBox(height: 14),
            SurgeField(
              label: strings.url,
              child: TextFormField(
                controller: url,
                textInputAction: importing
                    ? TextInputAction.done
                    : TextInputAction.next,
                keyboardType: TextInputType.url,
                minLines: 1,
                maxLines: 4,
                decoration: urlImportDecoration(
                  context,
                  hintText: importing ? 'https://…' : null,
                ).copyWith(errorMaxLines: 3),
                onFieldSubmitted: importing ? (_) => onImport!() : null,
                validator: (value) {
                  final text = importing ? value?.trim() : value;
                  if (text == null || text.isEmpty) {
                    return importing
                        ? strings.emptyTip('').trim()
                        : strings.profileUrlNullValidationDesc;
                  }
                  if (!validProfileUrl(text)) {
                    return importing
                        ? strings.urlTip('').trim()
                        : strings.profileUrlInvalidValidationDesc;
                  }
                  return null;
                },
              ),
            ),
            const SizedBox(height: 18),
            _updateGroup(context),
          ],
          if (fileActions != null) _resize(context, fileActions!),
        ],
      ),
    );
  }

  Widget _resize(
    BuildContext context,
    Widget child, {
    Curve curve = Curves.linear,
  }) {
    // A zero-duration AnimatedSize can mark itself dirty during layout.
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return AnimatedSize(
      alignment: Alignment.topCenter,
      duration: SurgeMotion.reveal,
      curve: curve,
      child: child,
    );
  }

  Widget _updateGroup(BuildContext context) {
    final strings = context.appLocalizations;
    final surge = SurgeTheme.of(context);
    final decoration = urlImportDecoration(context);
    final border = decoration.enabledBorder! as OutlineInputBorder;
    return Material(
      color: decoration.fillColor,
      shape: RoundedRectangleBorder(
        side: border.borderSide,
        borderRadius: border.borderRadius,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          MergeSemantics(
            child: InkWell(
              onTap: () => onUpdateChanged(!autoUpdate),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        strings.autoUpdate,
                        style: context.typography.rowTitle.copyWith(
                          color: surge.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SurgeSwitch(
                      value: autoUpdate,
                      glass: SheetGlassScope.of(context),
                      onChanged: onUpdateChanged,
                    ),
                  ],
                ),
              ),
            ),
          ),
          _resize(
            context,
            !autoUpdate
                ? const SizedBox(width: double.infinity)
                : _interval(context),
            curve: SurgeMotion.stateCurve,
          ),
        ],
      ),
    );
  }

  Widget _interval(BuildContext context) {
    final strings = context.appLocalizations;
    final surge = SurgeTheme.of(context);
    final decoration = urlImportDecoration(context);
    final unit = Localizations.localeOf(context).languageCode == 'zh'
        ? '分钟'
        : 'min';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Column(
        children: [
          Divider(
            height: 1,
            thickness: .5,
            color: surge.textPrimary.withValues(alpha: .11),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, bounds) {
              const gap = 8.0;
              final available = bounds.maxWidth - gap;
              final labelStyle = context.resolveBoldText(
                context.typography.controlLabel.copyWith(
                  color: surge.textSecondary,
                ),
              );
              final painter = TextPainter(
                text: TextSpan(text: strings.interval, style: labelStyle),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
                locale: Localizations.localeOf(context),
              )..layout();
              final stacked = painter.width.ceil() > available / 3;
              painter.dispose();
              // Keep the same field mounted when width or text scale changes.
              // The input baseline excludes its validation message.
              return Flex(
                direction: stacked ? Axis.vertical : Axis.horizontal,
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: stacked
                    ? CrossAxisAlignment.start
                    : CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                spacing: gap,
                children: [
                  SizedBox(
                    width: stacked ? bounds.maxWidth : available / 3,
                    child: Text(strings.interval, style: labelStyle),
                  ),
                  SizedBox(
                    width: stacked ? bounds.maxWidth : available * 2 / 3,
                    child: Semantics(
                      label: strings.autoUpdateInterval,
                      child: TextFormField(
                        textAlign: TextAlign.end,
                        controller: minutes,
                        textInputAction: TextInputAction.done,
                        keyboardType: TextInputType.number,
                        decoration: decoration.copyWith(
                          errorMaxLines: 4,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          suffixText: ' $unit',
                          suffixStyle: context.typography.supporting.copyWith(
                            color: surge.textSecondary,
                          ),
                        ),
                        onFieldSubmitted: onImport == null
                            ? null
                            : (_) => onImport!(),
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return strings
                                .profileAutoUpdateIntervalNullValidationDesc;
                          }
                          if (parseProfileMinutes(value) == null) {
                            return strings
                                .profileAutoUpdateIntervalInvalidValidationDesc;
                          }
                          return null;
                        },
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
