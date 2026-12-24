import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/media_check_data.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/agent/agent_data_source.dart';
import 'package:fl_clash/services/agent/agent_runtime_source.dart';
import 'package:fl_clash/services/agent/mcp_protocol.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/services/resources/resource_update_plan.dart';

const credentialKeys = [
  'password',
  'uuid',
  'private-key',
  'psk',
  'age-secret-key',
  'primary-key',
  'key',
  'seed',
  'tls-auth',
  'tls-crypt',
  'tls-crypt-v2',
  'header-protection-key',
  'userkey',
  'identity-secret',
  'network-secret',
  'local-private-key',
  'local-public-key',
  'token',
  'auth-str',
  'auth',
  'obfs-password',
  'short-id',
  'public-key',
  'username',
];

EffectiveConfig configFixture({bool empty = false}) {
  const provider = {
    'type': 'http',
    'url':
        'https://privateUser:privatePass@feed.test/list?token=privateToken&lang=en&API_KEY=privateKey',
    'header': {
      'aUthorization': ['privateAuth'],
      'Cookie': 'privateCookie',
      'Accept': 'text/plain',
    },
  };
  return synthesizeEffectiveConfig(
    scopeKey: '1:test',
    appendSystemDns: true,
    overrides: ConfigOverrides(
      global: {'ipv6': false},
      profiles: {
        '1:test': ProfileOverrideEntry(fields: {'dns.ipv6': true}),
      },
    ),
    source: {
      'mode': 'rule',
      'mixed-port': 0,
      'external-controller': '0.0.0.0:9090',
      'secret': 'privateSecret',
      'authentication': ['alice:privatePassword', 'privateMalformed'],
      'dns': {
        'enable': true,
        'nameserver': ['1.1.1.1'],
      },
      'sniffer': {'enable': true},
      'rules': empty
          ? <String>[]
          : [
              'DOMAIN,example.org,DIRECT',
              'DOMAIN,example.net,DIRECT',
              'MATCH,Auto',
            ],
      'proxy-groups': [
        {
          'name': 'Auto',
          'type': 'select',
          'proxies': ['Node'],
        },
      ],
      'proxies': [
        {
          'name': 'Node',
          'server': 'proxy.test',
          'port': 443,
          'type': 'vless',
          'tls': true,
          for (final key in credentialKeys) key: 'private-$key',
          'reality-opts': {'short-id': 'privateNested'},
        },
      ],
      'proxy-providers': {'nodes': provider},
      'rule-providers': {'ads': provider},
    },
  );
}

class FakeAgentDataSource implements AgentDataSource {
  final traceRequests = <Uri>[];

  @override
  Future<JsonMap> traceProbe(Uri uri) async {
    traceRequests.add(uri);
    return {
      'viaProxy': true,
      'statusCode': 204,
      'headerMs': 13,
      'rule': 'Domain',
      'rulePayload': uri.host,
      'chains': ['Node', 'Auto'],
      'destinationIP': '1.1.1.1',
    };
  }

  EffectiveConfig? config = configFixture();
  @override
  bool diagnosticsAvailable = true;
  bool enabled = true;
  bool failRead = false;
  int reads = 0;
  int probes = 0;
  Completer<void>? barrier;
  final started = <String>{};

  final controls = <JsonMap>[];
  final selected = <(String, String)>[];
  final checks = <(String, String)>[];
  final measurements = <(String, String)>[];
  final names = ['Provider HK', 'A', 'B', for (var i = 0; i < 32; i++) 'N$i'];
  final delays = {'A': 120, 'Provider HK': 20, 'B': -1};
  bool current = true;
  bool confirm = true;
  int inFlight = 0;
  int peak = 0;
  int cacheReads = 0;
  Completer<void>? waitForDelay;

  @override
  Future<AgentProxySnapshot> proxySnapshot({
    required bool includeLeaves,
    required bool includeCache,
  }) async {
    if (includeCache) cacheReads++;
    return AgentProxySnapshot(
      current: () => current,
      testUrl: 'https://test.example/',
      data: ProxiesData(
        proxies: {
          'Asia': {
            'type': 'Selector',
            'now': 'A',
            'all': ['A', 'B', 'Provider HK'],
          },
          'Big': {
            'type': 'Selector',
            'now': 'B',
            'all': ['DIRECT', 'Asia', ...names],
          },
          'Balance': {
            'type': 'LoadBalance',
            'all': ['A', 'B'],
          },
        },
        all: const ['Asia', 'Big', 'Balance'],
      ),
      leaves: [
        if (includeLeaves)
          for (final name in names) Proxy(name: name, type: 'Vmess'),
      ],
      delays: delays,
      media: {
        if (includeCache)
          'Provider HK': MediaCheckCacheEntry(
            key: '1::Provider HK',
            profileId: 1,
            profileLabel: 'demo',
            proxyName: 'Provider HK',
            samples: const [
              MediaHealthSample(
                checkedAt: 1,
                delay: 36,
                green: true,
                chatGPT: false,
              ),
            ],
            modeTimes: const {'gpt': 1},
            lastResult: MediaCheckResult.fromJson({
              'name': 'Provider HK',
              'chatgpt': {'status': 'clean', 'region': 'HK'},
            }),
          ),
      },
    );
  }

  @override
  Future<JsonMap> controlRuntime(
    String action, {
    Mode? mode,
    LogLevel? logLevel,
    String? connectionId,
  }) async {
    final command = <String, dynamic>{
      'action': action,
      'mode': ?mode?.name,
      'logLevel': ?logLevel?.name,
      'connectionId': ?connectionId,
    };
    controls.add(command);
    return {
      'sessionSnapshot': {'sessionId': 2},
    };
  }

  @override
  Future<int> measureDelay(String url, String name) async {
    measurements.add((url, name));
    inFlight++;
    if (inFlight > peak) peak = inFlight;
    try {
      await waitForDelay?.future;
      await Future<void>.delayed(Duration.zero);
      return delays[name] ?? 200;
    } finally {
      inFlight--;
    }
  }

  @override
  Future<String?> selectProxy(
    String group,
    String proxy,
    bool Function() current,
  ) async {
    if (!current()) throw StateError('stale');
    selected.add((group, proxy));
    return confirm ? proxy : null;
  }

  @override
  Future<List<String>> probeMedia(
    List<String> names,
    String kind,
    bool Function() current,
  ) async {
    final health = kind == 'health';
    checks.addAll(names.map((name) => (kind, name)));
    return [
      for (final name in names)
        jsonEncode({
          'name': name,
          'checked-at': 1000,
          'chatgpt': {
            'status': kind == 'gpt' ? 'clean' : 'skipped',
            'region': 'HK',
          },
          'youtube': {
            'status': kind == 'youtube' ? 'available' : 'skipped',
            'region': 'JP',
          },
          'https': {
            'total': health ? 3 : 0,
            'success': health ? 1 : 0,
            'delay': health ? 70 : -1,
            'values': health ? [70] : [],
          },
        }),
    ];
  }

  @override
  ({int id, String name, String type}) get profile =>
      (id: 1, name: 'demo', type: 'url');

  @override
  Future<EffectiveConfig?> effectiveConfig() async {
    started.add('config');
    await barrier?.future;
    return config;
  }

  @override
  Future<JsonMap> session() async {
    started.add('session');
    await barrier?.future;
    return {
      'vpnState': 'RUNNING',
      'sessionSnapshot': {'sessionId': 2},
      'settingsFence': {
        'vpn': {
          'receipt': {'tunStarted': true},
        },
      },
      'settingsApplyQueue': {'phase': 'idle', 'lastError': null},
      'effectiveMode': 'rule',
    };
  }

  @override
  Future<JsonMap> smartPause() async {
    started.add('pause');
    await barrier?.future;
    return {
      'manualOverride': true,
      'entries': [
        for (var i = 0; i < 12; i++) {'timestamp': i},
      ],
    };
  }

  @override
  Future<JsonMap> runtime() async {
    started.add('runtime');
    await barrier?.future;
    return {
      'dashboardInsights': {'tcp': 5, 'udp': 4, 'memoryBytes': 100},
      'traffic': {'up': 1},
    };
  }

  @override
  Future<JsonMap> probeNetwork() async {
    probes++;
    return {
      'targets': {
        'GitHub': {
          'latencyMs': 10,
          'chains': ['Node'],
        },
      },
    };
  }

  @override
  Future<DiagnosticSnapshot> readDiagnostics() async {
    reads++;
    started.add('health');
    await barrier?.future;
    if (failRead) throw StateError('private');
    const hour = Duration.millisecondsPerHour;
    DiagnosticRow row(DiagnosticEvent event, int count) => DiagnosticRow(
      event: event,
      hourMs: 100 * hour,
      count: count,
      firstMs: 100 * hour,
      lastMs: 100 * hour + 1,
      maxMs: 1000,
      peakMb: 64,
    );
    return DiagnosticSnapshot(
      enabled: enabled,
      version: '1.2.3',
      build: 123,
      sinceMs: hour,
      nowMs: 101 * hour,
      lost: 2,
      unconfirmed: 3,
      exitHistoryAvailable: true,
      rows: enabled
          ? [
              row(DiagnosticEvent.configApplied, 4),
              row(DiagnosticEvent.configFailed, 1),
              row(DiagnosticEvent.remoteConfirmed, 1),
            ]
          : [],
    );
  }

  @override
  Future<List<TrackerInfo>> connections() async => [
    for (final host in ['example.org', 'other.test'])
      TrackerInfo(
        id: host,
        start: DateTime.utc(2026),
        metadata: Metadata(
          host: host,
          destinationIP: '192.0.2.1',
          destinationPort: '443',
          process: 'com.app',
        ),
        chains: ['Node', 'Auto'],
        rule: 'Domain',
        rulePayload: host,
        upload: 100,
        download: 200,
      ),
  ];

  @override
  Future<List<ExternalProvider>> providers() async => [
    ExternalProvider(
      name: 'nodes',
      type: 'Proxy',
      count: 3,
      vehicleType: 'HTTP',
      updateAt: DateTime.utc(2026),
    ),
  ];

  @override
  Future<JsonMap> resources() => ResourceUpdatePlan(
    read: (key) async => key.contains('mode')
        ? 'daily'
        : jsonEncode({
            'geoip': {
              'failures': 1,
              'failure': 'timeout',
              'attemptedAt': 100,
              'retryAt': 4000,
            },
          }),
    write: (_, _) async => throw StateError('unexpected resource write'),
    now: () => DateTime.fromMillisecondsSinceEpoch(200),
  ).inspectState();
}
