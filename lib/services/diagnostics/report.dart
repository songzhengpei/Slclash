import 'dart:math';

import 'beta_diagnostics.dart';

// Count outcomes, source-specific details and recovery attempts separately.
// A timestamp alone does not establish a causal link across events.
class DiagnosticReport {
  DiagnosticReport(
    DiagnosticSnapshot snapshot, {
    required this.hours,
    required bool zh,
  }) {
    final now = snapshot.nowMs;
    const hour = Duration.millisecondsPerHour;
    final window = ((now + hour - 1) ~/ hour - hours) * hour;
    final start = max(window, snapshot.sinceMs);
    final version =
        RegExp(r'^\d{1,5}\.\d{1,5}\.\d{1,5}$').hasMatch(snapshot.version)
        ? snapshot.version
        : '—';
    String time(int ms) =>
        DateTime.fromMillisecondsSinceEpoch(ms).toString().substring(0, 16);
    final groups = <String, List<String>>{};
    final stats = <DiagnosticEvent, _Stats>{};
    final days = <String, Map<DiagnosticEvent, int>>{};
    final hoursByDay = <String, Set<int>>{};
    for (final row in snapshot.rows) {
      if (!snapshot.enabled || row.hourMs < window || row.lastMs > now) {
        continue;
      }
      (stats[row.event] ??= _Stats(row.firstMs)).add(row);
      if (hours == 168) {
        final day = time(row.hourMs).substring(0, 10);
        (hoursByDay[day] ??= {}).add(row.hourMs);
        final counts = days[day] ??= {};
        counts[row.event] = (counts[row.event] ?? 0) + row.count;
      }
    }
    int count(DiagnosticEvent key) => stats[key]?.count ?? 0;
    final ok =
        count(DiagnosticEvent.ipSuccess) + count(DiagnosticEvent.ipPartial);
    final failed =
        count(DiagnosticEvent.ipFailed) + count(DiagnosticEvent.ipTimeout);
    final errors = [
      DiagnosticEvent.ipSource1,
      DiagnosticEvent.ipSource2,
      DiagnosticEvent.ipSource3,
      DiagnosticEvent.ipSource4,
      DiagnosticEvent.ipSource5,
      DiagnosticEvent.ipSource6,
    ].map(count).fold(0, (a, b) => a + b);
    final lookedUp = ok + failed;
    final sourceNotes = [
      if (lookedUp > 0)
        zh
            ? '出口查询完成 $lookedUp 次，成功 $ok 次，整轮失败 $failed 次。'
            : 'Exit lookups completed $lookedUp · succeeded $ok · failed $failed.',
      if (errors > 0)
        zh
            ? '来源报错 $errors 次，按来源与原因分列。'
            : '$errors source errors, grouped by source and cause.',
    ];
    final priority = <String>{};
    for (final event in _displayOrder) {
      final stat = stats[event];
      if (stat == null) continue;
      final (group, label) = _labels(event, zh);
      if (_attention.contains(event) ||
          (event == DiagnosticEvent.vpnRecovered && stat.count >= 3)) {
        priority.add(group);
      }
      final span = stat.first == stat.last
          ? time(stat.first)
          : '${time(stat.first)} – ${time(stat.last)}';
      final duration = _duration(stat.longest);
      final memory = stat.peak == 0x7fffffff
          ? '> 1024 MiB'
          : '≤ ${stat.peak} MiB';
      final peers = _outcomes[event];
      final denominator = peers == null
          ? ''
          : ' / ${peers.map(count).fold(0, (a, b) => a + b)}';
      (groups[group] ??= []).add(
        '$label × ${stat.count}$denominator\n$span'
        '${duration == null
            ? ''
            : zh
            ? ' · 最长 $duration'
            : ' · max $duration'}'
        '${stat.peak < 0
            ? ''
            : zh
            ? ' · 样本峰值 $memory'
            : ' · sample peak $memory'}',
      );
    }
    final ipTitle = _labels(DiagnosticEvent.ipSuccess, zh).$1;
    sections = [
      for (final title in {...priority, ...groups.keys})
        DiagnosticSection(title, priority.contains(title), groups[title]!),
      if (days.isNotEmpty)
        DiagnosticSection(zh ? '每日小结' : 'Daily overview', false, [
          zh
              ? '按每小时起点的本地日期汇总。首尾可能不足一天，未列日期无样本。'
              : 'Grouped by the local date at the start of each hourly bucket. Boundary dates may be partial. Missing dates have no samples.',
          for (final day in days.keys.toList()..sort((a, b) => b.compareTo(a)))
            _dayLine(day, hoursByDay[day]!.length, days[day]!, zh),
        ]),
    ];
    heading = [
      'SlClash Beta $version (${snapshot.build})',
      if (!snapshot.enabled)
        zh ? '未开启记录' : 'Recording off'
      else ...[
        zh
            ? '按小时汇总  ${time(start)} – ${time(now)}'
            : 'Hourly totals  ${time(start)} – ${time(now)}',
        if (snapshot.sinceMs > window)
          zh ? '本次记录未覆盖整个时段。' : 'Recording began during this window.',
        if (!snapshot.exitHistoryAvailable)
          zh ? '系统退出记录不可用。' : 'System exit history unavailable.',
        if (snapshot.lost > 0)
          zh
              ? '保留期内记录缺口 ${snapshot.lost} 条。'
              : '${snapshot.lost} missing records during retention.',
        if (sections.isEmpty)
          zh ? '本时段没有样本，无法判断运行情况。' : 'No samples. Status unknown.'
        else ...[
          if (priority.isNotEmpty)
            zh
                ? '有 ${priority.length} 类记录需要关注。'
                : '${priority.length} categories need attention.',
          if (groups.containsKey(ipTitle)) ...sourceNotes,
        ],
      ],
    ].join('\n');
    note = zh
        ? '斜线后为同类已确认结果总数，不计取消、重试与未知结果。按整小时汇总，计数不能证明全程联网。仅保留近 7 天，无法与上周直接比较。'
        : 'Denominators count confirmed outcomes of the same kind, excluding cancellations, retries and unknowns. Counts do not prove uptime. Seven days cannot establish a weekly trend.';
    attention = zh ? '需要关注' : 'Review';
  }

  final int hours;
  late final String heading;
  late final String note;
  late final String attention;
  late final List<DiagnosticSection> sections;

  // Export exactly the visible summary, never the native map or raw logs.
  String toText() => [
    heading,
    note,
    for (final section in sections)
      [
        if (section.attention) attention,
        section.title,
        ...section.lines,
      ].join('\n'),
  ].join('\n\n');
}

class DiagnosticSection {
  const DiagnosticSection(this.title, this.attention, this.lines);
  final String title;
  final bool attention;
  final List<String> lines;
}

// Group only mutually exclusive terminal outcomes. Start/stop transitions,
// retries and unknowns are not individual user operations.
final _outcomes = {
  for (final group in const [
    [
      DiagnosticEvent.configApplied,
      DiagnosticEvent.configFailed,
      DiagnosticEvent.configFallback,
      DiagnosticEvent.configDegraded,
    ],
    [DiagnosticEvent.profileUpdated, DiagnosticEvent.profileFailed],
    [
      DiagnosticEvent.providerReady,
      DiagnosticEvent.providerFailed,
      DiagnosticEvent.providerTimeout,
      DiagnosticEvent.providerUnavailable,
    ],
    [DiagnosticEvent.selectionApplied, DiagnosticEvent.selectionFailed],
    [DiagnosticEvent.backupCreated, DiagnosticEvent.backupFailed],
    [
      DiagnosticEvent.restoreSuccess,
      DiagnosticEvent.restoreFailed,
      DiagnosticEvent.restorePartial,
    ],
    [DiagnosticEvent.probeFinished, DiagnosticEvent.probeFailed],
    [DiagnosticEvent.resourceSuccess, DiagnosticEvent.resourceFailed],
    [DiagnosticEvent.vpnRecovered, DiagnosticEvent.vpnRecoveryFailed],
    [DiagnosticEvent.handoverCleaned, DiagnosticEvent.handoverFailed],
  ])
    for (final event in group) event: group,
};

final _displayOrder = {
  ..._attention,
  DiagnosticEvent.vpnRecovered,
  ...DiagnosticEvent.values,
};

String _dayLine(
  String day,
  int hours,
  Map<DiagnosticEvent, int> counts,
  bool zh,
) {
  final lines = [
    for (final event in _displayOrder)
      if (counts.containsKey(event) &&
          (_attention.contains(event) || event == DiagnosticEvent.vpnRecovered))
        '${_labels(event, zh).$2} × ${counts[event]}',
  ];
  final description = zh ? '$hours 个小时有样本' : '$hours hours with samples';
  return [day, ...lines, description].join(' · ');
}

class _Stats {
  _Stats(this.first);
  int first;
  int last = 0;
  int count = 0;
  int longest = -1;
  int peak = -1;

  void add(DiagnosticRow row) {
    count += row.count;
    first = min(first, row.firstMs);
    last = max(last, row.lastMs);
    longest = max(longest, row.maxMs);
    peak = max(peak, row.peakMb);
  }
}

String? _duration(int maxMs) {
  const bins = BetaDiagnostics.durationBins;
  final index = bins.indexOf(maxMs);
  if (index < 1) return null;
  if (index == 1) return '≤ 50 ms';
  if (index == bins.length - 1) return '> 300 s';
  return '${bins[index - 1]}–$maxMs ms';
}

const _attention = {
  DiagnosticEvent.vpnUnexpectedRestart,
  DiagnosticEvent.ipFailed,
  DiagnosticEvent.ipTimeout,
  DiagnosticEvent.coreNotReady,
  DiagnosticEvent.providerFailed,
  DiagnosticEvent.providerTimeout,
  DiagnosticEvent.providerUnavailable,
  DiagnosticEvent.selectionFailed,
  DiagnosticEvent.selectionUnconfirmed,
  DiagnosticEvent.profileFailed,
  DiagnosticEvent.configFailed,
  DiagnosticEvent.configFallback,
  DiagnosticEvent.configDegraded,
  DiagnosticEvent.backupFailed,
  DiagnosticEvent.restorePartial,
  DiagnosticEvent.restoreFailed,
  DiagnosticEvent.resourceFailed,
  DiagnosticEvent.probeFailed,
  DiagnosticEvent.vpnStartFailed,
  DiagnosticEvent.vpnStopFailed,
  DiagnosticEvent.vpnRevokePending,
  DiagnosticEvent.operationInterrupted,
  DiagnosticEvent.operationPending,
  DiagnosticEvent.vpnRevoked,
  DiagnosticEvent.vpnRecoveryFailed,
  DiagnosticEvent.smartTransitionFailed,
  DiagnosticEvent.handoverFailed,
  DiagnosticEvent.coreListenerFailed,
  DiagnosticEvent.exitCrash,
  DiagnosticEvent.exitAnr,
  DiagnosticEvent.exitUnknown,
};

(String, String) _labels(DiagnosticEvent event, bool zh) {
  final ipGroup = zh ? '出口信息查询' : 'Exit lookup';
  final vpnGroup = zh ? '代理与内核' : 'VPN and core';
  final recoveryGroup = zh ? '代理恢复' : 'VPN recovery';
  final networkGroup = zh ? '智能暂停与切网' : 'Smart pause and handover';
  final nodesGroup = zh ? '节点来源与选择' : 'Providers and selection';
  final profilesGroup = zh ? '订阅与配置' : 'Profiles and configuration';
  final backupGroup = zh ? '备份与恢复' : 'Backup and restore';
  final activityGroup = zh ? '资源与健康检测' : 'Resources and checks';
  final processGroup = zh ? '应用运行与退出' : 'App activity and exits';
  return switch (event) {
    DiagnosticEvent.ipSuccess => (ipGroup, zh ? '成功' : 'Succeeded'),
    DiagnosticEvent.ipPartial => (
      ipGroup,
      zh ? '来源异常后成功' : 'Succeeded with source errors',
    ),
    DiagnosticEvent.ipFailed => (ipGroup, zh ? '全部来源失败' : 'All sources failed'),
    DiagnosticEvent.ipTimeout => (
      ipGroup,
      zh ? '整轮超时' : 'All sources timed out',
    ),
    DiagnosticEvent.ipCancelled => (ipGroup, zh ? '取消' : 'Cancelled'),
    DiagnosticEvent.ipSource1 => (ipGroup, zh ? '来源 1 失败' : 'Source 1 failed'),
    DiagnosticEvent.ipSource2 => (ipGroup, zh ? '来源 2 失败' : 'Source 2 failed'),
    DiagnosticEvent.ipSource3 => (ipGroup, zh ? '来源 3 失败' : 'Source 3 failed'),
    DiagnosticEvent.ipSource4 => (ipGroup, zh ? '来源 4 失败' : 'Source 4 failed'),
    DiagnosticEvent.ipSource5 => (ipGroup, zh ? '来源 5 失败' : 'Source 5 failed'),
    DiagnosticEvent.ipSource6 => (ipGroup, zh ? '来源 6 失败' : 'Source 6 failed'),
    DiagnosticEvent.ipSourceTimeout => (
      ipGroup,
      zh ? '来源超时' : 'Source timeout',
    ),
    DiagnosticEvent.ipSourceNetwork => (
      ipGroup,
      zh ? '来源网络异常' : 'Source network error',
    ),
    DiagnosticEvent.ipSourceInvalid => (
      ipGroup,
      zh ? '来源数据无效' : 'Invalid source data',
    ),
    DiagnosticEvent.ipSourceUnknown => (
      ipGroup,
      zh ? '来源原因未知' : 'Unknown source error',
    ),
    DiagnosticEvent.vpnStarted => (
      vpnGroup,
      zh
          ? '进入运行状态（含恢复与重新配置）'
          : 'Entered running state, including recovery and reloads',
    ),
    DiagnosticEvent.vpnStartFailed => (vpnGroup, zh ? '启动失败' : 'Start failed'),
    DiagnosticEvent.vpnStopped => (vpnGroup, zh ? '已断开' : 'Disconnected'),
    DiagnosticEvent.vpnUnexpectedRestart => (
      vpnGroup,
      zh
          ? '确认停止后又运行（同一代理进程内未观察到新启动请求，跨进程无法判断）'
          : 'Running again after a confirmed stop (no new start request observed in the same VPN process, unknown across processes)',
    ),
    DiagnosticEvent.vpnStopFailed => (
      vpnGroup,
      zh ? '最终清理未确认' : 'Final cleanup unconfirmed',
    ),
    DiagnosticEvent.vpnRevokePending => (
      vpnGroup,
      zh
          ? '已停止，撤销恢复权限待确认'
          : 'Stopped, removal of recovery permission unconfirmed',
    ),
    DiagnosticEvent.vpnRevoked => (
      vpnGroup,
      zh ? '系统撤权' : 'Permission revoked',
    ),
    DiagnosticEvent.vpnPermissionDenied => (
      vpnGroup,
      zh ? '授权未通过' : 'Permission denied',
    ),
    DiagnosticEvent.coreNotReady => (
      vpnGroup,
      zh ? '调用前内核未就绪' : 'Core unavailable before call',
    ),
    DiagnosticEvent.coreListenerFailed => (
      vpnGroup,
      zh ? '监听失败尝试（含重试）' : 'Failed listener attempts, including retries',
    ),
    DiagnosticEvent.vpnRecovered => (recoveryGroup, zh ? '恢复成功' : 'Recovered'),
    DiagnosticEvent.vpnRecoveryFailed => (
      recoveryGroup,
      zh ? '恢复失败' : 'Recovery failed',
    ),
    DiagnosticEvent.vpnRecoveryRetry => (
      recoveryGroup,
      zh ? '恢复尝试未成功' : 'Unsuccessful recovery attempt',
    ),
    DiagnosticEvent.smartPaused => (networkGroup, zh ? '自动暂停' : 'Paused'),
    DiagnosticEvent.smartResumed => (networkGroup, zh ? '恢复运行' : 'Resumed'),
    DiagnosticEvent.smartTransitionFailed => (
      networkGroup,
      zh ? '暂停或恢复失败' : 'Pause or resume failed',
    ),
    DiagnosticEvent.handoverCleaned => (
      networkGroup,
      zh ? '切网清理完成' : 'Handover cleanup completed',
    ),
    DiagnosticEvent.handoverFailed => (
      networkGroup,
      zh ? '切网清理失败' : 'Handover cleanup failed',
    ),
    DiagnosticEvent.providerReady => (
      nodesGroup,
      zh ? '来源已就绪' : 'Provider ready',
    ),
    DiagnosticEvent.providerFailed => (
      nodesGroup,
      zh ? '来源准备失败' : 'Provider failed',
    ),
    DiagnosticEvent.providerTimeout => (
      nodesGroup,
      zh ? '来源准备超时' : 'Provider timed out',
    ),
    DiagnosticEvent.providerUnavailable => (
      nodesGroup,
      zh ? '来源准备时内核不可用' : 'Core unavailable for provider',
    ),
    DiagnosticEvent.providerCancelled => (
      nodesGroup,
      zh ? '来源准备取消' : 'Provider check cancelled',
    ),
    DiagnosticEvent.selectionApplied => (
      nodesGroup,
      zh ? '选择已生效' : 'Selection applied',
    ),
    DiagnosticEvent.selectionFailed => (
      nodesGroup,
      zh ? '选择失败' : 'Selection failed',
    ),
    DiagnosticEvent.selectionUnconfirmed => (
      nodesGroup,
      zh ? '选择结果未确认' : 'Selection unconfirmed',
    ),
    DiagnosticEvent.profileUpdated => (
      profilesGroup,
      zh ? '订阅已保存' : 'Profile saved',
    ),
    DiagnosticEvent.profileFailed => (
      profilesGroup,
      zh ? '订阅更新失败' : 'Profile update failed',
    ),
    DiagnosticEvent.profileCancelled => (
      profilesGroup,
      zh ? '订阅更新取消' : 'Profile update cancelled',
    ),
    DiagnosticEvent.configApplied => (
      profilesGroup,
      zh ? '配置已生效' : 'Configuration applied',
    ),
    DiagnosticEvent.configFailed => (
      profilesGroup,
      zh ? '配置应用失败' : 'Configuration failed',
    ),
    DiagnosticEvent.configFallback => (
      profilesGroup,
      zh ? '已回退至旧配置' : 'Reverted to prior configuration',
    ),
    DiagnosticEvent.configDegraded => (
      profilesGroup,
      zh ? '已启用降级配置' : 'Degraded configuration applied',
    ),
    DiagnosticEvent.backupCreated => (
      backupGroup,
      zh ? '已生成备份包' : 'Archive prepared',
    ),
    DiagnosticEvent.backupFailed => (
      backupGroup,
      zh ? '生成备份失败' : 'Archive failed',
    ),
    DiagnosticEvent.restoreSuccess => (backupGroup, zh ? '恢复完成' : 'Restored'),
    DiagnosticEvent.restorePartial => (
      backupGroup,
      zh ? '已恢复但未激活' : 'Restored but inactive',
    ),
    DiagnosticEvent.restoreFailed => (
      backupGroup,
      zh ? '恢复失败' : 'Restore failed',
    ),
    DiagnosticEvent.resourceSuccess => (
      activityGroup,
      zh ? '资源更新成功' : 'Resource updated',
    ),
    DiagnosticEvent.resourceFailed => (
      activityGroup,
      zh ? '资源更新失败' : 'Resource failed',
    ),
    DiagnosticEvent.probeFinished => (
      activityGroup,
      zh ? '有效检测已保存' : 'Valid samples saved',
    ),
    DiagnosticEvent.probeFailed => (
      activityGroup,
      zh ? '检测未完成' : 'Check unsuccessful',
    ),
    DiagnosticEvent.probeCancelled => (
      activityGroup,
      zh ? '检测取消' : 'Check cancelled',
    ),
    DiagnosticEvent.mainStarted => (processGroup, zh ? '主程序启动' : 'App started'),
    DiagnosticEvent.remoteStarted => (
      processGroup,
      zh ? '代理进程启动' : 'Service process started',
    ),
    DiagnosticEvent.exitCrash => (processGroup, zh ? '崩溃' : 'Crash'),
    DiagnosticEvent.exitAnr => (processGroup, zh ? '无响应' : 'Not responding'),
    DiagnosticEvent.mainMemory => (
      processGroup,
      zh ? '主程序内存采样' : 'App PSS samples',
    ),
    DiagnosticEvent.remoteMemory => (
      processGroup,
      zh ? '代理进程内存采样' : 'Service PSS samples',
    ),
    DiagnosticEvent.vpnRecoveryCancelledByStop => (
      recoveryGroup,
      zh ? '停止时请求取消恢复' : 'Recovery cancellation requested on stop',
    ),
    DiagnosticEvent.operationInterrupted => (
      processGroup,
      zh ? '重启时发现操作未结束' : 'Unfinished at restart',
    ),
    DiagnosticEvent.operationPending => (
      processGroup,
      zh ? '等待超过 60 秒，结果未确认' : 'Pending for over 60 seconds',
    ),
    DiagnosticEvent.exitLowMemory => (
      processGroup,
      zh ? '内存不足被系统回收' : 'Reclaimed for low memory',
    ),
    DiagnosticEvent.exitRequested => (
      processGroup,
      zh ? '按请求退出' : 'Requested exit',
    ),
    DiagnosticEvent.exitUnknown => (
      processGroup,
      zh ? '退出原因未知' : 'Unknown exit',
    ),
  };
}
