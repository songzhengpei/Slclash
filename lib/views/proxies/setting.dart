import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/widgets/sheet_glass_controls.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'proxy_toolbar.dart';

class ProxiesSetting extends ConsumerWidget {
  const ProxiesSetting({super.key, this.columns, this.onColumnsChanged});

  final int? columns;
  final ValueChanged<int>? onColumnsChanged;

  String _sortLabel(BuildContext context, ProxiesSortType type) {
    final appLocalizations = context.appLocalizations;
    return switch (type) {
      ProxiesSortType.none => appLocalizations.defaultText,
      ProxiesSortType.delay => appLocalizations.delay,
      ProxiesSortType.name => appLocalizations.name,
    };
  }

  IconData _sortIcon(ProxiesSortType type) {
    return switch (type) {
      ProxiesSortType.none => SurgeIcons.sort,
      ProxiesSortType.delay => SurgeIcons.networkPing,
      ProxiesSortType.name => SurgeIcons.sortAlphabetically,
    };
  }

  String _iconStyleLabel(BuildContext context, ProxiesIconStyle style) {
    final appLocalizations = context.appLocalizations;
    return switch (style) {
      ProxiesIconStyle.standard => appLocalizations.standard,
      ProxiesIconStyle.none => appLocalizations.none,
      ProxiesIconStyle.icon => appLocalizations.onlyIcon,
    };
  }

  IconData _iconStyleIcon(ProxiesIconStyle style) {
    return switch (style) {
      ProxiesIconStyle.standard => SurgeIcons.agenda,
      ProxiesIconStyle.none => SurgeIcons.alignLeft,
      ProxiesIconStyle.icon => SurgeIcons.apps,
    };
  }

  void _setListStyle(WidgetRef ref) {
    ref.read(proxiesStyleSettingProvider.notifier).update((state) {
      return state.copyWith(type: ProxiesType.list);
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final state = ref.watch(proxiesStyleSettingProvider);

    if (state.type != ProxiesType.list) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) _setListStyle(ref);
      });
    }

    if (columns != null) {
      final zh = Localizations.localeOf(context).languageCode == 'zh';
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _SettingSegments(
              title: appLocalizations.columns,
              choices: [
                for (final count in [1, 2])
                  _Choice(
                    label: zh
                        ? (count == 1 ? '单列' : '双列')
                        : (count == 1 ? '1 column' : '2 columns'),
                    selected: columns == count,
                    icon: (ink) => CustomPaint(
                      size: const Size(18, 16),
                      painter: ProxyColumnGlyph(count, ink),
                    ),
                    onTap: onColumnsChanged == null && count == 2
                        ? null
                        : () => onColumnsChanged?.call(count),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            _SettingSegments(
              title: appLocalizations.sort,
              choices: [
                for (final item in ProxiesSortType.values)
                  _Choice(
                    label: _sortLabel(context, item),
                    icon: (ink) => Icon(_sortIcon(item), size: 18, color: ink),
                    selected: state.sortType == item,
                    onTap: () => ref
                        .read(proxiesStyleSettingProvider.notifier)
                        .update((value) => value.copyWith(sortType: item)),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            _SettingSegments(
              title: appLocalizations.iconStyle,
              choices: [
                for (final item in ProxiesIconStyle.values)
                  _Choice(
                    label: _iconStyleLabel(context, item),
                    icon: (ink) =>
                        Icon(_iconStyleIcon(item), size: 18, color: ink),
                    selected: state.iconStyle == item,
                    onTap: () => ref
                        .read(proxiesStyleSettingProvider.notifier)
                        .update((value) => value.copyWith(iconStyle: item)),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SettingSection(
            title: appLocalizations.sort,
            children: [
              for (final item in ProxiesSortType.values)
                _SettingOption(
                  icon: _sortIcon(item),
                  label: _sortLabel(context, item),
                  selected: state.sortType == item,
                  onTap: () {
                    ref.read(proxiesStyleSettingProvider.notifier).update((
                      state,
                    ) {
                      return state.copyWith(sortType: item);
                    });
                  },
                ),
            ],
          ),
          const SizedBox(height: 14),
          _SettingSection(
            title: appLocalizations.iconStyle,
            children: [
              for (final item in ProxiesIconStyle.values)
                _SettingOption(
                  icon: _iconStyleIcon(item),
                  label: _iconStyleLabel(context, item),
                  selected: state.iconStyle == item,
                  onTap: () {
                    ref.read(proxiesStyleSettingProvider.notifier).update((
                      state,
                    ) {
                      return state.copyWith(iconStyle: item);
                    });
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Choice {
  const _Choice({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Widget Function(Color ink) icon;
  final bool selected;
  final VoidCallback? onTap;
}

class _SettingSegments extends StatelessWidget {
  const _SettingSegments({required this.title, required this.choices});

  final String title;
  final List<_Choice> choices;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = surge.spacing.hairline;
    final labelStyle = context.typography.selectedModeTabLabel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 6, bottom: 7),
          child: Text(
            title,
            style: context.typography.rowTitle.copyWith(
              color: surge.textPrimary,
            ),
          ),
        ),
        LayoutBuilder(
          builder: (context, bounds) {
            final width = (bounds.maxWidth - 8) / choices.length;
            final stacked = choices.any((choice) {
              final painter = TextPainter(
                text: TextSpan(text: choice.label, style: labelStyle),
                textScaler: MediaQuery.textScalerOf(context),
                textDirection: Directionality.of(context),
              )..layout();
              final tooWide = painter.width + 62 > width;
              painter.dispose();
              return tooWide;
            });
            final vertical =
                MediaQuery.textScalerOf(context).scale(1) > 1.45 || width < 80;
            Widget option(_Choice choice) =>
                _Segment(choice: choice, stacked: stacked && !vertical);
            return DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: surge.textPrimary.withValues(alpha: dark ? .14 : .085),
                  width: line,
                ),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    surge.textPrimary.withValues(alpha: dark ? .105 : .024),
                    surge.textPrimary.withValues(alpha: dark ? .065 : .06),
                  ],
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: vertical
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final choice in choices) option(choice),
                        ],
                      )
                    : IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final choice in choices)
                              Expanded(child: option(choice)),
                          ],
                        ),
                      ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({required this.choice, required this.stacked});

  final _Choice choice;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final selected = choice.selected;
    final ink = surge.textPrimary.withValues(
      alpha: choice.onTap == null
          ? .36
          : selected
          ? 1
          : .76,
    );
    final style = selected
        ? context.typography.selectedModeTabLabel
        : context.typography.modeTabLabel;
    final radius = BorderRadius.circular(20);
    final text = Text(
      choice.label,
      textAlign: TextAlign.center,
      style: style.copyWith(color: ink),
    );
    final icon = choice.icon(ink);
    final decoration =
        sheetGlassDecoration(
          context,
          radius: radius,
          borderWidth: surge.spacing.hairline,
          accent: surge.primary,
        ) ??
        BoxDecoration(color: surge.card, borderRadius: radius);
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: SurgePressable(
        enabled: choice.onTap != null,
        onTap: choice.onTap,
        scaleFeedback: false,
        borderRadius: radius,
        child: DecoratedBox(
          decoration: selected ? decoration : const BoxDecoration(),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (stacked)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 5,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [icon, const SizedBox(height: 4), text],
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 8,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        icon,
                        const SizedBox(width: 6),
                        Flexible(child: text),
                      ],
                    ),
                  ),
                if (selected)
                  PositionedDirectional(
                    end: 6,
                    top: stacked ? 8 : null,
                    child: Icon(
                      SurgeIcons.confirm,
                      color: surge.primary,
                      size: 13,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingSection extends StatelessWidget {
  const _SettingSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Row(
            children: [
              Text(
                title,
                style: context.typography.rowTitle.copyWith(
                  color: surge.textPrimary,
                ),
              ),
            ],
          ),
        ),
        SurgeCard(
          padding: EdgeInsets.zero,
          borderRadius: 18,
          shadow: true,
          child: Column(children: children),
        ),
      ],
    );
  }
}

class _SettingOption extends StatelessWidget {
  const _SettingOption({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final foreground = selected ? surge.textPrimary : surge.textSecondary;
    final selectedFill = surge.selectedFill;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: selected ? selectedFill : surge.fill,
                  borderRadius: BorderRadius.circular(surge.radii.input),
                ),
                child: Icon(icon, size: 17, color: foreground),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.typography.rowTitle.copyWith(
                    color: surge.textPrimary,
                  ),
                ),
              ),
              SurgeSelectIndicator(
                selected: selected,
                size: 18,
                iconSize: 12,
                showCheck: false,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
