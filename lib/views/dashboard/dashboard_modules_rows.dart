import 'dart:math' as math;

import 'package:fl_clash/common/num.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/services/overview_traffic_history.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/dashboard_insights.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/sheet.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dashboard_layout.dart';
import 'dashboard_modules.dart';

String _date(DateTime date) => date.toIso8601String().split('T').first;

String _bytes(num n) {
  final text = n.traffic;
  return '${text.value} ${text.unit}';
}

/// Read the visible sample on tap, without starting a second data source.
Widget dashboardDetailTarget(
  BuildContext context,
  DashboardModule module,
  Widget child,
  List<(String, String)> Function() rows,
) {
  if (!DashboardBentoTileScope.browsingOf(context)) return child;
  final zh = Localizations.localeOf(context).languageCode == 'zh';
  return GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () {
      final values = rows();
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
              Text(
                zh ? '打开时的读数 · $time' : 'Snapshot · $time',
                style: context.typography.detailLabel.copyWith(
                  color: SurgeTheme.of(context).textSecondary,
                ),
              ),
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
  DashboardNodes? _nodes;
  DashboardArchive? _archive;
  int? _session;
  DashboardRuntimeSource? _owner;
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
        final owner = ref.watch(dashboardRuntimeSourceProvider);
        if (cache._session != generation || cache._owner != owner) {
          cache._insights = null;
        }
        cache._owner = owner;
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
          final owner = ref.watch(dashboardRuntimeSourceProvider);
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
      case DashboardModule.usage:
        {
          final scope = ref.watch(
            appSettingProvider.select((s) => s.onlyStatisticsProxy),
          );
          if (cache._onlyProxy != scope) cache._archive = null;
          cache._onlyProxy = scope;
          if (!preview && _visible) {
            final read = ref.watch(dashboardArchiveProvider);
            if (!read.isLoading) {
              final value = read.asData?.value;
              cache._archive = value?.onlyProxy == scope ? value : null;
            }
          }
        }
        final archive = cache._archive;
        final card = chart.week(archive);
        if (archive == null || preview) return card;
        return dashboardDetailTarget(context, module, card, () {
          final days = archive.usage.whereType<int>().toList();
          return [
            (
              zh ? '统计范围' : 'Scope',
              archive.onlyProxy
                  ? (zh ? '仅代理' : 'Proxy only')
                  : (zh ? '含直连' : 'All traffic'),
            ),
            (zh ? '记录天数' : 'Recorded days', '${days.length} / 7'),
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

class _ModuleView {
  _ModuleView(this.context, this.module, this.layout);

  final BuildContext context;
  final DashboardModule module;
  final DashboardResponsiveLayout layout;
  late final browsing = DashboardBentoTileScope.browsingOf(context);
  late final zh = Localizations.localeOf(context).languageCode == 'zh';
  late final surge = SurgeTheme.of(context);
  late final dark = Theme.of(context).brightness == Brightness.dark;
  late final green = dark ? const Color(0xff74c8a8) : const Color(0xff20745f);
  late final blue = dark ? const Color(0xff8bb4e9) : const Color(0xff4776a8);
  late final indigo = dark ? const Color(0xff92a8f0) : const Color(0xff5265c4);
  late final amber = dark ? const Color(0xffe3ac70) : const Color(0xffa16322);
  late final detail = context.typography.detailLabel.copyWith(
    color: surge.textSecondary,
  );
  late final rowLabel = context.typography.compactRowTitle.copyWith(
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

    final name = profile?.label.trim() ?? '';
    final heading = browsing && name.isNotEmpty
        ? name
        : (isLocal ? (zh ? '配置' : 'Profile') : (zh ? '订阅' : 'Plan'));

    String? trailingText;
    if (profile != null) {
      if (hasExpiry) {
        trailingText = _date(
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
      alignment: AlignmentDirectional.centerStart,
      child: Text(footerText, maxLines: 1, style: detail),
    );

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
      (tcp, green),
      (udp, indigo),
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
      color: active ? green : surge.textSecondary,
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
          style: large.copyWith(
            color: hasData ? surge.textPrimary : surge.textSecondary,
          ),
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
                        style: detail,
                      ),
                    ),
                  ),
              ],
            );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [count, memory, ratioTrack, protocols],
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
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

  Widget week(DashboardArchive? archive) {
    final scope = archive == null
        ? null
        : archive.onlyProxy
        ? (zh ? '仅代理' : 'Proxy')
        : (zh ? '含直连' : 'All');
    final values = archive?.usage ?? const <int?>[];
    final valid = values.whereType<int>().toList();
    final total = valid.fold(0, (a, b) => a + b);
    final peak = valid.fold<int>(1, math.max);
    final now = DateTime.now();
    final days = zh
        ? const ['一', '二', '三', '四', '五', '六', '日']
        : const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

    Widget dayRow(int offset) {
      final day = DateTime(now.year, now.month, now.day - offset);
      final n = values.length > offset
          ? values[values.length - 1 - offset]
          : null;
      final name = offset == 0
          ? (zh ? '今天' : 'Today')
          : zh
          ? '周${days[day.weekday - 1]}'
          : days[day.weekday - 1];
      final ink = offset == 0 ? green : surge.textSecondary;
      return Semantics(
        excludeSemantics: true,
        label:
            '${_date(day)} ${n == null ? (zh ? '无记录' : 'No sample') : _bytes(n)}',
        child: Row(
          children: [
            SizedBox(
              width: layout.geometry(53),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(name, style: detail.copyWith(color: ink)),
              ),
            ),
            Expanded(
              child: n == null
                  ? const SizedBox.shrink()
                  : bar(
                      n / peak,
                      offset == 0
                          ? green
                          : surge.textSecondary.withValues(alpha: .52),
                    ),
            ),
            SizedBox(
              width: layout.geometry(100),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  n == null ? '—' : _bytes(n),
                  style: detail.copyWith(
                    color: n == null ? surge.inactive : surge.textPrimary,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: layout.geometry(244)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          if (!browsing) header(icon: SurgeIcons.timeline, trailing: scope),
          Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(valid.isEmpty ? '—' : _bytes(total), style: large),
                      if (browsing) ...[
                        const SizedBox(width: 8),
                        Text(zh ? '近 7 天' : 'Last 7 days', style: detail),
                      ],
                    ],
                  ),
                ),
              ),
              Expanded(
                child: FittedBox(
                  alignment: AlignmentDirectional.centerEnd,
                  fit: BoxFit.scaleDown,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (browsing && scope != null) Text(scope, style: detail),
                      Text(
                        valid.isEmpty
                            ? (zh ? '暂无采样记录' : 'No samples yet')
                            : (zh
                                  ? '已记录 ${valid.length}/7 天'
                                  : '${valid.length}/7 days sampled'),
                        style: detail,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          for (int i = 6; i >= 0; i--) dayRow(i),
        ],
      ),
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
