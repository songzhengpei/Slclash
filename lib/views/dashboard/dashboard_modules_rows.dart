import 'dart:math' as math;

import 'package:fl_clash/common/num.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/services/overview_traffic_history.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/dashboard_insights.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/theme/typography/type_scale.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/sheet.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dashboard_layout.dart';
import 'dashboard_modules.dart';
import 'widgets/overview_traffic_metrics.dart';

part 'module_readout_view.dart';
part 'health_matrix.dart';

String _date(DateTime date) => date.toIso8601String().split('T').first;

String? _updateInterval(Profile profile) {
  final minutes = profile.autoUpdateDuration.inMinutes;
  if (!profile.autoUpdate || minutes <= 0) return null;
  return minutes % 60 == 0 ? '${minutes ~/ 60}h' : '${minutes}m';
}

String _bytes(num n) {
  final text = n.traffic;
  return '${text.value} ${text.unit}';
}

// Chart series are independent of latency warning thresholds.
extension DashboardSeries on SurgeTheme {
  Color get dashboardPrimary => family == SurgeColorFamily.grayBlack
      ? semantic.palette.latencyGood
      : readableInk(primary, card);

  Color get dashboardSecondary => switch (family) {
    SurgeColorFamily.grayBlack => semantic.palette.latencySlow,
    SurgeColorFamily.blueWhite => semantic.palette.selector,
    SurgeColorFamily.dynamicColor => semantic.palette.loadBalance,
  };
}

/// Read the visible sample on tap, without starting a second data source.
Widget dashboardDetailTarget(
  BuildContext context,
  DashboardModule module,
  Widget child,
  List<(String, String)> Function() rows, {
  Widget Function()? detail,
  WidgetBuilder? actions,
}) {
  if (!DashboardBentoTileScope.browsingOf(context)) return child;
  final zh = Localizations.localeOf(context).languageCode == 'zh';
  return GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () {
      final values = rows();
      final graph = detail?.call();
      final time = MaterialLocalizations.of(
        context,
      ).formatTimeOfDay(TimeOfDay.now(), alwaysUse24HourFormat: true);
      showSheet<void>(
        context: context,
        props: const SheetProps(materialPreview: true),
        builder: (context) => AdaptiveSheetScaffold(
          materialPreview: true,
          title: module.label(zh),
          body: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(22, 6, 22, 24),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      zh ? '打开时的读数 · $time' : 'Snapshot · $time',
                      style: context.typography.detailLabel.copyWith(
                        color: SurgeTheme.of(context).textSecondary,
                      ),
                    ),
                  ),
                  if (actions != null) actions(context),
                ],
              ),
              ?graph,
              for (final (label, value) in values)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(label, style: context.typography.rowTitle),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: Text(
                          value,
                          textAlign: TextAlign.end,
                          style: context.typography.selectedRowTitle,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    },
    child: child,
  );
}

/// A block has no fixed height. Headings wrap before long values can displace
/// the chart. In the editor passive snapshots never start a core poll.
class DashboardModuleRow extends ConsumerStatefulWidget {
  const DashboardModuleRow({
    super.key,
    required this.module,
    required this.layout,
    this.preview = false,
    this.sample = false,
  });
  final DashboardModule module;
  final DashboardResponsiveLayout layout;
  final bool preview, sample;

  @override
  ConsumerState<DashboardModuleRow> createState() => _DashboardModuleRowState();
}

/// One per module and editor. Drag overlays are mounted outside the grid
/// and need the last values without keeping subscriptions alive.
class DashboardReadout {
  DashboardInsights? _insights;
  DashboardRuleHits? _hits;
  Duration? _duration;
  DashboardNodes? _nodes;
  DashboardArchive? _archive;
  int? _session;
  (int?, int?)? _owner;
  bool? _onlyProxy;
}

class DashboardReadoutScope extends InheritedWidget {
  const DashboardReadoutScope({
    super.key,
    required this.readout,
    required super.child,
  });
  final DashboardReadout readout;

  @override
  bool updateShouldNotify(DashboardReadoutScope oldWidget) =>
      readout != oldWidget.readout;
}

class _DashboardModuleRowState extends ConsumerState<DashboardModuleRow> {
  DashboardReadout _local = DashboardReadout();

  // A paused provider can publish null while the screen is hidden. Detach
  // instead, then keep the last frame only until the new read completes.
  bool get _visible =>
      ref.watch(appForegroundProvider) &&
      ref.watch(currentPageLabelProvider) == PageLabel.dashboard;

  @override
  void didUpdateWidget(DashboardModuleRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.module != oldWidget.module) {
      _local = DashboardReadout();
    }
  }

  @override
  Widget build(BuildContext context) {
    final DashboardModuleRow(:module, :layout, :preview, :sample) = widget;
    final chart = _ModuleView(context, module, layout);
    if (preview && sample) return chart.example();
    final cache =
        context
            .dependOnInheritedWidgetOfExactType<DashboardReadoutScope>()
            ?.readout ??
        _local;
    final zh = chart.zh;
    switch (module) {
      case DashboardModule.traffic:
      case DashboardModule.latency:
      case DashboardModule.exit:
        throw StateError('Traffic and diagnostics use their own hosts');
      case DashboardModule.subscription:
        final profile = ref.watch(currentProfileProvider);
        final card = chart.subscription(profile);
        if (profile == null || preview) return card;
        return dashboardDetailTarget(context, module, card, () {
          final data = profile.subscriptionInfo;
          final expiry = data?.expire ?? 0;
          return [
            (zh ? '配置' : 'Profile', profile.label),
            if (data != null) ...[
              (zh ? '上传' : 'Upload', _bytes(data.upload)),
              (zh ? '下载' : 'Download', _bytes(data.download)),
              if (data.total > 0) (zh ? '总量' : 'Quota', _bytes(data.total)),
              if (expiry > 0 && expiry <= 8640000000000)
                (
                  zh ? '到期日' : 'Expires',
                  _date(
                    DateTime.fromMillisecondsSinceEpoch(
                      expiry * 1000,
                    ).toLocal(),
                  ),
                ),
            ],
            if (profile.url.isNotEmpty)
              (
                zh ? '更新方式' : 'Update schedule',
                _updateInterval(profile) ?? (zh ? '手动更新' : 'Manual'),
              ),
            if (profile.lastUpdateDate case final date?)
              (zh ? '最近更新' : 'Updated', _date(date.toLocal())),
          ];
        });
      case DashboardModule.runtime:
        final paused = ref.watch(isSmartStoppedProvider);
        final started = ref.watch(isStartProvider);
        final active = started && !paused;
        if (!active) {
          cache._insights = null;
          return chart.connections(null, active: false, paused: paused);
        }
        final source = dashboardInsightsProvider((
          runtime: true,
          ranking: false,
          rules: false,
        ));
        final generation = overviewTrafficHistory.sessionGeneration;
        if (cache._session != generation) cache._insights = null;
        cache._session = generation;
        if (!preview && _visible) {
          final read = ref.watch(source);
          if (!read.isLoading) cache._insights = read.asData?.value;
        }
        final data = cache._insights;
        final card = chart.connections(
          data,
          active: true,
          paused: false,
          pending:
              preview &&
              cache._insights == null &&
              !ref.watch(dashboardModulesProvider).contains(module),
        );
        if (data == null || preview) return card;
        return dashboardDetailTarget(
          context,
          module,
          card,
          () => [
            (zh ? '连接总数' : 'Connections', '${data.connections}'),
            ('TCP', '${data.tcp}'),
            ('UDP', '${data.udp}'),
            if (data.connections > data.tcp + data.udp)
              (
                zh ? '其他' : 'Other',
                '${data.connections - data.tcp - data.udp}',
              ),
            if (data.memoryBytes case final bytes?)
              (zh ? '内核内存' : 'Core memory', _bytes(bytes)),
            if (data.processRssBytes case final rss?)
              (zh ? '服务进程 (RSS)' : 'Service process (RSS)', _bytes(rss)),
          ],
        );
      case DashboardModule.health:
        {
          final owner = (
            ref.watch(currentProfileIdProvider),
            ref.watch(groupsOwnerProfileIdProvider),
          );
          if (cache._owner != owner) cache._nodes = null;
          cache._owner = owner;
          if (!preview && _visible) {
            final read = ref.watch(dashboardHealthProvider);
            if (!read.isLoading) cache._nodes = read.asData?.value;
          }
        }
        final nodes = cache._nodes;
        if (nodes != null) {
          final h = nodes.health;
          final card = chart.health(nodes);
          if (h == null || preview) return card;
          return dashboardDetailTarget(
            context,
            module,
            card,
            () => [
              (zh ? '已达标' : 'Passed', '${h.passed}'),
              (zh ? '异常' : 'Failed', '${h.failed}'),
              (zh ? '未检测' : 'Untested', '${h.untested}'),
              (zh ? '记录过期' : 'Expired', '${h.expired}'),
              (zh ? '数据来源' : 'Source', zh ? '本机健康检测记录' : 'Saved health checks'),
            ],
          );
        }
        if (preview && !ref.watch(dashboardModulesProvider).contains(module)) {
          return chart.health(
            null,
            emptyReason: zh ? '保存后读取' : 'Loads after saving',
          );
        }
        final needsStart =
            !ref.watch(isStartProvider) && !ref.watch(isSmartStoppedProvider);
        return chart.health(
          null,
          emptyReason: needsStart
              ? (zh ? '启动后统计节点' : 'Start to count nodes')
              : (zh ? '节点统计暂不可用' : 'Node counts unavailable'),
        );
      case DashboardModule.ruleHits:
        final paused = ref.watch(isSmartStoppedProvider);
        final started = ref.watch(isStartProvider);
        final mode = ref.watch(effectiveModeProvider);
        if (paused || !started || mode != Mode.rule) {
          cache._hits = null;
          return chart.hits(
            null,
            message: paused
                ? (zh ? '已暂停' : 'Paused')
                : !started
                ? (zh ? '未连接' : 'Offline')
                : mode == Mode.global
                ? (zh ? '全局模式' : 'Global mode')
                : (zh ? '直连模式' : 'Direct mode'),
          );
        }
        String? message;
        if (!preview && _visible) {
          final read = ref.watch(dashboardRuleHitsProvider);
          if (!read.isLoading) {
            cache._hits = read.asData?.value;
          }
          if (cache._hits == null) {
            message = read.isLoading
                ? (zh ? '读取中' : 'Loading')
                : (zh ? '读取失败' : 'Read failed');
          }
        }
        final hits = cache._hits;
        final card = chart.hits(hits, message: message);
        if (hits == null || preview) return card;
        return dashboardDetailTarget(
          context,
          module,
          card,
          () => [
            (zh ? '策略' : 'Policy', '${hits.policy}'),
            (zh ? '直连' : 'Direct', '${hits.direct}'),
            (zh ? '拦截' : 'Reject', '${hits.reject}'),
            (zh ? '其他（未计入比例）' : 'Other (excluded)', '${hits.other}'),
            (
              zh ? '统计口径' : 'Basis',
              zh ? '顶层规则声明的目标' : 'Declared top-level rule targets',
            ),
          ],
        );
      case DashboardModule.today:
      case DashboardModule.usage:
        {
          final scope = ref.watch(
            appSettingProvider.select((s) => s.onlyStatisticsProxy),
          );
          if (cache._onlyProxy != scope) cache._archive = null;
          cache._onlyProxy = scope;
          if (!preview && _visible) {
            final read = ref.watch(dashboardArchiveProvider);
            if (!read.isLoading) cache._archive = read.asData?.value;
          }
        }
        final archive = cache._archive;
        if (module == DashboardModule.today) {
          final paused = ref.watch(isSmartStoppedProvider);
          final started = ref.watch(isStartProvider);
          if (!started || paused) {
            cache._duration = null;
          } else if (!preview && _visible) {
            cache._duration = ref.watch(dashboardSessionDurationProvider);
          }
          final session = paused
              ? (zh ? '已暂停' : 'Paused')
              : !started
              ? (zh ? '未连接' : 'Offline')
              : _elapsed(cache._duration);
          final history = archive?.usage;
          final usage = history?.lastOrNull;
          final yesterday = history != null && history.length > 1
              ? history[history.length - 2]
              : null;
          final card = chart.today(usage, session, cache._onlyProxy!);
          if (preview) return card;
          return dashboardDetailTarget(
            context,
            module,
            card,
            () => [
              (zh ? '今日用量' : 'Today', usage == null ? '—' : _bytes(usage)),
              (
                zh ? '昨日用量' : 'Yesterday',
                yesterday == null ? '—' : _bytes(yesterday),
              ),
              (
                zh ? '统计范围' : 'Scope',
                cache._onlyProxy!
                    ? (zh ? '仅代理' : 'Proxy only')
                    : (zh ? '含直连' : 'All traffic'),
              ),
              (zh ? '会话（含暂停）' : 'Session incl. pauses', session),
            ],
          );
        }
        final card = chart.week(archive);
        if (archive == null || preview) return card;
        return dashboardDetailTarget(context, module, card, () {
          final days = archive.usage.whereType<int>().toList();
          final now = DateTime.now();
          return [
            (
              zh ? '统计范围' : 'Scope',
              archive.onlyProxy
                  ? (zh ? '仅代理' : 'Proxy only')
                  : (zh ? '含直连' : 'All traffic'),
            ),
            (zh ? '记录天数' : 'Recorded days', '${days.length} / 7'),
            for (final (i, n) in archive.usage.indexed)
              (
                _date(
                  DateTime(
                    now.year,
                    now.month,
                    now.day + i - archive.usage.length + 1,
                  ),
                ),
                n == null ? '—' : _bytes(n),
              ),
            if (days.isNotEmpty) ...[
              (
                zh ? '有记录日均' : 'Average per recorded day',
                _bytes((days.reduce((a, b) => a + b) / days.length).round()),
              ),
              (zh ? '单日最高' : 'Daily peak', _bytes(days.reduce(math.max))),
            ],
            if (archive.sampledAt case final sample?)
              (zh ? '最后采样' : 'Last sample', _date(sample.toLocal())),
          ];
        });
    }
  }
}

String _elapsed(Duration? duration) {
  if (duration == null || duration.isNegative) return '—';
  String pair(int n) => n.toString().padLeft(2, '0');
  return '${pair(duration.inHours)}:${pair(duration.inMinutes % 60)}:${pair(duration.inSeconds % 60)}';
}
