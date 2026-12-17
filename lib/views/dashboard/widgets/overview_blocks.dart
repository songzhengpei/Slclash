part of 'network_overview_card.dart';

class OverviewModuleBlock extends StatelessWidget {
  const OverviewModuleBlock({
    super.key,
    required this.layout,
    required this.module,
    this.preview = false,
    this.sample = false,
  }) : assert(!sample || preview);
  final DashboardResponsiveLayout layout;
  final DashboardModule module;
  final bool preview, sample;

  @override
  Widget build(BuildContext context) {
    if (module == DashboardModule.traffic) {
      return OverviewTrafficBlock(layout: layout, sample: preview && sample);
    }
    final inset = layout.cardHorizontalPadding;
    final stations = module == DashboardModule.latency;
    final exit = module == DashboardModule.exit;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: stations || exit ? math.max(0, inset - 4) : inset,
        vertical: layout.geometry(
          stations
              ? 12
              : exit
              ? 15
              : 18,
        ),
      ),
      child: switch (module) {
        DashboardModule.latency =>
          sample
              ? _StationGrid(
                  layout: layout,
                  results: {
                    for (final (i, t) in NetworkDiagnosticTarget.all.indexed)
                      t.name: NetworkDiagnosticTargetState(
                        target: t,
                        latencyStatus: NetworkDiagnosticLatencyStatus.fresh,
                        latencyMs: const [68, 142, 103][i],
                        countryCode: const ['HK', 'JP', 'SG'][i],
                      ),
                  },
                  onRetest: null,
                  direct: false,
                )
              : _OverviewLatencyHost(
                  layout: layout,
                  stationRow: true,
                  modern: true,
                  preview: preview,
                ),
        DashboardModule.exit => _ExitTile(
          layout: layout,
          preview: preview,
          sample: sample,
        ),
        _ => DashboardModuleRow(
          module: module,
          layout: layout,
          preview: preview,
          sample: sample,
        ),
      },
    );
  }
}

class OverviewTrafficBlock extends ConsumerWidget {
  const OverviewTrafficBlock({
    super.key,
    required this.layout,
    this.sample = false,
  });
  final DashboardResponsiveLayout layout;
  final bool sample;

  // This series is confined to the component library. Its preview uses the
  // actual dashboard chart, without listening to the session or its samples.
  static final _example = [
    for (final (up, down) in const [
      (4, 12),
      (28, 92),
      (12, 38),
      (8, 310),
      (63, 512),
      (38, 219),
      (9, 40),
      (16, 180),
      (24, 680),
      (57, 251),
      (84, 460),
      (24, 98),
      (13, 86),
      (25, 240),
      (78, 900),
      (258, 2450),
      (184, 1286),
      (39, 480),
      (13, 190),
      (18, 620),
      (12, 270),
      (40, 70),
      (6, 20),
      (9, 63),
      (5, 136),
      (10, 89),
      (39, 125),
      (64, 89),
      (7, 180),
      (9, 600),
      (23, 1650),
      (92, 1160),
      (79, 150),
      (40, 240),
      (62, 130),
      (18, 580),
      (128, 1843),
    ])
      Traffic(up: up * 1024, down: down * 1024),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active =
        sample ||
        (ref.watch(isStartProvider) && !ref.watch(isSmartStoppedProvider));
    final totals = sample
        ? const Traffic(up: 90596966, down: 1857574666)
        : ref.watch(totalTrafficProvider);
    final bool only = sample
        ? true
        : ref.watch(overviewTotalScopeProvider) ??
              ref.watch(
                appSettingProvider.select(
                  (settings) => settings.onlyStatisticsProxy,
                ),
              );
    final labels = context.appLocalizations;
    final surge = SurgeTheme.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final up = dark ? const Color(0xffe4ac70) : const Color(0xff9f5521);
    final down = dark ? const Color(0xff8dcc94) : const Color(0xff387542);
    Widget amount(num n, bool upload, {bool rate = false}) {
      final v = n.traffic;
      final ink = rate && !active
          ? surge.textSecondary
          : upload
          ? up
          : down;
      return Expanded(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: upload ? Alignment.centerLeft : Alignment.centerRight,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SlIcon(
                upload ? SurgeIcons.arrowUp : SurgeIcons.arrowDown,
                size: rate ? 19 : 15,
                color: ink,
              ),
              const SizedBox(width: 2),
              overviewMetricText(
                number: v.value,
                unit: rate ? '${v.unit}/s' : v.unit,
                style: context.typography
                    .dashboardTraffic(rate: rate)
                    .copyWith(color: ink),
                unitStyle: context.typography
                    .dashboardTrafficUnit(rate: rate)
                    .copyWith(color: ink),
              ),
            ],
          ),
        ),
      );
    }

    final scope = Text(
      only ? labels.onlyStatisticsProxy : labels.includesDirectTraffic,
      style: context.typography.overviewTrafficNote.copyWith(
        color: surge.textSecondary,
      ),
    );
    final stack =
        layout.separateReadings ||
        Localizations.localeOf(context).languageCode != 'zh' ||
        layout.isCompact;
    Widget trend(List<Traffic> samples) {
      final speed = active && samples.isNotEmpty
          ? samples.last
          : const Traffic();
      return Column(
        children: [
          Row(
            spacing: 10,
            children: [
              amount(speed.up, true, rate: true),
              amount(speed.down, false, rate: true),
            ],
          ),
          Padding(
            padding: EdgeInsets.symmetric(
              vertical: layout.geometry(active ? 10 : 4),
            ),
            child: SizedBox(
              height: layout.geometry(active ? 92 : 35),
              child: OverviewTrafficChart(
                samples: samples,
                connected: active,
                uploadColor: active ? up : surge.inactive,
                downloadColor: active ? down : surge.inactive,
              ),
            ),
          ),
        ],
      );
    }

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: layout.cardHorizontalPadding,
        vertical: layout.geometry(18),
      ),
      child: Column(
        children: [
          if (sample) ...[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                DashboardModule.traffic.label(
                  Localizations.localeOf(context).languageCode == 'zh',
                ),
                style: context.typography.cardTitle.copyWith(
                  color: surge.textPrimary,
                ),
              ),
            ),
            SizedBox(height: layout.geometry(12)),
            trend(_example),
          ] else
            ValueListenableBuilder<List<Traffic>>(
              valueListenable: overviewTrafficHistory,
              builder: (context, samples, _) => trend(samples),
            ),
          Row(
            spacing: 6,
            children: [
              amount(totals.up, true),
              if (!stack) scope,
              amount(totals.down, false),
            ],
          ),
          if (stack)
            Padding(padding: const EdgeInsets.only(top: 6), child: scope),
        ],
      ),
    );
  }
}

String _region(String code, bool zh) {
  final c = code.toUpperCase();
  if (!zh) return c;
  return const {
        'HK': '香港',
        'JP': '日本',
        'SG': '新加坡',
        'US': '美国',
        'KR': '韩国',
        'TW': '台湾',
        'CN': '中国',
        'DE': '德国',
        'GB': '英国',
        'FR': '法国',
        'CA': '加拿大',
        'AU': '澳大利亚',
        'IN': '印度',
        'NL': '荷兰',
      }[c] ??
      c;
}

class _ExitTile extends ConsumerWidget {
  const _ExitTile({
    required this.layout,
    required this.preview,
    required this.sample,
  });
  final DashboardResponsiveLayout layout;
  final bool preview, sample;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final surge = SurgeTheme.of(context);
    final labels = context.appLocalizations;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final title = DashboardModule.exit.label(zh);
    if (sample) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(
                  title,
                  style: context.typography.cardTitle.copyWith(
                    color: surge.textPrimary,
                  ),
                ),
                Text(
                  _region('HK', zh),
                  style: context.typography.overviewTrafficNote.copyWith(
                    color: surge.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                SlIcon(
                  SurgeIcons.network,
                  size: 20,
                  color: surge.semantic.dashboardActiveGreen,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    '203.0.113.27',
                    textDirection: TextDirection.ltr,
                    style: context.typography
                        .overviewTraffic(inRing: false)
                        .copyWith(color: surge.textPrimary),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }
    final result = ref.watch(networkDetectionProvider);
    final info = result.ipInfo;
    final region = info == null ? '' : _region(info.countryCode, zh);
    return SurgePressable(
      compact: true,
      enabled: !preview && !result.isLoading,
      onTap: () =>
          ref.read(networkDetectionProvider.notifier).startCheck(force: true),
      semanticLabel: preview ? null : labels.networkDetection,
      child: DashboardFrostedSurface(
        radius: BorderRadius.circular(18),
        base: surge.fill,
        track: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: layout.geometry(14),
            vertical: layout.geometry(11),
          ),
          child: Row(
            children: [
              SlIcon(
                SurgeIcons.network,
                size: 22,
                color: surge.semantic.dashboardActiveGreen,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      region.isEmpty ? title : '$title · $region',
                      style: context.typography.overviewTrafficNote.copyWith(
                        color: surge.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      info?.ip ??
                          (result.isLoading
                              ? labels.loading
                              : result.hasChecked
                              ? labels.timeout
                              : labels.networkDetection),
                      textDirection: TextDirection.ltr,
                      style: context.typography
                          .overviewTraffic(inRing: false)
                          .copyWith(
                            color: info == null
                                ? surge.textSecondary
                                : surge.textPrimary,
                          ),
                    ),
                  ],
                ),
              ),
              if (preview)
                const SizedBox(width: 23)
              else ...[
                const SizedBox(width: 6),
                SlIcon(
                  SurgeIcons.refresh,
                  size: 17,
                  color: result.isLoading
                      ? surge.inactive
                      : surge.textSecondary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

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
    final labels = context.appLocalizations;
    final busy = results.values.any((r) => r.refreshing);
    final note = context.typography.overviewTrafficNote.copyWith(
      color: surge.textSecondary,
    );
    Widget station(NetworkDiagnosticTarget t) {
      final r = results[t.name];
      final code = r?.countryCode;
      final path = direct
          ? (zh ? '直连' : 'Direct')
          : code == null || code.isEmpty
          ? (zh ? '未知' : 'Unknown')
          : _region(code, zh);
      final ms = r?.latencyMs;
      final timeout =
          r?.latencyStatus == NetworkDiagnosticLatencyStatus.timeout;
      final fallback = timeout
          ? labels.timeout
          : r?.refreshing == true
          ? labels.checking
          : r?.latencyStatus == NetworkDiagnosticLatencyStatus.unavailable
          ? labels.unavailable
          : zh
          ? '未测'
          : 'Untested';
      final reading = context.typography
          .dashboardStation(measured: ms != null)
          .copyWith(color: timeout ? surge.red : surge.textPrimary);
      return Expanded(
        child: SurgePressable(
          compact: true,
          enabled: onRetest != null && !busy,
          behavior: HitTestBehavior.opaque,
          onTap: onRetest ?? () {},
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
            child: Column(
              spacing: 7,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TooltipVisibility(
                        visible: false,
                        child: _PlatformBrandIcon(target: t, layout: layout),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        t.name,
                        style: context.typography.dashboardStationName.copyWith(
                          color: surge.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: ms == null
                      ? Text(fallback, style: reading, maxLines: 1)
                      : overviewMetricText(
                          number: '$ms',
                          unit: 'ms',
                          style: reading,
                          unitStyle: note,
                        ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _RouteFlagBadge(
                        countryCode: direct ? null : code,
                        layout: layout,
                        preview: true,
                      ),
                      const SizedBox(width: 4),
                      Text(path, style: note),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  DashboardModule.latency.label(zh),
                  style: context.typography.cardTitle.copyWith(
                    color: surge.textPrimary,
                  ),
                ),
              ),
              if (onRetest == null)
                const SizedBox(height: 40)
              else
                SurgePressable(
                  compact: true,
                  enabled: !busy,
                  onTap: onRetest!,
                  semanticLabel: labels.testLatency,
                  child: SizedBox(
                    width: 44,
                    height: 40,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: SlIcon(
                        SurgeIcons.refresh,
                        size: 17,
                        color: busy ? surge.inactive : surge.textSecondary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [for (final t in NetworkDiagnosticTarget.all) station(t)],
        ),
      ],
    );
  }
}
