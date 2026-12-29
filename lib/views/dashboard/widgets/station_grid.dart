part of 'network_overview_card.dart';

@visibleForTesting
Widget stationGridForTest({
  required DashboardResponsiveLayout layout,
  required Map<String, NetworkDiagnosticTargetState> results,
  VoidCallback? onRetest,
  bool direct = false,
}) => _StationGrid(
  layout: layout,
  results: results,
  onRetest: onRetest,
  direct: direct,
);

class _StationGrid extends StatelessWidget {
  const _StationGrid({
    required this.layout,
    required this.results,
    required this.onRetest,
    required this.direct,
  });
  final DashboardResponsiveLayout layout;
  final Map<String, NetworkDiagnosticTargetState> results;
  final VoidCallback? onRetest;
  final bool direct;

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final surge = SurgeTheme.of(context);
    final palette = surge.semantic.palette;
    final labels = context.appLocalizations;
    final busy = results.values.any((r) => r.refreshing);
    final enabled = !busy && onRetest != null;
    final detail = context.typography.detailLabel.copyWith(
      color: surge.textSecondary,
    );

    final browsing = DashboardBentoTileScope.browsingOf(context);
    final iconExtent = layout.geometry(browsing ? 23 : 20);
    final flagExtent = layout.geometry(browsing ? 21 : 18);
    Widget station(NetworkDiagnosticTarget t) {
      final r = results[t.name];
      final code = r?.countryCode;
      final path = code != null && code.isNotEmpty
          ? _region(code, zh)
          : direct
          ? (zh ? '直连' : 'Direct')
          : (zh ? '未知' : 'Unknown');
      final refreshing = r?.refreshing == true;
      final timeout =
          r?.latencyStatus == NetworkDiagnosticLatencyStatus.timeout;
      final ms = timeout ? null : r?.latencyMs;
      final fallback = refreshing
          ? labels.checking
          : timeout
          ? labels.timeout
          : r?.latencyStatus == NetworkDiagnosticLatencyStatus.unavailable
          ? labels.unavailable
          : zh
          ? '未测'
          : 'Untested';
      final color = ms == null
          ? timeout && !refreshing
                ? palette.latencyFailed
                : surge.textSecondary
          : ms < 250
          ? surge.dashboardPrimary
          : ms < 550
          ? surge.dashboardSecondary
          : palette.latencyFailed;
      return Semantics(
        label: '${t.name}, $path, ${ms == null ? fallback : '$ms ms'}',
        excludeSemantics: true,
        child: Row(
          children: [
            SizedBox.square(
              dimension: iconExtent,
              child: FittedBox(
                child: TooltipVisibility(
                  visible: false,
                  child: _PlatformBrandIcon(target: t, layout: layout),
                ),
              ),
            ),
            SizedBox(width: layout.geometry(10)),
            SizedBox.square(
              key: const ValueKey('dashboard-station-flag'),
              dimension: flagExtent,
              child: FittedBox(
                child: _RouteFlagBadge(
                  countryCode: code,
                  layout: layout,
                  preview: true,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: ms == null
                    ? Text(
                        fallback,
                        maxLines: 1,
                        style: detail.copyWith(color: color),
                      )
                    : overviewMetricText(
                        number: '$ms',
                        unit: 'ms',
                        gap: 3,
                        style: context.typography.dashboardModuleMetric
                            .copyWith(
                              color: color,
                              fontFeatures: SlclashTypeScale.tabularFigures,
                            ),
                        unitStyle: detail,
                      ),
              ),
            ),
          ],
        ),
      );
    }

    final grid = Padding(
      padding: DashboardTileGrid.padding(layout),
      child: DashboardTileGrid(
        rows: [
          if (!DashboardBentoTileScope.browsingOf(context))
            Text(
              DashboardModule.latency.label(zh),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.typography.sectionTitle.copyWith(
                color: surge.textSecondary,
              ),
            ),
          for (final t in NetworkDiagnosticTarget.all) station(t),
        ],
      ),
    );
    if (onRetest == null) return grid;
    return Semantics(
      button: true,
      enabled: enabled,
      label: labels.testLatency,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onRetest : null,
        child: grid,
      ),
    );
  }
}
