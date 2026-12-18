part of 'network_overview_card.dart';

class OverviewModuleBlock extends StatelessWidget {
  const OverviewModuleBlock({
    super.key,
    required this.layout,
    required this.module,
    this.preview = false,
    this.sample = false,
    this.compactWide = false,
  }) : assert(!sample || preview);

  final DashboardResponsiveLayout layout;
  final DashboardModule module;
  final bool preview, sample, compactWide;

  @override
  Widget build(BuildContext context) {
    final effectiveCompactWide =
        compactWide || DashboardBentoTileScope.compactWideOf(context);
    if (module == DashboardModule.traffic) {
      return OverviewTrafficBlock(layout: layout, sample: preview && sample);
    }
    if (module == DashboardModule.exit) {
      return _ExitTile(
        layout: layout,
        preview: preview,
        sample: sample,
        compactWide: effectiveCompactWide,
      );
    }
    if (module == DashboardModule.latency) {
      return Padding(
        padding: EdgeInsets.symmetric(
          horizontal: layout.geometry(16),
          vertical: layout.geometry(14),
        ),
        child: sample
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
      );
    }
    final padding = module.span == BentoSpan.half && !effectiveCompactWide
        ? EdgeInsets.all(layout.geometry(14))
        : EdgeInsets.symmetric(
            horizontal: layout.geometry(16),
            vertical: layout.geometry(14),
          );
    return Padding(
      padding: padding,
      child: DashboardModuleRow(
        module: module,
        layout: layout,
        preview: preview,
        sample: sample,
        compactWide: effectiveCompactWide,
      ),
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
                size: rate ? 18 : 15,
                color: ink,
              ),
              const SizedBox(width: 2),
              overviewMetricText(
                number: v.value,
                unit: rate ? '${v.unit}/s' : v.unit,
                gap: 2.5,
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
    Widget trend(List<Traffic> samples, {required bool bounded}) {
      final speed = active && samples.isNotEmpty
          ? samples.last
          : const Traffic();
      final chart = OverviewTrafficChart(
        samples: samples,
        connected: active,
        uploadColor: active ? up : surge.inactive,
        downloadColor: active ? down : surge.inactive,
      );
      return Column(
        mainAxisSize: bounded ? MainAxisSize.max : MainAxisSize.min,
        children: [
          Row(
            spacing: 10,
            children: [
              amount(speed.up, true, rate: true),
              amount(speed.down, false, rate: true),
            ],
          ),
          if (bounded)
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  vertical: layout.geometry(stack ? 4 : 7),
                ),
                child: chart,
              ),
            )
          else
            Padding(
              padding: EdgeInsets.symmetric(vertical: layout.geometry(7)),
              child: SizedBox(height: layout.geometry(56), child: chart),
            ),
        ],
      );
    }

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: layout.geometry(16),
        vertical: layout.geometry(14),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final bounded = constraints.hasTightHeight && !sample;
          final trendBlock = sample
              ? trend(_example, bounded: false)
              : ValueListenableBuilder<List<Traffic>>(
                  valueListenable: overviewTrafficHistory,
                  builder: (context, samples, _) =>
                      trend(samples, bounded: bounded),
                );
          return Column(
            mainAxisSize: bounded ? MainAxisSize.max : MainAxisSize.min,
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
                SizedBox(height: layout.geometry(10)),
                trendBlock,
              ] else if (bounded)
                Expanded(child: trendBlock)
              else
                trendBlock,
              Row(
                spacing: 6,
                children: [
                  amount(totals.up, true),
                  if (!stack) scope,
                  amount(totals.down, false),
                ],
              ),
              if (stack)
                Padding(
                  padding: EdgeInsets.only(top: layout.geometry(4)),
                  child: scope,
                ),
            ],
          );
        },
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
    required this.compactWide,
  });

  final DashboardResponsiveLayout layout;
  final bool preview, sample, compactWide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final surge = SurgeTheme.of(context);
    final labels = context.appLocalizations;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final fullTitle = DashboardModule.exit.label(zh);
    final shortTitle = zh ? '出口' : 'Exit';

    final result = sample ? null : ref.watch(networkDetectionProvider);
    final info = sample ? null : result!.ipInfo;
    final loading = !sample && result!.isLoading;
    final hasChecked = !sample && result!.hasChecked;
    final hasIp = sample || info != null;
    final countryCode = sample ? 'SG' : info?.countryCode;
    final hasFlag = countryCode != null && countryCode.length == 2;
    final headerText = sample || compactWide ? fullTitle : shortTitle;

    final regionText = sample
        ? _region('SG', zh)
        : info != null
        ? (info.countryCode.isNotEmpty
              ? _region(info.countryCode, zh)
              : (zh ? '直连' : 'Direct'))
        : loading
        ? labels.loading
        : hasChecked
        ? labels.timeout
        : (zh ? '点按检测' : 'Tap to check');

    final ipText = sample
        ? '203.0.113.27'
        : info?.ip ??
              (loading
                  ? (zh ? '正在检测出口' : 'Checking exit')
                  : hasChecked
                  ? (zh ? '点按重试' : 'Tap to retry')
                  : labels.networkDetection);

    final leadingIcon = hasFlag
        ? _RouteFlagBadge(countryCode: countryCode, layout: layout, preview: true)
        : SlIcon(
            SurgeIcons.network,
            size: 18,
            color: hasIp
                ? surge.semantic.dashboardActiveGreen
                : surge.textSecondary,
          );

    final refreshWidget = preview
        ? null
        : loading
        ? SizedBox.square(
            dimension: 15,
            child: CircularProgressIndicator(
              strokeWidth: 1.6,
              color: surge.textSecondary,
            ),
          )
        : SlIcon(
            SurgeIcons.refresh,
            size: 16,
            color: surge.textSecondary,
          );

    final regionWidget = Text(
      regionText,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: context.typography.featuredTitle.copyWith(
        color: hasIp ? surge.textPrimary : surge.textSecondary,
      ),
    );

    final ipWidget = Text(
      ipText,
      textDirection: hasIp ? TextDirection.ltr : null,
      textAlign: compactWide ? TextAlign.end : TextAlign.start,
      maxLines: !compactWide && layout.viewportWidth < 360 ? 1 : 2,
      overflow: TextOverflow.ellipsis,
      style: hasIp
          ? context.typography.dashboardIpValue.copyWith(
              color: surge.textPrimary,
            )
          : context.typography.detailLabel.copyWith(color: surge.textSecondary),
    );

    final Widget body;
    if (compactWide) {
      body = Padding(
        padding: EdgeInsets.symmetric(
          horizontal: layout.geometry(16),
          vertical: layout.geometry(14),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      leadingIcon,
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          headerText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.typography.sectionTitle.copyWith(
                            color: surge.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  regionWidget,
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 6,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Flexible(child: ipWidget),
                  if (refreshWidget != null) ...[
                    const SizedBox(width: 8),
                    refreshWidget,
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    } else {
      body = Padding(
        padding: EdgeInsets.all(layout.geometry(14)),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: layout.geometry(102)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  leadingIcon,
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      headerText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.typography.sectionTitle.copyWith(
                        color: surge.textSecondary,
                      ),
                    ),
                  ),
                  if (refreshWidget != null) ...[
                    const SizedBox(width: 4),
                    refreshWidget,
                  ],
                ],
              ),
              Padding(
                padding: EdgeInsets.symmetric(vertical: layout.geometry(2)),
                child: regionWidget,
              ),
              ipWidget,
            ],
          ),
        ),
      );
    }

    if (sample) return body;

    return SurgePressable(
      compact: true,
      borderRadius: BorderRadius.circular(18),
      enabled: !preview && !loading,
      onTap: () =>
          ref.read(networkDetectionProvider.notifier).startCheck(force: true),
      semanticLabel: preview ? null : labels.networkDetection,
      child: body,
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
    final dark = Theme.of(context).brightness == Brightness.dark;
    final goodDot = dark ? const Color(0xFF6BC99F) : const Color(0xFF28966C);
    final mediumDot = dark ? const Color(0xFFE5B36E) : const Color(0xFFD08A2E);
    final slowDot = dark ? const Color(0xFFE0857F) : const Color(0xFFD16660);
    final labels = context.appLocalizations;
    final busy = results.values.any((r) => r.refreshing);
    final stationNameStyle = context.typography.overviewTrafficNote.copyWith(
      color: surge.textSecondary,
    );
    final measuredStyle = context.typography
        .dashboardStation(measured: true)
        .copyWith(color: surge.textPrimary);
    final fallbackStyle = context.typography
        .dashboardStation(measured: false)
        .copyWith(color: surge.textSecondary);
    final detailStyle = context.typography.detailLabel.copyWith(
      color: surge.textSecondary,
    );
    final headerActionHeight = layout.geometry(26);

    Widget statusDot(Color color) => Container(
      width: 5.5,
      height: 5.5,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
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
      final dotColor = ms == null
          ? null
          : ms < 250
          ? goodDot
          : ms < 550
          ? mediumDot
          : slowDot;

      final Widget readout;
      if (ms != null) {
        readout = Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            statusDot(dotColor!),
            const SizedBox(width: 5),
            overviewMetricText(
              number: '$ms',
              unit: 'ms',
              gap: 2,
              style: measuredStyle,
              unitStyle: detailStyle,
            ),
          ],
        );
      } else if (timeout) {
        readout = Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            statusDot(slowDot),
            const SizedBox(width: 5),
            Text(
              fallback,
              style: fallbackStyle.copyWith(
                color: surge.red.withValues(alpha: 0.85),
              ),
              maxLines: 1,
            ),
          ],
        );
      } else {
        readout = Text(fallback, style: fallbackStyle, maxLines: 1);
      }

      return Expanded(
        child: SurgePressable(
          compact: true,
          borderRadius: BorderRadius.circular(12),
          enabled: onRetest != null && !busy,
          behavior: HitTestBehavior.opaque,
          onTap: onRetest ?? () {},
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: layout.geometry(4),
              vertical: layout.geometry(3),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox.square(
                        dimension: layout.geometry(15),
                        child: FittedBox(
                          fit: BoxFit.contain,
                          child: TooltipVisibility(
                            visible: false,
                            child: _PlatformBrandIcon(
                              target: t,
                              layout: layout,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(t.name, style: stationNameStyle, maxLines: 1),
                    ],
                  ),
                ),
                SizedBox(height: layout.geometry(5)),
                FittedBox(fit: BoxFit.scaleDown, child: readout),
                SizedBox(height: layout.geometry(5)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox.square(
                        dimension: layout.geometry(14),
                        child: FittedBox(
                          fit: BoxFit.contain,
                          child: _RouteFlagBadge(
                            countryCode: direct ? null : code,
                            layout: layout,
                            preview: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(path, style: detailStyle, maxLines: 1),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SlIcon(
          SurgeIcons.networkPing,
          size: 15,
          color: surge.textSecondary,
          duotone: true,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            DashboardModule.latency.label(zh),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.typography.sectionTitle.copyWith(
              color: surge.textSecondary,
            ),
          ),
        ),
        if (onRetest == null)
          SizedBox(height: headerActionHeight)
        else
          SurgePressable(
            compact: true,
            borderRadius: BorderRadius.circular(8),
            enabled: !busy,
            onTap: onRetest!,
            semanticLabel: labels.testLatency,
            child: SizedBox(
              width: layout.geometry(36),
              height: headerActionHeight,
              child: Align(
                alignment: Alignment.centerRight,
                child: SlIcon(
                  SurgeIcons.refresh,
                  size: 16,
                  color: busy ? surge.inactive : surge.textSecondary,
                ),
              ),
            ),
          ),
      ],
    );

    final hairline = Container(
      width: 0.5,
      height: layout.geometry(54),
      color: surge.separator.withValues(alpha: 0.65),
    );

    final columns = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (final (index, target) in NetworkDiagnosticTarget.all.indexed) ...[
          if (index > 0) hairline,
          station(target),
        ],
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.hasTightHeight) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              Expanded(child: Center(child: columns)),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            header,
            SizedBox(height: layout.geometry(8)),
            columns,
          ],
        );
      },
    );
  }
}
