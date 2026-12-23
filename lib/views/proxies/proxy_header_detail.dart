import 'dart:math' show pi;

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/text.dart';
import 'package:flutter/material.dart';

import 'proxy_polish.dart';

class ProxyGroupTitle extends StatelessWidget {
  const ProxyGroupTitle({
    super.key,
    required this.name,
    required this.type,
    this.dense = proxyDensityEnabled,
    this.refined = proxyRefinementEnabled,
  });

  final String name;
  final GroupType type;
  final bool dense;
  final bool refined;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final dark = Theme.of(context).brightness == Brightness.dark;
    final palette = surge.semantic.palette;
    final (label, ink) = switch (type) {
      GroupType.Selector => (zh ? '手动' : 'Manual', palette.selector),
      GroupType.URLTest => (zh ? '自动' : 'Auto', palette.urlTest),
      GroupType.Fallback => (zh ? '故障转移' : 'Fallback', palette.fallback),
      GroupType.LoadBalance => (zh ? '负载均衡' : 'Balance', palette.loadBalance),
      GroupType.Relay => (zh ? '链式' : 'Relay', palette.relay),
    };
    final title = EmojiText(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: context.typography.proxyGroupTitle.copyWith(
        color: surge.textPrimary,
      ),
    );
    if (dense) {
      final color = refined
          ? ink
          : surge.readableInk(Color.lerp(ink, surge.card, .12)!, surge.card);
      final style = context.typography.navigationLabel.copyWith(color: color);
      return Semantics(
        excludeSemantics: true,
        label: '$name, ${type.name}',
        child: Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final em = MediaQuery.textScalerOf(
                context,
              ).scale(style.fontSize!);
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
                    offset: refined ? Offset(0, -em * .06) : Offset.zero,
                    child: Text(type.name, maxLines: 1, style: style),
                  ),
                ],
              );
            },
          ),
        ),
      );
    }
    final fill = Color.alphaBlend(
      ink.withValues(alpha: dark ? .12 : .085),
      surge.card,
    );
    final style = context.typography.badgeLabel.copyWith(
      color: surge.readableInk(ink, fill),
    );
    return Semantics(
      excludeSemantics: true,
      label: '$name, $label, ${type.name}',
      child: Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final em = MediaQuery.textScalerOf(context).scale(style.fontSize!);
            // Never truncate a type into an ambiguous fragment.
            if (constraints.maxWidth < 48 + em * label.length) return title;
            return Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Flexible(child: title),
                const SizedBox(width: 5),
                Padding(
                  padding: const EdgeInsets.only(bottom: 1),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      child: Text(label, maxLines: 1, style: style),
                    ),
                  ),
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
