import 'dart:math' show pi;

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/text.dart';
import 'package:flutter/material.dart';

class ProxyGroupTitle extends StatelessWidget {
  const ProxyGroupTitle({super.key, required this.name, required this.type});

  final String name;
  final GroupType type;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final palette = surge.semantic.palette;
    final ink = switch (type) {
      GroupType.Selector => palette.selector,
      GroupType.URLTest => palette.urlTest,
      GroupType.Fallback => palette.fallback,
      GroupType.LoadBalance => palette.loadBalance,
      GroupType.Relay => palette.relay,
    };
    final title = EmojiText(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: context.typography.proxyGroupTitle.copyWith(
        color: surge.textPrimary,
      ),
    );
    final style = context.typography.navigationLabel.copyWith(color: ink);
    return Semantics(
      excludeSemantics: true,
      label: '$name, ${type.name}',
      child: Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final em = MediaQuery.textScalerOf(context).scale(style.fontSize!);
            if (constraints.maxWidth < 36 + em * type.name.length) {
              final painter = TextPainter(
                text: TextSpan(text: type.name, style: style),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
              )..layout();
              final fits = constraints.maxWidth >= 36 + painter.width;
              painter.dispose();
              if (!fits) return title;
            }
            return Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(child: title),
                const SizedBox(width: 8),
                // Match the visible bottom of the heavier group title.
                // The small label otherwise paints 1–2 px below it at 450 dpi.
                Transform.translate(
                  offset: Offset(0, -em * .06),
                  child: Text(type.name, maxLines: 1, style: style),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class ProxyActionGlass extends StatelessWidget {
  const ProxyActionGlass({
    super.key,
    required this.expanded,
    required this.actions,
    required this.toggle,
  });

  final bool expanded;
  final List<Widget> actions;
  final Widget toggle;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final metrics = SoftOsMetrics.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final height = metrics.value(34);
    final inset = (metrics.value(surge.controls.dockButtonWidth) - height) / 2;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final glass = BoxDecoration(
      borderRadius: BorderRadius.circular(height / 2),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          surge.textPrimary.withValues(alpha: dark ? .105 : .024),
          surge.textPrimary.withValues(alpha: dark ? .065 : .06),
        ],
      ),
      border: Border.all(
        color: surge.textPrimary.withValues(alpha: dark ? .14 : .085),
        width: surge.spacing.hairline,
      ),
    );
    final target = expanded ? 1.0 : 0.0;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: target),
      duration: reduced ? Duration.zero : SurgeDurations.slide,
      curve: Curves.easeOutCubic,
      child: toggle,
      builder: (context, progress, button) {
        final t = reduced ? target : progress;
        return Stack(
          alignment: Alignment.centerRight,
          children: [
            Positioned(
              left: inset,
              right: inset,
              height: height,
              child: DecoratedBox(decoration: glass),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Reveal the neighbours at their final coordinates. Only
                // the leading edge moves, including on a mid-flight reversal.
                if (t > 0)
                  ExcludeSemantics(
                    excluding: !expanded,
                    child: IgnorePointer(
                      ignoring: !expanded,
                      child: ClipRect(
                        child: Align(
                          alignment: Alignment.centerRight,
                          widthFactor: t,
                          heightFactor: 1,
                          child: Opacity(
                            opacity: t,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: actions,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                Transform.rotate(
                  key: const ValueKey('proxy-fold-toggle'),
                  angle: t * pi,
                  transformHitTests: false,
                  child: button,
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
