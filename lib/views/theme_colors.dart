part of 'theme.dart';

enum _StaticThemePreset { blueWhite, grayBlack }

class _DynamicColorItem extends ConsumerWidget {
  const _DynamicColorItem();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeSettingProvider);
    final dynamicColor = theme.dynamicColor;
    final isLegacyGray =
        !dynamicColor && theme.primaryColor == legacyGraySeedColor;
    final staticPreset = isLegacyGray
        ? _StaticThemePreset.grayBlack
        : _StaticThemePreset.blueWhite;
    final schemeVariant = normalizeDynamicSchemeVariant(theme.schemeVariant);
    final toggle = SwitchDelegate(
      value: dynamicColor,
      onChanged: (value) {
        ref
            .read(themeSettingProvider.notifier)
            .update(
              (state) => state.copyWith(
                dynamicColor: value,
                primaryColor: value && state.primaryColor == defaultPrimaryColor
                    ? null
                    : state.primaryColor,
                schemeVariant: value
                    ? normalizeDynamicSchemeVariant(state.schemeVariant)
                    : state.schemeVariant,
              ),
            );
      },
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ToolDetailRow(
          ToolSymbol.color,
          context.appLocalizations.dynamicColor,
          toggle: toggle,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 14),
          child: dynamicColor
              ? SurgeSegmentedControl<DynamicSchemeVariant>(
                  value: schemeVariant,
                  items: [
                    SurgeSegmentedItem(
                      value: DynamicSchemeVariant.monochrome,
                      label: context.appLocalizations.monochrome,
                    ),
                    SurgeSegmentedItem(
                      value: DynamicSchemeVariant.tonalSpot,
                      label: context.appLocalizations.tonal,
                    ),
                    SurgeSegmentedItem(
                      value: DynamicSchemeVariant.content,
                      label: context.appLocalizations.contentColor,
                    ),
                  ],
                  onChanged: (value) {
                    ref
                        .read(themeSettingProvider.notifier)
                        .update(
                          (state) => state.copyWith(
                            dynamicColor: true,
                            schemeVariant: value,
                          ),
                        );
                  },
                )
              : _SurgeSegmentedControl<_StaticThemePreset>(
                  value: staticPreset,
                  items: [
                    _SegmentedItem(
                      value: _StaticThemePreset.blueWhite,
                      iconData: SurgeIcons.water,
                      label: context.appLocalizations.blueWhiteMonochrome,
                    ),
                    _SegmentedItem(
                      value: _StaticThemePreset.grayBlack,
                      iconData: SurgeIcons.contrast,
                      label: context.appLocalizations.darkMonochrome,
                    ),
                  ],
                  onChanged: (value) {
                    ref
                        .read(themeSettingProvider.notifier)
                        .update(
                          (state) => switch (value) {
                            _StaticThemePreset.blueWhite => state.copyWith(
                              dynamicColor: false,
                              primaryColor: null,
                            ),
                            _StaticThemePreset.grayBlack => state.copyWith(
                              dynamicColor: false,
                              primaryColor: legacyGraySeedColor,
                            ),
                          },
                        );
                  },
                ),
        ),
      ],
    );
  }
}

class _TextScaleFactorItem extends ConsumerWidget {
  const _TextScaleFactorItem();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final surge = SurgeTheme.of(context);
    final textScale = ref.watch(
      themeSettingProvider.select((state) => state.textScale),
    );
    final clampedScale = textScale.scale.isFinite
        ? textScale.scale.clamp(minTextScale, maxTextScale).toDouble()
        : 1.0;
    final String process = '${(clampedScale * 100).round()}%';
    return Column(
      children: [
        ToolDetailRow(
          ToolSymbol.text,
          appLocalizations.textScale,
          detail: process,
          toggle: SwitchDelegate(
            value: textScale.enable,
            onChanged: (value) => ref
                .read(themeSettingProvider.notifier)
                .update((state) => state.copyWith.textScale(enable: value)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
          child: SizedBox(
            height: 48,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                thumbShape: const RoundSliderThumbShape(
                  enabledThumbRadius: 9,
                  elevation: 2,
                ),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 20),
                activeTrackColor: surge.primary,
                inactiveTrackColor: surge.separator,
              ),
              child: Slider(
                padding: const EdgeInsets.symmetric(horizontal: 9),
                min: minTextScale,
                max: maxTextScale,
                value: clampedScale,
                onChanged: textScale.enable
                    ? (value) => ref
                          .read(themeSettingProvider.notifier)
                          .update(
                            (state) => state.copyWith.textScale(scale: value),
                          )
                    : null,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
