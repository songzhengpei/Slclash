import 'package:fl_clash/enum/enum.dart';

import 'agent_data_source.dart';
import 'agent_diagnostics.dart';
import 'agent_redaction.dart';
import 'mcp_log_buffer.dart';
import 'mcp_protocol.dart';

const _hours = {
  'type': 'integer',
  'enum': [24, 168],
  'default': 24,
};
const _secrets = {
  'type': 'boolean',
  'default': false,
  'description':
      'Explicitly reveal credentials in the requested configuration.',
};
const _text = {'type': 'string', 'description': 'Case-insensitive substring'};
JsonMap _limit(int count) => {
  'type': 'integer',
  'minimum': 0,
  'default': count,
};

class AgentReadonlyTools {
  AgentReadonlyTools(this.source, this.logs);

  final AgentDataSource source;
  final McpLogBuffer logs;

  List<McpTool> get tools => [
    McpTool(
      'run_full_checkup',
      'Inspect session, configuration, health, pause decisions and runtime. Network probes are opt-in.',
      {
        'hours': _hours,
        'probeNetwork': const {'type': 'boolean', 'default': false},
        'smartPauseLimit': _limit(10),
        'includeSecrets': _secrets,
      },
      _full,
      openWorld: true,
    ),
    McpTool(
      'get_health_checkup',
      'Read the V4 diagnostics report with coverage and interpretation rules.',
      const {
        'hours': _hours,
        'zh': {'type': 'boolean', 'default': true},
      },
      _health,
    ),
    McpTool(
      'get_effective_config',
      'Inspect effective settings, constraints and rule order.',
      {
        'section': const {
          'type': 'string',
          'enum': configSections,
          'default': 'overview',
        },
        'ruleQuery': _text,
        'ruleLimit': _limit(100),
        'includeSecrets': _secrets,
      },
      _config,
    ),
    McpTool(
      'get_connections',
      'Filter active connections by destination, rule, chain or process.',
      {'query': _text, 'rule': _text, 'process': _text, 'limit': _limit(50)},
      _connections,
    ),
    McpTool(
      'get_logs',
      'Read recent core logs newest first, with optional minimum severity.',
      {
        'level': {
          'type': 'string',
          'enum': LogLevel.values.map((e) => e.name).toList(),
        },
        'query': _text,
        'limit': _limit(100),
      },
      _logs,
    ),
    McpTool(
      'get_providers_and_resources',
      'Inspect external providers, rule sources and Geo update history without refreshing.',
      const {},
      _providers,
    ),
  ];

  Future<JsonMap> _health(JsonMap args) => buildHealthCheckupPayload(
    hours: args['hours'],
    zh: args['zh'] ?? true,
    available: source.diagnosticsAvailable,
    read: source.readDiagnostics,
  );

  Future<JsonMap> _config(JsonMap args) async {
    final config = await source.effectiveConfig();
    if (config == null) {
      return {
        'available': false,
        'reason': source.profile == null
            ? 'no_active_profile'
            : 'config_unavailable',
      };
    }
    return projectEffectiveConfig(
      config,
      section: args['section'],
      ruleQuery: args['ruleQuery'],
      ruleLimit: args['ruleLimit'],
      includeSecrets: args['includeSecrets'],
    );
  }

  Future<JsonMap> _audit(bool secrets) async {
    final profile = source.profile;
    if (profile == null) {
      return {
        'profile': null,
        'available': false,
        'reason': 'no_active_profile',
      };
    }
    final config = await source.effectiveConfig();
    if (profile != source.profile) {
      return {'available': false, 'reason': 'profile_changed'};
    }
    return {
      'profile': {'id': profile.id, 'name': profile.name, 'type': profile.type},
      'available': config != null,
      if (config == null) 'reason': 'config_unavailable',
      if (config != null) ...{
        ...auditEffectiveConfig(config),
        'overview': projectEffectiveConfig(config, includeSecrets: secrets),
      },
    };
  }

  Future<JsonMap> _pause(int limit) async {
    final snapshot = await source.smartPause();
    if (snapshot == null) {
      return {'available': false, 'reason': 'service_unavailable'};
    }
    return {
      ...snapshot,
      'entries': (snapshot['entries'] as List).reversed.take(limit).toList(),
    };
  }

  Future<JsonMap> _summary(JsonMap args) async {
    final health = await _health(args);
    return {
      for (final key in [
        'status',
        'message',
        'hours',
        'coverage',
        'attentionSections',
        if (health['status'] == 'ok') 'interpretationRules',
      ])
        if (health.containsKey(key)) key: health[key],
    };
  }

  // A missing core or profile must not discard the other evidence.
  Future<JsonMap> _part(Future<JsonMap> Function() read) async {
    try {
      final part = await read();
      if (part['available'] == false && part['reason'] == null) {
        return {...part, 'reason': 'service_unavailable'};
      }
      return part;
    } catch (_) {
      return {'available': false, 'reason': 'read_failed'};
    }
  }

  Future<JsonMap> _full(JsonMap args) async {
    final secrets = args['includeSecrets'] as bool;
    final parts = {
      'session': _part(source.session),
      'configAudit': _part(() => _audit(secrets)),
      'healthCheckup': _part(() => _summary(args)),
      'smartPause': _part(() => _pause(args['smartPauseLimit'])),
      'runtime': _part(source.runtime),
      if (args['probeNetwork']) 'networkProbe': _part(source.probeNetwork),
    };
    final values = await Future.wait(parts.values);
    return {
      'secretsIncluded': secrets,
      ...Map.fromIterables(parts.keys, values),
    };
  }

  Future<JsonMap> _connections(JsonMap args) async {
    final items = await source.connections();
    bool matches(String key, String value) =>
        args[key] == null ||
        value.toLowerCase().contains((args[key] as String).toLowerCase());
    final filtered = items.where(
      (item) =>
          matches('rule', '${item.rule} ${item.rulePayload}') &&
          matches(
            'process',
            '${item.metadata.process} ${item.metadata.processPath}',
          ) &&
          (args['query'] == null ||
              matches(
                'query',
                [
                  item.id,
                  item.rule,
                  item.rulePayload,
                  ...item.chains,
                  ...item.metadata.toJson().values,
                ].join(' '),
              )),
    );
    return {
      'total': items.length,
      'connections': [
        for (final item in filtered.take(args['limit'])) item.toJson(),
      ],
    };
  }

  Future<JsonMap> _logs(JsonMap args) async => {
    'bufferCapacity': logs.capacity,
    'bufferedCount': logs.bufferedCount,
    'capturing': logs.capturing,
    'logs': [
      for (final log in logs.query(
        level: args['level'],
        text: args['query'],
        limit: args['limit'],
      ))
        {
          'level': log.logLevel.name,
          'payload': log.payload,
          'dateTime': log.dateTime,
        },
    ],
  };

  Future<JsonMap> _providers(JsonMap args) async {
    final (external, rules, resources) = await (
      _part(
        () async => {
          'providers': [for (final p in await source.providers()) p.toJson()],
        },
      ),
      _part(() async {
        final config = await source.effectiveConfig();
        final providers = config?.resolved['rule-providers'] as Map?;
        return {
          'rule-providers': {
            if (providers != null)
              for (final p in providers.entries)
                if (p.value is Map)
                  p.key: {
                    for (final key in [
                      'type',
                      'behavior',
                      'format',
                      'interval',
                      'path',
                      'url',
                      'header',
                    ])
                      if (p.value.containsKey(key))
                        key: redactConfigValue(key, p.value[key]),
                  },
          },
        };
      }),
      _part(source.resources),
    ).wait;
    return {
      'providers': external['providers'],
      'rule-providers': rules['rule-providers'],
      'resourceUpdatePlan': resources,
    };
  }
}
