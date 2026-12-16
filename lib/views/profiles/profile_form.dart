import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/widgets/sheet_glass_scope.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/material.dart';

import 'url_import_decoration.dart';

const bool useR38 = uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R38');

// The interval field can disappear before its controller is disposed.
Duration profileUpdateDuration({
  required bool enabled,
  required String minutes,
  required Duration fallback,
}) {
  if (!enabled) return fallback;
  final value = int.tryParse(minutes);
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
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : SurgeMotion.reveal;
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
                  !importing && (value == null || value.isEmpty)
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
                  if (!text.isUrl) {
                    return importing
                        ? strings.urlTip('').trim()
                        : strings.profileUrlInvalidValidationDesc;
                  }
                  return null;
                },
              ),
            ),
            const SizedBox(height: 18),
            _updateGroup(context, motion),
          ],
          if (fileActions != null)
            AnimatedSize(
              duration: motion,
              alignment: Alignment.topCenter,
              child: fileActions!,
            ),
        ],
      ),
    );
  }

  Widget _updateGroup(BuildContext context, Duration motion) {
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
          AnimatedSize(
            alignment: Alignment.topCenter,
            duration: motion,
            curve: SurgeMotion.stateCurve,
            child: !autoUpdate
                ? const SizedBox(width: double.infinity)
                : _interval(context),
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
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.interval,
                  style: context.typography.controlLabel.copyWith(
                    color: surge.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                flex: 2,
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
                      if (int.tryParse(value) == null) {
                        return strings
                            .profileAutoUpdateIntervalInvalidValidationDesc;
                      }
                      return null;
                    },
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
