import 'dart:math' as math;

import 'package:fl_clash/common/num.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/dashboard_insights.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/overview_traffic_history.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dashboard_layout.dart';
import 'dashboard_modules.dart';
import 'widgets/overview_traffic_chart.dart';
import 'widgets/overview_traffic_metrics.dart';

String _date(DateTime date) => date.toIso8601String().split('T').first;

String _bytes(num n) {
  final text = n.traffic;
  return '${text.value} ${text.unit}';
}

// The editor describes the same fields as the row, including profiles whose
// last download supplied no traffic counters.
({String? detail, String hint, int used}) _subscriptionFields(
  Profile? profile,
  bool zh,
) {
  if (profile == null) {
    return (detail: null, hint: zh ? '未选择配置' : 'No profile selected', used: 0);
  }
  final data = profile.subscriptionInfo;
  final used = (data?.upload ?? 0) + (data?.download ?? 0);
  final expiry = data?.expire ?? 0;
  final hasExpiry = expiry > 0 && expiry <= 8640000000000;
  String? detail;
  if (hasExpiry) {
    final date = _date(DateTime.fromMillisecondsSinceEpoch(expiry * 1000));
    detail = zh ? '$date 到期' : 'Expires $date';
  } else if (profile.url.isEmpty) {
    detail = zh ? '本地文件' : 'Local file';
  } else if (!profile.autoUpdate) {
    detail = zh ? '手动更新' : 'Manual updates';
  } else {
    final minutes = profile.autoUpdateDuration.inMinutes;
    if (minutes > 0) {
      final hours = minutes % 60 == 0;
      final interval = hours ? minutes ~/ 60 : minutes;
      final unit = hours ? (zh ? '小时' : 'h') : (zh ? '分钟' : 'min');
      detail = zh ? '更新间隔 $interval $unit' : 'Interval: $interval $unit';
    }
  }
  final primary = switch (data) {
    SubscriptionInfo(total: > 0) => zh ? '剩余流量' : 'Remaining data',
    _ when used > 0 => zh ? '已用流量' : 'Data used',
    _ when profile.lastUpdateDate != null => zh ? '最近更新' : 'Last update',
    _ => null,
  };
  final secondary = hasExpiry
      ? (zh ? '到期日' : 'expiry')
      : profile.url.isNotEmpty && profile.autoUpdate && detail != null
      ? (zh ? '更新间隔' : 'update interval')
      : null;
  final hint = primary == null
      ? detail ?? (zh ? '暂无更新记录' : 'No updates recorded')
      : secondary == null
      ? primary
      : (zh ? '$primary与$secondary' : '$primary and $secondary');
  return (detail: detail, hint: hint, used: used);
}

String _clock(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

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

class _DashboardModuleRowState extends ConsumerState<DashboardModuleRow> {
  // The editor moves the same keyed face between layouts. Keep the last
  // values it painted when the live providers are released, never a reference
  // to an auto-disposed subscription or to a rendered widget.
  DashboardInsights? _insights;
  DashboardNodes? _nodes;
  DashboardArchive? _archive;

  @override
  void didUpdateWidget(DashboardModuleRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.module != oldWidget.module) {
      _insights = null;
      _nodes = null;
      _archive = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final DashboardModuleRow(:module, :layout, :preview, :sample) = widget;
    final chart = _ModuleView(context, module, layout);
    if (preview && sample) return chart.example();
    final zh = chart.zh;
    switch (module) {
      case DashboardModule.traffic:
      case DashboardModule.latency:
      case DashboardModule.exit:
        throw StateError('Traffic and diagnostics use their own hosts');
      case DashboardModule.subscription:
        return chart.subscription(ref.watch(currentProfileProvider));
      case DashboardModule.peak:
        final hasTrend = ref.watch(
          dashboardModulesProvider.select(
            (items) => items.contains(DashboardModule.traffic),
          ),
        );
        final active =
            ref.watch(isStartProvider) && !ref.watch(isSmartStoppedProvider);
        return ValueListenableBuilder<List<Traffic>>(
          valueListenable: overviewTrafficHistory,
          builder: (context, samples, _) => chart.peaks(
            active ? visibleOverviewSamples(samples) : const [],
            hasTrend: hasTrend,
          ),
        );
      case DashboardModule.runtime:
      case DashboardModule.rules:
      case DashboardModule.ranking:
        if (ref.watch(isSmartStoppedProvider)) {
          return chart.empty(zh ? '暂停采样' : 'Paused');
        }
        if (!ref.watch(isStartProvider)) {
          return chart.empty(zh ? '代理未启动' : 'Not connected');
        }
        final modules = ref.watch(dashboardModulesProvider);
        final source = dashboardInsightsProvider((
          runtime: modules.contains(DashboardModule.runtime),
          ranking: modules.contains(DashboardModule.ranking),
          rules: modules.contains(DashboardModule.rules),
        ));
        if (!preview) _insights = ref.watch(source).asData?.value;
        final data = _insights;
        if (data == null) return chart.empty();
        if (module == DashboardModule.runtime) return chart.connections(data);
        if (module == DashboardModule.ranking) return chart.ranking(data);
        return chart.rules(data);
      case DashboardModule.policies:
      case DashboardModule.health:
      case DashboardModule.providers:
        final modules = ref.watch(dashboardModulesProvider);
        final source = dashboardNodesForProvider((
          health: modules.contains(DashboardModule.health),
          providers: modules.contains(DashboardModule.providers),
        ));
        if (!preview) _nodes = ref.watch(source).asData?.value;
        final nodes = _nodes;
        if (nodes == null) {
          final needsStart =
              !ref.watch(isStartProvider) && !ref.watch(isSmartStoppedProvider);
          return chart.empty(switch (module) {
            DashboardModule.policies =>
              needsStart
                  ? (zh ? '启动后读取策略' : 'Start to load policies')
                  : (zh ? '策略暂不可用' : 'Policies unavailable'),
            DashboardModule.health =>
              needsStart
                  ? (zh ? '启动后统计节点' : 'Start to count nodes')
                  : (zh ? '节点统计暂不可用' : 'Node counts unavailable'),
            _ =>
              needsStart
                  ? (zh ? '启动后读取来源' : 'Start to load providers')
                  : (zh ? '代理集暂不可用' : 'Providers unavailable'),
          });
        }
        if (module == DashboardModule.health) return chart.health(nodes);
        if (module == DashboardModule.providers) return chart.providers(nodes);
        return chart.policies(nodes);
      case DashboardModule.usage:
      case DashboardModule.last:
        if (!preview) {
          _archive = ref.watch(dashboardArchiveProvider).asData?.value;
        }
        final archive = _archive;
        if (archive == null) return chart.empty();
        return module == DashboardModule.last
            ? chart.last(archive)
            : chart.week(archive);
    }
  }
}

class _ModuleView {
  _ModuleView(this.context, this.module, this.layout);
  final BuildContext context;
  final DashboardModule module;
  final DashboardResponsiveLayout layout;
  late final zh = Localizations.localeOf(context).languageCode == 'zh';
  late final surge = SurgeTheme.of(context);
  late final dark = Theme.of(context).brightness == Brightness.dark;
  late final green = dark ? const Color(0xff74c8a8) : const Color(0xff20745f);
  late final blue = dark ? const Color(0xff8bb4e9) : const Color(0xff4776a8);
  late final amber = dark ? const Color(0xffe3ac70) : const Color(0xffa16322);
  late final note = context.typography.overviewTrafficNote.copyWith(
    color: surge.textSecondary,
  );
  late final metric = context.typography.dashboardModuleMetric.copyWith(
    color: surge.textPrimary,
  );
  late final summary = context.typography.dashboardModuleSummary.copyWith(
    color: surge.textPrimary,
  );
  late final large = context.typography.dashboardModuleLarge.copyWith(
    color: surge.textPrimary,
  );
  late final title = context.typography.cardTitle.copyWith(
    color: surge.textPrimary,
  );

  Widget pair(Widget a, Widget b) => SizedBox(
    width: double.infinity,
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 5,
      children: [a, b],
    ),
  );

  Widget section({
    String? name,
    String? detail,
    List<Widget> body = const [],
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      pair(
        Text(name ?? module.label(zh), style: title),
        detail == null ? const SizedBox.shrink() : Text(detail, style: note),
      ),
      for (final item in body) ...[SizedBox(height: layout.geometry(12)), item],
    ],
  );
  Widget empty([String? why]) =>
      section(detail: why ?? (zh ? '暂无数据' : 'No data'));
  Widget bar(double fraction, Color color) => LinearProgressIndicator(
    value: fraction.clamp(0, 1),
    minHeight: 6,
    borderRadius: BorderRadius.circular(6),
    color: color,
    backgroundColor: surge.fill,
  );

  Widget subscription(Profile? profile) {
    final fields = _subscriptionFields(profile, zh);
    final info = profile?.subscriptionInfo;
    if (profile == null) return empty(fields.hint);
    if (info != null && info.total > 0) {
      final remaining = (info.total - fields.used).clamp(0, info.total);
      final total = _bytes(info.total);
      return section(
        detail: fields.detail,
        body: [
          pair(
            Text(
              zh ? '剩余 ${_bytes(remaining)}' : '${_bytes(remaining)} left',
              style: summary,
            ),
            Text(zh ? '共 $total' : '$total total', style: note),
          ),
          bar(remaining / info.total, green),
        ],
      );
    }
    final usage = fields.used > 0;
    final updated = profile.lastUpdateDate;
    return section(
      name: !usage && profile.url.isEmpty
          ? (zh ? '配置信息' : 'Profile info')
          : null,
      detail: fields.detail,
      body: [
        pair(
          Text(
            usage ? (zh ? '已用流量' : 'Data used') : (zh ? '最近更新' : 'Last update'),
            style: note,
          ),
          Text(
            usage
                ? _bytes(fields.used)
                : updated == null
                ? '—'
                : _date(updated.toLocal()),
            style: metric,
          ),
        ),
      ],
    );
  }

  Widget peaks(List<Traffic> samples, {bool hasTrend = true}) {
    final heading = !hasTrend && zh ? '速率峰值' : module.label(zh);
    if (samples.isEmpty) {
      return section(name: heading, detail: zh ? '暂无速率样本' : 'No rate samples');
    }
    final heights = overviewTrafficHeights(samples);
    Widget side(bool up) {
      num peak = 0;
      for (final sample in samples) {
        final n = up ? sample.up : sample.down;
        if (n.isFinite) peak = math.max(peak, n);
      }
      final color = up ? amber : green;
      final f = peak.traffic;
      return Expanded(
        child: Row(
          children: [
            Flexible(
              flex: 3,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SlIcon(
                      up ? SurgeIcons.arrowUp : SurgeIcons.arrowDown,
                      color: color,
                      size: 15,
                    ),
                    overviewMetricText(
                      number: f.value,
                      unit: '${f.unit}/s',
                      style: metric.copyWith(color: color),
                      unitStyle: note.copyWith(color: color),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              flex: 2,
              child: CustomPaint(
                size: const Size(double.infinity, 30),
                painter: _PeakPainter(heights, up, color),
              ),
            ),
          ],
        ),
      );
    }

    return section(
      name: heading,
      detail: zh ? '最近 ${samples.length} 个样本' : '${samples.length} samples',
      body: [
        Row(children: [side(true), const SizedBox(width: 20), side(false)]),
      ],
    );
  }

  Widget chip(String name, int n, Color color) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      DecoratedBox(
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        child: const SizedBox.square(dimension: 7),
      ),
      const SizedBox(width: 5),
      Flexible(
        child: Text(
          '$name  $n',
          style: note.copyWith(color: surge.textPrimary),
        ),
      ),
    ],
  );

  Widget connections(DashboardInsights data, {bool sample = false}) {
    final bytes = data.memoryBytes;
    final unknown = data.connections - data.tcp - data.udp;
    final parts = [
      (data.tcp, green),
      (data.udp, blue),
      (unknown, surge.inactive),
    ].where((e) => e.$1 > 0);
    final available = data.tcp + data.udp > 0 && unknown >= 0;
    return section(
      name: sample
          ? module.label(zh)
          : zh
          ? '活跃连接'
          : 'Active connections',
      detail: bytes == null
          ? null
          : '${zh ? '内核内存' : 'Core RSS'}  ${_bytes(bytes)}',
      body: [
        pair(
          Text('${data.connections}', style: large),
          !available
              ? const SizedBox.shrink()
              : Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    chip('TCP', data.tcp, green),
                    chip('UDP', data.udp, blue),
                    if (unknown > 0)
                      chip(zh ? '其他' : 'Other', unknown, surge.inactive),
                  ],
                ),
        ),
        if (available)
          Row(
            spacing: 3,
            children: [
              for (final part in parts)
                Expanded(
                  flex: part.$1,
                  child: Container(
                    height: 8,
                    decoration: BoxDecoration(
                      color: part.$2,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget ranking(DashboardInsights data) {
    final rows = data.ranking;
    if (rows.isEmpty) return empty(zh ? '暂无活跃流量' : 'No active traffic');
    final max = rows.map((r) => r.bytes).reduce(math.max);
    return section(
      detail: zh ? '活跃连接 · 按节点' : 'Active by node',
      body: [
        for (final row in rows)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      row.name,
                      style: metric,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(child: Text(_bytes(row.bytes), style: note)),
                ],
              ),
              const SizedBox(height: 5),
              bar(max > 0 ? row.bytes / max : 0, green),
            ],
          ),
      ],
    );
  }

  /// Keep the plot and key together. The legend grows with its longest row
  /// and moves below the plot when the pair cannot fit at the user's scale.
  Widget distribution(
    Widget plot,
    List<(String, int, Color)> entries, {
    required double gap,
  }) => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: gap,
    runSpacing: 14,
    children: [
      plot,
      IntrinsicWidth(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 108),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: entries.length == 3 ? 8 : 5,
            children: [
              for (final (name, count, color) in entries)
                MergeSemantics(
                  child: Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        name,
                        style: note.copyWith(color: surge.textPrimary),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text('$count', style: metric),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    ],
  );

  Widget rules(DashboardInsights data) {
    final r = data.rules;
    if (r == null) return empty();
    final total = r.domain + r.ip + r.other;
    if (total == 0) return empty(zh ? '暂未命中' : 'No hits');
    final parts = [(r.domain, green), (r.ip, blue), (r.other, surge.inactive)];
    return section(
      detail: zh ? '顶层规则命中' : 'Top-level hits',
      body: [
        distribution(
          CustomPaint(
            painter: _SegmentPainter(parts),
            child: SizedBox.square(
              dimension: 86,
              child: Padding(
                padding: const EdgeInsets.all(13),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('$total', style: summary),
                ),
              ),
            ),
          ),
          [
            (zh ? '域名' : 'Domain', r.domain, green),
            (zh ? 'IP 地址' : 'IP', r.ip, blue),
            (zh ? '其他' : 'Other', r.other, surge.inactive),
          ],
          gap: 56,
        ),
      ],
    );
  }

  Widget policies(DashboardNodes nodes) {
    final rows = nodes.policies;
    if (rows.isEmpty) return empty(zh ? '暂无测速记录' : 'No saved tests');
    final peak = rows.fold(1, (n, r) => math.max(n, r.delay ?? 0));
    Widget item(String name, int? delay) {
      final reading = delay == null
          ? (zh ? '未测' : 'Untested')
          : delay < 0
          ? (zh ? '超时' : 'Timeout')
          : '$delay ms';
      final color = (delay ?? 0) < 0
          ? surge.red
          : (delay ?? 0) < 180
          ? green
          : amber;
      return Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              name,
              style: metric,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(flex: 4, child: bar((delay ?? 0) / peak, color)),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(reading, style: metric),
            ),
          ),
        ],
      );
    }

    return section(
      detail: zh ? '所选节点 · 上次测速' : 'Selected nodes · Last test',
      body: [for (final row in rows) item(row.name, row.delay)],
    );
  }

  Widget health(DashboardNodes nodes) {
    final h = nodes.health;
    if (h == null) return empty(zh ? '暂无健康记录' : 'No health data');
    final total = h.passed + h.failed + h.untested + h.expired;
    if (total == 0) return empty(zh ? '暂无节点' : 'No nodes');
    final parts = [
      (h.passed, green),
      (h.failed, amber),
      (h.expired, blue),
      (h.untested, surge.inactive),
    ];
    return section(
      detail: zh ? '共 $total 个节点' : '$total nodes',
      body: [
        distribution(
          CustomPaint(
            size: const Size(130, 68),
            painter: _HealthPainter(parts),
          ),
          [
            (zh ? '达标' : 'Passed', h.passed, green),
            (zh ? '未达标' : 'Failed', h.failed, amber),
            if (h.expired > 0) (zh ? '已过期' : 'Expired', h.expired, blue),
            (zh ? '未测' : 'Untested', h.untested, surge.inactive),
          ],
          gap: 32,
        ),
      ],
    );
  }

  Widget providers(DashboardNodes nodes) {
    final sorted = nodes.providers.toList()
      ..sort(
        (a, b) => (b.updated?.millisecondsSinceEpoch ?? 0).compareTo(
          a.updated?.millisecondsSinceEpoch ?? 0,
        ),
      );
    if (nodes.providers.isEmpty) return empty(zh ? '暂无代理集' : 'No providers');
    return section(
      detail: sorted.length > 3
          ? (zh
                ? '共 ${sorted.length} 个 · 最近更新 3 个'
                : '3 latest of ${sorted.length}')
          : zh
          ? '共 ${nodes.providers.length} 个'
          : '${nodes.providers.length} providers',
      body: [
        for (final p in sorted.take(3))
          Row(
            children: [
              SlIcon(SurgeIcons.profilesOutlined, color: green, size: 17),
              const SizedBox(width: 7),
              Expanded(
                flex: 4,
                child: Text(
                  p.name,
                  style: metric,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                flex: 3,
                child: Text(
                  zh ? '${p.count} 节点' : '${p.count} nodes',
                  style: note,
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                flex: 4,
                child: Text(
                  p.updated == null
                      ? (zh ? '未更新' : 'No update')
                      : _date(p.updated!.toLocal()),
                  style: note,
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget week(DashboardArchive archive) {
    final values = archive.usage;
    final valid = values.whereType<int>();
    if (valid.isEmpty) return empty(zh ? '暂无采样记录' : 'No samples yet');
    final total = valid.fold(0, (a, b) => a + b);
    final peak = math.max(1, valid.reduce(math.max));
    final now = DateTime.now();
    final days = zh
        ? ['一', '二', '三', '四', '五', '六', '日']
        : ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    Widget column(int i, int? n) {
      final today = i == values.length - 1;
      final day = DateTime(
        now.year,
        now.month,
        now.day + i + 1 - values.length,
      );
      final label = today ? (zh ? '今' : 'Now') : days[day.weekday - 1];
      final caption = n == null ? (zh ? '无记录' : 'No sample') : _bytes(n);
      return Expanded(
        child: Semantics(
          excludeSemantics: true,
          label: '${_date(day)} $caption',
          child: Column(
            children: [
              SizedBox(
                height: 58,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: n == null
                      ? Text('–', style: note)
                      : Container(
                          width: 13,
                          height: math.max(2, 58 * n / peak),
                          decoration: BoxDecoration(
                            color: green.withValues(alpha: today ? 1 : .45),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 5),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(label, style: note),
              ),
            ],
          ),
        ),
      );
    }

    return section(
      detail: archive.onlyProxy
          ? (zh ? '仅代理 · 采样统计' : 'Proxy · Sampled')
          : (zh ? '含直连 · 采样统计' : 'All · Sampled'),
      body: [
        pair(
          Text(_bytes(total), style: large),
          SizedBox(
            width: layout.geometry(165),
            child: Row(
              children: [for (final e in values.indexed) column(e.$1, e.$2)],
            ),
          ),
        ),
      ],
    );
  }

  /// Only the explicitly labelled library renders synthetic samples.
  Widget example() {
    const insight = DashboardInsights(
      connections: 48,
      tcp: 36,
      udp: 12,
      memoryBytes: 247463936,
      rules: (domain: 720, ip: 312, other: 168),
      ranking: [
        (name: 'HK 01', bytes: 180355072),
        (name: 'JP 02', bytes: 88080384),
        (name: 'SG 03', bytes: 13631488),
      ],
    );
    final nodes = DashboardNodes(
      policies: [
        (name: zh ? '自动选择' : 'Auto', delay: 41),
        (name: zh ? '流媒体' : 'Media', delay: 125),
        (name: 'AI', delay: 83),
      ],
      health: (passed: 18, failed: 2, untested: 4, expired: 0),
      providers: [
        (
          name: zh ? '亚洲高速' : 'Asia',
          count: 16,
          updated: DateTime(2026, 12, 17),
        ),
        (
          name: zh ? '备用线路' : 'Backup',
          count: 8,
          updated: DateTime(2026, 12, 16),
        ),
      ],
    );
    final archive = DashboardArchive(
      onlyProxy: true,
      usage: const [
        3200000000,
        5300000000,
        4100000000,
        2500000000,
        3800000000,
        1400000000,
        2200000000,
      ],
      last: (
        start: DateTime(2026, 12, 16, 19, 10),
        end: DateTime(2026, 12, 16, 20, 52),
        up: 37000000,
        down: 1160000000,
      ),
    );
    return switch (module) {
      DashboardModule.runtime => connections(insight, sample: true),
      DashboardModule.ranking => ranking(insight),
      DashboardModule.rules => rules(insight),
      DashboardModule.policies => policies(nodes),
      DashboardModule.providers => providers(nodes),
      DashboardModule.health => health(nodes),
      DashboardModule.last => last(archive),
      DashboardModule.usage => week(archive),
      DashboardModule.subscription => subscription(
        Profile.normal(url: 'https://example.invalid/').copyWith(
          subscriptionInfo: const SubscriptionInfo(
            total: 107374182400,
            download: 38869454029,
            expire: 1802736000,
          ),
        ),
      ),
      DashboardModule.peak => peaks([
        for (final (i, n) in [
          3,
          8,
          4,
          10,
          6,
          1,
          7,
          8,
          2,
          6,
          11,
          4,
          6,
          9,
        ].indexed)
          Traffic(up: n * 30000, down: 4000000 ~/ n + i),
      ]),
      _ => throw StateError('Network diagnostics require their own host'),
    };
  }

  Widget last(DashboardArchive archive) {
    final last = archive.last;
    if (last == null) return empty(zh ? '暂无已结束会话' : 'No completed session');
    final start = last.start.toLocal();
    final end = last.end.toLocal();
    final elapsed = end.difference(start);
    final minutes = elapsed.inMinutes.remainder(60);
    final duration = elapsed.inMinutes < 1
        ? (zh ? '不足 1 分钟' : '< 1 min')
        : elapsed.inHours == 0
        ? (zh ? '$minutes 分钟' : '$minutes min')
        : zh
        ? '${elapsed.inHours}时$minutes分'
        : '${elapsed.inHours} h $minutes min';
    final date = _date(start);
    final crossDay = _date(end) != date;
    final scope = archive.onlyProxy
        ? (zh ? '仅代理' : 'Proxy')
        : (zh ? '含直连' : 'All');
    return section(
      detail: zh ? '$scope · 截至末次采样' : '$scope · Last sample',
      body: [
        pair(
          Text(crossDay ? '$date – ${_date(end)}' : date, style: note),
          Text(duration, style: note),
        ),
        Row(
          spacing: 6,
          children: [
            Flexible(child: Text(_clock(start), style: metric)),
            Expanded(
              child: Row(
                children: [
                  for (final first in [true, false]) ...[
                    if (!first)
                      Expanded(child: Container(height: 2, color: green)),
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: green,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Flexible(child: Text(_clock(end), style: metric)),
          ],
        ),
        pair(
          Text('↑ ${_bytes(last.up)}', style: metric.copyWith(color: amber)),
          Text('↓ ${_bytes(last.down)}', style: metric.copyWith(color: green)),
        ),
      ],
    );
  }
}

class _SegmentPainter extends CustomPainter {
  _SegmentPainter(this.parts);
  final List<(int, Color)> parts;
  @override
  void paint(Canvas canvas, Size size) {
    final total = parts.fold(0, (n, p) => n + p.$1);
    var start = -math.pi / 2;
    for (final (count, color) in parts) {
      final sweep = math.pi * 2 * count / total;
      final gap = count == total ? 0.0 : math.min(.045, sweep * .15);
      canvas.drawArc(
        (Offset.zero & size).deflate(5),
        start + gap / 2,
        sweep - gap,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 8
          ..color = color,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_SegmentPainter old) => old.parts != parts;
}

class _HealthPainter extends CustomPainter {
  _HealthPainter(this.parts);
  final List<(int, Color)> parts;
  @override
  void paint(Canvas canvas, Size size) {
    final total = parts.fold(0, (n, p) => n + p.$1);
    final count = math.min(32, total);
    final columns = math.min(count, 8);
    final rows = (count / columns).ceil();
    final dx = size.width / columns;
    final dy = size.height / rows;
    final brush = Paint();
    for (var i = 0; i < count; i++) {
      var index = ((i + .5) * total / count).floor();
      for (final (n, color) in parts) {
        if (index < n) {
          brush.color = color;
          break;
        }
        index -= n;
      }
      canvas.drawCircle(
        Offset((i % columns + .5) * dx, (i ~/ columns + .5) * dy),
        4,
        brush,
      );
    }
  }

  @override
  bool shouldRepaint(_HealthPainter old) => old.parts != parts;
}

class _PeakPainter extends CustomPainter {
  _PeakPainter(this.points, this.up, this.color);
  final List<Offset> points;
  final bool up;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    final pen = Paint()
      ..color = color
      ..strokeWidth = 1.25
      ..style = PaintingStyle.stroke;
    final floor = size.height - 1;
    for (final (i, p) in points.indexed) {
      final x = size.width * i / math.max(1, points.length - 1);
      final y = floor - (up ? p.dx : p.dy) * (floor - 1);
      if (points.length == 1) {
        canvas.drawCircle(Offset(size.width - 2, y), 1, pen);
        return;
      }
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, pen);
  }

  @override
  bool shouldRepaint(_PeakPainter old) =>
      old.points != points || old.color != color || old.up != up;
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
