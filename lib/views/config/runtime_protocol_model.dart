part of 'runtime_field_spec.dart';

// KCP and mKCP are two spellings of the same VMess transport.
Object? _transportKey(Object? key) => key == 'kcp' ? 'mkcp' : key;

bool _matchesTransport(String field, Object? network) =>
    field == '${_transportKey(network)}-opts' ||
    field == 'ws-headers' && network == 'ws';

bool _proxyFieldAvailable(
  Map row,
  String key,
  Document root,
  List<String> path,
) {
  if (!_packetAvailable(row, key, root, path)) return false;
  if (!_accountFieldAvailable(row, key)) return false;
  if (!_datagramFieldAvailable(row, key, listener: false)) return false;
  final type = row['type'];
  if (key == 'plugin-opts') return _filled(row['plugin']);
  if (type == 'snell' && key == 'mode') {
    return _transportInt(row['version']) == 6;
  }
  if (_transportFields[type]?.contains(key) == true) {
    return _matchesTransport(key, row['network']);
  }
  return true;
}

/// A decoder may continue reading a legacy key after a canonical selector
/// is removed. Keep such edits in YAML, where both spellings are visible.
bool selectorNeedsYaml(Document root, List<String> path) {
  final base = const {'proxies', 'listeners'}.contains(path.firstOrNull)
      ? 2
      : path.firstOrNull == 'proxy-providers' &&
            path.length >= 4 &&
            path[2] == 'payload'
      ? 4
      : 0;
  if (base == 0 || path.length <= base || path.length > base + 2) return false;
  final row = valueAt(root, path.take(base));
  if (row is! Map) return false;
  bool same(String actual, String target, {bool outer = true}) =>
      decoderKey({actual: true}, target, replaceUnderscores: outer).key != null;
  bool alias(Map map, String field, {bool outer = true}) => map.keys
      .whereType<String>()
      .any((name) => name != field && same(name, field, outer: outer));
  final field = path[base];
  if (row['type'] == 'snell' && same(field, 'obfs-opts')) {
    if (path.length != base + 2 || !same(path.last, 'mode', outer: false)) {
      return false;
    }
    if (field != 'obfs-opts' ||
        alias(row, 'obfs-opts') ||
        path.last != 'mode') {
      return true;
    }
    final opts = row[field];
    return opts is Map && alias(opts, 'mode', outer: false);
  }
  if (path.length != base + 1) return false;
  if (row['type'] == 'ss' && same(field, 'plugin')) {
    return field != 'plugin' ||
        alias(row, 'plugin') ||
        alias(row, 'plugin-opts');
  }
  if (row['type'] == 'hysteria2' && same(field, 'obfs')) {
    return field != 'obfs' ||
        alias(row, 'obfs') ||
        _hy2ObfsFields.any((name) => alias(row, name));
  }
  final fields = _transportFields[row['type']];
  if (fields != null && same(field, 'network')) {
    return field != 'network' ||
        alias(row, 'network') ||
        fields.any((name) => alias(row, name));
  }
  return false;
}

/// Only filter suggestions. The value tree enumerates existing keys first,
/// including unknown or inactive settings. Avoid cloning rows on each search.
Iterable<String> runtimeSuggestedFields(Document root, List<String> path) {
  final names = runtimeFieldsFor(root, path).keys;
  if (names.isEmpty ||
      !const {
        'proxies',
        'proxy-providers',
        'listeners',
      }.contains(path.firstOrNull)) {
    return names;
  }
  final template = runtimePattern(path);
  final value = valueAt(root, path);
  if (template == 'listeners/*' && value is Map) {
    return names.where(
      (key) => _datagramFieldAvailable(value, key, listener: true),
    );
  }
  if (template == 'proxies/*' && value is Map) {
    return names.where((key) => _proxyFieldAvailable(value, key, root, path));
  }
  if (template == 'proxies/*/plugin-opts' ||
      template == 'proxies/*/obfs-opts') {
    final snell = template.endsWith('/obfs-opts');
    if (_owner(root, path, 'type') != (snell ? 'snell' : 'ss')) return names;
    final options = value is Map ? value : const {};
    final plugin = snell ? options['mode'] : _owner(root, path, 'plugin');
    return names.where(
      (k) => pluginAvailable(k, options, plugin, snell: snell),
    );
  }
  return names;
}

const _providersPath = {'proxy-providers/*', 'rule-providers/*'};
const _transportFields = {
  'vmess': {
    'http-opts',
    'h2-opts',
    'grpc-opts',
    'ws-opts',
    'mekya-opts',
    'mkcp-opts',
  },
  'vless': {
    'http-opts',
    'h2-opts',
    'grpc-opts',
    'ws-opts',
    'xhttp-opts',
    'ws-headers',
  },
  'trojan': {'grpc-opts', 'ws-opts'},
};

// Non-optional decoder tags plus constructor dependencies. Empty lists of
// members, ports with alternatives and security modes are handled below.
const _outboundNeeds = {
  'ss': ['server', 'port', 'cipher', 'password'],
  'ssr': ['server', 'port', 'cipher', 'password', 'obfs', 'protocol'],
  'socks5': ['server', 'port'],
  'http': ['server', 'port'],
  'vmess': ['server', 'port', 'uuid', 'alterId', 'cipher'],
  'vless': ['server', 'port', 'uuid'],
  'snell': ['server', 'port', 'psk'],
  'trojan': ['server', 'port', 'password'],
  'hysteria': ['server', 'up', 'down'],
  'hysteria2': ['server'],
  'wireguard': ['private-key'],
  'tuic': ['server', 'port'],
  'shadowquic': ['server', 'port'],
  'gost-relay': ['server', 'port'],
  'direct': <String>[],
  'dns': <String>[],
  'reject': <String>[],
  'rematch': <String>[],
  'ssh': ['server', 'port', 'username'],
  'mieru': ['server', 'transport', 'username', 'password'],
  'anytls': ['server', 'port', 'password'],
  'sudoku': ['server', 'port', 'key'],
  'masque': ['server', 'port', 'private-key', 'public-key'],
  'trusttunnel': ['server', 'port'],
  'openvpn': ['server', 'port', 'ca'],
  'tailscale': <String>[],
  'zerotier': ['network'],
  'easytier': <String>[],
};

const _listenerNeeds = {
  'socks': <String>[],
  'http': <String>[],
  'tproxy': <String>[],
  'redir': <String>[],
  'mixed': <String>[],
  'tunnel': ['network', 'target'],
  'tun': <String>[],
  'shadowsocks': ['cipher'],
  'snell': ['psk'],
  'vmess': ['users'],
  'vless': ['users'],
  'trojan': ['users'],
  'hysteria2': ['certificate', 'private-key'],
  'hysteria2-realm': ['token'],
  'tuic': ['certificate', 'private-key'],
  'shadowquic': ['jls-upstream'],
  'anytls': <String>[],
  'mieru': ['port', 'transport', 'users'],
  'sudoku': ['key'],
  'trusttunnel': ['certificate', 'private-key'],
};

bool _filled(dynamic value) => switch (value) {
  null => false,
  final String s => s.trim().isNotEmpty,
  final Map m => m.isNotEmpty,
  final List l => l.isNotEmpty,
  _ => true,
};

bool _enabled(dynamic value) => value == true || value is int && value != 0;

enum ProtocolProblem {
  missing,
  invalid,
  conflict,
  cycle,
  reference,
  duplicate,
  tls,
  alternative,
}

typedef ProtocolIssue = ({String field, ProtocolProblem problem});

/// Only the edited row and its ancestor containers are copied. Other rows
/// remain available to reference pickers without cloning an entire profile.
class RuntimeProtocolDraft {
  RuntimeProtocolDraft(Document source, this.path)
    : root = {...source},
      original = Map<String, dynamic>.from(valueAt(source, path) as Map) {
    dynamic branch = root;
    for (final segment in path.take(path.length - 1)) {
      final key = branch is List ? int.parse(segment) : segment;
      final next = branch[key];
      branch[key] = next is List
          ? List<dynamic>.of(next)
          : Map<String, dynamic>.from(next as Map);
      branch = branch[key];
    }
    _setRow(deepCopyConfigValue(original) as Document);
  }

  final Document root, original;
  final List<String> path;
  late final pattern = runtimePattern(path);
  final _versions = <Object?, Document>{};
  final _options = <(Object?, String, Object?), Document>{};
  final _transportDefaults = <Object?, Document>{};
  final _snellVariants = <Object?, Document>{};
  bool get hasObfsDrafts => _snellVariants.isNotEmpty;
  Set<String> get excluded => {
    for (final entry in _versions.entries)
      if (entry.key != row['type'])
        ...entry.value.keys.where((k) => k != 'name' && k != 'type'),
    for (final entry in _options.entries)
      if (entry.key.$1 == row['type'] &&
          entry.key.$3 !=
              (entry.key.$2 == 'network'
                  ? _transportKey(row['network'])
                  : row[entry.key.$2]))
        ...entry.value.keys.where(
          (k) => entry.key.$2 != 'network' || !row.containsKey(k),
        ),
  };
  bool get fallbackPayload => spec.provider && row['type'] != 'inline';

  Document get row => valueAt(root, path) as Document;
  RuntimeFieldSpec get spec => RuntimeFieldSpec(root, path);
  RuntimeFieldSpec field(String key) => RuntimeFieldSpec(root, [...path, key]);
  Map<String, String> get fields => runtimeFieldsFor(root, path);

  void _setRow(Document value) {
    final parent = valueAt(root, path.take(path.length - 1));
    if (parent is List) {
      parent[int.parse(path.last)] = value;
    } else {
      parent[path.last] = value;
    }
  }

  /// No source-specific values (including unknown extension maps) follow a
  /// protocol switch. Backtracking in this editor restores each local version.
  void select(String key, String? next) {
    final before = row;
    final current = before[key];
    if (current == next || selectorNeedsYaml(root, [...path, key])) return;
    if (key == 'type') {
      _versions[current] = before;
      _setRow(
        _versions[next] ??
            {
              if (spec.named && before.containsKey('name'))
                'name': before['name'],
              'type': next,
            },
      );
      return;
    }
    final type = before['type'];
    final dependents = switch (key) {
      'obfs' when type == 'hysteria2' => _hy2ObfsFields,
      'plugin' => const {'plugin-opts'},
      'network' => _transportFields[type] ?? const <String>{},
      'behavior' => const {'payload'},
      _ => throw ArgumentError.value(key),
    };
    final network = key == 'network';
    final from = network ? _transportKey(current) : current;
    final to = network ? _transportKey(next) : next;
    if (network && from == to) {
      before[key] = next;
      return;
    }
    final stash = <String, dynamic>{};
    for (final option in dependents) {
      if (before.containsKey(option)) stash[option] = before.remove(option);
    }
    _options[(type, key, from)] = stash;
    if (network) {
      _transportDefaults.putIfAbsent(
        type,
        () => deepCopyConfigValue(stash) as Document,
      );
    }
    if (next == null) {
      before.remove(key);
    } else {
      before[key] = next;
    }
    final saved = _options[(type, key, to)];
    if (saved != null) {
      before.addAll(saved);
    } else if (network) {
      // Subscriptions may supply settings for more than one network.
      // Take only the matching block, never headers from another network.
      for (final e in _transportDefaults[type]!.entries) {
        if (_matchesTransport(e.key, next)) {
          before[e.key] = deepCopyConfigValue(e.value);
        }
      }
    }
  }

  // A Snell mode is a selector *inside* obfs-opts. Keep these local to the
  // nested editor so cancelling it cannot mutate the parent draft.
  void selectSnellMode(String? next) {
    if (selectorNeedsYaml(root, [...path, 'obfs-opts', 'mode'])) return;
    final current = row['obfs-opts'] as Map;
    final mode = current['mode'];
    if (mode == next) return;
    _snellVariants[mode] = Map<String, dynamic>.from(current);
    row['obfs-opts'] = _snellVariants[next] ?? <String, dynamic>{'mode': ?next};
  }

  List<String> get requiredFields {
    final type = row['type'];
    return [
      'type',
      if (spec.named) 'name',
      if (pattern == 'proxies/*')
        for (final key in _outboundNeeds[type] ?? const <String>[])
          if (type == 'ssh' && key == 'username')
            decoderKey(row, key).key ?? key
          else
            key,
      if (pattern == 'listeners/*') ...?_listenerNeeds[type],
      if (spec.provider) ...[
        if (pattern == 'rule-providers/*') 'behavior',
        if (type == 'file') 'path',
        if (type == 'http') 'url',
        if (type == 'inline') 'payload',
      ],
    ];
  }

  bool available(String key) {
    final type = row['type'];
    if (spec.provider) {
      // Non-inline providers can use a local fallback payload until the
      // file or HTTP resource is loaded (both pinned provider constructors).
      if (key == 'interval' || key == 'path-in-bundle') return type != 'inline';
      if (key == 'path') return type == 'file';
      if ({'header', 'url', 'proxy', 'size-limit'}.contains(key)) {
        return type == 'http';
      }
    }
    if (pattern == 'proxies/*') {
      return _proxyFieldAvailable(row, key, root, path);
    }
    if (pattern == 'listeners/*') {
      return _datagramFieldAvailable(row, key, listener: true);
    }
    if (pattern == 'proxy-groups/*') {
      if (key == 'hash-key') return row['strategy'] != 'round-robin';
      if (key == 'use') {
        return !_enabled(row['include-all']) &&
            !_enabled(row['include-all-providers']);
      }
    }
    return true;
  }

  bool managed(List<String> p) => runtimeManaged(root, p);

  ProtocolIssue? validate() {
    final data = row;
    final type = data['type'];
    ProtocolIssue issue(
      String key, [
      ProtocolProblem problem = ProtocolProblem.invalid,
    ]) => (field: key, problem: problem);
    bool has(String key) => _filled(data[key]);
    if (!spec.protocols.contains(type)) return issue('type');
    final accountIssue = _validateAccount();
    if (accountIssue != null) return accountIssue;
    for (final k in requiredFields) {
      if (!has(k)) return issue(k, ProtocolProblem.missing);
    }
    if (spec.named) {
      final name = data['name'];
      if (name is! String) return issue('name');
      final peers = valueAt(root, path.take(path.length - 1));
      if (peers is List &&
              peers.whereType<Map>().any(
                (v) => !identical(v, data) && v['name'] == name,
              ) ||
          path.length == 2 &&
              pattern != 'listeners/*' &&
              field('name').targets.contains(name)) {
        return issue('name', ProtocolProblem.duplicate);
      }
    }
    if (spec.provider) {
      if (type == 'http') {
        final uri = Uri.tryParse(data['url'].toString());
        if (uri == null ||
            !{'https', 'http'}.contains(uri.scheme) ||
            uri.host.isEmpty) {
          return issue('url');
        }
      }
      if (data.containsKey('payload') && data['payload'] is! List) {
        return issue('payload');
      }
      if (data['health-check'] is Map &&
          !(data['health-check'] as Map).containsKey('enable')) {
        return issue('health-check.enable', ProtocolProblem.missing);
      }
      if (pattern == 'rule-providers/*' &&
          !field('behavior').choices!.contains(data['behavior'])) {
        return issue('behavior');
      }
      return null;
    }
    if (pattern == 'proxy-groups/*') return _validateGroup();
    final listener = pattern == 'listeners/*';
    if (!listener) {
      final key = packetVersionIssue(data);
      if (key != null &&
          _packetSelection(data, root, path) == ProviderSelection.candidate) {
        return issue(key);
      }
    }
    final issueForBranch = _validateDatagram(data, listener: listener);
    if (issueForBranch != null) return issueForBranch;
    final singlePort =
        has('port') &&
        !(!listener &&
            (type == 'mieru' || type == 'hysteria2') &&
            _transportInt(data['port']) == 0);
    if (singlePort && !validRuntimeRanges(data['port'].toString())) {
      return issue('port');
    }
    if (has('transport') && !{'TCP', 'UDP'}.contains(data['transport'])) {
      return issue('transport');
    }
    if (pattern == 'listeners/*') {
      if (has('listen') &&
          InternetAddress.tryParse(data['listen'].toString()) == null) {
        return issue('listen');
      }
      if (type == 'shadowsocks' && !has('users') && !has('password')) {
        return issue('users / password', ProtocolProblem.alternative);
      }
      if (type == 'shadowquic' &&
          !_filled(valueAt(data, ['jls-upstream', 'addr']))) {
        return issue('jls-upstream.addr', ProtocolProblem.missing);
      }
      if (type == 'tunnel') {
        final networks = data['network'];
        if (networks is! List ||
            networks.isEmpty ||
            networks.toSet().length != networks.length ||
            networks.any((v) => !{'tcp', 'udp'}.contains(v))) {
          return issue('network');
        }
        if (!validRuntimeEndpoint(data['target'].toString())) {
          return issue('target');
        }
      }
      if (has('users')) {
        final users = data['users'];
        if (field('users').schema == 'map') {
          if (users is! Map ||
              users.entries.any((e) => !_filled(e.key) || !_filled(e.value))) {
            return issue('users');
          }
        } else {
          final need = switch (type) {
            'vmess' || 'vless' => ['uuid'],
            'trojan' => ['password'],
            _ => ['username', 'password'],
          };
          if (users is! List ||
              users.any((v) => v is! Map || need.any((k) => !_filled(v[k])))) {
            return issue('users');
          }
        }
      }
      return null;
    }
    if (has('port') &&
        int.tryParse(data['port'].toString(), radix: 10) == null) {
      return issue('port');
    }
    if (has('server') && !validRuntimeHost(data['server'].toString())) {
      return issue('server');
    }
    if (type == 'rematch' &&
        !data.containsKey('target-rematch-name') &&
        !data.containsKey('target-sub-rule')) {
      return issue(
        'target-rematch-name / target-sub-rule',
        ProtocolProblem.alternative,
      );
    }
    if (type == 'mieru') {
      if (singlePort && has('port-range')) {
        return issue('port / port-range', ProtocolProblem.conflict);
      }
      if (!singlePort && !has('port-range')) {
        return issue('port / port-range', ProtocolProblem.alternative);
      }
      if (has('port-range') &&
          (!RegExp(r'^\d+-\d+$').hasMatch(data['port-range'].toString()) ||
              !validRuntimeRanges(data['port-range'].toString()))) {
        return issue('port-range');
      }
    }
    if (type == 'hysteria' || type == 'hysteria2') {
      if (!singlePort && !has('ports')) {
        return issue('port / ports', ProtocolProblem.alternative);
      }
      if (has('ports') && !validRuntimeRanges(data['ports'].toString())) {
        return issue('ports');
      }
    }
    if (type == 'wireguard' || type == 'masque') {
      if (!has('ip') && !has('ipv6')) {
        return issue('ip / ipv6', ProtocolProblem.alternative);
      }
      if (type == 'wireguard') {
        const keys = ['server', 'port', 'public-key'];
        if (has('peers')) {
          final peers = data['peers'];
          if (peers is! List ||
              peers.any(
                (v) =>
                    v is! Map ||
                    [...keys, 'allowed-ips'].any((k) => !_filled(v[k])),
              )) {
            return issue('peers');
          }
        } else {
          for (final key in keys) {
            if (!has(key)) return issue(key, ProtocolProblem.missing);
          }
        }
      }
    }
    if (type == 'snell' || type == 'ss') return validatePlugin(data);
    return _validateTransport(data);
  }

  ProtocolIssue? _validateGroup() {
    final data = row;
    final proxies = data['proxies'] ?? const [];
    final use = data['use'] ?? const [];
    final providers = spec.names('proxy-providers').toSet();
    if (proxies is! List || use is! List) {
      return (field: 'proxies / use', problem: ProtocolProblem.invalid);
    }
    final include = !available('use');
    if (proxies.isEmpty &&
        !_enabled(data['include-all']) &&
        !_enabled(data['include-all-proxies']) &&
        (include ? providers.isEmpty : use.isEmpty)) {
      return (field: 'proxies / use', problem: ProtocolProblem.alternative);
    }
    if (!include && use.any((v) => !providers.contains(v))) {
      return (field: 'use', problem: ProtocolProblem.reference);
    }
    if (_filled(data['empty-fallback']) &&
        !field('empty-fallback').targets.contains(data['empty-fallback'])) {
      return (field: 'empty-fallback', problem: ProtocolProblem.reference);
    }
    if (data['type'] == 'load-balance') {
      if (_filled(data['strategy']) &&
          !field('strategy').choices!.contains(data['strategy'])) {
        return (field: 'strategy', problem: ProtocolProblem.invalid);
      }
      if (_filled(data['hash-key']) &&
          (data['hash-key'] != 'in-user' || !available('hash-key'))) {
        return (field: 'hash-key', problem: ProtocolProblem.invalid);
      }
    }
    if (_groupReaches(root, data['name'], proxies)) {
      return (field: 'proxies', problem: ProtocolProblem.cycle);
    }
    final targets = spec.targets.toSet();
    if (proxies.any((v) => !targets.contains(v))) {
      return (field: 'proxies', problem: ProtocolProblem.reference);
    }
    return null;
  }
}

bool _groupReaches(Document root, dynamic source, List start) {
  if (root['proxy-groups'] is! List) return false;
  final groups = <String, List>{
    for (final item in (root['proxy-groups'] as List).whereType<Map>())
      if (item['name'] is String && item['proxies'] is List)
        item['name'] as String: item['proxies'] as List,
  };
  final pending = [...start];
  final seen = <String>{};
  while (pending.isNotEmpty) {
    final node = pending.removeLast();
    if (node == source) return true;
    if (node is String && seen.add(node)) {
      pending.addAll(groups[node] ?? const []);
    }
  }
  return false;
}

/// Also guard direct field editing through search, outside the object page.
ProtocolProblem? groupReferenceProblem(RuntimeFieldSpec spec, String target) {
  if (spec.pattern == 'proxy-groups/*/proxies/*') {
    final source = valueAt(spec.root, [...spec.path.take(2), 'name']);
    if (_groupReaches(spec.root, source, [target])) {
      return ProtocolProblem.cycle;
    }
  }
  if ({
        'proxy-groups/*/proxies/*',
        'proxy-groups/*/use/*',
        'proxy-groups/*/empty-fallback',
      }.contains(spec.pattern) &&
      !spec.references!.contains(target)) {
    return ProtocolProblem.reference;
  }
  return null;
}

bool runtimeManaged(Document root, List<String> path) {
  for (int i = 1; i <= path.length; i++) {
    if (platformField(path.sublist(0, i), root)) return true;
  }
  return false;
}

bool validRuntimeHost(String raw) =>
    raw.isNotEmpty &&
    !RegExp(r'[\s/@?#]').hasMatch(raw) &&
    (!raw.contains(':') || InternetAddress.tryParse(raw) != null);

bool validRuntimeEndpoint(String raw) {
  final split = raw.lastIndexOf(':');
  if (split < 0) return false;
  final port = int.tryParse(raw.substring(split + 1), radix: 10);
  if (port == null || port < 1 || port > 65535) return false;
  final host = raw.substring(0, split);
  if (host.startsWith('[') && host.endsWith(']')) {
    return InternetAddress.tryParse(host.substring(1, host.length - 1))?.type ==
        InternetAddressType.IPv6;
  }
  return host.isEmpty || !host.contains(':') && validRuntimeHost(host);
}
