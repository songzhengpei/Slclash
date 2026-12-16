import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';

import 'proxy_polish.dart';

class ProxyDelayPill extends StatelessWidget {
  const ProxyDelayPill({
    super.key,
    required this.delay,
    required this.selected,
    this.selectedSurface,
    this.compact = false,
    this.refined = proxyRefinementEnabled,
    this.lineAreaHeight,
    required this.onTap,
  });

  final int? delay;
  final bool selected;
  final Color? selectedSurface;
  final bool compact;
  final bool refined;
  /// Center the readout in the first line while retaining the full tap target.
  final double? lineAreaHeight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final l10n = context.appLocalizations;
    final value = delay;
    final (state, label, accent) = switch (value) {
      null => (
        SurgeMetricState.idle,
        Localizations.localeOf(context).languageCode == 'zh' ? '测速' : 'Test',
        surge.textPrimary,
      ),
      0 => (SurgeMetricState.loading, '', surge.textSecondary),
      < 0 => (SurgeMetricState.error, l10n.timeout, surge.red),
      _ => (
        SurgeMetricState.value,
        '$value ms',
        utils.getDelayColor(value) ?? surge.green,
      ),
    };
    final neutral = value == null || value == 0;
    final tint = neutral
        ? surge.textSecondary.withValues(alpha: .052)
        : accent.withValues(alpha: .085);
    // Match the custom or default surface painted by SurgeSelectableRow.
    final row = selected
        ? selectedSurface ??
              Color.alphaBlend(
                surge.primary.withValues(alpha: surge.opacity.selectedSurface),
                surge.card,
              )
        : surge.card;
    if (compact && refined) {
      final metrics = SoftOsMetrics.of(context);
      final muted = _readableInk(surge.textSecondary, row);
      final ink = neutral ? muted : _readableInk(accent, row);
      final unit = context.typography.navigationLabel.copyWith(color: muted);
      Widget alignReadout(Widget child) {
        if (lineAreaHeight == null) return child;
        return SizedBox(
          height: lineAreaHeight,
          child: Center(widthFactor: 1, child: child),
        );
      }

      return Semantics(
        hint: l10n.testLatency,
        child: SurgePressable(
          compact: true,
          borderRadius: BorderRadius.circular(surge.radii.input),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: metrics.value(40)),
            child: SizedBox(
              height: lineAreaHeight ?? metrics.value(30),
              child: Align(
                alignment: lineAreaHeight == null
                    ? Alignment.centerRight
                    : Alignment.topRight,
                widthFactor: 1,
                child: alignReadout(switch (state) {
                  SurgeMetricState.loading => SizedBox.square(
                    dimension: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.6,
                      color: ink,
                      semanticsLabel: l10n.testLatency,
                    ),
                  ),
                  SurgeMetricState.value => Text.rich(
                    TextSpan(
                      text: '$value',
                      style: context.typography.pillLabel.copyWith(
                        color: ink,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                      children: [TextSpan(text: ' ms', style: unit)],
                    ),
                    maxLines: 1,
                    semanticsLabel: label,
                  ),
                  _ => Text(
                    label,
                    maxLines: 1,
                    style: context.typography.proxyCardSubtitle.copyWith(
                      color: ink,
                    ),
                  ),
                }),
              ),
            ),
          ),
        ),
      );
    }
    return Semantics(
      hint: l10n.testLatency,
      child: SurgeMetricBadge(
        state: state,
        label: label,
        background: tint,
        border: neutral
            ? surge.separator.withValues(alpha: .42)
            : accent.withValues(alpha: .14),
        foreground: _readableInk(accent, Color.alphaBlend(tint, row)),
        singleLayer: true,
        onTap: onTap,
      ),
    );
  }

  static Color _readableInk(Color accent, Color background) {
    final base = background.computeLuminance() + .05;
    final dark = base < .23;
    final endpoint = dark ? Colors.white : Colors.black;
    final opaque = accent.withValues(alpha: 1);
    for (var step = 0; step < 20; step++) {
      final ink = Color.lerp(opaque, endpoint, step / 20)!;
      final light = ink.computeLuminance() + .05;
      if ((dark ? light / base : base / light) >= 5) return ink;
    }
    return endpoint;
  }
}
