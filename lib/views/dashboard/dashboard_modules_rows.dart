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
          cache._hits = read.asData?.value;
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

class _ModuleView {
  _ModuleView(this.context, this.module, this.layout);

  final BuildContext context;
  final DashboardModule module;
  final DashboardResponsiveLayout layout;
  late final browsing = DashboardBentoTileScope.browsingOf(context);
  late final zh = Localizations.localeOf(context).languageCode == 'zh';
  late final surge = SurgeTheme.of(context);
  late final palette = surge.semantic.palette;
  late final primary = surge.dashboardPrimary;
  late final secondary = surge.dashboardSecondary;
  late final detail = context.typography.detailLabel.copyWith(
    color: surge.readableInk(surge.textSecondary, surge.card),
    fontFeatures: SlclashTypeScale.tabularFigures,
  );
  late final rowLabel = context.typography.compactRowTitle.copyWith(
    color: surge.textPrimary,
  );
  late final summary = context.typography.dashboardModuleSummary.copyWith(
    color: surge.textPrimary,
    fontFeatures: SlclashTypeScale.tabularFigures,
  );
  late final large = context.typography.dashboardModuleLarge.copyWith(
    color: primary,
    fontFeatures: SlclashTypeScale.tabularFigures,
  );

  late final suppressTrailing = DashboardBentoTileScope.suppressTrailingOf(
    context,
  );

  Widget header({
    required IconData icon,
    String? label,
    String? trailing,
    Color? iconColor,
    double maxTrailingWidth = 88,
  }) {
    final visibleTrailing = suppressTrailing ? null : trailing;
    return Row(
      children: [
        if (!browsing) ...[
          SlIcon(
            icon,
            size: 15,
            color: iconColor ?? surge.textSecondary,
            duotone: true,
          ),
          const SizedBox(width: 5),
        ],
        Expanded(
          child: browsing && module == DashboardModule.subscription
              ? DashboardTileLabel(label ?? module.label(zh), style: rowLabel)
              : Text(
                  label ?? module.label(zh),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: browsing
                      ? rowLabel
                      : context.typography.sectionTitle.copyWith(
                          color: surge.textSecondary,
                        ),
                ),
        ),
        if (visibleTrailing != null) ...[
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: layout.geometry(maxTrailingWidth),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: Text(visibleTrailing, maxLines: 1, style: detail),
            ),
          ),
        ],
      ],
    );
  }

  Widget bar(double fraction, Color color) => LinearProgressIndicator(
    value: fraction.clamp(0, 1),
    minHeight: 4,
    borderRadius: BorderRadius.circular(4),
    color: color,
    backgroundColor: surge.fill,
  );

  Widget subscription(Profile? profile, {bool sample = false}) {
    final data = profile?.subscriptionInfo;
    final used = (data?.upload ?? 0) + (data?.download ?? 0);
    final hasQuota = data != null && data.total > 0;
    final isLocal =
        profile != null && profile.url.isEmpty && !hasQuota && used == 0;
    final expiry = data?.expire ?? 0;
    final hasExpiry = expiry > 0 && expiry <= 8640000000000;

    final heading = isLocal
        ? (zh ? '配置' : 'Profile')
        : browsing
        ? (zh ? '订阅用量' : 'Plan usage')
        : module.label(zh);

    String? trailingText;
    if (profile != null) {
      if (hasExpiry) {
        trailingText = _date(
          DateTime.fromMillisecondsSinceEpoch(expiry * 1000).toLocal(),
        );
      } else if (profile.url.isEmpty) {
        trailingText = zh ? '本地' : 'Local';
      } else {
        trailingText = _updateInterval(profile);
      }
    }

    final hasUsage = used > 0 || hasQuota;
    final updated = profile?.lastUpdateDate;
    final remaining = hasQuota
        ? (data.total - used).clamp(0, data.total)
        : null;
    final fraction = hasQuota ? (used / data.total).clamp(0.0, 1.0) : null;
    final right = hasExpiry && hasQuota
        ? (zh
              ? '${trailingText!.substring(5)} 到期'
              : 'Exp. ${trailingText!.substring(5)}')
        : hasQuota
        ? (zh ? '共 ${_bytes(data.total)}' : '${_bytes(data.total)} total')
        : trailingText;
    final left = profile == null
        ? (zh ? '未选择配置' : 'No profile selected')
        : remaining != null
        ? (zh ? '剩余 ${_bytes(remaining)}' : '${_bytes(remaining)} left')
        : hasUsage
        ? (zh ? '已用流量' : 'Data used')
        : (zh ? '最近更新' : 'Last update');
    return DashboardTileGrid(
      rows: [
        header(icon: SurgeIcons.profiles, label: heading),
        if (hasUsage)
          fit(
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                overviewMetricText(
                  number: used.traffic.value,
                  unit: used.traffic.unit,
                  style: large,
                  unitStyle: detail,
                ),
                if (hasQuota) ...[
                  const SizedBox(width: 6),
                  Text(zh ? '已用' : 'used', style: detail),
                ],
              ],
            ),
          )
        else
          fit(
            Text(
              updated == null ? '—' : _date(updated.toLocal()),
              style: updated == null
                  ? large.copyWith(color: surge.textSecondary)
                  : summary,
            ),
          ),
        if (fraction != null)
          bar(fraction, fraction > .85 ? palette.latencySlow : primary),
        _footer(left, right),
      ],
    );
  }

  Widget _footer(String left, String? right) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Flexible(child: fit(Text(left, style: detail))),
      if (right != null) ...[
        const SizedBox(width: 5),
        Flexible(child: fit(Text(right, style: detail), end: true)),
      ],
    ],
  );

  Widget connections(
    DashboardInsights? data, {
    required bool active,
    required bool paused,
    bool pending = false,
    bool sample = false,
  }) {
    final hasData = active && data != null;
    final bytes = hasData ? data.memoryBytes : null;
    final tcp = hasData ? data.tcp : 0;
    final udp = hasData ? data.udp : 0;
    final total = hasData ? data.connections : 0;
    final unknown = total - tcp - udp;
    final hasRatio = hasData && (tcp + udp > 0) && unknown >= 0;
    final parts = [
      (tcp, primary),
      (udp, secondary),
      (unknown, surge.inactive),
    ].where((e) => e.$1 > 0).toList();

    final heading =
        sample || (!browsing && DashboardBentoTileScope.present(context))
        ? module.label(zh)
        : (zh ? '连接' : 'Connections');

    final String? trailingText = !active
        ? (paused ? (zh ? '暂停' : 'Paused') : (zh ? '待命' : 'Idle'))
        : data == null
        ? pending
              ? (zh ? '保存后读取' : 'After save')
              : (zh ? '暂无数据' : 'No data')
        : bytes == null
        ? null
        : _bytes(bytes);

    final countText = !active
        ? '0'
        : data == null
        ? '—'
        : '$total';

    final breakdownText = active && data == null
        ? 'TCP — · UDP —'
        : 'TCP $tcp · UDP $udp${unknown > 0 ? (zh ? ' · 其他 $unknown' : ' · Other $unknown') : ''}';

    final titleIcon = SlIcon(
      SurgeIcons.connections,
      size: 16,
      color: active ? primary : surge.textSecondary,
      duotone: true,
    );

    final countWidget = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: AnimatedSwitcher(
        duration:
            browsing && hasData && !MediaQuery.disableAnimationsOf(context)
            ? const Duration(milliseconds: 160)
            : Duration.zero,
        layoutBuilder: (current, _) => current ?? const SizedBox.shrink(),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: Tween<double>(begin: .72, end: 1).animate(animation),
          child: child,
        ),
        child: Text(
          countText,
          key: ValueKey(countText),
          style: large.copyWith(color: hasData ? primary : surge.textSecondary),
        ),
      ),
    );

    final ratioTrack = hasRatio
        ? Row(
            spacing: 2,
            children: [
              for (final part in parts)
                Expanded(
                  flex: part.$1,
                  child: Container(
                    height: 4,
                    decoration: BoxDecoration(
                      color: part.$2,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            ],
          )
        : Container(
            height: 4,
            decoration: BoxDecoration(
              color: surge.fill,
              borderRadius: BorderRadius.circular(2),
            ),
          );

    final breakdownWidget = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Text(breakdownText, maxLines: 1, style: detail),
    );

    if (browsing) {
      final count = Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Flexible(child: countWidget),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              zh ? '连接' : 'connections',
              style: detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
      final memory = FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          bytes == null
              ? trailingText ?? (zh ? '内存 —' : 'Memory —')
              : (zh ? '内存  $trailingText' : 'Memory  $trailingText'),
          style: detail,
        ),
      );
      final protocols = unknown > 0
          ? breakdownWidget
          : Row(
              children: [
                for (final (label, value, end) in [
                  ('TCP', tcp, false),
                  ('UDP', udp, true),
                ])
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: end
                          ? AlignmentDirectional.centerEnd
                          : AlignmentDirectional.centerStart,
                      child: Text(
                        '$label ${active && data == null ? '—' : value}',
                        style: hasRatio
                            ? detail.copyWith(color: end ? secondary : primary)
                            : detail,
                      ),
                    ),
                  ),
              ],
            );
      return DashboardTileGrid(rows: [count, memory, ratioTrack, protocols]);
    }

    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: layout.geometry(102)),
      child: DashboardTileGrid(
        rows: [
          Row(
            children: [
              titleIcon,
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  heading,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.typography.sectionTitle.copyWith(
                    color: surge.textSecondary,
                  ),
                ),
              ),
              if (trailingText != null && !suppressTrailing) ...[
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: layout.geometry(76)),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text(trailingText, maxLines: 1, style: detail),
                  ),
                ),
              ],
            ],
          ),
          Padding(
            padding: EdgeInsets.symmetric(vertical: layout.geometry(2)),
            child: countWidget,
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [ratioTrack, breakdownWidget],
          ),
        ],
      ),
    );
  }

  Widget health(DashboardNodes? nodes, {String? emptyReason}) {
    final h = nodes?.health;
    final total = h == null ? 0 : h.passed + h.failed + h.untested + h.expired;
    final hasData = h != null && total > 0;
    final tested = hasData && (h.passed + h.failed + h.expired > 0);
    final parts = hasData
        ? [
            (h.passed, primary),
            (h.failed, palette.latencyFailed),
            if (h.expired > 0) (h.expired, secondary),
            (h.untested, surge.fill),
          ]
        : const <(int, Color)>[];

    final matrix = ExcludeSemantics(
      child: CustomPaint(
        size: _HealthDotMatrixPainter.matrixSize,
        painter: _HealthDotMatrixPainter(parts, emptyColor: surge.fill),
      ),
    );

    // The count above the matrix already gives the number passing. Reserve
    // the last line for exceptions, keeping untested and expired distinct.
    final notes = <String>[
      if (!hasData)
        emptyReason ??
            (h == null
                ? (zh ? '暂无健康记录' : 'No health data')
                : (zh ? '暂无节点' : 'No nodes'))
      else if (!tested)
        zh ? '全部未测' : 'All untested'
      else if (h.passed == total)
        zh ? '全部达标' : 'All passed'
      else ...[
        if (h.failed > 0) zh ? '异常 ${h.failed}' : 'Fail ${h.failed}',
        if (h.untested > 0) zh ? '未测 ${h.untested}' : 'Untested ${h.untested}',
        if (h.expired > 0) zh ? '过期 ${h.expired}' : 'Expired ${h.expired}',
      ],
    ];
    final footer = Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      spacing: 4,
      children: [
        for (final note in notes)
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(note, style: detail, maxLines: 1),
            ),
          ),
      ],
    );
    final ratio = !hasData
        ? '—'
        : tested
        ? '${h.passed} / $total'
        : '$total';
    final count = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(tested ? '${h.passed}' : ratio, style: large),
          const SizedBox(width: 5),
          Text(
            tested
                ? (zh ? '/ $total 节点达标' : '/ $total passed')
                : (zh ? '节点' : 'nodes'),
            style: detail,
          ),
        ],
      ),
    );
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: layout.geometry(102)),
      child: DashboardTileGrid(
        rows: [
          if (browsing && hasData)
            count
          else
            header(
              icon: SurgeIcons.monitorHealth,
              trailing: hasData ? ratio : null,
              maxTrailingWidth: 70,
            ),
          matrix,
          footer,
        ],
      ),
    );
  }

  Widget fit(Widget child, {bool end = false}) => FittedBox(
    alignment: end
        ? AlignmentDirectional.centerEnd
        : AlignmentDirectional.centerStart,
    fit: BoxFit.scaleDown,
    child: child,
  );

  Widget today(int? usage, String session, bool onlyProxy) {
    final amount = usage?.traffic;
    final value = fit(
      amount == null
          ? Text('—', style: large.copyWith(color: surge.textSecondary))
          : overviewMetricText(
              number: amount.value,
              unit: amount.unit,
              style: large,
              unitStyle: detail,
            ),
    );
    return DashboardTileGrid(
      rows: [
        header(icon: SurgeIcons.timeline),
        value,
        _footer(
          onlyProxy
              ? (zh ? '仅代理' : 'Proxy only')
              : (zh ? '含直连' : 'All traffic'),
          session,
        ),
      ],
    );
  }

  Widget hits(DashboardRuleHits? data, {String? message}) {
    final policy = data?.policy ?? 0;
    final direct = data?.direct ?? 0;
    final reject = data?.reject ?? 0;
    final total = policy + direct + reject;
    final parts = [
      (zh ? '策略' : 'Policy', policy, primary),
      (zh ? '直连' : 'Direct', direct, secondary),
      (zh ? '拦截' : 'Reject', reject, palette.latencyFailed),
    ];
    String percent(int count) =>
        total == 0 ? '—' : '${(count * 100 / total).round()}%';
    Widget metric(
      String label,
      int count,
      Color color, {
      bool primary = false,
    }) => Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        if (primary) Text(percent(count), style: large),
        if (primary) const SizedBox(width: 6),
        Text(label, style: detail.copyWith(color: color)),
        if (!primary) ...[
          const SizedBox(width: 4),
          Text(percent(count), style: detail.copyWith(color: color)),
        ],
      ],
    );
    final status =
        message ??
        (data == null
            ? (zh ? '保存后读取' : 'After save')
            : data.other > 0
            ? (zh ? '仅其他命中' : 'Other hits only')
            : (zh ? '暂无命中' : 'No hits yet'));
    return DashboardTileGrid(
      rows: [
        header(icon: SurgeIcons.timeline),
        if (total == 0)
          fit(Text(status, style: rowLabel))
        else
          fit(metric(parts.first.$1, policy, parts.first.$3, primary: true)),
        if (total == 0)
          bar(0, palette.selector)
        else
          Row(
            spacing: 2,
            children: [
              for (final (_, count, color) in parts)
                if (count > 0)
                  Expanded(
                    flex: count,
                    child: Container(
                      height: 4,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
            ],
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          spacing: 5,
          children: [
            for (final (label, count, color) in parts.skip(1))
              Flexible(child: fit(metric(label, count, color))),
          ],
        ),
      ],
    );
  }

  Widget week(DashboardArchive? archive) {
    final values = archive?.usage ?? const <int?>[];
    final valid = values.whereType<int>().toList();
    final total = valid.fold(0, (a, b) => a + b);
    final peak = valid.fold<int>(1, math.max);
    final now = DateTime.now();
    final days = zh
        ? const ['一', '二', '三', '四', '五', '六', '日']
        : const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final accent = primary;
    final weekStyle = rowLabel.copyWith(
      color: detail.color,
      fontFeatures: SlclashTypeScale.tabularFigures,
    );
    Widget dayColumn(int offset, double height) {
      final day = DateTime(now.year, now.month, now.day - offset);
      final n = values.length > offset
          ? values[values.length - 1 - offset]
          : null;
      final name = offset == 0 ? (zh ? '今' : 'Today') : days[day.weekday - 1];
      final ink = offset == 0 ? accent : surge.textSecondary;
      return Expanded(
        child: Semantics(
          excludeSemantics: true,
          label:
              '${_date(day)} ${n == null ? (zh ? '无记录' : 'No sample') : _bytes(n)}',
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (n == null)
                Text('—', style: detail.copyWith(color: surge.inactive))
              else
                Container(
                  key: ValueKey('usage-column-$offset'),
                  width: layout.geometry(14),
                  height: n == 0 ? 3 : math.max(6, n / peak * height),
                  decoration: BoxDecoration(
                    color: offset == 0 ? accent : ink.withValues(alpha: .38),
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(name, style: detail.copyWith(color: ink)),
              ),
            ],
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.hasBoundedHeight
            ? math.max(8.0, constraints.maxHeight - 54 * layout.textScale)
            : layout.geometry(44);
        return Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              spacing: 5,
              children: [
                Expanded(
                  child: fit(
                    Text(
                      browsing
                          ? (zh ? '近七天' : 'Last 7 days')
                          : module.label(zh),
                      style: weekStyle,
                    ),
                  ),
                ),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      valid.isEmpty ? '—' : _bytes(total),
                      key: const ValueKey('usage-week-total'),
                      style: large,
                    ),
                  ),
                ),
                Expanded(
                  child: fit(
                    Text(
                      valid.isEmpty
                          ? (zh ? '暂无采样记录' : 'No samples yet')
                          : (zh
                                ? '已记录 ${valid.length}/7 天'
                                : '${valid.length}/7 days sampled'),
                      style: weekStyle,
                    ),
                    end: true,
                  ),
                ),
              ],
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [for (int i = 6; i >= 0; i--) dayColumn(i, height)],
            ),
          ],
        );
      },
    );
  }

  Widget example() {
    const insight = DashboardInsights(
      connections: 48,
      tcp: 36,
      udp: 12,
      memoryBytes: 247463936,
    );
    const nodes = DashboardNodes(
      health: (passed: 162, failed: 20, untested: 12, expired: 0),
    );
    const archive = DashboardArchive(
      onlyProxy: true,
      usage: [
        251658240,
        429916160,
        null,
        188743680,
        346030080,
        173015040,
        134217728,
      ],
    );
    return switch (module) {
      DashboardModule.runtime => connections(
        insight,
        active: true,
        paused: false,
        sample: true,
      ),
      DashboardModule.health => health(nodes),
      DashboardModule.usage => week(archive),
      DashboardModule.ruleHits => hits((
        policy: 52,
        direct: 32,
        reject: 16,
        other: 0,
      )),
      DashboardModule.today => today(archive.usage.last, '01:27:36', true),
      DashboardModule.subscription => subscription(
        Profile.normal(
          label: zh ? '星云订阅' : 'Nebula',
          url: 'https://example.invalid/',
        ).copyWith(
          subscriptionInfo: const SubscriptionInfo(
            total: 107374182400,
            download: 38869454029,
            expire: 1802736000,
          ),
        ),
        sample: true,
      ),
      _ => throw StateError('Network diagnostics require their own host'),
    };
  }
}

class _HealthDotMatrixPainter extends CustomPainter {
  _HealthDotMatrixPainter(this.parts, {required this.emptyColor});

  static const int columns = 12;
  static const int rows = 3;
  static const int totalDots = columns * rows;
  static const Size matrixSize = Size(132, 30);

  final List<(int, Color)> parts;
  final Color emptyColor;

  List<Color> _allocateDots() {
    final active = parts.where((p) => p.$1 > 0).toList();
    final total = active.fold<int>(0, (sum, p) => sum + p.$1);
    if (total <= 0) {
      return List<Color>.filled(totalDots, emptyColor);
    }
    final exact = [for (final p in active) p.$1 * totalDots / total];
    final counts = [for (final q in exact) math.max(1, q.floor())];
    final remainders = [
      for (var i = 0; i < active.length; i++) exact[i] - exact[i].floor(),
    ];

    var assigned = counts.fold<int>(0, (a, b) => a + b);
    while (assigned < totalDots) {
      var best = 0;
      for (var i = 1; i < active.length; i++) {
        if (remainders[i] > remainders[best] ||
            (remainders[i] == remainders[best] &&
                active[i].$1 > active[best].$1)) {
          best = i;
        }
      }
      counts[best] += 1;
      remainders[best] = -1;
      assigned += 1;
    }
    while (assigned > totalDots) {
      var largest = -1;
      for (var i = 0; i < active.length; i++) {
        if (counts[i] > 1 && (largest == -1 || counts[i] > counts[largest])) {
          largest = i;
        }
      }
      if (largest == -1) break;
      counts[largest] -= 1;
      assigned -= 1;
    }

    final dots = <Color>[];
    for (var i = 0; i < active.length; i++) {
      for (var k = 0; k < counts[i] && dots.length < totalDots; k++) {
        dots.add(active[i].$2);
      }
    }
    while (dots.length < totalDots) {
      dots.add(emptyColor);
    }
    return dots;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final dots = _allocateDots();
    final paint = Paint()..isAntiAlias = true;
    // Fill by column so the distribution reads left to right like the
    // adjacent quota bar. The numbers remain exact even for tiny groups.
    final dotRadius = math.min(
      2.8,
      math.min(size.width / columns, size.height / rows) * .32,
    );
    final dx = (size.width - dotRadius * 2) / (columns - 1);
    final dy = (size.height - dotRadius * 2) / (rows - 1);
    for (var i = 0; i < totalDots; i++) {
      final col = i ~/ rows;
      final row = i % rows;
      paint.color = dots[i];
      canvas.drawCircle(
        Offset(dotRadius + col * dx, dotRadius + row * dy),
        dotRadius,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_HealthDotMatrixPainter old) {
    if (old.emptyColor != emptyColor || old.parts.length != parts.length) {
      return true;
    }
    for (var i = 0; i < parts.length; i++) {
      if (old.parts[i] != parts[i]) return true;
    }
    return false;
  }
}

class DashboardModuleHeading extends StatelessWidget {
  const DashboardModuleHeading({
    super.key,
    required this.module,
    required this.layout,
    this.title,
    this.trailing,
  });
  final DashboardModule module;
  final DashboardResponsiveLayout layout;
  final String? title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final surge = SurgeTheme.of(context);
    final type = context.typography;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: layout.geometry(22)),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: layout.geometry(8),
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SlIcon(
                SurgeIcons.networkPing,
                size: layout.textIcon(18),
                color: surge.textPrimary,
                duotone: true,
              ),
              SizedBox(width: layout.geometry(8)),
              Flexible(
                child: Text(
                  title ?? module.label(zh),
                  style: type.cardTitle.copyWith(color: surge.textPrimary),
                ),
              ),
            ],
          ),
          ?trailing,
        ],
      ),
    );
  }
}
