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
    if (module == DashboardModule.exit) {
      return _ExitTile(layout: layout, preview: preview, sample: sample);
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
    final padding = module.span == BentoSpan.half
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
    final reportedScope = sample ? true : ref.watch(overviewTotalScopeProvider);
    final bool only =
        reportedScope ??
        ref.watch(
          appSettingProvider.select((settings) => settings.onlyStatisticsProxy),
        );
    final labels = context.appLocalizations;
    final surge = SurgeTheme.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final up = dark ? const Color(0xffe4ac70) : const Color(0xff9f5521);
    final down = dark ? const Color(0xff8dcc94) : const Color(0xff387542);
    Widget amount(num? n, bool upload, {bool rate = false}) {
      final v = n?.traffic;
      final ink = v == null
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
                number: v?.value ?? '—',
                unit: rate ? '${v?.unit ?? 'B'}/s' : v?.unit ?? 'B',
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
    final namedTile =
        DashboardBentoTileScope.present(context) &&
        !DashboardBentoTileScope.browsingOf(context);
    Widget trend(List<Traffic> samples, {required bool bounded}) {
      final speed = active && samples.isNotEmpty ? samples.last : null;
      final window = visibleOverviewSamples(samples);
      final peakUp = window.fold<num>(0, (m, t) => math.max(m, t.up)).traffic;
      final peakDown = window
          .fold<num>(0, (m, t) => math.max(m, t.down))
          .traffic;
      final zh = Localizations.localeOf(context).languageCode == 'zh';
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
              amount(speed?.up, true, rate: true),
              if (namedTile && (bounded || !sample))
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      DashboardModule.traffic.label(zh),
                      style: context.typography.detailLabel.copyWith(
                        color: surge.textSecondary,
                      ),
                    ),
                  ),
                ),

              amount(speed?.down, false, rate: true),
            ],
          ),
          if (active && window.isNotEmpty && !stack)
            Padding(
              padding: EdgeInsets.only(top: layout.geometry(2)),
              child: Row(
                children: [
                  for (final (peak, align) in [
                    (peakUp, Alignment.centerLeft),
                    (peakDown, Alignment.centerRight),
                  ])
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: align,
                        child: Text(
                          '${zh ? '峰值' : 'Peak'} ${peak.value} ${peak.unit}/s',
                          style: context.typography.detailLabel.copyWith(
                            color: surge.textSecondary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (bounded)
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  vertical: layout.geometry(stack ? 2 : 3),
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

    final card = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: layout.geometry(16),
        vertical: layout.geometry(14),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final bounded = constraints.hasTightHeight;
          final trendBlock = sample
              ? trend(_example, bounded: bounded)
              : ValueListenableBuilder<List<Traffic>>(
                  valueListenable: overviewTrafficHistory,
                  builder: (context, samples, _) =>
                      trend(samples, bounded: bounded),
                );
          return Column(
            mainAxisSize: bounded ? MainAxisSize.max : MainAxisSize.min,
            children: [
              if (sample &&
                  !bounded &&
                  !DashboardBentoTileScope.browsingOf(context)) ...[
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
                  amount(reportedScope != null ? totals.up : null, true),
                  if (!stack)
                    scope
                  else if (bounded)
                    Flexible(
                      child: FittedBox(fit: BoxFit.scaleDown, child: scope),
                    ),
                  amount(reportedScope != null ? totals.down : null, false),
                ],
              ),
              if (stack && !bounded)
                Padding(
                  padding: EdgeInsets.only(top: layout.geometry(4)),
                  child: scope,
                ),
            ],
          );
        },
      ),
    );
    if (sample) return card;
    return dashboardDetailTarget(context, DashboardModule.traffic, card, () {
      final zh = Localizations.localeOf(context).languageCode == 'zh';
      final window = visibleOverviewSamples(overviewTrafficHistory.value);
      String amountText(num bytes) =>
          '${bytes.traffic.value} ${bytes.traffic.unit}';
      return [
        (
          zh ? '统计范围' : 'Scope',
          only ? labels.onlyStatisticsProxy : labels.includesDirectTraffic,
        ),
        (
          zh ? '累计上传' : 'Uploaded',
          reportedScope != null ? amountText(totals.up) : '—',
        ),
        (
          zh ? '累计下载' : 'Downloaded',
          reportedScope != null ? amountText(totals.down) : '—',
        ),
        if (active && window.isNotEmpty) ...[
          (zh ? '图内样本' : 'Visible samples', '${window.length}'),
          for (final upload in [true, false])
            (
              upload
                  ? (zh ? '平均上传' : 'Mean upload')
                  : (zh ? '平均下载' : 'Mean download'),
              '${amountText((window.fold<num>(0, (n, t) => n + (upload ? t.up : t.down)) / window.length).round())}/s',
            ),
        ],
      ];
    });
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

class _ExitTile extends ConsumerStatefulWidget {
  const _ExitTile({
    required this.layout,
    required this.preview,
    required this.sample,
  });

  final DashboardResponsiveLayout layout;
  final bool preview, sample;

  @override
  ConsumerState<_ExitTile> createState() => _ExitTileState();
}

class _ExitTileState extends ConsumerState<_ExitTile> {
  IpInfo? _previous;
  bool _routeChanged = false;
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    if (widget.sample) return;
    NetworkDiagnosticsRevision.addListener(_revision);
    ref.listenManual(currentProfileIdProvider, (_, _) => _invalidate());
    ref.listenManual(checkIpNumProvider, (_, _) => _invalidate());
    ref.listenManual(isStartProvider, (_, _) => _invalidate());
    ref.listenManual(isSmartStoppedProvider, (_, _) => _invalidate());
    ref.listenManual(connectivityResultsProvider, (old, next) {
      if (old != null && !setEquals(old.toSet(), next.toSet())) _invalidate();
    });
    ref.listenManual(
      effectivePatchProvider.select((p) => (p.mode, p.mixedPort)),
      (_, _) => _revision(),
    );
  }

  void _revision() {
    if (ref.read(isStartProvider) && !ref.read(isSmartStoppedProvider)) {
      _invalidate();
    }
  }

  void _invalidate() {
    if (!mounted || _routeChanged) return;
    ref.read(networkDetectionProvider.notifier).invalidatePath();
    setState(() {
      _previous = null;
      _routeChanged = true;
    });
  }

  @override
  void dispose() {
    NetworkDiagnosticsRevision.removeListener(_revision);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _ExitTile(:layout, :sample, :preview) = widget;
    final visible =
        !sample &&
        !preview &&
        ref.watch(appForegroundProvider) &&
        ref.watch(currentPageLabelProvider) == PageLabel.dashboard;
    final offline =
        !sample &&
        ref.watch(connectivityResultsProvider.select(dashboardNetworkOffline));
    if (_routeChanged &&
        visible &&
        !offline &&
        !_scheduled &&
        ref.watch(initProvider)) {
      _scheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scheduled = false;
        if (!mounted ||
            widget.preview ||
            dashboardNetworkOffline(ref.read(connectivityResultsProvider)) ||
            !ref.read(appForegroundProvider) ||
            ref.read(currentPageLabelProvider) != PageLabel.dashboard) {
          return;
        }
        setState(() => _routeChanged = false);
        ref.read(networkDetectionProvider.notifier).startCheck(force: true);
      });
    }
    final surge = SurgeTheme.of(context);
    final labels = context.appLocalizations;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final fullTitle = DashboardModule.exit.label(zh);
    final shortTitle = zh ? '出口' : 'Exit';

    final result = sample ? null : ref.watch(networkDetectionProvider);
    final current = _routeChanged || offline ? null : result?.ipInfo;
    if (current != null) _previous = current;
    final loading = !_routeChanged && result?.isLoading == true;
    final hasChecked = !_routeChanged && result?.hasChecked == true;
    final info = current ?? (loading || hasChecked ? _previous : null);
    final historical = current == null && info != null;
    final historyLabel = zh ? '上次检测' : 'Last check';
    final hasIp = sample || info != null;
    final countryCode = sample ? 'SG' : info?.countryCode;
    final hasFlag = countryCode != null && countryCode.length == 2;
    final headerText = preview ? fullTitle : shortTitle;

    final organization = sample ? 'Oracle Corporation' : info?.organization;
    final asn = sample ? 'AS31898' : info?.asn;
    final family = hasIp
        ? ((info?.ip ?? '').contains(':') ? 'IPv6' : 'IPv4')
        : null;
    final networkNote = historical
        ? historyLabel
        : organization ?? asn ?? family;
    final note = networkNote == null
        ? null
        : Text(
            networkNote,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.start,
            style: context.typography.detailLabel.copyWith(
              color: surge.textSecondary,
            ),
          );

    final regionText = offline
        ? (zh ? '网络不可用' : 'Offline')
        : sample
        ? _region('SG', zh)
        : info != null
        ? (info.countryCode.isNotEmpty
              ? _region(info.countryCode, zh)
              : (zh ? '未知地区' : 'Unknown region'))
        : loading
        ? labels.loading
        : hasChecked
        ? exitCheckFailureLabel(context)
        : (zh ? '点按检测' : 'Tap to check');

    final ipText = offline
        ? (zh ? '联网后检测' : 'Waiting for network')
        : sample
        ? '203.0.113.27'
        : info?.ip ??
              (loading
                  ? (zh ? '正在检测出口' : 'Checking exit')
                  : hasChecked
                  ? (zh ? '点按重试' : 'Tap to retry')
                  : labels.networkDetection);

    final leadingIcon = hasFlag
        ? _RouteFlagBadge(
            countryCode: countryCode,
            layout: layout,
            preview: true,
          )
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
        : SlIcon(SurgeIcons.refresh, size: 16, color: surge.textSecondary);

    final regionWidget = Text(
      regionText,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: context.typography.featuredTitle.copyWith(
        color: hasIp ? surge.textPrimary : surge.textSecondary,
      ),
    );

    final shorten = family == 'IPv6' && ipText.length > 17;
    final address = Text(
      shorten
          ? '${ipText.substring(0, 9)}…${ipText.substring(ipText.length - 5)}'
          : ipText,
      semanticsLabel: hasIp ? ipText : null,
      textDirection: hasIp ? TextDirection.ltr : null,
      textAlign: TextAlign.start,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: hasIp
          ? context.typography.dashboardIpValue.copyWith(
              color: surge.textPrimary,
            )
          : context.typography.detailLabel.copyWith(color: surge.textSecondary),
    );

    final ipWidget = hasIp
        ? FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: address,
          )
        : address;
    final Widget body;
    if (DashboardBentoTileScope.browsingOf(context)) {
      final detail = context.typography.detailLabel.copyWith(
        color: surge.textSecondary,
      );
      final location = Row(
        children: [
          leadingIcon,
          const SizedBox(width: 7),
          Expanded(child: regionWidget),
          if (visible && loading && refreshWidget != null) refreshWidget,
        ],
      );
      final network = organization == null
          ? null
          : DashboardTileLabel(organization, style: detail);
      final identifiers = Row(
        children: [
          if (historical)
            Expanded(
              child: Text(
                historyLabel,
                style: detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            )
          else if (asn != null)
            Expanded(
              child: Text(
                asn,
                style: detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          if (historical && !loading)
            Text(zh ? '重试' : 'Retry', style: detail)
          else if (family != null)
            Text(family, style: detail),
        ],
      );
      body = Padding(
        padding: EdgeInsets.symmetric(
          horizontal: layout.geometry(14),
          vertical: layout.geometry(14),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [location, ipWidget, ?network, if (hasIp) identifiers],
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
                  if (asn != null &&
                      organization != null &&
                      !DashboardBentoTileScope.suppressTrailingOf(context))
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          asn,
                          style: context.typography.detailLabel.copyWith(
                            color: surge.textSecondary,
                          ),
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
              ?note,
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
      enabled: visible && !offline && !loading,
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
    final stationNameStyle = context.typography.rowTitle.copyWith(
      color: surge.textPrimary,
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
    final headerActionHeight = layout.geometry(24);
    final times = [
      for (final target in NetworkDiagnosticTarget.all)
        if (results[target.name]?.latencyMs case final int ms) ms,
    ]..sort();
    final summary = busy
        ? labels.checking
        : times.length == 3
        ? (zh ? '中位数 ${times[1]} ms' : 'Median ${times[1]} ms')
        : (zh ? '测得 ${times.length}/3' : '${times.length}/3 timed');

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
            if (r?.refreshing == true && onRetest != null)
              SizedBox.square(
                dimension: layout.geometry(10),
                child: CircularProgressIndicator(
                  strokeWidth: 1.4,
                  color: surge.textSecondary,
                ),
              )
            else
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

      Widget fit(Widget child, {bool end = false}) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: end
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: child,
      );

      return SurgePressable(
        compact: true,
        borderRadius: BorderRadius.circular(8),
        enabled: onRetest != null && !busy,
        behavior: HitTestBehavior.opaque,
        onTap: onRetest,
        child: Row(
          children: [
            Expanded(
              flex: 40,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox.square(
                    dimension: layout.geometry(17),
                    child: FittedBox(
                      fit: BoxFit.contain,
                      child: TooltipVisibility(
                        visible: false,
                        child: _PlatformBrandIcon(target: t, layout: layout),
                      ),
                    ),
                  ),
                  SizedBox(width: layout.geometry(8)),
                  Flexible(
                    child: fit(
                      Text(t.name, style: stationNameStyle, maxLines: 1),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 27,
              child: fit(
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!direct && code != null && code.isNotEmpty) ...[
                      SizedBox.square(
                        dimension: layout.geometry(14),
                        child: FittedBox(
                          child: _RouteFlagBadge(
                            countryCode: code,
                            layout: layout,
                            preview: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                    ],
                    Text(path, style: detailStyle, maxLines: 1),
                  ],
                ),
              ),
            ),
            Expanded(flex: 33, child: fit(readout, end: true)),
          ],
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
          flex: 3,
          child: Text(
            DashboardModule.latency.label(zh),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.typography.sectionTitle.copyWith(
              color: surge.textSecondary,
            ),
          ),
        ),
        if (!DashboardBentoTileScope.suppressTrailingOf(context))
          Flexible(
            flex: 2,
            fit: FlexFit.tight,
            child: FittedBox(
              alignment: AlignmentDirectional.centerEnd,
              fit: BoxFit.scaleDown,
              child: Text(summary, style: detailStyle),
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

    return LayoutBuilder(
      builder: (context, constraints) {
        final fixed = constraints.hasTightHeight;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: fixed ? MainAxisSize.max : MainAxisSize.min,
          children: [
            if (!DashboardBentoTileScope.browsingOf(context)) ...[
              if (fixed)
                SizedBox(height: headerActionHeight, child: header)
              else
                header,
              SizedBox(height: layout.geometry(4)),
            ] else
              Semantics(label: summary),
            for (final t in NetworkDiagnosticTarget.all)
              if (fixed)
                Expanded(child: station(t))
              else
                ConstrainedBox(
                  constraints: BoxConstraints(minHeight: layout.geometry(32)),
                  child: station(t),
                ),
          ],
        );
      },
    );
  }
}
