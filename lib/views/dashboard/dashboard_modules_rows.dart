import 'dart:math' as math;

import 'package:fl_clash/common/num.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/dashboard_insights.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dashboard_layout.dart';
import 'dashboard_modules.dart';

String _date(DateTime date) => date.toIso8601String().split('T').first;

String _yearMonth(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}';

String _bytes(num n) {
  final text = n.traffic;
  return '${text.value} ${text.unit}';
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
    this.compactWide = false,
  });
  final DashboardModule module;
  final DashboardResponsiveLayout layout;
  final bool preview, sample, compactWide;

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
    final DashboardModuleRow(:module, :layout, :preview, :sample, :compactWide) =
        widget;
    final effectiveCompactWide =
        compactWide || DashboardBentoTileScope.compactWideOf(context);
    final chart = _ModuleView(
      context,
      module,
      layout,
      compactWide: effectiveCompactWide,
    );
    if (preview && sample) return chart.example();
    final zh = chart.zh;
    switch (module) {
      case DashboardModule.traffic:
      case DashboardModule.latency:
      case DashboardModule.exit:
        throw StateError('Traffic and diagnostics use their own hosts');
      case DashboardModule.subscription:
        return chart.subscription(ref.watch(currentProfileProvider));
      case DashboardModule.runtime:
        final paused = ref.watch(isSmartStoppedProvider);
        final started = ref.watch(isStartProvider);
        final active = started && !paused;
        if (!active) {
          if (!preview) _insights = null;
          return chart.connections(
            null,
            active: false,
            paused: paused,
          );
        }
        final source = dashboardInsightsProvider(
          (runtime: true, ranking: false, rules: false),
        );
        if (!preview) _insights = ref.watch(source).asData?.value;
        return chart.connections(
          _insights,
          active: true,
          paused: false,
        );
      case DashboardModule.policies:
      case DashboardModule.health:
        final modules = ref.watch(dashboardModulesProvider);
        final source = dashboardNodesForProvider((
          health:
              module == DashboardModule.health ||
              modules.contains(DashboardModule.health),
          providers: false,
        ));
        if (!preview) _nodes = ref.watch(source).asData?.value;
        final nodes = _nodes;
        if (nodes == null) {
          final needsStart =
              !ref.watch(isStartProvider) && !ref.watch(isSmartStoppedProvider);
          if (module == DashboardModule.health) {
            return chart.health(
              null,
              emptyReason: needsStart
                  ? (zh ? '启动后统计节点' : 'Start to count nodes')
                  : (zh ? '节点统计暂不可用' : 'Node counts unavailable'),
            );
          }
          return chart.policies(
            null,
            emptyReason: needsStart
                ? (zh ? '启动后读取策略' : 'Start to load policies')
                : (zh ? '策略暂不可用' : 'Policies unavailable'),
          );
        }
        if (module == DashboardModule.health) return chart.health(nodes);
        return chart.policies(nodes);
      case DashboardModule.usage:
      case DashboardModule.last:
        if (!preview) {
          _archive = ref.watch(dashboardArchiveProvider).asData?.value;
        }
        final archive = _archive;
        return module == DashboardModule.last
            ? chart.last(archive)
            : chart.week(archive);
    }
  }
}

class _ModuleView {
  _ModuleView(
    this.context,
    this.module,
    this.layout, {
    required this.compactWide,
  });

  final BuildContext context;
  final DashboardModule module;
  final DashboardResponsiveLayout layout;
  final bool compactWide;
  late final zh = Localizations.localeOf(context).languageCode == 'zh';
  late final surge = SurgeTheme.of(context);
  late final dark = Theme.of(context).brightness == Brightness.dark;
  late final green = dark ? const Color(0xff74c8a8) : const Color(0xff20745f);
  late final blue = dark ? const Color(0xff8bb4e9) : const Color(0xff4776a8);
  late final indigo = dark ? const Color(0xff92a8f0) : const Color(0xff5265c4);
  late final amber = dark ? const Color(0xffe3ac70) : const Color(0xffa16322);
  late final coral = dark ? const Color(0xffe0857f) : const Color(0xffd16660);
  late final detail = context.typography.detailLabel.copyWith(
    color: surge.textSecondary,
  );
  late final rowLabel = context.typography.compactRowTitle.copyWith(
    color: surge.textPrimary,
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
        SlIcon(
          icon,
          size: 15,
          color: iconColor ?? surge.textSecondary,
          duotone: true,
        ),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            label ?? module.label(zh),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.typography.sectionTitle.copyWith(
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

    final heading = sample || compactWide
        ? (isLocal ? (zh ? '配置信息' : 'Profile info') : module.label(zh))
        : (isLocal ? (zh ? '配置' : 'Profile') : (zh ? '订阅' : 'Plan'));

    String? trailingText;
    if (profile != null) {
      if (hasExpiry) {
        trailingText = _yearMonth(
          DateTime.fromMillisecondsSinceEpoch(expiry * 1000).toLocal(),
        );
      } else if (profile.url.isEmpty) {
        trailingText = zh ? '本地' : 'Local';
      } else if (!profile.autoUpdate) {
        trailingText = zh ? '手动' : 'Manual';
      } else {
        final minutes = profile.autoUpdateDuration.inMinutes;
        if (minutes > 0) {
          trailingText = minutes % 60 == 0
              ? '${minutes ~/ 60}h'
              : '${minutes}m';
        }
      }
    }

    final Widget primaryWidget;
    final String footerText;
    Widget? progressTrack;

    if (profile == null) {
      primaryWidget = FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          '—',
          maxLines: 1,
          style: large.copyWith(color: surge.textSecondary),
        ),
      );
      footerText = zh ? '未选择配置' : 'No profile selected';
    } else if (hasQuota) {
      final remaining = (data.total - used).clamp(0, data.total);
      final fraction = (remaining / data.total).clamp(0.0, 1.0);
      final totalText = _bytes(data.total);
      primaryWidget = FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Text(_bytes(remaining), maxLines: 1, style: large),
      );
      progressTrack = bar(fraction, fraction < 0.15 ? amber : green);
      footerText = zh ? '剩余 · 共 $totalText' : 'Left · $totalText total';
    } else {
      final hasUsage = used > 0;
      final updated = profile.lastUpdateDate;
      final valueText = hasUsage
          ? _bytes(used)
          : updated == null
          ? '—'
          : _date(updated.toLocal());
      final valueStyle = hasUsage
          ? large
          : updated == null
          ? summary.copyWith(color: surge.textSecondary)
          : summary;
      primaryWidget = FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Text(valueText, maxLines: 1, style: valueStyle),
      );
      footerText = hasUsage
          ? (zh ? '已用流量' : 'Data used')
          : (zh ? '最近更新' : 'Last update');
    }

    final footerWidget = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: compactWide
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Text(footerText, maxLines: 1, style: detail),
    );

    if (compactWide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                header(icon: SurgeIcons.profiles, label: heading),
                const SizedBox(height: 6),
                primaryWidget,
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            flex: 6,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (trailingText != null && !suppressTrailing) ...[
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text(
                      trailingText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: detail,
                    ),
                  ),
                  SizedBox(height: progressTrack != null ? 8 : 6),
                ],
                if (progressTrack != null) ...[
                  progressTrack,
                  const SizedBox(height: 6),
                ],
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: footerWidget,
                ),
              ],
            ),
          ),
        ],
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: layout.geometry(102)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          header(
            icon: SurgeIcons.profiles,
            label: heading,
            trailing: trailingText,
            maxTrailingWidth: 68,
          ),
          Padding(
            padding: EdgeInsets.symmetric(vertical: layout.geometry(2)),
            child: primaryWidget,
          ),
          if (progressTrack != null)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [progressTrack, footerWidget],
            )
          else
            footerWidget,
        ],
      ),
    );
  }

  Widget connections(
    DashboardInsights? data, {
    required bool active,
    required bool paused,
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
      (tcp, green),
      (udp, indigo),
      (unknown, surge.inactive),
    ].where((e) => e.$1 > 0).toList();

    final heading = sample || compactWide
        ? module.label(zh)
        : (zh ? '连接' : 'Connections');

    final String? trailingText = !active
        ? (paused ? (zh ? '暂停' : 'Paused') : (zh ? '待命' : 'Idle'))
        : data == null
        ? (zh ? '暂无数据' : 'No data')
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
        : 'TCP $tcp · UDP $udp';

    final titleIcon = SlIcon(
      SurgeIcons.connections,
      size: 16,
      color: active ? green : surge.textSecondary,
      duotone: true,
    );

    final countWidget = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Text(
        countText,
        style: large.copyWith(
          color: hasData ? surge.textPrimary : surge.textSecondary,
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
      alignment: compactWide
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Text(breakdownText, maxLines: 1, style: detail),
    );

    if (compactWide) {
      return Row(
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
                    titleIcon,
                    const SizedBox(width: 6),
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
                  ],
                ),
                const SizedBox(height: 6),
                countWidget,
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            flex: 6,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (trailingText != null && !suppressTrailing) ...[
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text(
                      trailingText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: detail,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                ratioTrack,
                const SizedBox(height: 6),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: breakdownWidget,
                ),
              ],
            ),
          ),
        ],
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: layout.geometry(102)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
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

  Widget policies(DashboardNodes? nodes, {String? emptyReason}) {
    final rows = nodes?.policies.take(3).toList() ?? const <DashboardPolicy>[];
    if (rows.isEmpty) {
      final message =
          emptyReason ?? (zh ? '暂无测速记录' : 'No saved tests');
      return ConstrainedBox(
        constraints: BoxConstraints(minHeight: layout.geometry(120)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            header(
              icon: SurgeIcons.proxyGroup,
              trailing: zh ? '所选节点' : 'Selected',
            ),
            Center(
              child: Text(
                message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: detail,
              ),
            ),
            const SizedBox.shrink(),
          ],
        ),
      );
    }

    const referenceMaxMs = 600.0;

    Widget gauge(double? fraction, Color? color) => ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: SizedBox(
        height: 3,
        child: ColoredBox(
          color: surge.fill,
          child: fraction == null || color == null
              ? const SizedBox.expand()
              : Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FractionallySizedBox(
                    widthFactor: fraction,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );

    Widget item(String name, int? delay) {
      final measured = delay != null && delay > 0;
      final timeout = delay != null && delay < 0;
      final Color? semanticColor = timeout
          ? coral
          : !measured
          ? null
          : delay < 250
          ? green
          : delay < 550
          ? amber
          : coral;
      final double? fraction = measured
          ? (delay / referenceMaxMs).clamp(0.06, 1.0)
          : null;

      final Widget reading;
      if (measured) {
        reading = Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                color: semanticColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 4),
            Text.rich(
              TextSpan(
                text: '$delay',
                children: [
                  const WidgetSpan(child: SizedBox(width: 2)),
                  TextSpan(text: 'ms', style: detail),
                ],
              ),
              semanticsLabel: '$delay ms',
              maxLines: 1,
              softWrap: false,
              style: metric,
            ),
          ],
        );
      } else if (timeout) {
        reading = Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: coral, shape: BoxShape.circle),
            ),
            const SizedBox(width: 4),
            Text(
              zh ? '超时' : 'Timeout',
              maxLines: 1,
              style: detail.copyWith(color: coral),
            ),
          ],
        );
      } else {
        reading = Text(
          zh ? '未测' : 'Untested',
          maxLines: 1,
          style: detail,
        );
      }

      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 4,
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: rowLabel,
            ),
          ),
          SizedBox(width: layout.geometry(10)),
          Expanded(flex: 3, child: gauge(fraction, semanticColor)),
          SizedBox(width: layout.geometry(10)),
          SizedBox(
            width: layout.geometry(68),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: reading,
            ),
          ),
        ],
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: layout.geometry(120)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          header(
            icon: SurgeIcons.proxyGroup,
            trailing: zh ? '所选节点' : 'Selected',
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: layout.isCompact ? 4 : layout.geometry(7),
            children: [for (final row in rows) item(row.name, row.delay)],
          ),
          const SizedBox.shrink(),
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
            (h.passed, green),
            (h.failed, amber),
            if (h.expired > 0) (h.expired, blue),
            (h.untested, surge.fill),
          ]
        : const <(int, Color)>[];

    final matrix = ExcludeSemantics(
      child: CustomPaint(
        size: _HealthDotMatrixPainter.matrixSize,
        painter: _HealthDotMatrixPainter(parts, emptyColor: surge.fill),
      ),
    );

    final String footerText;
    if (!hasData) {
      footerText =
          emptyReason ??
          (h == null
              ? (zh ? '暂无健康记录' : 'No health data')
              : (zh ? '暂无节点' : 'No nodes'));
    } else if (!tested) {
      footerText = zh ? '未测 $total' : 'Untested $total';
    } else {
      footerText = zh
          ? '达标 ${h.passed} · 异常 ${h.failed}'
          : 'OK ${h.passed} · Fail ${h.failed}';
    }

    final footerWidget = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: compactWide
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Text(footerText, maxLines: 1, style: detail),
    );

    if (compactWide) {
      final ratioText = !hasData
          ? '—'
          : !tested
          ? (zh ? '$total 节点' : '$total nodes')
          : '${h.passed} / $total';
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                header(icon: SurgeIcons.monitorHealth),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    ratioText,
                    maxLines: 1,
                    style: hasData
                        ? summary
                        : summary.copyWith(color: surge.textSecondary),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 6,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                matrix,
                const SizedBox(height: 6),
                footerWidget,
              ],
            ),
          ),
        ],
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: layout.geometry(102)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          header(
            icon: SurgeIcons.monitorHealth,
            trailing: hasData ? '$total' : null,
            maxTrailingWidth: 64,
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: matrix,
          ),
          footerWidget,
        ],
      ),
    );
  }

  Widget week(DashboardArchive? archive) {
    final scope = archive == null
        ? null
        : archive.onlyProxy
        ? (zh ? '仅代理' : 'Proxy')
        : (zh ? '含直连' : 'All');
    final values = archive?.usage ?? const <int?>[];
    final valid = values.whereType<int>();
    if (archive == null || valid.isEmpty) {
      final message = archive == null
          ? (zh ? '暂无数据' : 'No data')
          : (zh ? '暂无采样记录' : 'No samples yet');
      return ConstrainedBox(
        constraints: BoxConstraints(minHeight: layout.geometry(120)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            header(icon: SurgeIcons.timeline, trailing: scope),
            Center(
              child: Text(
                message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: detail,
              ),
            ),
            const SizedBox.shrink(),
          ],
        ),
      );
    }

    final total = valid.fold(0, (a, b) => a + b);
    final peak = math.max(1, valid.reduce(math.max));
    final todayValue = values.isNotEmpty ? values.last : null;
    final todayCaption = todayValue != null
        ? (zh ? '今日 ${_bytes(todayValue)}' : 'Today ${_bytes(todayValue)}')
        : (zh ? '最近 7 天' : 'Last 7 days');
    final now = DateTime.now();
    final days = zh
        ? const ['一', '二', '三', '四', '五', '六', '日']
        : const ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    final barMaxHeight = layout.geometry(46);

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
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: barMaxHeight,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: n == null
                      ? Padding(
                          padding: const EdgeInsets.only(bottom: 1),
                          child: Container(
                            width: 3.5,
                            height: 3.5,
                            decoration: BoxDecoration(
                              color: surge.inactive.withValues(alpha: 0.45),
                              shape: BoxShape.circle,
                            ),
                          ),
                        )
                      : Container(
                          width: 9,
                          height: math.max(4.5, barMaxHeight * n / peak),
                          decoration: BoxDecoration(
                            color: today
                                ? green
                                : green.withValues(alpha: dark ? 0.42 : 0.36),
                            borderRadius: BorderRadius.circular(4.5),
                          ),
                        ),
                ),
              ),
              SizedBox(height: layout.geometry(5)),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: today
                      ? detail.copyWith(color: surge.textPrimary)
                      : detail,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: layout.geometry(120)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          header(icon: SurgeIcons.timeline, trailing: scope),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(_bytes(total), maxLines: 1, style: large),
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(todayCaption, maxLines: 1, style: detail),
                    ),
                  ],
                ),
              ),
              SizedBox(width: layout.geometry(10)),
              Expanded(
                flex: 6,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final e in values.indexed) column(e.$1, e.$2),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox.shrink(),
        ],
      ),
    );
  }

  /// Only the explicitly labelled library renders synthetic samples.
  Widget example() {
    const insight = DashboardInsights(
      connections: 48,
      tcp: 36,
      udp: 12,
      memoryBytes: 247463936,
    );
    final nodes = DashboardNodes(
      policies: [
        (name: zh ? '自动选择' : 'Auto', delay: 41),
        (name: zh ? '流媒体' : 'Media', delay: 125),
        (name: 'AI', delay: 83),
      ],
      health: (passed: 162, failed: 20, untested: 12, expired: 0),
    );
    final archive = DashboardArchive(
      onlyProxy: true,
      usage: const [
        251658240,
        429916160,
        null,
        188743680,
        346030080,
        173015040,
        134217728,
      ],
      last: (
        start: DateTime(2026, 12, 16, 16, 24),
        end: DateTime(2026, 12, 16, 18, 40),
        up: 90596966,
        down: 1825361101,
      ),
    );
    return switch (module) {
      DashboardModule.runtime => connections(
        insight,
        active: true,
        paused: false,
        sample: true,
      ),
      DashboardModule.policies => policies(nodes),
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
        sample: true,
      ),
      _ => throw StateError('Network diagnostics require their own host'),
    };
  }

  Widget last(DashboardArchive? archive) {
    final session = archive?.last;
    final hasSession = session != null;

    String? endClock;
    String durationText = '—';
    String footerText = zh ? '停止代理后记录' : 'Recorded after stop';

    if (hasSession) {
      final start = session.start.toLocal();
      final end = session.end.toLocal();
      final totalMinutes = math.max(0, end.difference(start).inMinutes);
      final hours = totalMinutes ~/ 60;
      final minutes = totalMinutes.remainder(60);
      durationText = totalMinutes < 1
          ? (zh ? '不足 1 分钟' : '< 1 min')
          : hours == 0
          ? (zh ? '$minutes 分钟' : '$minutes min')
          : minutes == 0
          ? '${hours}h'
          : '${hours}h ${minutes}m';
      endClock = _clock(end);
      footerText = '↑ ${_bytes(session.up)} · ↓ ${_bytes(session.down)}';
    }

    final durationWidget = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Text(
        durationText,
        maxLines: 1,
        style: hasSession ? large : large.copyWith(color: surge.textSecondary),
      ),
    );

    final footerWidget = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: compactWide
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Text(footerText, maxLines: 1, style: detail),
    );

    if (compactWide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                header(icon: SurgeIcons.schedule),
                const SizedBox(height: 6),
                durationWidget,
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            flex: 6,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (endClock != null && !suppressTrailing) ...[
                  Text(endClock, maxLines: 1, style: detail),
                  const SizedBox(height: 8),
                ],
                footerWidget,
              ],
            ),
          ),
        ],
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: layout.geometry(102)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          header(
            icon: SurgeIcons.schedule,
            trailing: endClock,
            maxTrailingWidth: 52,
          ),
          Padding(
            padding: EdgeInsets.symmetric(vertical: layout.geometry(2)),
            child: durationWidget,
          ),
          footerWidget,
        ],
      ),
    );
  }
}

class _HealthDotMatrixPainter extends CustomPainter {
  _HealthDotMatrixPainter(this.parts, {required this.emptyColor});

  static const int columns = 6;
  static const int rows = 3;
  static const int totalDots = columns * rows;
  static const double dotDiameter = 7.0;
  static const double dotRadius = dotDiameter / 2;
  static const double horizontalGap = 11.5;
  static const double verticalGap = 7.0;
  static const double pitchX = dotDiameter + horizontalGap;
  static const double pitchY = dotDiameter + verticalGap;
  static const Size matrixSize = Size(
    columns * dotDiameter + (columns - 1) * horizontalGap,
    rows * dotDiameter + (rows - 1) * verticalGap,
  );

  final List<(int, Color)> parts;
  final Color emptyColor;

  List<Color> _allocateDots() {
    final active = parts.where((p) => p.$1 > 0).toList();
    final total = active.fold<int>(0, (sum, p) => sum + p.$1);
    if (total <= 0) {
      return List<Color>.filled(totalDots, emptyColor);
    }
    final exact = [for (final p in active) p.$1 * totalDots / total];
    final counts = [
      for (final q in exact) math.max(1, q.floor()),
    ];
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
    for (var i = 0; i < totalDots; i++) {
      final col = i % columns;
      final row = i ~/ columns;
      paint.color = dots[i];
      canvas.drawCircle(
        Offset(dotRadius + col * pitchX, dotRadius + row * pitchY),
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
