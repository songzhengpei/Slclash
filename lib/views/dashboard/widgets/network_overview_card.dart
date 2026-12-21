import 'dart:async';
import 'dart:math' as math;

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/overview_traffic_history.dart';
import 'package:fl_clash/theme/typography/type_scale.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules_rows.dart';
import 'package:fl_clash/views/dashboard/dashboard_surface.dart';
import 'package:fl_clash/widgets/surge/dashboard_frosted_surface.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'network_detection.dart' show exitCheckFailureLabel;
import 'overview_latency_bar.dart';
import 'overview_probe_display.dart';
import 'overview_traffic_chart.dart';
import 'overview_traffic_metrics.dart';
import 'overview_traffic_ring.dart';

part 'overview_blocks.dart';

@visibleForTesting
class NetworkOverviewCardLayout {
  const NetworkOverviewCardLayout({
    required this.headerHeight,
    required this.chartHeight,
    required this.trafficTitleToChartGap,
    required this.latencyHeaderToRowsGap,
    required this.afterTrafficGap,
    required this.headerToChartGap,
    required this.chartToDividerGap,
    required this.dividerToTrafficGap,
    required this.detectionTopGap,
    required this.detectionBottomGap,
    required this.latencyRowGap,
  });

  final double headerHeight;
  final double chartHeight;
  final double trafficTitleToChartGap;
  final double latencyHeaderToRowsGap;
  final double afterTrafficGap;
  final double headerToChartGap;
  final double chartToDividerGap;
  final double dividerToTrafficGap;
  final double detectionTopGap;
  final double detectionBottomGap;
  final double latencyRowGap;
}

class NetworkOverviewCardLayoutCalculator {
  const NetworkOverviewCardLayoutCalculator._();

  static const double dividerHeight = 1;
  static const double detectionVerticalGap = 16;
  static const double pixelRoundingAllowance = 1;

  static double headerHeightFor(DashboardResponsiveLayout layout) =>
      math.max(layout.legacy(28), layout.textIcon(18));
  static double chartHeightFor(DashboardResponsiveLayout layout) =>
      layout.legacy(82);
  static double headerToChartGapFor(DashboardResponsiveLayout layout) =>
      layout.legacy(10);
  static double chartToDividerGapFor(DashboardResponsiveLayout layout) =>
      layout.legacy(16);
  static double dividerToTrafficGapFor(DashboardResponsiveLayout layout) =>
      layout.legacy(16);
  static double trafficTitleToChartGapFor(DashboardResponsiveLayout layout) =>
      layout.legacy(24);
  static double latencyHeaderToRowsGapFor(DashboardResponsiveLayout layout) =>
      layout.legacy(14);
  static double latencyRowGapFor(DashboardResponsiveLayout layout) =>
      layout.legacy(12);
  static double trafficToDividerGapFor(DashboardResponsiveLayout layout) =>
      layout.legacy(16);
  static double detectionBarHeightFor(DashboardResponsiveLayout layout) {
    const metricLineHeight = 16.0;
    final scaledLineHeight = metricLineHeight * layout.textScale;
    return layout.legacy(34) + math.max(0, scaledLineHeight - metricLineHeight);
  }

  static double detectionSectionHeightFor(DashboardResponsiveLayout layout) =>
      detectionVerticalGap * 2 + detectionBarHeightFor(layout);

  static double _trafficSectionMinHeightFor(DashboardResponsiveLayout layout) {
    final donutColumn =
        headerHeightFor(layout) +
        trafficTitleToChartGapFor(layout) +
        layout.legacy(78);
    final latencyColumn =
        headerHeightFor(layout) +
        latencyHeaderToRowsGapFor(layout) +
        layout.legacy(25) * 3 +
        latencyRowGapFor(layout) * 2;
    if (layout.requiresReflow) {
      return donutColumn + layout.geometry(12) + latencyColumn;
    }
    return math.max(donutColumn, latencyColumn);
  }

  static double naturalOuterHeightFor(DashboardResponsiveLayout layout) {
    return layout.legacy(16) +
        naturalInnerHeightFor(layout) +
        pixelRoundingAllowance;
  }

  static double naturalInnerHeightFor(DashboardResponsiveLayout layout) {
    if (overviewChartEnabled) {
      return headerHeightFor(layout) +
          headerToChartGapFor(layout) +
          chartHeightFor(layout) +
          layout.geometry(68 + 70 * 2) +
          dividerHeight * 3 +
          detectionSectionHeightFor(layout);
    }
    final reflowHeaderExtra = layout.requiresReflow ? layout.geometry(32) : 0.0;
    final reflowTextExtra = layout.requiresReflow
        ? layout.legacy(72) * math.max(0, layout.textScale - 1)
        : 0.0;
    return headerHeightFor(layout) +
        reflowHeaderExtra +
        reflowTextExtra +
        headerToChartGapFor(layout) +
        chartHeightFor(layout) +
        chartToDividerGapFor(layout) +
        dividerHeight +
        dividerToTrafficGapFor(layout) +
        _trafficSectionMinHeightFor(layout) +
        trafficToDividerGapFor(layout) +
        dividerHeight +
        detectionSectionHeightFor(layout);
  }

  @visibleForTesting
  static NetworkOverviewCardLayout layoutFor({
    required double availableOuterHeight,
    required DashboardResponsiveLayout responsiveLayout,
    required double contentExpansionFraction,
  }) {
    final naturalOuterHeight = naturalOuterHeightFor(responsiveLayout);
    final resolvedOuterHeight = math.max(
      availableOuterHeight,
      naturalOuterHeight,
    );
    final extraHeight = resolvedOuterHeight - naturalOuterHeight;
    final distributedExtraHeight =
        extraHeight * contentExpansionFraction.clamp(0.0, 1.0);
    return NetworkOverviewCardLayout(
      headerHeight: headerHeightFor(responsiveLayout),
      chartHeight:
          chartHeightFor(responsiveLayout) + distributedExtraHeight * 0.40,
      headerToChartGap:
          headerToChartGapFor(responsiveLayout) + distributedExtraHeight * 0.10,
      chartToDividerGap:
          chartToDividerGapFor(responsiveLayout) +
          distributedExtraHeight * 0.075,
      dividerToTrafficGap:
          dividerToTrafficGapFor(responsiveLayout) +
          distributedExtraHeight * 0.075,
      trafficTitleToChartGap:
          trafficTitleToChartGapFor(responsiveLayout) +
          distributedExtraHeight * 0.10,
      latencyHeaderToRowsGap:
          latencyHeaderToRowsGapFor(responsiveLayout) +
          distributedExtraHeight * 0.06,
      latencyRowGap:
          latencyRowGapFor(responsiveLayout) + distributedExtraHeight * 0.02,
      afterTrafficGap:
          trafficToDividerGapFor(responsiveLayout) +
          distributedExtraHeight * 0.02,
      detectionTopGap: detectionVerticalGap,
      detectionBottomGap: detectionVerticalGap,
    );
  }
}

const _trafficChartMaxY = 0.2;
const _uploadChartCenterY = 0.13;
const _downloadChartCenterY = 0.077;
const _trafficChartHalfSpan =
    (_uploadChartCenterY - _downloadChartCenterY) * 0.45;

List<Point> _trafficSeries(
  List<Traffic> traffics,
  num Function(Traffic traffic) valueOf,
  List<double> placeholder,
  double centerY,
) {
  final values = traffics
      .map((traffic) => valueOf(traffic).toDouble())
      .toList();
  final hasRealData = values.any((value) => value > 0);
  final source = hasRealData ? values : placeholder;
  final minValue = source.reduce((a, b) => a < b ? a : b);
  final maxValue = source.reduce((a, b) => a > b ? a : b);
  final valueSpan = maxValue - minValue;
  return source.asMap().entries.map((entry) {
    final normalized = valueSpan == 0
        ? 0.5
        : (entry.value - minValue) / valueSpan;
    final y =
        centerY -
        _trafficChartHalfSpan +
        normalized * _trafficChartHalfSpan * 2;
    return Point(entry.key.toDouble(), y);
  }).toList();
}

class SurgeNetworkOverviewCard extends StatelessWidget {
  const SurgeNetworkOverviewCard({
    super.key,
    required this.layout,
    this.contentExpansionFraction = 0,
    this.onEdit,
  });

  final VoidCallback? onEdit;

  /// Keeps latency results/timer across Row ↔ Column reflow.
  static final GlobalKey _overviewLatencyHostKey = GlobalKey(
    debugLabel: 'overviewLatencyHost',
  );

  final DashboardResponsiveLayout layout;
  final double contentExpansionFraction;

  @override
  Widget build(BuildContext context) {
    if (NavigationTrace.enabled) {
      NavigationTrace.noteHotspotBuild('network_overview');
    }
    final surge = SurgeTheme.of(context);
    final inset = OverviewStationRow.stationInset(layout);
    Widget aligned(Widget child) => Padding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      child: child,
    );
    final card = Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        layout.cardHorizontalPadding - inset,
        layout.legacy(16),
        layout.cardHorizontalPadding - inset,
        0,
      ),
      decoration: DashboardSurface.cardDecoration(
        surge: surge,
        brightness: Theme.of(context).brightness,
        borderRadius: BorderRadius.circular(layout.cardRadius),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final cardLayout = NetworkOverviewCardLayoutCalculator.layoutFor(
            availableOuterHeight: constraints.maxHeight.isFinite
                ? constraints.maxHeight + layout.legacy(16)
                : NetworkOverviewCardLayoutCalculator.naturalOuterHeightFor(
                    layout,
                  ),
            responsiveLayout: layout,
            contentExpansionFraction: contentExpansionFraction,
          );
          final trafficSection = layout.requiresReflow
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _OverviewTrafficTotals(
                      layout: layout,
                      cardLayout: cardLayout,
                    ),
                    SizedBox(height: layout.geometry(12)),
                    _OverviewLatencyHost(
                      key: _overviewLatencyHostKey,
                      layout: layout,
                      cardLayout: cardLayout,
                    ),
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: layout.geometry(112),
                      child: _OverviewTrafficTotals(
                        layout: layout,
                        cardLayout: cardLayout,
                      ),
                    ),
                    Expanded(
                      child: _OverviewLatencyHost(
                        key: _overviewLatencyHostKey,
                        layout: layout,
                        cardLayout: cardLayout,
                      ),
                    ),
                  ],
                );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              aligned(_OverviewHeader(layout: layout, cardLayout: cardLayout)),
              SizedBox(height: cardLayout.headerToChartGap),
              aligned(
                _OverviewSpeedCharts(layout: layout, cardLayout: cardLayout),
              ),
              if (overviewChartEnabled) ...[
                aligned(_OverviewTotalsHost(layout: layout)),
                Consumer(
                  builder: (context, ref, _) => OverviewModuleSlots(
                    layout: layout,
                    cardLayout: cardLayout,
                    modules: ref.watch(dashboardModulesProvider),
                    ready: ref.watch(dashboardModulesReadyProvider),
                  ),
                ),
              ] else ...[
                SizedBox(height: cardLayout.chartToDividerGap),
                aligned(Container(height: 1, color: surge.separator)),
                SizedBox(height: cardLayout.dividerToTrafficGap),
                aligned(trafficSection),
                SizedBox(height: cardLayout.afterTrafficGap),
              ],
              aligned(Container(height: 1, color: surge.separator)),
              SizedBox(height: cardLayout.detectionTopGap),
              aligned(_OverviewDetectionHost(layout: layout)),
              SizedBox(height: cardLayout.detectionBottomGap),
            ],
          );
        },
      ),
    );
    if (onEdit == null) return card;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: onEdit,
      child: card,
    );
  }
}

Widget _overviewVariant({
  required Widget original,
  required WidgetBuilder preview,
}) {
  return overviewChartEnabled ? Builder(builder: preview) : original;
}

class _OverviewHeader extends ConsumerWidget {
  const _OverviewHeader({required this.layout, required this.cardLayout});

  final DashboardResponsiveLayout layout;
  final NetworkOverviewCardLayout cardLayout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final surge = SurgeTheme.of(context);
    final isStart = ref.watch(isStartProvider);
    final overviewLabels = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: layout.textIcon(18),
          height: cardLayout.headerHeight,
          child: Align(
            alignment: Alignment.centerLeft,
            child: SlIcon(
              SurgeIcons.network,
              color: useR49
                  ? (isStart ? surge.textPrimary : surge.textSecondary)
                  : (isStart ? surge.primary : surge.inactive),
              duotone: isStart,
              size: layout.textIcon(18),
            ),
          ),
        ),
        SizedBox(width: layout.geometry(8)),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.appLocalizations.networkOverview,
                style: context.typography.cardTitle.copyWith(
                  color: surge.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
    final semantic = surge.semantic;
    final uploadColor = isStart
        ? semantic.dashboardDynamicActive
        : semantic.dashboardInactive;
    final downloadColor = isStart
        ? semantic.dashboardActiveGreen
        : semantic.dashboardInactiveVariant;
    Widget badge(Traffic speed) => _LiveSpeedBadge(
      up: speed.up,
      down: speed.down,
      upColor: uploadColor,
      downColor: downloadColor,
      layout: layout,
      reflow: layout.requiresReflow,
    );
    final originalSpeed = ValueListenableBuilder<Traffic>(
      valueListenable: currentSpeedNotifier,
      builder: (_, speed, _) => badge(speed),
    );
    final liveSpeed = _overviewVariant(
      original: originalSpeed,
      preview: (_) => ValueListenableBuilder<List<Traffic>>(
        valueListenable: overviewTrafficHistory,
        builder: (_, samples, _) => OverviewTrafficMetrics(
          traffic: isStart && samples.isNotEmpty
              ? samples.last
              : const Traffic(),
          layout: layout,
          connected: isStart,
          rate: true,
          separate: layout.separateReadings,
        ),
      ),
    );
    if (layout.requiresReflow ||
        (overviewChartEnabled && layout.separateReadings)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          overviewLabels,
          SizedBox(height: layout.geometry(8)),
          Align(alignment: Alignment.centerRight, child: liveSpeed),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: overviewLabels),
        SizedBox(width: layout.geometry(12)),
        liveSpeed,
      ],
    );
  }
}

class _OverviewSpeedCharts extends ConsumerWidget {
  const _OverviewSpeedCharts({required this.layout, required this.cardLayout});

  final DashboardResponsiveLayout layout;
  final NetworkOverviewCardLayout cardLayout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (NavigationTrace.enabled) {
      NavigationTrace.noteHotspotEvent('traffic_history_update');
    }
    final surge = SurgeTheme.of(context);
    final semantic = surge.semantic;
    final traffics = ref.watch(trafficsProvider).list;
    final isStart = ref.watch(isStartProvider);
    final uploadColor = isStart
        ? semantic.dashboardDynamicActive
        : semantic.dashboardInactive;
    final downloadColor = isStart
        ? semantic.dashboardActiveGreen
        : semantic.dashboardInactiveVariant;
    Widget original() =>
        _originalChart(traffics, isStart, uploadColor, downloadColor);

    return SizedBox(
      height: cardLayout.chartHeight,
      child: overviewChartEnabled
          ? ValueListenableBuilder<List<Traffic>>(
              valueListenable: overviewTrafficHistory,
              builder: (_, samples, _) => OverviewTrafficChart(
                samples: samples,
                connected: isStart,
                uploadColor: uploadColor,
                downloadColor: downloadColor,
              ),
            )
          : original(),
    );
  }

  Widget _originalChart(
    List<Traffic> traffics,
    bool isStart,
    Color uploadColor,
    Color downloadColor,
  ) {
    final uploadPoints = _trafficSeries(
      traffics,
      (traffic) => traffic.up,
      const [0.13, 0.13, 0.13, 0.13, 0.13, 0.13, 0.13, 0.13],
      _uploadChartCenterY,
    );
    final downloadPoints = _trafficSeries(
      traffics,
      (traffic) => traffic.down,
      const [0.077, 0.077, 0.077, 0.077, 0.077, 0.077, 0.077, 0.077],
      _downloadChartCenterY,
    );
    final lineFillStartAlpha = isStart ? 0.16 : 1.0;
    final lineFillEndAlpha = isStart ? 0.03 : 0.08;
    return Stack(
      children: [
        Positioned.fill(
          child: LineChart(
            points: uploadPoints,
            color: uploadColor,
            gradient: true,
            gradientStartAlpha: lineFillStartAlpha,
            gradientEndAlpha: lineFillEndAlpha,
            duration: commonDuration,
            minY: 0,
            maxY: _trafficChartMaxY,
          ),
        ),
        Positioned.fill(
          child: LineChart(
            points: downloadPoints,
            color: downloadColor,
            gradient: true,
            gradientStartAlpha: lineFillStartAlpha,
            gradientEndAlpha: lineFillEndAlpha,
            duration: commonDuration,
            minY: 0,
            maxY: _trafficChartMaxY,
          ),
        ),
      ],
    );
  }
}

class _OverviewTrafficTotals extends ConsumerWidget {
  const _OverviewTrafficTotals({
    required this.layout,
    required this.cardLayout,
  });

  final DashboardResponsiveLayout layout;
  final NetworkOverviewCardLayout cardLayout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (NavigationTrace.enabled) {
      NavigationTrace.noteHotspotEvent('total_traffic_update');
    }
    final surge = SurgeTheme.of(context);
    final semantic = surge.semantic;
    final totalTraffic = ref.watch(totalTrafficProvider);
    final isStart = ref.watch(isStartProvider);
    final uploadColor = isStart
        ? semantic.dashboardDynamicActive
        : semantic.dashboardInactive;
    final downloadColor = isStart
        ? semantic.dashboardActiveGreen
        : semantic.dashboardInactiveVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: layout.textIcon(18),
              height: cardLayout.headerHeight,
              child: Align(
                alignment: Alignment.centerLeft,
                child: SlIcon(
                  SurgeIcons.traffic,
                  size: layout.textIcon(18),
                  color: useR49
                      ? (isStart ? surge.textPrimary : surge.textSecondary)
                      : (isStart ? surge.primary : surge.inactive),
                  duotone: isStart,
                ),
              ),
            ),
            SizedBox(width: layout.geometry(8)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.appLocalizations.trafficUsage,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.typography.cardTitle.copyWith(
                      color: surge.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        SizedBox(height: cardLayout.trafficTitleToChartGap),
        Padding(
          padding: EdgeInsets.only(left: layout.geometry(2)),
          child: SizedBox(
            width: layout.legacy(78),
            height: layout.legacy(78),
            child: _overviewVariant(
              preview: (_) => OverviewTrafficRing(
                up: totalTraffic.up,
                down: totalTraffic.down,
                connected: isStart,
                animate: ref
                    .read(setupActionProvider.notifier)
                    .animateOverviewTotal,
                uploadColor: uploadColor,
                downloadColor: downloadColor,
              ),
              original: DonutChart(
                data: [
                  DonutChartData(
                    value: totalTraffic.up.toDouble(),
                    color: uploadColor,
                  ),
                  DonutChartData(
                    value: totalTraffic.down.toDouble(),
                    color: downloadColor,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _OverviewDetectionHost extends ConsumerWidget {
  const _OverviewDetectionHost({required this.layout});

  final DashboardResponsiveLayout layout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (NavigationTrace.enabled) {
      NavigationTrace.noteHotspotEvent('network_detection_update');
    }
    final surge = SurgeTheme.of(context);
    final networkIpInfo = ref.watch(
      networkDetectionProvider.select((s) => s.ipInfo),
    );
    final networkIsLoading = ref.watch(
      networkDetectionProvider.select((s) => s.isLoading),
    );
    final networkHasChecked = ref.watch(
      networkDetectionProvider.select((s) => s.hasChecked),
    );
    final isForeground = ref.watch(appForegroundProvider);
    final isDashboardActive = ref.watch(
      currentPageLabelProvider.select((l) => l == PageLabel.dashboard),
    );
    final animate = isForeground && isDashboardActive && networkIsLoading;
    return _overviewVariant(
      preview: (_) => OverviewDetectionRow(
        ipInfo: networkIpInfo,
        isLoading: networkIsLoading,
        hasChecked: networkHasChecked,
        shouldAnimate: animate,
        layout: layout,
      ),
      original: _NetworkDetectionBar(
        ipInfo: networkIpInfo,
        isLoading: networkIsLoading,
        hasChecked: networkHasChecked,
        shouldAnimate: animate,
        primaryColor: surge.primary,
        textColor: surge.textPrimary,
        secondaryTextColor: surge.textSecondary,
        fillColor: surge.fill,
        dangerColor: surge.red,
        label: context.appLocalizations.networkDetection,
        layout: layout,
      ),
    );
  }
}

/// Test-only mount/dispose counters. Production never reads these.
@visibleForTesting
class OverviewLatencyHostLifecycle {
  OverviewLatencyHostLifecycle._();

  static int mounts = 0;
  static int disposes = 0;

  static void reset() {
    mounts = 0;
    disposes = 0;
  }
}

final overviewLatencySessionFactoryProvider =
    Provider<NetworkDiagnosticsSession Function()>(
      (_) =>
          () => NetworkDiagnosticsSession(
            listConnections: () async {
              if (!coreController.isCompleted) return [];
              return coreController.getConnections();
            },
            coreCountryLookup: (ip) async {
              if (!coreController.isCompleted) return null;
              final info = await coreController
                  .getCountryCode(ip)
                  .timeout(networkDiagnosticsTimeout);
              return info?.countryCode;
            },
          ),
    );

class _OverviewLatencyHost extends ConsumerStatefulWidget {
  const _OverviewLatencyHost({
    super.key,
    required this.layout,
    this.cardLayout,
    this.stationRow = false,
    this.modern = false,
    this.preview = false,
  });

  final bool stationRow;
  final bool modern, preview;
  final DashboardResponsiveLayout layout;
  final NetworkOverviewCardLayout? cardLayout;

  @override
  ConsumerState<_OverviewLatencyHost> createState() =>
      _OverviewLatencyHostState();
}

class _OverviewLatencyHostState extends ConsumerState<_OverviewLatencyHost> {
  static const _latencyRefreshInterval = Duration(seconds: 60);
  static const _pageLabel = PageLabel.dashboard;
  static const _coalesceWindow = Duration(milliseconds: 200);

  late final NetworkDiagnosticsSession _session;
  late final _display = widget.stationRow ? OverviewProbeDisplay() : null;
  Map<String, NetworkDiagnosticTargetState>? _previewResults;
  bool? _previewDirect;
  late bool _usingProxy;
  Timer? _latencyRefreshTimer;
  Timer? _coalesceTimer;
  var _pendingRouteChange = false;
  String _pendingReason = 'periodic';

  Map<String, NetworkDiagnosticTargetState> get _latencyResults =>
      _session.store.states;

  @override
  void initState() {
    super.initState();
    OverviewLatencyHostLifecycle.mounts++;
    if (widget.stationRow) _usingProxy = _shouldUseClashRoute(ref);
    _session = ref.read(overviewLatencySessionFactoryProvider)();
    ref.listenManual(appForegroundProvider, (prev, next) {
      _syncLatencyRefreshTimer();
      if (next) {
        _requestRefresh(reason: 'foreground', routeChange: true);
      }
    });
    ref.listenManual(currentPageLabelProvider, (prev, next) {
      _syncLatencyRefreshTimer();
      if (next == _pageLabel) {
        _requestRefresh(reason: 'dashboard_active', routeChange: true);
      }
    });
    ref.listenManual(isStartProvider, (prev, next) {
      if (prev != next) {
        _checkProxyPath();
        _requestRefresh(
          reason: next ? 'vpn_start' : 'vpn_stop',
          routeChange: true,
        );
      }
    });
    ref.listenManual(checkIpNumProvider, (prev, next) {
      if (prev != next) {
        _invalidatePath();
        _requestRefresh(reason: 'connectivity', routeChange: true);
      }
    });
    ref.listenManual(currentProfileIdProvider, (_, _) {
      _invalidatePath();
      _requestRefresh(reason: 'profile', routeChange: true);
    });
    ref.listenManual(isSmartStoppedProvider, (prev, next) {
      if (prev != next) {
        _checkProxyPath();
        _requestRefresh(reason: 'smart_stop', routeChange: true);
      }
    });
    ref.listenManual(connectivityResultsProvider, (previous, next) {
      if (previous != null && !setEquals(previous.toSet(), next.toSet())) {
        _invalidatePath();
        _syncLatencyRefreshTimer();
        _requestRefresh(reason: 'connectivity', routeChange: true);
      }
    });
    if (widget.stationRow) {
      ref.listenManual(
        effectivePatchProvider.select(
          (config) => (config.mode, config.mixedPort),
        ),
        (_, _) {
          if (_shouldUseClashRoute(ref)) {
            _invalidatePath();
            _requestRefresh(reason: 'route_revision', routeChange: true);
          }
        },
      );
    }
    NetworkDiagnosticsRevision.addListener(_onRevision);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_shouldRunLatencyRefresh(ref)) {
        _requestRefresh(reason: 'dashboard_active', routeChange: false);
      }
      _syncLatencyRefreshTimer();
    });
  }

  void _onRevision() {
    if (_shouldUseClashRoute(ref)) _invalidatePath();
    _requestRefresh(reason: 'route_revision', routeChange: true);
  }

  void _invalidatePath() {
    _session.cancel();
    if (mounted) _latencySetState(() => _display?.invalidate());
  }

  void _checkProxyPath() {
    if (!widget.stationRow) return _invalidatePath();
    final proxy = _shouldUseClashRoute(ref);
    if (_usingProxy == proxy) return;
    _usingProxy = proxy;
    _invalidatePath();
  }

  @override
  void dispose() {
    _session.cancel();
    OverviewLatencyHostLifecycle.disposes++;
    NetworkDiagnosticsRevision.removeListener(_onRevision);
    if (NavigationTrace.enabled) {
      NavigationTrace.networkLatencyTimerActive = false;
    }
    _latencyRefreshTimer?.cancel();
    _coalesceTimer?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(_OverviewLatencyHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.preview == oldWidget.preview) return;
    if (widget.modern) {
      _previewResults = widget.preview ? Map.of(_display!.results) : null;
      _previewDirect = widget.preview ? !_usingProxy : null;
    }
    _syncLatencyRefreshTimer();
    if (!widget.preview && (_display?.results.isEmpty ?? false)) {
      _requestRefresh(reason: 'dashboard_active', routeChange: false);
    }
  }

  bool _shouldRunLatencyRefresh(WidgetRef ref) {
    if (widget.preview) return false;
    final uiAutoRefresh = ref.read(uiAutoRefreshEnabledProvider);
    final isDashboardPage = ref.read(currentPageLabelProvider) == _pageLabel;
    return uiAutoRefresh &&
        isDashboardPage &&
        ref.read(appForegroundProvider) &&
        !dashboardNetworkOffline(ref.read(connectivityResultsProvider));
  }

  bool _shouldUseClashRoute(WidgetRef ref) {
    final isRunning = ref.read(isStartProvider);
    final isSmartStopped = ref.read(isSmartStoppedProvider);
    return isRunning && !isSmartStopped;
  }

  void _syncLatencyRefreshTimer() {
    if (!_shouldRunLatencyRefresh(ref)) {
      _session.cancel();
      _display?.invalidate();
      _coalesceTimer?.cancel();
      _pendingRouteChange = false;
      if (_latencyRefreshTimer != null) {
        _latencyRefreshTimer?.cancel();
        _latencyRefreshTimer = null;
      }
      if (NavigationTrace.enabled) {
        NavigationTrace.networkLatencyTimerActive = false;
      }
      return;
    }
    if (_latencyRefreshTimer != null) return;
    _latencyRefreshTimer = Timer.periodic(_latencyRefreshInterval, (_) {
      _requestRefresh(reason: 'periodic', routeChange: false);
    });
    if (NavigationTrace.enabled) {
      NavigationTrace.networkLatencyTimerActive = true;
    }
  }

  void _requestRefresh({
    required String reason,
    required bool routeChange,
    bool immediate = false,
  }) {
    if (!mounted || (!immediate && !_shouldRunLatencyRefresh(ref))) return;
    if (immediate) {
      _coalesceTimer?.cancel();
      final pendingChange = routeChange || _pendingRouteChange;
      _pendingRouteChange = false;
      unawaited(_runRefresh(reason: reason, routeChange: pendingChange));
      return;
    }
    _pendingRouteChange = _pendingRouteChange || routeChange;
    _pendingReason = reason;
    _coalesceTimer?.cancel();
    _coalesceTimer = Timer(_coalesceWindow, () {
      final pendingChange = _pendingRouteChange;
      _pendingRouteChange = false;
      unawaited(
        _runRefresh(reason: _pendingReason, routeChange: pendingChange),
      );
    });
  }

  Future<void> _runRefresh({
    required String reason,
    required bool routeChange,
  }) async {
    if (!mounted ||
        widget.preview ||
        dashboardNetworkOffline(ref.read(connectivityResultsProvider)) ||
        !ref.read(appForegroundProvider) ||
        ref.read(currentPageLabelProvider) != _pageLabel ||
        (reason != 'manual' && !ref.read(uiAutoRefreshEnabledProvider))) {
      return;
    }
    final hasProxy = _shouldUseClashRoute(ref);
    final mixedPort = hasProxy
        ? ref.read(effectivePatchProvider).mixedPort
        : null;
    final path = _display?.path;
    await _session.refresh(
      mixedPort: mixedPort != 0 ? mixedPort : null,
      routeChange: routeChange,
      reason: reason,
      onChanged: () {
        if (mounted) {
          _latencySetState(() {
            if (path != null) _display!.update(path, _latencyResults);
          });
        }
      },
    );
  }

  void _latencySetState(VoidCallback fn) {
    if (NavigationTrace.enabled) {
      NavigationTrace.noteHotspotEvent('latency_setState');
    }
    setState(fn);
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final semantic = surge.semantic;
    final isForeground = ref.watch(appForegroundProvider);
    final isDashboardActive = ref.watch(
      currentPageLabelProvider.select((l) => l == PageLabel.dashboard),
    );
    final hasRefreshing = _latencyResults.values.any((r) => r.refreshing);
    final shouldAnimatePending =
        isForeground && isDashboardActive && hasRefreshing;

    final responsiveLayout = widget.layout;
    void retest() =>
        _requestRefresh(reason: 'manual', routeChange: false, immediate: true);

    if (widget.modern) {
      final offline = ref.watch(
        connectivityResultsProvider.select(dashboardNetworkOffline),
      );
      return _StationGrid(
        layout: responsiveLayout,
        results: _previewResults ?? _display!.results,
        onRetest:
            widget.preview || offline || !isForeground || !isDashboardActive
            ? null
            : retest,
        direct: _previewDirect ?? !_usingProxy,
      );
    }
    if (widget.stationRow) {
      return OverviewStationRow(
        layout: responsiveLayout,
        results: _display!.results,
        onRetest: retest,
        animate: isForeground && isDashboardActive,
      );
    }
    final cardLayout = widget.cardLayout!;
    return Column(
      children: [
        SizedBox(
          height: cardLayout.headerHeight,
          child: Row(
            children: [
              const Spacer(),
              _OverviewTotalTrafficBadge(layout: responsiveLayout),
            ],
          ),
        ),
        SizedBox(height: cardLayout.latencyHeaderToRowsGap),
        _overviewVariant(
          preview: (_) => OverviewLatencyPreview(
            results: _display!.results,
            onRetest: retest,
            animate: isForeground && isDashboardActive,
            rowGap: cardLayout.latencyRowGap,
            layout: responsiveLayout,
          ),
          original: PlatformLatencyPanel(
            targets: NetworkDiagnosticTarget.all,
            results: _latencyResults,
            fallbackCountryCode: null,
            activeColor: semantic.dashboardDynamicActive,
            fillColor: surge.fill,
            textColor: surge.textPrimary,
            secondaryTextColor: surge.textSecondary,
            dangerColor: surge.red,
            latencyGood: semantic.latencyGood,
            latencyMedium: semantic.latencyMedium,
            latencyBad: semantic.latencyBad,
            onRetest: retest,
            shouldAnimatePending: shouldAnimatePending,
            rowGap: cardLayout.latencyRowGap,
            layout: responsiveLayout,
          ),
        ),
      ],
    );
  }
}

class _OverviewTotalTrafficBadge extends ConsumerWidget {
  const _OverviewTotalTrafficBadge({required this.layout});

  final DashboardResponsiveLayout layout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final surge = SurgeTheme.of(context);
    final semantic = surge.semantic;
    final totalTraffic = ref.watch(totalTrafficProvider);
    final isStart = ref.watch(isStartProvider);
    return _overviewVariant(
      preview: (_) => OverviewTrafficMetrics(
        traffic: totalTraffic,
        layout: layout,
        connected: isStart,
        rate: false,
      ),
      original: _TotalTrafficBadge(
        up: totalTraffic.up,
        down: totalTraffic.down,
        upColor: isStart
            ? semantic.dashboardDynamicActive
            : semantic.dashboardInactive,
        downColor: isStart
            ? semantic.dashboardActiveGreen
            : semantic.dashboardInactiveVariant,
        layout: layout,
      ),
    );
  }
}

class _LiveSpeedBadge extends StatelessWidget {
  const _LiveSpeedBadge({
    required this.up,
    required this.down,
    required this.upColor,
    required this.downColor,
    required this.layout,
    required this.reflow,
  });

  final num up;
  final num down;
  final Color upColor;
  final Color downColor;
  final DashboardResponsiveLayout layout;
  final bool reflow;

  @override
  Widget build(BuildContext context) {
    final lines = [
      _LiveSpeedLine(
        icon: SurgeIcons.arrowUp,
        value: '${up.traffic.show}/s',
        color: upColor,
        layout: layout,
      ),
      _LiveSpeedLine(
        icon: SurgeIcons.arrowDown,
        value: '${down.traffic.show}/s',
        color: downColor,
        layout: layout,
      ),
    ];
    return reflow
        ? Wrap(
            spacing: layout.geometry(12),
            runSpacing: layout.geometry(6),
            alignment: WrapAlignment.end,
            children: lines,
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              lines.first,
              SizedBox(width: layout.geometry(12)),
              lines.last,
            ],
          );
  }
}

class _LiveSpeedLine extends StatelessWidget {
  const _LiveSpeedLine({
    required this.icon,
    required this.value,
    required this.color,
    required this.layout,
  });

  final IconData icon;
  final String value;
  final Color color;
  final DashboardResponsiveLayout layout;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SlIcon(icon, size: layout.textIcon(14), color: color, duotone: false),
        SizedBox(width: layout.geometry(4)),
        Text(value, style: context.typography.metric.copyWith(color: color)),
      ],
    );
  }
}

class OverviewDetectionRow extends StatelessWidget {
  const OverviewDetectionRow({
    super.key,
    required this.ipInfo,
    required this.isLoading,
    required this.hasChecked,
    required this.shouldAnimate,
    required this.layout,
  });

  final IpInfo? ipInfo;
  final bool isLoading;
  final bool hasChecked;
  final bool shouldAnimate;
  final DashboardResponsiveLayout layout;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final label = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SlIcon(
          SurgeIcons.networkCheck,
          renewal: useR49 || networkDetectionRenewal,
          size: layout.textIcon(18),
          color: useR49 || networkDetectionRenewal
              ? surge.textPrimary
              : surge.primary,
          duotone: true,
        ),
        SizedBox(width: layout.geometry(8)),
        Text(
          context.appLocalizations.networkDetection,
          maxLines: 1,
          style: context.typography.overviewDetectionLabel.copyWith(
            color: surge.textSecondary,
          ),
        ),
      ],
    );
    final height = NetworkOverviewCardLayoutCalculator.detectionBarHeightFor(
      layout,
    );
    return SizedBox(
      height: height,
      child: DashboardFrostedSurface(
        radius: BorderRadius.circular(height / 2),
        base: surge.fill,
        track: false,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: layout.geometry(14)),
          child: LayoutBuilder(
            builder: (context, constraints) => Row(
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * .43,
                  ),
                  child: FittedBox(fit: BoxFit.scaleDown, child: label),
                ),
                SizedBox(width: layout.geometry(10)),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: _value(context, surge),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _value(BuildContext context, SurgeTheme surge) {
    final info = ipInfo;
    if (info != null) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        textDirection: TextDirection.ltr,
        children: [
          if (info.countryCode.isNotEmpty) ...[
            _RouteFlagBadge(
              countryCode: info.countryCode,
              layout: layout,
              preview: true,
            ),
            SizedBox(width: layout.geometry(5)),
          ],
          Flexible(child: _OverviewAddress(ip: info.ip)),
        ],
      );
    }
    final labels = context.appLocalizations;
    final style = context.typography.overviewDetectionStatus.copyWith(
      color: surge.textSecondary,
    );
    if (isLoading) {
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: layout.geometry(12),
              child: CommonCircleLoading(
                color: surge.primary,
                active:
                    shouldAnimate &&
                    !MediaQuery.disableAnimationsOf(context) &&
                    TickerMode.valuesOf(context).enabled,
              ),
            ),
            SizedBox(width: layout.geometry(6)),
            Text(labels.loading, maxLines: 1, style: style),
          ],
        ),
      );
    }
    if (hasChecked) {
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: Transform.translate(
          offset: Localizations.localeOf(context).languageCode == 'zh'
              ? const Offset(0, -.75)
              : Offset.zero,
          child: Text(
            exitCheckFailureLabel(context),
            maxLines: 1,
            style: style.copyWith(color: surge.red),
          ),
        ),
      );
    }
    return Semantics(
      label: labels.noData,
      child: Container(
        width: layout.geometry(8),
        height: layout.geometry(1.5),
        decoration: BoxDecoration(
          color: surge.textSecondary,
          borderRadius: BorderRadius.circular(1),
        ),
      ),
    );
  }
}

class _OverviewAddress extends StatelessWidget {
  const _OverviewAddress({required this.ip});

  final String ip;

  @override
  Widget build(BuildContext context) {
    final style =
        (networkDetectionRenewal
                ? context.typography.overviewProportionalAddress
                : context.typography.overviewAddress)
            .copyWith(color: SurgeTheme.of(context).textPrimary);
    return LayoutBuilder(
      builder: (context, constraints) {
        final measure = TextPainter(
          textDirection: TextDirection.ltr,
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
        );
        final effective = context.resolveBoldText(
          DefaultTextStyle.of(context).style.merge(style),
        );
        bool fits(String value) {
          measure.text = TextSpan(text: value, style: effective);
          measure.layout();
          return measure.width <= constraints.maxWidth;
        }

        final overflow = !fits(ip);
        var shown = ip;
        // Keep both ends of long IPv6 addresses. Scale down only when even
        // two short groups won't fit, or for an intact IPv4 address.
        if (overflow && ip.contains(':') && ip.length > 9) {
          String compact(int n) =>
              '${ip.substring(0, (n + 1) ~/ 2)}…${ip.substring(ip.length - n ~/ 2)}';
          var low = 8;
          var high = ip.length - 2;
          while (low < high) {
            final n = (low + high + 1) ~/ 2;
            if (fits(compact(n))) {
              low = n;
            } else {
              high = n - 1;
            }
          }
          shown = compact(low);
        }
        measure.dispose();
        final text = FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(
            shown,
            style: style,
            maxLines: 1,
            textDirection: TextDirection.ltr,
            semanticsLabel: ip,
          ),
        );
        return overflow
            ? Tooltip(
                message: ip,
                excludeFromSemantics: true,
                triggerMode: TooltipTriggerMode.longPress,
                preferBelow: false,
                child: text,
              )
            : text;
      },
    );
  }
}

class _NetworkDetectionBar extends StatelessWidget {
  const _NetworkDetectionBar({
    required this.ipInfo,
    required this.isLoading,
    required this.hasChecked,
    required this.shouldAnimate,
    required this.primaryColor,
    required this.textColor,
    required this.secondaryTextColor,
    required this.fillColor,
    required this.dangerColor,
    required this.label,
    required this.layout,
  });

  final DashboardResponsiveLayout layout;

  final IpInfo? ipInfo;
  final bool isLoading;
  final bool hasChecked;
  final bool shouldAnimate;
  final Color primaryColor;
  final Color textColor;
  final Color secondaryTextColor;
  final Color fillColor;
  final Color dangerColor;
  final String label;

  String _countryCodeToEmoji(String countryCode) {
    final code = countryCode.toUpperCase();
    if (code.length != 2) return countryCode;
    final firstLetter = code.codeUnitAt(0) - 0x41 + 0x1F1E6;
    final secondLetter = code.codeUnitAt(1) - 0x41 + 0x1F1E6;
    return String.fromCharCode(firstLetter) + String.fromCharCode(secondLetter);
  }

  @override
  Widget build(BuildContext context) {
    final height = NetworkOverviewCardLayoutCalculator.detectionBarHeightFor(
      layout,
    );
    // Local variables for type promotion (fields can't be promoted by null check)
    final localIpInfo = ipInfo;
    final localIsLoading = isLoading;

    Widget valueWidget;
    if (localIpInfo != null) {
      valueWidget = Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            _countryCodeToEmoji(localIpInfo.countryCode),
            maxLines: 1,
            style: context.typography.controlLabel.copyWith(
              fontFamily: FontFamily.twEmoji.value,
            ),
          ),
          SizedBox(width: layout.geometry(6)),
          Flexible(
            child: TooltipText(
              text: Text(
                localIpInfo.ip,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
                style: context.typography.dashboardIpValue.copyWith(
                  color: textColor,
                ),
              ),
            ),
          ),
        ],
      );
    } else if (localIsLoading) {
      valueWidget = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          RepaintBoundary(
            child: SizedBox(
              width: layout.geometry(12),
              height: layout.geometry(12),
              child: CommonCircleLoading(
                color: primaryColor,
                active: shouldAnimate,
              ),
            ),
          ),
          SizedBox(width: layout.geometry(6)),
          Text(
            context.appLocalizations.loading,
            maxLines: 1,
            style: context.typography.compactMetric.copyWith(
              color: secondaryTextColor,
            ),
          ),
        ],
      );
    } else if (hasChecked) {
      valueWidget = Text(
        exitCheckFailureLabel(context),
        maxLines: 1,
        style: context.typography.compactMetric.copyWith(color: dangerColor),
      );
    } else {
      valueWidget = const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      height: height,
      padding: EdgeInsets.symmetric(horizontal: layout.geometry(14)),
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: BorderRadius.circular(layout.geometry(22)),
      ),
      child: Row(
        children: [
          SlIcon(
            SurgeIcons.networkCheck,
            size: layout.geometry(16),
            color: primaryColor,
          ),
          SizedBox(width: layout.geometry(8)),
          Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: context.typography.supporting.copyWith(
              color: secondaryTextColor,
            ),
          ),
          SizedBox(width: layout.geometry(12)),
          Flexible(
            child: Align(alignment: Alignment.centerRight, child: valueWidget),
          ),
        ],
      ),
    );
  }
}

class _TotalTrafficBadge extends StatelessWidget {
  const _TotalTrafficBadge({
    required this.up,
    required this.down,
    required this.upColor,
    required this.downColor,
    required this.layout,
  });

  final num up;
  final num down;
  final Color upColor;
  final Color downColor;
  final DashboardResponsiveLayout layout;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _TrafficAmount(
          icon: SurgeIcons.arrowUp,
          value: up,
          color: upColor,
          layout: layout,
        ),
        SizedBox(width: layout.geometry(12)),
        _TrafficAmount(
          icon: SurgeIcons.arrowDown,
          value: down,
          color: downColor,
          layout: layout,
        ),
      ],
    );
  }
}

class _TrafficAmount extends StatelessWidget {
  const _TrafficAmount({
    required this.icon,
    required this.value,
    required this.color,
    required this.layout,
  });

  final IconData icon;
  final num value;
  final Color color;
  final DashboardResponsiveLayout layout;

  @override
  Widget build(BuildContext context) {
    final formatted = value.traffic.show;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SlIcon(icon, size: layout.textIcon(14), color: color, duotone: false),
        SizedBox(width: layout.geometry(4)),
        Text(
          formatted,
          style: context.typography.metric.copyWith(color: color),
        ),
      ],
    );
  }
}

@visibleForTesting
class PlatformLatencyPanel extends StatelessWidget {
  const PlatformLatencyPanel({
    super.key,
    required this.targets,
    required this.results,
    required this.fallbackCountryCode,
    required this.activeColor,
    required this.fillColor,
    required this.textColor,
    required this.secondaryTextColor,
    required this.dangerColor,
    required this.latencyGood,
    required this.latencyMedium,
    required this.latencyBad,
    required this.onRetest,
    required this.shouldAnimatePending,
    required this.rowGap,
    required this.layout,
  });

  final List<NetworkDiagnosticTarget> targets;
  final Map<String, NetworkDiagnosticTargetState> results;
  final String? fallbackCountryCode;
  final Color activeColor;
  final Color fillColor;
  final Color textColor;
  final Color secondaryTextColor;
  final Color dangerColor;
  final Color latencyGood;
  final Color latencyMedium;
  final Color latencyBad;
  final VoidCallback onRetest;
  final bool shouldAnimatePending;
  final double rowGap;
  final DashboardResponsiveLayout layout;

  Color _flowColor(NetworkDiagnosticTargetState? result) {
    if (result == null || result.latencyMs == null) return activeColor;
    final latency = result.latencyMs;
    if (latency == null) return latencyBad;
    if (latency < 180) return latencyGood;
    if (latency < 420) return latencyMedium;
    return latencyBad;
  }

  Color _trackColor(NetworkDiagnosticTargetState? result) {
    final flow = _flowColor(result);
    return Color.lerp(flow, Colors.black, 0.76)!.withValues(alpha: 0.58);
  }

  double _barWidth(NetworkDiagnosticTargetState? result) {
    if (result == null || result.latencyMs == null) return 1;
    final latency = result.latencyMs;
    if (latency == null) return 1;
    return (latency / 640).clamp(0.08, 1).toDouble();
  }

  String _valueLabel(NetworkDiagnosticTargetState? result) {
    if (result?.latencyStatus == NetworkDiagnosticLatencyStatus.timeout) {
      return 'Timeout';
    }
    final latency = result?.latencyMs;
    return latency == null ? '-' : '${latency.toString().padLeft(3, '0')}ms';
  }

  Widget _value(BuildContext context, NetworkDiagnosticTargetState? result) {
    final timedOut =
        result?.latencyStatus == NetworkDiagnosticLatencyStatus.timeout;
    final hasLatency = result?.latencyMs != null;
    final color = timedOut
        ? dangerColor
        : hasLatency
        ? textColor
        : secondaryTextColor;
    // Refreshing is indicated by the bar, not a different text compositing
    // path. Keep glyph rendering stable while the route lookup completes.
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Text(
        _valueLabel(result),
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.visible,
        style: _valueStyle(context).copyWith(color: color),
      ),
    );
  }

  TextStyle _valueStyle(BuildContext context) {
    // A font-size multiplier is not a reliable ascent/descent budget for
    // OEM or user-selected fonts. Use the actual font's vertical metrics.
    return context.typography.dashboardLatencyValue;
  }

  double _sharedValueWidth(BuildContext context) {
    var width = layout.geometry(50);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
      maxLines: 1,
    );
    var style = DefaultTextStyle.of(context).style.merge(_valueStyle(context));
    style = context.resolveBoldText(style);
    for (final target in targets) {
      painter.text = TextSpan(
        text: _valueLabel(results[target.name]),
        style: style,
      );
      painter.layout();
      // Leave a little room for glyph edges and fractional pixel rounding.
      width = math.max(width, painter.width.ceilToDouble() + 2);
    }
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final valueWidth = _sharedValueWidth(context);
    return Column(
      children: [
        for (final target in targets) ...[
          // Do not show fallback country code in pending state;
          // only use the resolved countryCode from a completed probe.
          _PlatformLatencyRow(
            target: target,
            countryCode: results[target.name]?.countryCode,
            bar: _FlowingLatencyBar(
              trackColor: _trackColor(results[target.name]),
              flowColor: _flowColor(results[target.name]),
              widthFactor: _barWidth(results[target.name]),
              layout: layout,
              active:
                  shouldAnimatePending &&
                  (results[target.name]?.refreshing ?? false),
            ),
            trailing: SizedBox(
              // Every row fits the same natural width into the same column,
              // so a long value scales all three labels by the same amount.
              width: valueWidth,
              child: Align(
                alignment: Alignment.centerRight,
                child: _value(context, results[target.name]),
              ),
            ),
            onRetest: onRetest,
            dimmed: results[target.name]?.refreshing == true,
            layout: layout,
          ),
          if (target != targets.last) SizedBox(height: rowGap),
        ],
      ],
    );
  }
}

class _OverviewTotalsHost extends ConsumerWidget {
  const _OverviewTotalsHost({required this.layout});

  final DashboardResponsiveLayout layout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (NavigationTrace.enabled) {
      NavigationTrace.noteHotspotEvent('total_traffic_update');
    }
    return OverviewTrafficSection(
      layout: layout,
      connected:
          ref.watch(isStartProvider) && !ref.watch(isSmartStoppedProvider),
      traffic: ref.watch(totalTrafficProvider),
      onlyProxy:
          ref.watch(overviewTotalScopeProvider) ??
          ref.watch(
            appSettingProvider.select(
              (settings) => settings.onlyStatisticsProxy,
            ),
          ),
    );
  }
}

/// Totals stay next to the chart independently of the choice of modules.
class OverviewTrafficSection extends StatelessWidget {
  const OverviewTrafficSection({
    super.key,
    required this.layout,
    required this.connected,
    required this.traffic,
    required this.onlyProxy,
  });

  final DashboardResponsiveLayout layout;
  final bool connected;
  final Traffic traffic;
  final bool onlyProxy;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final labels = context.appLocalizations;
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            SlIcon(
              SurgeIcons.traffic,
              size: layout.textIcon(18),
              color: connected ? surge.textPrimary : surge.textSecondary,
              duotone: connected,
            ),
            SizedBox(width: layout.geometry(8)),
            Flexible(
              child: Text(
                labels.trafficUsage,
                style: context.typography.cardTitle.copyWith(
                  color: surge.textPrimary,
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: layout.geometry(3)),
        Text(
          onlyProxy ? labels.onlyStatisticsProxy : labels.includesDirectTraffic,
          style: context.typography.overviewTrafficNote.copyWith(
            color: surge.textSecondary,
          ),
        ),
      ],
    );
    final metrics = OverviewTrafficMetrics(
      traffic: traffic,
      layout: layout,
      connected: connected,
      rate: false,
      separate: layout.separateReadings,
    );
    return Container(
      constraints: BoxConstraints(minHeight: layout.geometry(68)),
      padding: EdgeInsets.symmetric(vertical: layout.geometry(7)),
      alignment: Alignment.center,
      child: layout.requiresReflow || layout.textScale > 1.4
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [heading, metrics],
            )
          : Row(
              children: [
                Expanded(child: heading),
                SizedBox(width: layout.geometry(12)),
                if (layout.separateReadings)
                  Expanded(child: metrics)
                else
                  metrics,
              ],
            ),
    );
  }
}

class OverviewModuleSlots extends StatelessWidget {
  const OverviewModuleSlots({
    super.key,
    required this.layout,
    required this.cardLayout,
    required this.modules,
    required this.ready,
  });

  final DashboardResponsiveLayout layout;
  final NetworkOverviewCardLayout cardLayout;
  final List<DashboardModule> modules;
  final bool ready;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final inset = OverviewStationRow.stationInset(layout);
    final padding = EdgeInsets.symmetric(horizontal: inset);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // This legacy container supplies the chart and exit separately.
        for (final module in modules.where(
          (item) =>
              item != DashboardModule.traffic && item != DashboardModule.exit,
        )) ...[
          Padding(
            padding: padding,
            child: Container(height: 1, color: surge.separator),
          ),
          // A reorder moves the existing timer and samples with their row.
          KeyedSubtree(
            key: ValueKey(module),
            child: !ready
                ? SizedBox(height: layout.geometry(70))
                : module == DashboardModule.latency
                ? _OverviewLatencyHost(
                    layout: layout,
                    cardLayout: cardLayout,
                    stationRow: true,
                  )
                : Padding(
                    padding: padding,
                    child: DashboardModuleRow(module: module, layout: layout),
                  ),
          ),
        ],
      ],
    );
  }
}

/// Both routes use the same three hit regions. Large readings may occupy
/// their own line, while the site and route remain a single visual group.
class OverviewStationRow extends StatelessWidget {
  const OverviewStationRow({
    super.key,
    required this.layout,
    required this.results,
    required this.onRetest,
    required this.animate,
  });

  static double stationInset(DashboardResponsiveLayout layout) =>
      !layout.separateReadings && layout.textScale > 1.15 ? 12.0 : 0.0;

  final DashboardResponsiveLayout layout;
  final Map<String, NetworkDiagnosticTargetState> results;
  final VoidCallback onRetest;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final busy = results.values.any((r) => r.refreshing);
    void retest() {
      if (!results.values.any((r) => r.refreshing)) onRetest();
    }

    final stacked = layout.separateReadings || layout.cardInnerWidth < 272;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: stationInset(layout)),
          child: DashboardModuleHeading(
            module: DashboardModule.latency,
            layout: layout,
            trailing: SurgePressable(
              compact: true,
              enabled: !busy,
              onTap: retest,
              semanticLabel: context.appLocalizations.testLatency,
              child: SizedBox(
                width: layout.geometry(48),
                height: layout.geometry(38),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: SlIcon(
                    SurgeIcons.refresh,
                    size: layout.textIcon(17),
                    color: busy ? surge.inactive : surge.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        ),
        SizedBox(
          height: stacked
              ? layout.legacy(34) + 22 * layout.textScale
              : math.max(32, layout.legacy(32)),
          child: OverviewLatencyPreview(
            results: results,
            layout: layout,
            rowGap: 0,
            animate: animate,
            onRetest: retest,
            horizontal: true,
            separate: stacked,
            allowRetest: !busy,
          ),
        ),
      ],
    );
  }
}

class OverviewLatencyPreview extends StatelessWidget {
  const OverviewLatencyPreview({
    super.key,
    required this.results,
    required this.onRetest,
    required this.animate,
    required this.rowGap,
    required this.layout,
    this.separate = false,
    this.horizontal = false,
    this.allowRetest = true,
  });

  final bool separate;
  final bool horizontal;
  final bool allowRetest;
  final Map<String, NetworkDiagnosticTargetState> results;
  final VoidCallback onRetest;
  final bool animate;
  final double rowGap;
  final DashboardResponsiveLayout layout;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final style = context.typography.overviewLatency.copyWith(
      color: surge.textPrimary,
    );
    Widget row(NetworkDiagnosticTarget target) {
      final result = results[target.name];
      final status = result?.latencyStatus;
      final timeout = status == NetworkDiagnosticLatencyStatus.timeout;
      final pending =
          status == NetworkDiagnosticLatencyStatus.refreshing &&
          result?.refreshing == true;
      final ms = switch (status) {
        NetworkDiagnosticLatencyStatus.fresh ||
        NetworkDiagnosticLatencyStatus.refreshing => result?.latencyMs,
        _ => null,
      };
      final color = switch (ms) {
        null => surge.textSecondary,
        < 180 => dark ? const Color(0xFF83C591) : const Color(0xFF62A878),
        < 420 => dark ? const Color(0xFFDEAE76) : const Color(0xFFC68C48),
        _ => dark ? const Color(0xFFDE8B86) : const Color(0xFFD37470),
      };
      final warning = dark ? const Color(0xFFFFA39D) : const Color(0xFFA43D39);
      final trailing = Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: ms != null
            ? overviewMetricText(
                number: '$ms',
                unit: 'ms',
                unitStyle: SlclashTypeScale.overviewLatencyUnit,
                style: style,
              )
            : timeout
            ? Transform.translate(
                offset: Localizations.localeOf(context).languageCode == 'zh'
                    ? const Offset(0, -0.75)
                    : Offset.zero,
                child: Text(
                  context.appLocalizations.timeout,
                  style: style.copyWith(color: warning),
                  maxLines: 1,
                  softWrap: false,
                ),
              )
            : Semantics(
                label: pending
                    ? context.appLocalizations.checking
                    : status == NetworkDiagnosticLatencyStatus.unavailable
                    ? context.appLocalizations.unavailable
                    : context.appLocalizations.noData,
                child: _LatencyPlaceholder(
                  pending: pending,
                  color: surge.textSecondary,
                ),
              ),
      );
      if (horizontal) {
        // The 100px brand assets have 8–9 transparent pixels on each side.
        // Leave the inner gap by the flag, but omit the outer blank margin
        // from the width used to center the visible group.
        const iconScale = .9;
        const outerMargin = (1 - .84 * iconScale) / 2;
        final identity = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Align(
              widthFactor: 1 - outerMargin,
              alignment: AlignmentDirectional.centerEnd,
              child: Transform.scale(
                scale: iconScale,
                child: _PlatformBrandIcon(target: target, layout: layout),
              ),
            ),
            _RouteFlagBadge(
              countryCode: result?.countryCode,
              layout: layout,
              preview: true,
            ),
          ],
        );
        final reading = FittedBox(fit: BoxFit.scaleDown, child: trailing);
        return Expanded(
          child: SurgePressable(
            compact: true,
            enabled: allowRetest,
            behavior: HitTestBehavior.opaque,
            onTap: onRetest,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: layout.textScale > 1.15 ? 4 : 0,
              ).copyWith(bottom: layout.legacy(7)),
              child: Center(
                child: separate
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          identity,
                          Flexible(child: reading),
                        ],
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          identity,
                          SizedBox(width: layout.geometry(2)),
                          Flexible(child: reading),
                        ],
                      ),
              ),
            ),
          ),
        );
      }
      return _PlatformLatencyRow(
        separate: separate,
        preview: true,
        target: target,
        countryCode: result?.countryCode,
        bar: OverviewLatencyBar(
          fraction: ms == null ? null : (ms / 640).clamp(0.0, 1.0),
          color: color,
          pending: pending,
          animate: animate,
          height: layout.legacy(8),
        ),
        trailing: trailing,
        onRetest: onRetest,
        layout: layout,
      );
    }

    if (horizontal) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: NetworkDiagnosticTarget.all.map(row).toList(),
      );
    }
    return Column(
      spacing: rowGap,
      children: NetworkDiagnosticTarget.all.map(row).toList(),
    );
  }
}

// Glyphs such as the ellipsis can sit on the font baseline instead of the
// bar's centerline. Give both placeholders their own fixed paint bounds.
class _LatencyPlaceholder extends StatelessWidget {
  const _LatencyPlaceholder({required this.pending, required this.color});

  final bool pending;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (!pending) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(1),
        ),
        child: const SizedBox(width: 8, height: 1.5),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2.9,
      children: [
        for (var i = 0; i < 3; i++)
          DecoratedBox(
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: const SizedBox.square(dimension: 2.2),
          ),
      ],
    );
  }
}

class _PlatformLatencyRow extends StatelessWidget {
  const _PlatformLatencyRow({
    required this.target,
    required this.countryCode,
    required this.bar,
    required this.trailing,
    required this.onRetest,
    this.preview = false,
    this.separate = false,
    this.dimmed = false,
    required this.layout,
  });

  final NetworkDiagnosticTarget target;
  final String? countryCode;
  final Widget bar;
  final Widget trailing;
  final VoidCallback onRetest;
  final bool preview;
  final bool separate;
  final bool dimmed;
  final DashboardResponsiveLayout layout;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (preview)
          Transform.scale(
            scale: 0.92,
            child: _PlatformBrandIcon(target: target, layout: layout),
          )
        else
          _PlatformBrandIcon(target: target, layout: layout),
        SizedBox(width: layout.geometry(6)),
        Opacity(
          opacity: dimmed ? 0.82 : 1,
          child: _RouteFlagBadge(
            countryCode: countryCode,
            layout: layout,
            preview: preview,
          ),
        ),
        SizedBox(width: layout.geometry(8)),
        Expanded(
          child: SurgePressable(
            compact: true,
            behavior: HitTestBehavior.opaque,
            onTap: onRetest,
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: layout.legacy(8)),
              child: bar,
            ),
          ),
        ),
        SizedBox(width: layout.geometry(8)),
        SizedBox(
          width: separate
              ? math.min(56 * layout.textScale, layout.cardInnerWidth * .44)
              : layout.geometry(50),
          height: preview
              ? separate
                    ? math.max(layout.legacy(25), 20 * layout.textScale + 4)
                    : layout.legacy(25)
              : null,
          // Geometry shrinks on narrow phones independently of system fonts.
          // Lay out the complete value before fitting it, including long
          // latencies and Timeout, rather than clipping a constrained Text.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: trailing,
          ),
        ),
      ],
    );
  }
}

class _PlatformBrandIcon extends StatelessWidget {
  const _PlatformBrandIcon({required this.target, required this.layout});

  final NetworkDiagnosticTarget target;
  final DashboardResponsiveLayout layout;

  @override
  Widget build(BuildContext context) {
    final name = target.name.toLowerCase();
    if (name == 'youtube') {
      return _BrandImageIcon(
        tooltip: target.name,
        assetPath: 'assets/images/icon/latency_youtube.png',
        layout: layout,
      );
    }
    if (name == 'chatgpt') {
      return _BrandImageIcon(
        tooltip: target.name,
        assetPath: 'assets/images/icon/latency_chatgpt.png',
        tintInDarkMode: true,
        layout: layout,
      );
    }
    return _BrandImageIcon(
      tooltip: target.name,
      assetPath: 'assets/images/icon/latency_github.png',
      tintInDarkMode: true,
      layout: layout,
    );
  }
}

class _BrandImageIcon extends StatelessWidget {
  const _BrandImageIcon({
    required this.tooltip,
    required this.assetPath,
    this.tintInDarkMode = false,
    required this.layout,
  });

  final String tooltip;
  final String assetPath;
  final bool tintInDarkMode;
  final DashboardResponsiveLayout layout;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tintColor = tintInDarkMode && isDark
        ? SurgeTheme.of(context).textPrimary
        : null;
    return Tooltip(
      message: tooltip,
      child: SizedBox(
        width: layout.legacy(25),
        height: layout.legacy(25),
        child: Image.asset(
          assetPath,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          color: tintColor,
          colorBlendMode: tintColor == null ? null : BlendMode.srcIn,
        ),
      ),
    );
  }
}

class _RouteFlagBadge extends StatelessWidget {
  const _RouteFlagBadge({
    required this.countryCode,
    required this.layout,
    required this.preview,
  });

  final String? countryCode;
  final DashboardResponsiveLayout layout;
  final bool preview;

  String _countryCodeToEmoji(String code) {
    final c = code.toUpperCase();
    if (c.length != 2) return '';
    final firstLetter = c.codeUnitAt(0) - 0x41 + 0x1F1E6;
    final secondLetter = c.codeUnitAt(1) - 0x41 + 0x1F1E6;
    return String.fromCharCode(firstLetter) + String.fromCharCode(secondLetter);
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final flag = countryCode?.length == 2
        ? _countryCodeToEmoji(countryCode!)
        : null;
    return SizedBox(
      width: layout.legacy(20),
      height: layout.legacy(20),
      child: flag == null || flag.isEmpty
          ? Center(
              child: SlIcon(
                SurgeIcons.network,
                size: layout.geometry(13),
                color: surge.textSecondary,
              ),
            )
          : Center(child: _flag(context, flag)),
    );
  }

  Widget _flag(BuildContext context, String flag) {
    final text = Text(
      flag,
      maxLines: 1,
      style: context.typography.controlLabel.copyWith(fontFamily: 'Twemoji'),
    );
    return preview ? FittedBox(fit: BoxFit.scaleDown, child: text) : text;
  }
}

class _FlowingLatencyBar extends StatefulWidget {
  const _FlowingLatencyBar({
    required this.widthFactor,
    required this.trackColor,
    required this.flowColor,
    required this.layout,
    this.active = false,
  });

  final double widthFactor;
  final Color trackColor;
  final Color flowColor;
  final DashboardResponsiveLayout layout;
  final bool active;

  @override
  State<_FlowingLatencyBar> createState() => _FlowingLatencyBarState();
}

class _FlowingLatencyBarState extends State<_FlowingLatencyBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: SurgeMotion.latencyFlow,
    );
    if (widget.active) {
      _controller.repeat();
    }
    if (NavigationTrace.enabled) {
      NavigationTrace.networkLatencyBarRepeating = _controller.isAnimating;
    }
  }

  @override
  void didUpdateWidget(covariant _FlowingLatencyBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.active && _controller.isAnimating) {
      _controller.stop();
    }
    if (NavigationTrace.enabled) {
      NavigationTrace.networkLatencyBarRepeating = _controller.isAnimating;
    }
  }

  @override
  void dispose() {
    if (NavigationTrace.enabled) {
      NavigationTrace.networkLatencyBarRepeating = false;
    }
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(surge.radii.chart),
        child: SizedBox(
          height: widget.layout.legacy(8),
          child: Stack(
            children: [
              Positioned.fill(child: ColoredBox(color: widget.trackColor)),
              FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: widget.widthFactor,
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) {
                    final sweep = _controller.value;
                    return DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment(-1.8 + 3.6 * sweep, 0),
                          end: Alignment(-0.2 + 3.6 * sweep, 0),
                          colors: [
                            widget.flowColor.withValues(alpha: 0.70),
                            widget.flowColor,
                            widget.flowColor.withValues(alpha: 0.74),
                          ],
                          stops: const [0, 0.48, 1],
                        ),
                      ),
                      child: const SizedBox.expand(),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
