import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/proxies/card.dart' show CompactProxyName;
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';

/// Cohesive two-row ceramic-glass control dock anchored at the bottom of the
/// Hero card.
///
/// Confirmed Candidate A layout:
/// - Top row: Zero-jitter sculpted tactile Mode Segmented Control (`规则 | 直连 | 全局`)
/// - 8 dp visual gap
/// - Bottom row: High-legibility Dual Selector Bar (`Group v | Node v`).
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
  final ValueChanged<Mode> onChangeMode;
  final String groupName;
  final String nodeName;
  final VoidCallback onGroupTap;
  final VoidCallback? onNodeTap;

  @override
  Widget build(BuildContext context) {
    final labels = context.appLocalizations;
    final modeTrackHeight = math.max(
      layout.geometry(36),
      layout.modeTrackHeight,
    );
    final modeHitHeight = math.max(44.0, modeTrackHeight);
    final selectorVisualHeight = math.max(
      layout.geometry(38),
      22 * layout.textScale + layout.geometry(10),
    );
    final selectorHitHeight = math.max(44.0, selectorVisualHeight);

    // Maintain an exact 8 dp visual separation between the two control rows
    // while keeping both 44 dp hit zones flush and non-overlapping.
    final modeBottomInset = (modeHitHeight - modeTrackHeight) / 2;
    final selectorTopInset = (selectorHitHeight - selectorVisualHeight) / 2;
    final extraGap = math.max(
      0.0,
      layout.geometry(8) - modeBottomInset - selectorTopInset,
    );

    return Column(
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
          hitHeight: modeHitHeight,
          trackHeight: modeTrackHeight,
          outerRadius: layout.geometry(13),
          thumbRadius: layout.geometry(10),
          padding: EdgeInsets.all(layout.legacy(3)),
        ),
        if (extraGap > 0) SizedBox(height: extraGap),
        _HeroSelectorRow(
          layout: layout,
          groupName: groupName,
          nodeName: nodeName,
          onGroupTap: onGroupTap,
          onNodeTap: onNodeTap,
          hitHeight: selectorHitHeight,
          visualHeight: selectorVisualHeight,
        ),
      ],
    );
  }
}

/// Zero-jitter sculpted ceramic-glass tactile segmented control for the
/// dashboard Hero card.
///
/// Intentionally avoids [BackdropFilter] and [SurgeSelectionLens] so Android
/// `StretchEffect` overscroll transforms smoothly without ever causing thumb
/// jitter.
class HeroModeSegmentedControl extends StatelessWidget {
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
  });

  final Mode value;
  final List<SurgeSegmentedItem<Mode>> items;
  final ValueChanged<Mode> onChanged;
  final double hitHeight;
  final double trackHeight;
  final double outerRadius;
  final double thumbRadius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final selectedIndex = items.indexWhere((item) => item.value == value);
    final resolvedIndex = selectedIndex < 0 ? 0 : selectedIndex;

    final selectedInk = dark ? Colors.white : const Color(0xFF181816);
    final unselectedInk = dark
        ? const Color(0xFFA6A6A0)
        : const Color(0xFF5C5C57);
    final outerCorners = BorderRadius.circular(outerRadius);
    final thumbCorners = BorderRadius.circular(thumbRadius);

    final direction = Directionality.of(context);
    final inset = padding.resolve(direction);
    final start = direction == TextDirection.ltr ? inset.left : inset.right;

    EdgeInsetsDirectional labelPadding(int slot) {
      final shift = start - (slot + .5) * inset.horizontal / items.length;
      return shift >= 0
          ? EdgeInsetsDirectional.only(start: 2 * shift)
          : EdgeInsetsDirectional.only(end: -2 * shift);
    }

    final trackDecoration = BoxDecoration(
      borderRadius: outerCorners,
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: dark
            ? const [Color(0xFF161718), Color(0xFF1C1D1E)]
            : const [Color(0xFFE9E8E2), Color(0xFFEFEEE9)],
      ),
      border: Border.all(
        color: dark
            ? Colors.white.withValues(alpha: 0.10)
            : const Color(0xFFD2D1CB),
        width: 0.65,
      ),
    );

    final thumbDecoration = BoxDecoration(
      borderRadius: thumbCorners,
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: dark
            ? const [Color(0xFF383A3D), Color(0xFF2E3032)]
            : const [Color(0xFFFFFFFF), Color(0xFFF7F7F3)],
      ),
      border: Border.all(
        color: dark
            ? Colors.white.withValues(alpha: 0.16)
            : Colors.black.withValues(alpha: 0.08),
        width: 0.75,
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: dark ? 0.35 : 0.11),
          offset: const Offset(0, 1.5),
          blurRadius: 5,
          spreadRadius: -0.5,
        ),
      ],
    );

    return SizedBox(
      height: hitHeight,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            height: trackHeight,
            width: double.infinity,
            child: DecoratedBox(
              decoration: trackDecoration,
              child: Padding(
                padding: padding,
                child: AnimatedAlign(
                  alignment: AlignmentDirectional(
                    items.length > 1
                        ? 2 * resolvedIndex / (items.length - 1) - 1
                        : 0,
                    0,
                  ),
                  duration: reduceMotion
                      ? Duration.zero
                      : SurgeMotion.container,
                  curve: SurgeMotion.stateCurve,
                  child: FractionallySizedBox(
                    widthFactor: 1 / items.length,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: thumbDecoration,
                      child: CustomPaint(
                        painter: _TopSheenRimPainter(
                          radius: thumbRadius,
                          color: Colors.white.withValues(
                            alpha: dark ? 0.14 : 0.92,
                          ),
                          strokeWidth: 0.75,
                          inset: 0.75,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final (slot, item) in items.indexed)
                Expanded(
                  child: Semantics(
                    selected: item.value == value,
                    child: SurgePressable(
                      compact: true,
                      scaleFeedback: false,
                      overlayOpacity: dark ? 0.08 : 0.05,
                      borderRadius: thumbCorners,
                      onTap: () => onChanged(item.value),
                      child: Padding(
                        padding: labelPadding(slot),
                        child: Center(
                          child: AnimatedDefaultTextStyle(
                            duration: reduceMotion
                                ? Duration.zero
                                : SurgeMotion.state,
                            curve: SurgeMotion.stateCurve,
                            style: item.value == value
                                ? context.typography.selectedModeTabLabel
                                      .copyWith(color: selectedInk)
                                : context.typography.modeTabLabel.copyWith(
                                    color: unselectedInk,
                                  ),
                            child: Text(
                              item.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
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

class _HeroSelectorRow extends StatelessWidget {
  const _HeroSelectorRow({
    required this.layout,
    required this.groupName,
    required this.nodeName,
    required this.onGroupTap,
    required this.onNodeTap,
    required this.hitHeight,
    required this.visualHeight,
  });

  final DashboardResponsiveLayout layout;
  final String groupName;
  final String nodeName;
  final VoidCallback onGroupTap;
  final VoidCallback? onNodeTap;
  final double hitHeight;
  final double visualHeight;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final labels = context.appLocalizations;
    final radiusValue = layout.geometry(13);
    final corners = BorderRadius.circular(radiusValue);

    final primaryInk = dark ? const Color(0xFFF5F5F2) : const Color(0xFF1C1C1A);
    final chevronInk = dark ? const Color(0xFFADADA7) : const Color(0xFF5A5A55);
    final disabledChevronInk = chevronInk.withValues(alpha: 0.35);
    final dividerColor = dark
        ? Colors.white.withValues(alpha: 0.15)
        : const Color(0xFFC7C6BF);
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

    final plateDecoration = BoxDecoration(
      borderRadius: corners,
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: dark
            ? const [Color(0xFF2B2C2E), Color(0xFF252628)]
            : const [Color(0xFFF3F2ED), Color(0xFFECEBE5)],
      ),
      border: Border.all(
        color: dark
            ? Colors.white.withValues(alpha: 0.11)
            : const Color(0xFFD3D2CC),
        width: 0.7,
      ),
    );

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
              child: CustomPaint(
                painter: _TopSheenRimPainter(
                  radius: radiusValue,
                  color: Colors.white.withValues(alpha: dark ? 0.09 : 0.75),
                  strokeWidth: 0.7,
                  inset: 0.7,
                ),
                child: Center(
                  child: IgnorePointer(
                    child: SizedBox(
                      width: 0.8,
                      height: layout.geometry(16),
                      child: ColoredBox(color: dividerColor),
                    ),
                  ),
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

/// Subtle inner top specular glint painted inside sculpted ceramic/satin glass
/// plates without using any [BackdropFilter].
class _TopSheenRimPainter extends CustomPainter {
  const _TopSheenRimPainter({
    required this.radius,
    required this.color,
    required this.strokeWidth,
    required this.inset,
  });

  final double radius;
  final Color color;
  final double strokeWidth;
  final double inset;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.shortestSide <= inset * 2 + 1) return;
    final rect = Offset.zero & size;
    final offset = inset + strokeWidth / 2;
    final shape = RRect.fromRectAndRadius(
      rect.deflate(offset),
      Radius.circular(math.max(0, radius - offset)),
    ).scaleRadii();
    canvas.drawRRect(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          Offset(rect.center.dx, size.height * 0.45),
          [color, color.withValues(alpha: 0)],
        ),
    );
  }

  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_TopSheenRimPainter oldDelegate) =>
      radius != oldDelegate.radius ||
      color != oldDelegate.color ||
      strokeWidth != oldDelegate.strokeWidth ||
      inset != oldDelegate.inset;
}
