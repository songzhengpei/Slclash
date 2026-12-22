import 'dart:async';

import 'package:fl_clash/common/media_check_data.dart';
import 'package:fl_clash/enum/enum.dart';

import 'agent_runtime_source.dart';
import 'mcp_protocol.dart';

const _actions = [
  'start_vpn',
  'stop_vpn',
  'smart_pause',
  'smart_resume',
  'set_mode',
  'set_log_level',
  'close_connection',
  'close_all_connections',
  'reset_connections',
];
const _name = {'type': 'string', 'minLength': 1};
const _off = {'type': 'boolean', 'default': false};
JsonMap _names(int max) => {
  'type': 'array',
  'items': _name,
  'minItems': 1,
  'maxItems': max,
  'uniqueItems': true,
};

bool _validControl(JsonMap args) {
  final parameter = switch (args['action']) {
    'set_mode' => 'mode',
    'set_log_level' => 'logLevel',
    'close_connection' => 'connectionId',
    _ => null,
  };
  return parameter == null
      ? args.length == 1
      : args.length == 2 && args.containsKey(parameter);
}

bool _validSelection(JsonMap args) {
  if (args['autoSelectBest'] && args['group'] == null) return false;
  if (args['proxy'] != null && args['proxies'] != null) return false;
  if (args['testUrl'] case final String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        !const {'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return false;
    }
  }
  return args['benchmark'] ||
      args['autoSelectBest'] ||
      (args['group'] != null && args['proxy'] != null);
}

typedef _Group = ({
  String name,
  String type,
  String? now,
  List<String> members,
});

Iterable<_Group> _groups(AgentProxySnapshot snapshot) sync* {
  final data = snapshot.data;
  for (final name in {...data.all, ...data.proxies.keys}) {
    final raw = data.proxies[name];
    if (raw is! Map || raw['all'] is! List || raw['type'] is! String) continue;
    yield (
      name: name,
      type: raw['type'] as String,
      now: raw['now'] as String?,
      members: (raw['all'] as List).whereType<String>().toList(),
    );
  }
}

JsonMap _cached(MediaCheckCacheEntry? entry) {
  if (entry == null) return {};
  final result = entry.lastResult;
  return {
    for (final kind in ['health', 'gpt', 'youtube'])
      if (entry.hasModeAny(kind))
        kind: {
          'checkedAt': entry.modeTime(kind),
          'expired': entry.isModeExpired(kind),
          if (kind == 'health') ...{
            'delay': entry.samples.last.delay,
            'green': entry.samples.last.green,
            'cooldownUntil': entry.observeCooldownUntil,
          } else if (result != null)
            ...(kind == 'gpt' ? result.chatGPT : result.youTube).toJson(),
        },
  };
}

class AgentRuntimeTools {
  AgentRuntimeTools(this.source, this.timeout, this.generation);
  final AgentRuntimeSource source;
  final Duration timeout;
  final int Function() generation;
  bool _benchmarking = false;

  List<McpTool> get tools => [
    McpTool(
      'get_proxies',
      'List runtime groups and provider leaves with cached delay and media results. Does not probe.',
      const {
        'group': _name,
        'query': {'type': 'string'},
        'includeLeaves': {'type': 'boolean', 'default': true},
        'limit': {'type': 'integer', 'minimum': 0, 'default': 100},
      },
      _list,
    ),
    McpTool(
      'control_runtime',
      'Control VPN, pause or connections (connectionId for close_connection). '
          'set_mode (mode) and set_log_level (logLevel) persist global settings. '
          'Use logLevel "default" to clear the global log-level override.',
      const {
        'action': {'type': 'string', 'enum': _actions},
        'mode': {
          'type': 'string',
          'enum': ['rule', 'global', 'direct'],
        },
        'logLevel': {
          'type': 'string',
          'enum': ['silent', 'error', 'warning', 'info', 'debug', 'default'],
        },
        'connectionId': _name,
      },
      _control,
      required: const ['action'],
      validArguments: _validControl,
      readOnly: false,
      idempotent: false,
    ),
    McpTool(
      'select_or_benchmark_proxy',
      'Select an exact group member, or benchmark up to 30 runtime leaves. autoSelectBest requires a group and selects the fastest successful candidate.',
      {
        'group': _name,
        'proxy': _name,
        'proxies': _names(30),
        'benchmark': _off,
        'autoSelectBest': _off,
        'testUrl': _name,
      },
      _select,
      validArguments: _validSelection,
      readOnly: false,
      idempotent: false,
      openWorld: true,
    ),
    McpTool(
      'probe_media_node',
      'Check one service on 1–5 explicitly named runtime leaves.',
      {
        'proxies': _names(5),
        'kind': const {
          'type': 'string',
          'enum': ['health', 'gpt', 'youtube'],
        },
      },
      _media,
      required: const ['proxies', 'kind'],
      readOnly: false,
      idempotent: false,
      openWorld: true,
    ),
  ];

  Future<JsonMap> _list(JsonMap args) async {
    final leaves = args['includeLeaves'] as bool;
    final snapshot = await source.proxySnapshot(
      includeLeaves: leaves,
      includeCache: leaves,
    );
    final filter = (args['group'] as String?)?.toLowerCase();
    final query = (args['query'] as String?)?.toLowerCase() ?? '';
    final limit = args['limit'] as int;
    final groups = _groups(snapshot)
        .where((g) => filter == null || g.name.toLowerCase().contains(filter))
        .toList();
    final members = {for (final g in groups) ...g.members};
    bool matches(String name) => name.toLowerCase().contains(query);
    return {
      'groups': [
        for (final group in groups.take(limit))
          {
            'name': group.name,
            'type': group.type,
            'now': group.now,
            'allCount': group.members.length,
            'members': group.members.where(matches).take(limit).toList(),
          },
      ],
      'leaves': [
        if (leaves)
          for (final node
              in snapshot.leaves
                  .where(
                    (p) =>
                        (filter == null || members.contains(p.name)) &&
                        matches(p.name),
                  )
                  .take(limit))
            {
              'name': node.name,
              'type': node.type,
              'delay': snapshot.delays[node.name],
              'media': _cached(snapshot.media[node.name]),
            },
      ],
    };
  }

  Future<JsonMap> _control(JsonMap args) async {
    final action = args['action'] as String;
    return {
      'action': action,
      ...await source.controlRuntime(
        action,
        mode: args['mode'] == null ? null : Mode.values.byName(args['mode']),
        logLevel: args['logLevel'] == null || args['logLevel'] == 'default'
            ? null
            : LogLevel.values.byName(args['logLevel']),
        connectionId: args['connectionId'],
      ),
    };
  }

  // Future.timeout does not cancel Dart work. Never start a later batch or
  // auto-select after the client timed out or the service was restarted.
  bool Function() _lifetime() {
    final start = generation();
    final elapsed = Stopwatch()..start();
    return () => start == generation() && elapsed.elapsed < timeout;
  }

  Future<JsonMap> _select(JsonMap args) async {
    final live = _lifetime();
    final auto = args['autoSelectBest'] as bool;
    final benchmark = auto || args['benchmark'];
    final snapshot = await source.proxySnapshot(
      includeLeaves: benchmark,
      includeCache: false,
    );
    bool current() => live() && snapshot.current();
    final groupName = args['group'] as String?;
    final proxy = args['proxy'] as String?;
    final group = _groups(
      snapshot,
    ).where((g) => g.name == groupName).firstOrNull;
    if (groupName != null && group == null) {
      throw const McpToolFailure('Unknown group');
    }
    if ((auto || !benchmark) &&
        GroupTypeExtension.getGroupType(group!.type)?.supportsManualSelection !=
            true) {
      throw const McpToolFailure('Group does not support selection');
    }

    Future<JsonMap> select(String name) async {
      if (!group!.members.contains(name)) {
        throw const McpToolFailure('Not a group member');
      }
      if (!current()) throw const McpToolFailure('Runtime changed');
      final after = await source.selectProxy(group.name, name, current);
      return {
        'group': group.name,
        'before': group.now,
        'requested': name,
        'after': after,
        'confirmed': after == name,
      };
    }

    if (!benchmark) return select(proxy!);
    final leaves = snapshot.leaves.map((p) => p.name).toSet();
    final eligible = (group?.members ?? leaves).where(leaves.contains).toSet();
    final explicit =
        (args['proxies'] as List?)?.cast<String>() ??
        (proxy == null ? null : [proxy]);
    if (explicit != null && !eligible.containsAll(explicit)) {
      throw const McpToolFailure('Candidate is not an eligible runtime leaf');
    }
    final candidates = explicit ?? eligible.take(30).toList();
    if (candidates.isEmpty) {
      throw const McpToolFailure('No eligible runtime leaves');
    }
    final url = args['testUrl'] as String? ?? snapshot.testUrl;
    final results = await _measure(candidates, url, current);
    final best = results.first.delay > 0 ? results.first.name : null;
    return {
      'totalEligible': eligible.length,
      'testedCount': results.length,
      'truncated': results.length < eligible.length,
      'results': [
        for (final item in results) {'name': item.name, 'delay': item.delay},
      ],
      'best': best,
      if (auto && best != null) ...await select(best),
      if (auto && best == null) 'confirmed': false,
    };
  }

  Future<List<({String name, int delay})>> _measure(
    List<String> names,
    String url,
    bool Function() current,
  ) async {
    if (_benchmarking) {
      throw const McpToolFailure('Benchmark already in progress');
    }
    _benchmarking = true;
    try {
      final results = <({String name, int delay})>[];
      var next = 0;
      Future<void> worker() async {
        while (next < names.length && current()) {
          final name = names[next++];
          var delay = -1;
          try {
            delay = await source.measureDelay(url, name);
          } catch (_) {
            // Keep this candidate in the output as a failed measurement.
          }
          results.add((name: name, delay: delay > 0 ? delay : -1));
        }
      }

      await Future.wait([
        for (var i = 0; i < 6 && i < names.length; i++) worker(),
      ]);
      if (!current()) throw const McpToolFailure('Runtime changed');
      results.sort((a, b) {
        if ((a.delay < 0) != (b.delay < 0)) return a.delay < 0 ? 1 : -1;
        final byDelay = a.delay.compareTo(b.delay);
        return byDelay != 0
            ? byDelay
            : names.indexOf(a.name).compareTo(names.indexOf(b.name));
      });
      return results;
    } finally {
      _benchmarking = false;
    }
  }

  Future<JsonMap> _media(JsonMap args) async {
    final live = _lifetime();
    final names = (args['proxies'] as List).cast<String>();
    final kind = args['kind'] as String;
    final snapshot = await source.proxySnapshot(
      includeLeaves: true,
      includeCache: false,
    );
    if (!snapshot.leaves.map((p) => p.name).toSet().containsAll(names)) {
      throw const McpToolFailure('Unknown runtime leaf');
    }
    bool current() => live() && snapshot.current();
    if (!current()) throw const McpToolFailure('Runtime changed');
    final replies = await source.probeMedia(names, kind, current);
    if (!current()) throw const McpToolFailure('Runtime changed');
    final results = <JsonMap>[];
    for (var i = 0; i < names.length; i++) {
      final reply = classifyMediaCheckReply(replies[i], names[i], kind);
      final result = reply.result;
      results.add({
        'name': names[i],
        'outcome': reply.kind.name,
        if (result != null) ...{
          'checkedAt': result.checkedAt,
          kind: switch (kind) {
            'health' => result.https.toJson(),
            'gpt' => result.chatGPT.toJson(),
            _ => result.youTube.toJson(),
          },
        },
      });
    }
    return {'kind': kind, 'results': results};
  }
}
