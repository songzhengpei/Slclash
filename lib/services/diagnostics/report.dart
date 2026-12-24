import 'dart:math';

import 'beta_diagnostics.dart';

part 'report_labels.dart';

// Count outcomes, source-specific details and recovery attempts separately.
// A timestamp alone does not establish a causal link across events.
class DiagnosticReport {
  DiagnosticReport(
    DiagnosticSnapshot snapshot, {
    required this.hours,
    required bool zh,
    DiagnosticBuild source = DiagnosticBuild.current,
  }) {
    fileName = 'SlClash-${source.label}-${snapshot.build}-${hours}h.txt';
    final now = snapshot.nowMs;
    const hour = Duration.millisecondsPerHour;
    final window = ((now + hour - 1) ~/ hour - hours) * hour;
    final start = max(window, snapshot.sinceMs);
    windowStartMs = start;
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
      final details = [
        for (final op in DiagnosticOperation.values)
          if (stat.tasks[op] case final task?)
            '${_taskName(op, zh)} × ${task.count}'
                '${_wait(task.maxMs, zh)}',
      ];
      final countLabel = _isStreak(event)
          ? zh
                ? '最长 ${stat.count} 次'
                : 'longest ${stat.count}'
          : '× ${stat.count}$denominator';
      (groups[group] ??= []).add(
        '$label $countLabel\n$span'
        '${duration == null
            ? ''
            : zh
            ? ' · 最长 $duration'
            : ' · max $duration'}'
        '${stat.peak < 0
            ? ''
            : zh
            ? ' · 样本峰值 $memory'
            : ' · sample peak $memory'}'
        '${details.isEmpty ? '' : '\n${details.join(' · ')}'}',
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
    final remote = stats[DiagnosticEvent.remoteConfirmed];
    remoteLastConfirmedMs = remote?.last;
    heading = [
      'SlClash ${source.label} $version (${snapshot.build})',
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
        if (snapshot.exitHistoryAvailable)
          zh
              ? '系统退出历史仅查询最近最多 64 条，可能不完整。'
              : 'System exit history is limited to the 64 most recent entries and may be incomplete.',
        if (remote == null)
          zh
              ? '时段内未见代理进程确认，无法判断其记录覆盖。'
              : 'No VPN recorder confirmation in this window. Coverage unknown.'
        else
          zh
              ? '代理进程最近确认记录于 ${time(remote.last)}，不代表当前仍在运行。'
              : 'VPN recording last confirmed at ${time(remote.last)}. Current status unknown.',
        if (snapshot.unconfirmed > 0)
          zh
              ? '本次主程序有 ${snapshot.unconfirmed} 条记录回执未确认，可能已写入。'
              : '${snapshot.unconfirmed} app messages not acknowledged this run. They may have been recorded.',
        if (snapshot.lost > 0)
          zh
              ? '已知记录缺口 ${snapshot.lost} 条。'
              : '${snapshot.lost} missing records reported.',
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
        ? '斜线后为同类已确认结果总数，不计取消、重试与未知结果。原因分项已包含在对应总数内。按整小时汇总，计数不能证明全程联网。仅保留近 7 天，无法与上周直接比较。'
        : 'Denominators count confirmed outcomes of the same kind, excluding cancellations, retries and unknowns. Do not add cause breakdowns to totals. Counts do not prove uptime. Seven days cannot establish a weekly trend.';
    if (stats.keys.any(_isStreak) ||
        stats.containsKey(DiagnosticEvent.profileRecovered) ||
        stats.containsKey(DiagnosticEvent.providerRecovered)) {
      note += zh
          ? ' 连续失败仅统计来源可确认且无重叠的同一系列。恢复耗时从首个失败到成功，按结束时段计入，可能跨越时段起点。'
          : ' Failure runs require the same known source without overlap. Recovery is timed from the first failure and counted when it ends, possibly across the window boundary.';
    }
    if (stats.keys.any(
      const {
        DiagnosticEvent.coreTransportUnknown,
        DiagnosticEvent.coreParseFailed,
        DiagnosticEvent.coreRejected,
        DiagnosticEvent.appFrameworkError,
      }.contains,
    )) {
      note += zh
          ? ' 内核回执异常与框架异常按类别合并，同类 10 秒内只记首次。'
          : 'Core reply and framework incidents are counted at most once per category per 10 seconds.';
    }
    attention = zh ? '需要关注' : 'Review';
  }

  final int hours;
  late final int windowStartMs;
  late final int? remoteLastConfirmedMs;
  late final String fileName;
  late final String heading;
  late String note;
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
    [DiagnosticEvent.providerRefreshed, DiagnosticEvent.providerRefreshFailed],
    [DiagnosticEvent.providerImported, DiagnosticEvent.providerImportFailed],
    [
      DiagnosticEvent.settingsApplied,
      DiagnosticEvent.settingsRejected,
      DiagnosticEvent.settingsRolledBack,
      DiagnosticEvent.settingsRollbackFailed,
    ],
    [DiagnosticEvent.backupSaved, DiagnosticEvent.backupSaveFailed],
    [DiagnosticEvent.backupUploaded, DiagnosticEvent.backupUploadFailed],
    [DiagnosticEvent.restoreRead, DiagnosticEvent.restoreReadFailed],
    [DiagnosticEvent.restoreDownloaded, DiagnosticEvent.restoreDownloadFailed],
    [DiagnosticEvent.profileApplied, DiagnosticEvent.profileApplyFailed],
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

bool _isStreak(DiagnosticEvent event) =>
    event == DiagnosticEvent.providerStreak ||
    event == DiagnosticEvent.profileStreak;

String _wait(int ms, bool zh) {
  final duration = _duration(ms);
  if (duration == null) return '';
  return zh ? '（最长等待 $duration）' : ' (max wait $duration)';
}

class _Stats {
  _Stats(this.first);
  int first;
  int last = 0;
  int count = 0;
  int longest = -1;
  int peak = -1;

  final tasks = <DiagnosticOperation, DiagnosticTask>{};
  void add(DiagnosticRow row) {
    count = _isStreak(row.event) ? max(count, row.count) : count + row.count;
    for (final entry in row.tasks.entries) {
      final prior = tasks[entry.key];
      tasks[entry.key] = (
        count: (prior?.count ?? 0) + entry.value.count,
        maxMs: max(prior?.maxMs ?? -1, entry.value.maxMs),
      );
    }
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
  DiagnosticEvent.smartOverrideLost,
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
  DiagnosticEvent.providerRefreshFailed,
  DiagnosticEvent.providerImportFailed,
  DiagnosticEvent.providerRefreshUnknown,
  DiagnosticEvent.providerImportUnknown,
  DiagnosticEvent.selectionMirrorFailed,
  DiagnosticEvent.profileDownloadFailed,
  DiagnosticEvent.profileValidationFailed,
  DiagnosticEvent.profileWriteFailed,
  DiagnosticEvent.profileApplyFailed,
  DiagnosticEvent.settingsRejected,
  DiagnosticEvent.settingsRolledBack,
  DiagnosticEvent.settingsRollbackFailed,
  DiagnosticEvent.preferenceRestoreFailed,
  DiagnosticEvent.backupSaveFailed,
  DiagnosticEvent.backupSaveUnknown,
  DiagnosticEvent.backupUploadFailed,
  DiagnosticEvent.restoreReadFailed,
  DiagnosticEvent.restoreDownloadFailed,
  DiagnosticEvent.resourceUnconfirmed,
  DiagnosticEvent.probePreparationFailed,
  DiagnosticEvent.probeNoSamples,
  DiagnosticEvent.probeNonePassed,
  DiagnosticEvent.probeCacheReadFailed,
  DiagnosticEvent.probeCacheWriteFailed,
  DiagnosticEvent.coreTransportUnknown,
  DiagnosticEvent.coreRejected,
  DiagnosticEvent.coreParseFailed,
  DiagnosticEvent.coreConnectFailed,
  DiagnosticEvent.coreInitFailed,
  DiagnosticEvent.appFrameworkError,
  DiagnosticEvent.appInitFailed,
  DiagnosticEvent.appPreferenceCorrupt,
  DiagnosticEvent.vpnServiceLost,
  DiagnosticEvent.vpnStateMismatch,
  DiagnosticEvent.vpnStartRejected,
  DiagnosticEvent.vpnCommandUnknown,
  DiagnosticEvent.recoveryProtectionLost,
  DiagnosticEvent.smartRetryExhausted,
  DiagnosticEvent.manualResumeSaveFailed,
  DiagnosticEvent.providerAutoFailed,
  DiagnosticEvent.remoteExitCrash,
  DiagnosticEvent.remoteExitAnr,
  DiagnosticEvent.remoteExitUnknown,
  DiagnosticEvent.remoteCoverageGap,
  DiagnosticEvent.diagnosticWriteFailed,
};
