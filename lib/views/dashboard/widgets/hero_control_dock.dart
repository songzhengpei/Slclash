import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/proxies/card.dart' show CompactProxyName;
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';

/// Both control plates let the full-card light through equally.
class HeroControlDock extends StatelessWidget {
  const HeroControlDock({
    super.key,
    required this.layout,
    required this.mode,
    required this.onChangeMode,
    required this.groupName,
    required this.nodeName,
    required this.onGroupTap,
    required this.onNodeTap,
  });

  final DashboardResponsiveLayout layout;
  final Mode mode;
  final FutureOr<void> Function(Mode) onChangeMode;
  final String groupName;
  final String nodeName;
  final VoidCallback onGroupTap;
  final VoidCallback? onNodeTap;

  @override
  Widget build(BuildContext context) {
    final labels = context.appLocalizations;
    final surge = SurgeTheme.of(context);
    final color = _plateBase(surge).withValues(alpha: .64);
    final rowHeight = layout.controlRowHeight;
    final hitHeight = layout.controlHitHeight;
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: color),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : SurgeDurations.selection,
      curve: Curves.easeOutCubic,
      builder: (context, plate, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HeroModeSegmentedControl(
            value: mode,
            items: [
              SurgeSegmentedItem(value: Mode.rule, label: labels.rule),
              SurgeSegmentedItem(value: Mode.direct, label: labels.direct),
              SurgeSegmentedItem(value: Mode.global, label: labels.global),
            ],
            onChanged: onChangeMode,
            hitHeight: hitHeight,
            trackHeight: rowHeight,
            outerRadius: layout.geometry(13),
            thumbRadius: layout.geometry(10),
            padding: EdgeInsets.all(layout.legacy(3)),
            plate: plate,
          ),
          if (layout.dockRowGap > 0) SizedBox(height: layout.dockRowGap),
          _HeroSelectorRow(
            layout: layout,
            groupName: groupName,
            nodeName: nodeName,
            onGroupTap: onGroupTap,
            onNodeTap: onNodeTap,
            hitHeight: hitHeight,
            visualHeight: rowHeight,
            plate: plate!,
          ),
        ],
      ),
    );
  }
}

Color _plateBase(SurgeTheme surge) => surge.brightness == Brightness.dark
    ? Color.lerp(surge.card, surge.fill, .60)!
    : surge.fill;

BoxDecoration _dockPlate(SurgeTheme surge, Color color, double radius) =>
    BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: surge.separator.withValues(alpha: .78),
        width: .7,
      ),
    );

/// The solid thumb covers the secondary text beneath it and reveals a
/// matching foreground through a single moving mask. Only the lower row
/// participates in hit testing and semantics.
class HeroModeSegmentedControl extends StatefulWidget {
  const HeroModeSegmentedControl({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    required this.hitHeight,
    required this.trackHeight,
    required this.outerRadius,
    required this.thumbRadius,
    required this.padding,
    this.plate,
  }) : assert(items.length > 0);

  final Mode value;
  final List<SurgeSegmentedItem<Mode>> items;
  final FutureOr<void> Function(Mode) onChanged;
  final double hitHeight;
  final double trackHeight;
  final double outerRadius;
  final double thumbRadius;
  final EdgeInsetsGeometry padding;
  final Color? plate;

  @override
  State<HeroModeSegmentedControl> createState() =>
      _HeroModeSegmentedControlState();
}

class _HeroModeSegmentedControlState extends State<HeroModeSegmentedControl> {
  Mode? _pending;
  int _request = 0;

  Future<void> _select(Mode mode) async {
    // Resolving a profile override can briefly rebuild the parent with its
    // old effective mode. Follow only the latest tap until the write settles.
    final request = ++_request;
    setState(() => _pending = mode);
    try {
      await widget.onChanged(mode);
    } finally {
      if (mounted && request == _request) {
        // Give the provider's watcher one frame to publish the result. If a
        // write was rejected, the confirmed value then takes precedence.
        await WidgetsBinding.instance.endOfFrame;
        if (mounted && request == _request) setState(() => _pending = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final plate = widget.plate ?? _plateBase(surge);
    final thumb = surge.brightness == Brightness.dark
        ? const Color(0xFF3B3C3F)
        : Colors.white;
    final primary = surge.selectionInk(thumb);
    final secondary = surge.readableInk(
      surge.textSecondary,
      Color.alphaBlend(plate, surge.card),
    );
    final style = DefaultTextStyle.of(
      context,
    ).style.merge(context.typography.rowTitle);
    final items = widget.items;
    final selected = _pending ?? widget.value;
    final slot = items.indexWhere((item) => item.value == selected);
    final direction = Directionality.of(context);
    final inset = widget.padding.resolve(direction);
    final start = direction == TextDirection.ltr ? inset.left : inset.right;

    // Each touch target owns a full-width slot. Its label is centered on
    // the corresponding, slightly shorter, thumb track.
    Widget label(int index, {required bool active}) {
      final shift = start - (index + .5) * inset.horizontal / items.length;
      final text = items[index].label;
      return Padding(
        padding: shift >= 0
            ? EdgeInsetsDirectional.only(start: 2 * shift)
            : EdgeInsetsDirectional.only(end: -2 * shift),
        child: Center(
          child: active
              ? RichText(
                  text: TextSpan(
                    text: text,
                    style: style.copyWith(color: primary),
                  ),
                  textScaler: MediaQuery.textScalerOf(context),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                )
              : Text(
                  text,
                  style: style.copyWith(color: secondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
        ),
      );
    }

    return SizedBox(
      height: widget.hitHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: SizedBox(
              height: widget.trackHeight,
              width: double.infinity,
              child: DecoratedBox(
                decoration: _dockPlate(surge, plate, widget.outerRadius),
              ),
            ),
          ),
          Row(
            children: [
              for (final (index, item) in items.indexed)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: index == slot,
                    inMutuallyExclusiveGroup: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _select(item.value),
                      child: label(index, active: false),
                    ),
                  ),
                ),
            ],
          ),
          IgnorePointer(
            child: ExcludeSemantics(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width =
                      (constraints.maxWidth - inset.horizontal) / items.length;
                  return TweenAnimationBuilder<double>(
                    tween: Tween(end: slot < 0 ? 0.0 : slot.toDouble()),
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : SurgeDurations.slide,
                    curve: SurgeMotion.stateCurve,
                    child: Row(
                      children: [
                        for (var i = 0; i < items.length; i++)
                          Expanded(child: label(i, active: true)),
                      ],
                    ),
                    builder: (context, position, foreground) {
                      final visual = direction == TextDirection.ltr
                          ? position
                          : items.length - 1 - position;
                      final rect = Rect.fromLTWH(
                        inset.left + visual * width,
                        (widget.hitHeight - widget.trackHeight) / 2 + inset.top,
                        width,
                        widget.trackHeight - inset.vertical,
                      );
                      return ClipRRect(
                        clipper: _ThumbClip(
                          RRect.fromRectAndRadius(
                            rect,
                            Radius.circular(widget.thumbRadius),
                          ),
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Positioned.fromRect(
                              rect: rect,
                              child: DecoratedBox(
                                decoration: BoxDecoration(color: thumb),
                              ),
                            ),
                            foreground!,
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ThumbClip extends CustomClipper<RRect> {
  const _ThumbClip(this.rect);

  final RRect rect;

  @override
  RRect getClip(Size size) => rect;

  @override
  bool shouldReclip(_ThumbClip oldClipper) => oldClipper.rect != rect;
}

class _HeroSelectorRow extends StatelessWidget {
  const _HeroSelectorRow({
    required this.layout,
    required this.groupName,
    required this.nodeName,
    required this.onGroupTap,
    required this.onNodeTap,
    required this.hitHeight,
    required this.visualHeight,
    required this.plate,
  });

  final DashboardResponsiveLayout layout;
  final String groupName;
  final String nodeName;
  final VoidCallback onGroupTap;
  final VoidCallback? onNodeTap;
  final double hitHeight;
  final double visualHeight;
  final Color plate;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final dark = surge.brightness == Brightness.dark;
    final labels = context.appLocalizations;
    final radiusValue = layout.geometry(13);
    final base = Color.alphaBlend(plate, surge.card);
    final primaryInk = surge.readableInk(surge.textPrimary, base);
    final chevronInk = surge.readableInk(surge.textSecondary, base);
    final disabledChevronInk = chevronInk.withValues(alpha: 0.35);
    final dividerColor = surge.separator;
    final labelStyle = context.typography.rowTitle.copyWith(color: primaryInk);
    final iconSize = layout.geometry(15);

    Widget buildHalf({
      required String semanticLabel,
      required String value,
      required VoidCallback? onTap,
      required bool leading,
    }) {
      final enabled = onTap != null;
      final pressRadius = leading
          ? BorderRadiusDirectional.horizontal(
              start: Radius.circular(radiusValue),
            )
          : BorderRadiusDirectional.horizontal(
              end: Radius.circular(radiusValue),
            );

      return Semantics(
        container: true,
        excludeSemantics: true,
        label: semanticLabel,
        value: value,
        button: true,
        enabled: enabled,
        onTap: onTap,
        child: Tooltip(
          message: value == '–' ? '' : value,
          excludeFromSemantics: true,
          child: SurgePressable(
            enabled: enabled,
            onTap: onTap,
            compact: true,
            scaleFeedback: false,
            borderRadius: pressRadius,
            overlayOpacity: dark ? 0.08 : 0.05,
            child: SizedBox(
              height: hitHeight,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: layout.geometry(10)),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: CompactProxyName(
                        name: value,
                        style: labelStyle,
                        inline: true,
                        refined: true,
                        trailingControl: true,
                      ),
                    ),
                    const SizedBox(width: 3),
                    SlIcon(
                      SurgeIcons.expand,
                      size: iconSize,
                      color: enabled ? chevronInk : disabledChevronInk,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final plateDecoration = _dockPlate(surge, plate, radiusValue);

    return SizedBox(
      height: hitHeight,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            height: visualHeight,
            width: double.infinity,
            child: DecoratedBox(
              decoration: plateDecoration,
              child: Center(
                child: SizedBox(
                  width: 0.8,
                  height: layout.geometry(16),
                  child: ColoredBox(color: dividerColor),
                ),
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: buildHalf(
                  semanticLabel: labels.proxyGroup,
                  value: groupName,
                  onTap: onGroupTap,
                  leading: true,
                ),
              ),
              const SizedBox(width: 1),
              Expanded(
                child: buildHalf(
                  semanticLabel: labels.nodes,
                  value: nodeName,
                  onTap: onNodeTap,
                  leading: false,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
