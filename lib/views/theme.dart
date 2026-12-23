// ignore_for_file: deprecated_member_use

import 'dart:math';
import 'dart:ui' as ui;

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'launcher_icon.dart';
import 'tool_detail.dart';

part 'theme_colors.dart';

class ThemeModeItem {
  final ThemeMode themeMode;
  final IconData iconData;
  final String label;

  const ThemeModeItem({
    required this.themeMode,
    required this.iconData,
    required this.label,
  });
}

class _SegmentedItem<T> {
  final T value;
  final IconData iconData;
  final String label;

  const _SegmentedItem({
    required this.value,
    required this.iconData,
    required this.label,
  });
}

class ThemeView extends StatelessWidget {
  const ThemeView({super.key});

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final surge = SurgeTheme.of(context);
    return CommonScaffold(
      title: appLocalizations.theme,
      backgroundColor: surge.background,
      body: const ToolDetailList(
        children: [
          ToolDetailGroup(
            children: [
              _ThemeModeItem(),
              _DynamicColorItem(),
              LauncherIconItem(),
              _TextScaleFactorItem(),
            ],
          ),
        ],
      ),
    );
  }
}

class ItemCard extends StatelessWidget {
  final Widget child;
  final Info info;
  final List<Widget> actions;

  const ItemCard({
    super.key,
    required this.info,
    required this.child,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: surge.spacing.pagePadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    info.label,
                    style: context.typography.supporting.copyWith(
                      color: surge.textSecondary,
                    ),
                  ),
                ),
                if (actions.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Row(mainAxisSize: MainAxisSize.min, children: actions),
                ],
              ],
            ),
          ),
          SurgeCard(
            borderRadius: surge.radii.list,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shadow: false,
            child: child,
          ),
        ],
      ),
    );
  }
}

class _ThemeModeItem extends ConsumerWidget {
  const _ThemeModeItem();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final surge = SurgeTheme.of(context);
    final themeMode = ref.watch(
      themeSettingProvider.select((state) => state.themeMode),
    );
    final List<ThemeModeItem> themeModeItems = [
      ThemeModeItem(
        iconData: SurgeIcons.loading,
        label: appLocalizations.auto,
        themeMode: ThemeMode.system,
      ),
      ThemeModeItem(
        iconData: SurgeIcons.themeLight,
        label: appLocalizations.light,
        themeMode: ThemeMode.light,
      ),
      ThemeModeItem(
        iconData: SurgeIcons.themeDark,
        label: appLocalizations.dark,
        themeMode: ThemeMode.dark,
      ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const ToolSymbolIcon(ToolSymbol.appearance),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  appLocalizations.themeMode,
                  style: context.typography.toolTileTitle.copyWith(
                    color: surge.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _SurgeThemeModeControl(
            value: themeMode,
            items: themeModeItems,
            onChanged: (value) {
              ref
                  .read(themeSettingProvider.notifier)
                  .update((state) => state.copyWith(themeMode: value));
            },
          ),
        ],
      ),
    );
  }
}

class _SurgeThemeModeControl extends StatelessWidget {
  const _SurgeThemeModeControl({
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final ThemeMode value;
  final List<ThemeModeItem> items;
  final ValueChanged<ThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return _SurgeSegmentedControl<ThemeMode>(
      value: value,
      items: [
        for (final item in items)
          _SegmentedItem(
            value: item.themeMode,
            iconData: item.iconData,
            label: item.label,
          ),
      ],
      onChanged: onChanged,
    );
  }
}

class _SurgeSegmentedControl<T> extends StatelessWidget {
  const _SurgeSegmentedControl({
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final T value;
  final List<_SegmentedItem<T>> items;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final selectedIndex = items
        .indexWhere((item) => item.value == value)
        .clamp(0, items.length - 1);
    final surge = SurgeTheme.of(context);
    final dark = surge.brightness == Brightness.dark;
    final track = Color.alphaBlend(
      surge.textPrimary.withValues(alpha: dark ? .065 : .13),
      surge.card,
    );
    final indicator = dark
        ? Color.alphaBlend(surge.textPrimary.withValues(alpha: .23), surge.card)
        : Colors.white;
    final active = surge.readableInk(surge.textPrimary, indicator);
    final inactive = surge.readableInk(surge.textSecondary, track);
    final radius = BorderRadius.circular(surge.radii.button);
    return Container(
      key: const ValueKey('theme-choice-track'),
      padding: const EdgeInsets.all(3),
      decoration: ShapeDecoration(color: track, shape: const StadiumBorder()),
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedAlign(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : SurgeMotion.container,
              curve: SurgeMotion.stateCurve,
              alignment: AlignmentDirectional(
                -1 + 2 * selectedIndex / (items.length - 1),
                0,
              ),
              child: FractionallySizedBox(
                widthFactor: 1 / items.length,
                heightFactor: 1,
                child: DecoratedBox(
                  key: const ValueKey('theme-choice-indicator'),
                  decoration: ShapeDecoration(
                    color: indicator,
                    shape: const StadiumBorder(),
                  ),
                ),
              ),
            ),
          ),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, item) in items.indexed)
                  Expanded(
                    child: Semantics(
                      selected: i == selectedIndex,
                      inMutuallyExclusiveGroup: true,
                      child: SurgePressable(
                        scaleFeedback: false,
                        borderRadius: radius,
                        onTap: () => onChanged(item.value),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 44),
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 8,
                          ),
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              if (item.value is _StaticThemePreset)
                                Container(
                                  width: 14,
                                  height: 14,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: surge.separator,
                                      width: 0.6,
                                    ),
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        item.value ==
                                                _StaticThemePreset.blueWhite
                                            ? const Color(0xff5089df)
                                            : const Color(0xff353638),
                                        const Color(0xfffafafa),
                                      ],
                                      stops: const [.49, .51],
                                    ),
                                  ),
                                )
                              else if (item.value is ThemeMode)
                                SlIcon(
                                  item.value == ThemeMode.system
                                      ? SurgeIcons.contrast
                                      : item.iconData,
                                  size: 17,
                                  color: i == selectedIndex ? active : inactive,
                                ),
                              Text(
                                item.label,
                                textAlign: TextAlign.center,
                                style:
                                    (i == selectedIndex
                                            ? context
                                                  .typography
                                                  .selectedModeTabLabel
                                            : context.typography.modeTabLabel)
                                        .copyWith(
                                          color: i == selectedIndex
                                              ? active
                                              : inactive,
                                        ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
