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
    final description = dynamicColor
        ? context.appLocalizations.followMaterialYou(
            _schemeVariantLabel(context, schemeVariant),
          )
        : isLegacyGray
        ? context.appLocalizations.darkMonochromeStyle
        : context.appLocalizations.blueWhiteMonochromeStyle;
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
          subtitle: description,
          toggle: toggle,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 14),
          child: dynamicColor
              ? _SurgeSegmentedControl<DynamicSchemeVariant>(
                  value: schemeVariant,
                  items: [
                    _SegmentedItem(
                      value: DynamicSchemeVariant.monochrome,
                      iconData: SurgeIcons.contrast,
                      label: context.appLocalizations.monochrome,
                    ),
                    _SegmentedItem(
                      value: DynamicSchemeVariant.tonalSpot,
                      iconData: SurgeIcons.blur,
                      label: context.appLocalizations.tonal,
                    ),
                    _SegmentedItem(
                      value: DynamicSchemeVariant.content,
                      iconData: SurgeIcons.appearance,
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

String _schemeVariantLabel(
  BuildContext context,
  DynamicSchemeVariant schemeVariant,
) {
  return switch (schemeVariant) {
    DynamicSchemeVariant.monochrome => context.appLocalizations.monochrome,
    DynamicSchemeVariant.tonalSpot => context.appLocalizations.tonal,
    DynamicSchemeVariant.content => context.appLocalizations.contentColor,
    _ => context.appLocalizations.monochrome,
  };
}

class _PrimaryColorItem extends ConsumerStatefulWidget {
  const _PrimaryColorItem();

  @override
  ConsumerState<_PrimaryColorItem> createState() => _PrimaryColorItemState();
}

class _PrimaryColorItemState extends ConsumerState<_PrimaryColorItem> {
  int? _removablePrimaryColor;

  int _calcColumns(double maxWidth) {
    return max((maxWidth / 96).ceil(), 3);
  }

  Future<void> _handleReset() async {
    final res = await globalState.showMessage(
      danger: true,
      title: context.appLocalizations.colorSchemes,
      confirmText: context.appLocalizations.reset,
      message: TextSpan(
        text: (Localizations.localeOf(context).languageCode == 'zh'
            ? '恢复默认配色方案并移除自定义颜色？'
            : 'Restore the default color scheme and remove custom colors?'),
      ),
    );
    if (res != true) {
      return;
    }
    ref.read(themeSettingProvider.notifier).update((state) {
      return state.copyWith(
        primaryColors: defaultPrimaryColors,
        primaryColor: defaultPrimaryColor,
        schemeVariant: defaultDynamicSchemeVariant,
      );
    });
  }

  Future<void> _handleDel() async {
    final appLocalizations = context.appLocalizations;
    if (_removablePrimaryColor == null) {
      return;
    }
    final res = await globalState.showMessage(
      danger: true,
      title: appLocalizations.colorSchemes,
      confirmText: appLocalizations.delete,
      message: TextSpan(
        text: appLocalizations.deleteTip(Color(_removablePrimaryColor!).hex),
      ),
    );
    if (res != true) {
      return;
    }
    ref.read(themeSettingProvider.notifier).update((state) {
      final newPrimaryColors = List<int>.from(state.primaryColors)
        ..remove(_removablePrimaryColor);
      int? newPrimaryColor = state.primaryColor;
      if (state.primaryColor == _removablePrimaryColor) {
        if (newPrimaryColors.contains(defaultPrimaryColor)) {
          newPrimaryColor = defaultPrimaryColor;
        } else {
          newPrimaryColor = null;
        }
      }
      return state.copyWith(
        primaryColors: newPrimaryColors,
        primaryColor: newPrimaryColor,
      );
    });
    setState(() {
      _removablePrimaryColor = null;
    });
  }

  Future<void> _handleAdd() async {
    final appLocalizations = context.appLocalizations;
    final res = await globalState.showCommonDialog<int>(
      child: const _PaletteDialog(),
    );
    if (res == null) {
      return;
    }
    final isExists = ref.read(
      themeSettingProvider.select((state) => state.primaryColors.contains(res)),
    );
    if (isExists && mounted) {
      context.showNotifier(
        appLocalizations.existsTip(appLocalizations.colorSchemes),
      );
      return;
    }
    ref.read(themeSettingProvider.notifier).update((state) {
      return state.copyWith(
        primaryColors: List.from(state.primaryColors)..add(res),
      );
    });
  }

  Future<void> _handleChangeSchemeVariant() async {
    final schemeVariant = ref.read(
      themeSettingProvider.select((state) => state.schemeVariant),
    );
    final value = await globalState.showCommonDialog<DynamicSchemeVariant>(
      child: OptionsDialog<DynamicSchemeVariant>(
        title: context.appLocalizations.colorSchemes,
        options: DynamicSchemeVariant.values,
        textBuilder: (item) => Intl.message('${item.name}Scheme'),
        value: schemeVariant,
      ),
    );
    if (value == null) {
      return;
    }
    ref.read(themeSettingProvider.notifier).update((state) {
      return state.copyWith(schemeVariant: value);
    });
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final vm4 = ref.watch(
      themeSettingProvider.select(
        (state) => VM4(
          state.primaryColor,
          state.primaryColors,
          state.schemeVariant,
          state.primaryColor == defaultPrimaryColor &&
              intListEquality.equals(
                state.primaryColors,
                defaultPrimaryColors,
              ) &&
              state.schemeVariant == defaultDynamicSchemeVariant,
        ),
      ),
    );
    final primaryColor = vm4.a;
    final primaryColors = [null, ...vm4.b];
    final schemeVariant = vm4.c;
    final isEquals = vm4.d;

    return SliverToBoxAdapter(
      child: CommonPopScope(
        onPop: (context) {
          if (_removablePrimaryColor != null) {
            setState(() {
              _removablePrimaryColor = null;
            });
            return false;
          }
          return true;
        },
        child: ItemCard(
          info: Info(
            label: appLocalizations.themeColor,
            iconData: SurgeIcons.appearance,
          ),
          actions: genActions([
            if (_removablePrimaryColor == null)
              FilledButton(
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: _handleChangeSchemeVariant,
                child: Text(Intl.message('${schemeVariant.name}Scheme')),
              ),
            if (_removablePrimaryColor != null)
              FilledButton(
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () {
                  setState(() {
                    _removablePrimaryColor = null;
                  });
                },
                child: Text(appLocalizations.cancel),
              ),
            if (_removablePrimaryColor == null && !isEquals)
              IconButton.filledTonal(
                iconSize: 20,
                padding: const EdgeInsets.all(4),
                visualDensity: VisualDensity.compact,
                onPressed: _handleReset,
                icon: const SlIcon(SurgeIcons.replay),
              ),
          ], space: 8),
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            child: LayoutBuilder(
              builder: (_, constraints) {
                final columns = _calcColumns(constraints.maxWidth);
                final itemWidth =
                    (constraints.maxWidth - (columns - 1) * 16) / columns;
                return Wrap(
                  spacing: 16,
                  runSpacing: 16,
                  children: [
                    for (final color in primaryColors)
                      Container(
                        clipBehavior: Clip.none,
                        width: itemWidth,
                        height: itemWidth,
                        child: Stack(
                          alignment: Alignment.center,
                          clipBehavior: Clip.none,
                          children: [
                            EffectGestureDetector(
                              child: ColorSchemeBox(
                                isSelected: color == primaryColor,
                                primaryColor: color != null
                                    ? Color(color)
                                    : null,
                                onPressed: () {
                                  setState(() {
                                    _removablePrimaryColor = null;
                                  });
                                  ref
                                      .read(themeSettingProvider.notifier)
                                      .update(
                                        (state) =>
                                            state.copyWith(primaryColor: color),
                                      );
                                },
                              ),
                              onLongPress: () {
                                setState(() {
                                  _removablePrimaryColor = color;
                                });
                              },
                            ),
                            if (_removablePrimaryColor != null &&
                                _removablePrimaryColor == color)
                              Container(
                                color: Colors.white.opacity0,
                                padding: const EdgeInsets.all(8),
                                child: IconButton.filledTonal(
                                  onPressed: _handleDel,
                                  padding: const EdgeInsets.all(12),
                                  iconSize: 30,
                                  icon: SlIcon(
                                    color: context.colorScheme.primary,
                                    SurgeIcons.delete,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    if (_removablePrimaryColor == null)
                      Container(
                        width: itemWidth,
                        height: itemWidth,
                        padding: const EdgeInsets.all(4),
                        child: IconButton.filledTonal(
                          onPressed: _handleAdd,
                          iconSize: 32,
                          icon: SlIcon(
                            color: context.colorScheme.primary,
                            SurgeIcons.add,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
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
    final String process = '${(textScale.scale * 100).round()}%';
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
                value: textScale.scale,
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

class _PaletteDialog extends StatefulWidget {
  const _PaletteDialog();

  @override
  State<_PaletteDialog> createState() => _PaletteDialogState();
}

class _PaletteDialogState extends State<_PaletteDialog> {
  final _controller = ValueNotifier<ui.Color>(Colors.transparent);

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return CommonDialog(
      title: appLocalizations.palette,
      actions: [
        DialogActions(
          cancel: appLocalizations.cancel,
          onCancel: () => Navigator.pop(context),
          confirm: appLocalizations.save,
          onConfirm: () => Navigator.pop(context, _controller.value.toARGB32()),
        ),
      ],
      child: Column(
        children: [
          const SizedBox(height: 8),
          SizedBox(
            width: 250,
            height: 250,
            child: Palette(controller: _controller),
          ),
          const SizedBox(height: 24),
          ValueListenableBuilder(
            valueListenable: _controller,
            builder: (_, color, _) {
              return PrimaryColorBox(
                primaryColor: color,
                child: FilledButton(
                  onPressed: () {},
                  child: Text(_controller.value.hex),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
