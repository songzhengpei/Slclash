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
      return sample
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
          : _OverviewLatencyHost(layout: layout, preview: preview);
    }
    final padding = module.span == BentoSpan.half
        ? DashboardTileGrid.padding(layout)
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
    final up = surge.dashboardSecondary;
    final down = surge.dashboardPrimary;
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
    final namedTile =
        DashboardBentoTileScope.present(context) &&
        !DashboardBentoTileScope.browsingOf(context);
    Widget trend(List<Traffic> samples, {required bool bounded}) {
      final speed = active && samples.isNotEmpty
          ? samples.last
          : const Traffic();
      final zh = Localizations.localeOf(context).languageCode == 'zh';
      final chart = OverviewTrafficChart(
        samples: samples,
        connected: active,
        motionEnabled: !namedTile,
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

              amount(speed.down, false, rate: true),
            ],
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
        vertical: layout.geometry(11),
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
                  amount(totals.up, true),
                  if (!stack)
                    scope
                  else if (bounded)
                    Flexible(
                      child: FittedBox(fit: BoxFit.scaleDown, child: scope),
                    ),
                  amount(totals.down, false),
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
    return dashboardDetailTarget(
      context,
      DashboardModule.traffic,
      card,
      () {
        final zh = Localizations.localeOf(context).languageCode == 'zh';
        final window = visibleOverviewSamples(overviewTrafficHistory.value);
        String amountText(num bytes) =>
            '${bytes.traffic.value} ${bytes.traffic.unit}';
        return [
          (
            zh ? '统计范围' : 'Scope',
            only ? labels.onlyStatisticsProxy : labels.includesDirectTraffic,
          ),
          (zh ? '累计上传' : 'Uploaded', amountText(totals.up)),
          (zh ? '累计下载' : 'Downloaded', amountText(totals.down)),
          if (active && window.isNotEmpty) ...[
            for (final upload in [true, false])
              (
                upload
                    ? (zh ? '峰值上传' : 'Peak upload')
                    : (zh ? '峰值下载' : 'Peak download'),
                '${amountText(window.fold<num>(0, (n, t) => math.max(n, upload ? t.up : t.down)))}/s',
              ),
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
      },
      detail: () {
        final history = overviewTrafficHistory;
        final samples = visibleOverviewSamples(history.value);
        return _TrafficDetails(
          active: active,
          samples: samples,
          generation: history.generation,
          times: history.times.length == history.value.length
              ? history.times
                    .skip(history.times.length - samples.length)
                    .toList()
              : const [],
        );
      },
    );
  }
}

class _TrafficDetails extends ConsumerStatefulWidget {
  const _TrafficDetails({
    required this.active,
    required this.generation,
    required this.samples,
    required this.times,
  });
  final bool active;
  final int generation;
  final List<Traffic> samples;
  final List<DateTime> times;
  @override
  ConsumerState<_TrafficDetails> createState() => _TrafficDetailsState();
}

class _TrafficDetailsState extends ConsumerState<_TrafficDetails> {
  int? selected;

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final surge = SurgeTheme.of(context);
    final samples = widget.samples;
    final index = selected ?? samples.length - 1;
    final style = context.typography.detailLabel.copyWith(
      fontFeatures: SlclashTypeScale.tabularFigures,
      color: surge.textSecondary,
    );
    String bytes(num n) => '${n.traffic.value} ${n.traffic.unit}';
    final stats =
        widget.active && widget.generation == overviewTrafficHistory.generation
        ? ref.watch(dashboardTrafficCompositionProvider)
        : null;
    final data = stats?.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.active && samples.isNotEmpty) ...[
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              void select(Offset local) {
                final next = overviewSampleIndex(
                  local.dx,
                  width,
                  samples.length,
                );
                if (next != selected) setState(() => selected = next);
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onLongPressStart: (e) => select(e.localPosition),
                onLongPressMoveUpdate: (e) => select(e.localPosition),
                child: SizedBox(
                  height: 128,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      OverviewTrafficChart(
                        samples: samples,
                        connected: true,
                        uploadColor: surge.dashboardSecondary,
                        downloadColor: surge.dashboardPrimary,
                      ),
                      if (selected != null)
                        Positioned(
                          left: overviewSampleX(index, width, samples.length),
                          top: 0,
                          bottom: 0,
                          width: 1,
                          child: ColoredBox(color: surge.textSecondary),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
          Wrap(
            spacing: 12,
            children: [
              if (widget.times.isNotEmpty)
                Text(
                  widget.times[index].toIso8601String().substring(11, 19),
                  style: style,
                ),
              Text(
                '↑ ${bytes(samples[index].up)}/s',
                style: style.copyWith(color: surge.dashboardSecondary),
              ),
              Text(
                '↓ ${bytes(samples[index].down)}/s',
                style: style.copyWith(color: surge.dashboardPrimary),
              ),
            ],
          ),
          if (selected == null)
            Text(zh ? '按住曲线查看采样点' : 'Hold to inspect a sample', style: style),
        ],
        const SizedBox(height: 16),
        Text(
          zh ? '流量构成' : 'Traffic breakdown',
          style: context.typography.rowTitle,
        ),
        if (data == null || data.proxy < 0 || data.total < data.proxy)
          Text(
            stats?.isLoading == true ? context.appLocalizations.loading : '—',
            style: style,
          )
        else
          Wrap(
            spacing: 12,
            children: [
              Text('${zh ? '代理' : 'Proxy'} ${bytes(data.proxy)}', style: style),
              Text(
                '${zh ? '直连' : 'Direct'} ${bytes(data.total - data.proxy)}',
                style: style,
              ),
              Text(
                '${zh ? '代理占比' : 'Proxy share'} ${data.total == 0 ? '—' : '${(100 * data.proxy / data.total).toStringAsFixed(1)}%'}',
                style: style,
              ),
            ],
          ),
      ],
    );
  }
}
