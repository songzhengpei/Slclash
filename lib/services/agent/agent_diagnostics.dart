import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:fl_clash/services/diagnostics/report.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';

List<String> interpretationRules(bool zh) => zh
    ? const [
        '斜线后为同类已确认结果的分母，取消、重试和未知结果不计入。',
        '不同阶段、重试和结果可能来自同一操作，不可相加作为故障次数。',
        '无样本或覆盖未确认时，无法判断正常或异常。最近确认不代表当前仍在运行。',
        '切网清理完成不等于已联网，计数不能证明全天联网率。',
        '等待和中断不能断定失败，内存峰值分档不能证明泄漏。',
      ]
    : const [
        'Denominators after / count confirmed outcomes only, excluding retries, cancellations and unknowns.',
        'Do not add stages, retries and outcomes as separate failures.',
        'Missing samples or unconfirmed coverage leave health unknown. Last confirmation does not establish current state.',
        'Network cleanup does not prove connectivity or uptime.',
        'Waiting and interruptions do not prove failure. Sample peaks do not prove leaks.',
      ];

Future<Map<String, dynamic>> buildHealthCheckupPayload({
  int hours = 24,
  bool zh = true,
  bool? available,
  Future<DiagnosticSnapshot> Function() read = BetaDiagnostics.read,
}) async {
  if (hours != 24 && hours != 168) throw ArgumentError.value(hours);
  final supported = available ?? BetaDiagnostics.available;
  DiagnosticSnapshot? snapshot;
  if (supported) {
    try {
      snapshot = await read();
    } catch (_) {
      // A failed bridge read gives no evidence about recording consent.
    }
  }
  final enabled = snapshot?.enabled == true;
  final report = enabled
      ? DiagnosticReport(snapshot!, hours: hours, zh: zh)
      : null;
  final sections = [
    for (final section in report?.sections ?? const <DiagnosticSection>[])
      {
        'title': section.title,
        'attention': section.attention,
        'lines': section.lines,
      },
  ];
  final attention = sections.where((s) => s['attention'] == true).toList();
  return {
    'available': supported,
    'enabled': snapshot?.enabled ?? (supported ? null : false),
    'status': snapshot == null
        ? 'unavailable'
        : enabled
        ? 'ok'
        : 'disabled',
    if (!enabled)
      'message': !supported
          ? (zh ? '当前构建不支持运行体检。' : 'Diagnostics unavailable in this build.')
          : snapshot == null
          ? (zh ? '无法读取体检快照。' : 'Snapshot unavailable.')
          : (zh ? '本地运行记录已关闭。' : 'Recording disabled.'),
    'build': snapshot?.build,
    'version': snapshot?.version,
    'hours': hours,
    'window': {'startMs': report?.windowStartMs, 'endMs': snapshot?.nowMs},
    'coverage': {
      'lost': snapshot?.lost,
      'unconfirmed': snapshot?.unconfirmed,
      'remoteLastConfirmedMs': report?.remoteLastConfirmedMs,
      'exitHistoryAvailable': snapshot?.exitHistoryAvailable,
      'hasSamples': sections.isNotEmpty,
    },
    'attentionCount': attention.length,
    'attentionSections': attention,
    'sections': sections,
    if (report != null) ...{'heading': report.heading, 'note': report.note},
    'interpretationRules': interpretationRules(zh),
  };
}

Map<String, dynamic> auditEffectiveConfig(EffectiveConfig config) {
  final dns = config.field<dynamic>(['dns', 'ipv6']);
  final servers = config.field<dynamic>(['dns', 'nameserver']);
  final controller = config.field<dynamic>(['external-controller']);
  final mixed = config.field<dynamic>(['mixed-port']);
  final suppressed =
      config.resolved['ipv6'] == false &&
      dns.configuredValue == true &&
      dns.value == false;
  final blocked = controller.constraint != null && controller.value == '';
  final automatic = mixed.configuredValue == 0 && mixed.value != 0;
  final appended =
      servers.value is List &&
      servers.value.contains('system://') &&
      (servers.configuredValue is! List ||
          !servers.configuredValue.contains('system://'));
  return {
    'isMinimalNoRules': config.isMinimalNoRules,
    'dnsIpv6Suppressed': suppressed,
    'controllerBlocked': blocked,
    'mixedPortAutomatic': automatic,
    'mixedPort': mixed.value,
    'systemDnsAppended': appended,
    'overrideCounts': {
      'global': config.overrideCount(FieldSource.globalOverride),
      'profile': config.overrideCount(FieldSource.profileOverride),
    },
    'warnings': [
      if (config.isMinimalNoRules) '规则模式下没有规则',
      if (suppressed) 'ipv6=false 压制 dns.ipv6',
      if (blocked) '非本机 external-controller 已被拦截',
      if (automatic) 'mixed-port 自动选择 ${mixed.value}',
      if (appended) '已追加 system://',
    ],
  };
}
