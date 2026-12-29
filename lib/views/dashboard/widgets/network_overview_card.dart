import 'dart:async';
import 'dart:math' as math;

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/dashboard_insights.dart';
import 'package:fl_clash/services/overview_traffic_history.dart';
import 'package:fl_clash/theme/typography/type_scale.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules_rows.dart';
import 'package:fl_clash/widgets/surge/surge.dart';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'overview_probe_display.dart';
import 'overview_traffic_chart.dart';
import 'overview_traffic_metrics.dart';
part 'overview_blocks.dart';
part 'exit_labels.dart';
part 'exit_labels_en.dart';
part 'exit_tile.dart';
part 'station_grid.dart';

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

class _OverviewLatencyHost extends ConsumerStatefulWidget {
  const _OverviewLatencyHost({required this.layout, this.preview = false});
  final bool preview;
  final DashboardResponsiveLayout layout;

  @override
  ConsumerState<_OverviewLatencyHost> createState() =>
      _OverviewLatencyHostState();
}

class _OverviewLatencyHostState extends ConsumerState<_OverviewLatencyHost> {
  static const _latencyRefreshInterval = Duration(seconds: 60);
  static const _pageLabel = PageLabel.dashboard;
  static const _coalesceWindow = Duration(milliseconds: 200);

  late final NetworkDiagnosticsSession _session;
  final _display = OverviewProbeDisplay();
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
    _usingProxy = _shouldUseClashRoute(ref);
    _session = NetworkDiagnosticsSession(
      listConnections: () => CoreController().getConnections(),
      coreCountryLookup: (ip) async {
        final info = await CoreController().getCountryCode(ip);
        return info?.countryCode;
      },
    );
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
        _requestRefresh(reason: 'connectivity', routeChange: true);
      }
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
        _requestRefresh(reason: 'connectivity', routeChange: true);
      }
    });
    ref.listenManual(modeAndPortProvider, (_, _) {
      if (_shouldUseClashRoute(ref)) {
        _invalidatePath();
        _requestRefresh(reason: 'route_revision', routeChange: true);
      }
    });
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
    if (!mounted) return;
    final willRefresh =
        !widget.preview && ref.read(uiAutoRefreshEnabledProvider);
    _latencySetState(() => _display.invalidate(refreshing: willRefresh));
  }

  void _checkProxyPath() {
    final proxy = _shouldUseClashRoute(ref);
    if (_usingProxy == proxy) return;
    _usingProxy = proxy;
    _invalidatePath();
  }

  @override
  void dispose() {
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
    _previewResults = widget.preview ? Map.of(_display.results) : null;
    _previewDirect = widget.preview ? !_usingProxy : null;
    _syncLatencyRefreshTimer();
    if (!widget.preview && _display.results.isEmpty) {
      _requestRefresh(reason: 'dashboard_active', routeChange: false);
    }
  }

  bool _shouldRunLatencyRefresh(WidgetRef ref) {
    if (widget.preview) return false;
    final uiAutoRefresh = ref.read(uiAutoRefreshEnabledProvider);
    final isDashboardPage = ref.read(currentPageLabelProvider) == _pageLabel;
    return uiAutoRefresh && isDashboardPage && ref.read(appForegroundProvider);
  }

  bool _shouldUseClashRoute(WidgetRef ref) {
    final isRunning = ref.read(isStartProvider);
    final isSmartStopped = ref.read(isSmartStoppedProvider);
    return isRunning && !isSmartStopped;
  }

  void _syncLatencyRefreshTimer() {
    if (!_shouldRunLatencyRefresh(ref)) {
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
        !ref.read(appForegroundProvider) ||
        ref.read(currentPageLabelProvider) != _pageLabel ||
        (reason != 'manual' && !ref.read(uiAutoRefreshEnabledProvider))) {
      return;
    }
    final hasProxy = _shouldUseClashRoute(ref);
    final mixedPort = hasProxy ? ref.read(effectiveMixedPortProvider) : null;
    final path = _display.path;
    await _session.refresh(
      mixedPort: mixedPort != 0 ? mixedPort : null,
      routeChange: routeChange,
      reason: reason,
      onChanged: () {
        if (mounted) {
          _latencySetState(() {
            _display.update(path, _latencyResults);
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
    final responsiveLayout = widget.layout;
    void retest() =>
        _requestRefresh(reason: 'manual', routeChange: false, immediate: true);

    return _StationGrid(
      layout: responsiveLayout,
      results: _previewResults ?? _display.results,
      onRetest: widget.preview ? null : retest,
      direct: _previewDirect ?? !_usingProxy,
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
