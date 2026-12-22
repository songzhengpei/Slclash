import 'dart:io';

import 'package:fl_clash/models/models.dart';

import 'agent_data_source.dart';
import 'agent_redaction.dart';
import 'agent_trace_probe.dart';
import 'mcp_log_buffer.dart';
import 'mcp_protocol.dart';

class _Target {
  _Target(this.raw) {
    final value = raw.trim();
    final url = value.contains('://');
    final parsed = url ? Uri.tryParse(value) : null;
    host = (parsed?.host ?? value).toLowerCase().replaceFirst(
      RegExp(r'\.$'),
      '',
    );
    address = InternetAddress.tryParse(host);
    // A reverse-DNS package name is ambiguous. An explicit URL always wins.
    kind = url
        ? 'url'
        : address != null
        ? 'ip'
        : RegExp(
            r'^(com|org|net|io|cn|android|dev|app)\.[a-z][\w]*(\.[a-z][\w]*)+$',
          ).hasMatch(host)
        ? 'package'
        : 'domain';
    if (kind == 'package' ||
        !publicTraceHost(host) ||
        RegExp(r'[\s\\\x00-\x1f]').hasMatch(value)) {
      return;
    }
    if (url) {
      if (parsed == null ||
          !const {'http', 'https'}.contains(parsed.scheme) ||
          parsed.userInfo.isNotEmpty ||
          parsed.authority.contains('@') ||
          value.split('://')[1].split(RegExp(r'[/#?]')).first.contains('@') ||
          parsed.port <= 0 ||
          parsed.port > 65535) {
        return;
      }
      probeUri = parsed.removeFragment();
    } else {
      probeUri = Uri(scheme: 'https', host: host, path: '/');
    }
  }
  final String raw;
  late final String host, kind;
  late final InternetAddress? address;
  Uri? probeUri;

  bool related(String field) => field.toLowerCase().contains(host);

  bool pattern(String pattern) {
    final p = pattern.trim().toLowerCase();
    if (p.isEmpty) return false;
    if (p.startsWith('+.') || p.startsWith('.')) {
      final suffix = p.substring(p.indexOf('.') + 1);
      return host == suffix || host.endsWith('.$suffix');
    }
    if (p.contains('*')) {
      final labels = p.split('.');
      final domain = host.split('.');
      if (p == '*') return true;
      if (labels.length != domain.length) return false;
      for (var i = 0; i < labels.length; i++) {
        if (labels[i] != '*' && labels[i] != domain[i]) return false;
      }
      return true;
    }
    return p == host || host.endsWith('.$p') || related(p);
  }

  bool matches(TrackerInfo item) {
    final m = item.metadata;
    return [
      m.host,
      m.destinationIP,
      m.remoteDestination,
      m.process,
      m.processPath,
      item.rulePayload,
    ].any(related);
  }

  JsonMap evidence(JsonMap config) {
    final rules = config['rules'] as List? ?? const [];
    final hits = <JsonMap>[];
    JsonMap? fallback;
    for (var i = 0; i < rules.length; i++) {
      final line = rules[i];
      if (line is! String) continue;
      final parts = line.toLowerCase().split(',').map((s) => s.trim()).toList();
      if (parts.length < 2) continue;
      final entry = {'index': i + 1, 'rule': line};
      final value = parts[1];
      if (parts.first == 'match') {
        fallback = entry;
        continue;
      }
      if (value.isEmpty) continue;
      final match = switch (parts.first) {
        'domain' || 'process-name' => value == host,
        'domain-suffix' => host == value || host.endsWith('.$value'),
        'domain-keyword' => host.contains(value),
        'ip-cidr' ||
        'ip-cidr6' => address != null && matchesTraceCidr(address!, value),
        _ => related(line),
      };
      if (match) hits.add(entry);
    }
    Map section(dynamic data) => data is Map ? data : const {};
    JsonMap mapping(dynamic data) => {
      for (final e in section(data).entries)
        if (e.key is String && pattern(e.key))
          e.key: redactConfigValue(e.key, e.value),
    };
    List<String> entries(dynamic data) =>
        data is List ? data.whereType<String>().where(pattern).toList() : [];
    final dns = section(config['dns']);
    final sniffer = section(config['sniffer']);
    return {
      'rules': hits,
      'fallback': fallback,
      'dns': {
        'nameserver-policy': mapping(dns['nameserver-policy']),
        'fake-ip-filter': entries(dns['fake-ip-filter']),
      },
      'hosts': mapping(config['hosts']),
      'sniffer': {
        'force-domain': entries(sniffer['force-domain']),
        'skip-domain': entries(sniffer['skip-domain']),
      },
    };
  }
}

McpTool traceTargetTool(AgentDataSource source, McpLogBuffer logs) {
  const limit = {'type': 'integer', 'minimum': 0, 'default': 20};
  return McpTool(
    'trace_target',
    'Correlate static rules, DNS, sniffer, connections and logs for one target. A single public HTTP GET requires activeProbe.',
    const {
      'target': {'type': 'string', 'minLength': 1},
      'activeProbe': {'type': 'boolean', 'default': false},
      'connectionLimit': limit,
      'logLimit': limit,
    },
    (args) async {
      final target = _Target(args['target']);
      if (target.host.isEmpty) {
        throw const McpToolFailure('Missing target host');
      }
      final probe = args['activeProbe'] as bool;
      if (probe && target.probeUri == null) {
        throw const McpToolFailure(
          'Only public IPs, domains and HTTP(S) URLs without credentials can be probed',
        );
      }
      final config = await source.effectiveConfig();
      final result = probe ? await source.traceProbe(target.probeUri!) : null;
      List<TrackerInfo>? items;
      try {
        items = await source.connections();
      } catch (_) {
        // A stopped core need not prevent static diagnostics.
      }
      final raw = target.raw.toLowerCase();
      return {
        'target': {'raw': target.raw, 'host': target.host, 'kind': target.kind},
        'staticMatchNote':
            '静态分析仅检查直接规则与 MATCH 兜底，不展开 RULE-SET、GEOSITE 或 GEOIP。'
            '真实命中以 activeProbe: true 的探测结果或实时连接、日志为准。',
        'config': config == null
            ? {'available': false}
            : target.evidence(config.resolved),
        'connections': [
          for (final item
              in (items ?? <TrackerInfo>[])
                  .where(target.matches)
                  .take(args['connectionLimit']))
            item.toJson(),
        ],
        if (items == null) 'connectionError': 'Connections unavailable',
        'logs': [
          for (final log
              in logs
                  .query(limit: logs.capacity)
                  .where(
                    (log) =>
                        target.related(log.payload) ||
                        log.payload.toLowerCase().contains(raw),
                  )
                  .take(args['logLimit']))
            {
              'level': log.logLevel.name,
              'payload': log.payload,
              'dateTime': log.dateTime,
            },
        ],
        if (probe) 'probe': result,
      };
    },
    required: const ['target'],
    openWorld: true,
  );
}
