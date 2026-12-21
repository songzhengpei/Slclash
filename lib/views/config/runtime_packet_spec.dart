part of 'runtime_field_spec.dart';

typedef PacketText = String Function(String, String);

String? _packetKey(String key, Object? type) {
  final keys = packetFields[type];
  if (keys == null) return null;
  if (keys.contains(key)) return key;
  if (!key.contains('_') && key.toLowerCase() == key && !key.contains('ſ')) {
    return null;
  }
  for (final k in keys) {
    if (decoderKey({key: true}, k).key != null) return k;
  }
  return null;
}

extension RuntimePacketSpec on RuntimeFieldSpec {
  String? get _key => parent == 'proxies/*'
      ? _packetKey(path.last, _owner(root, path, 'type'))
      : null;
  bool get packetVersion => switch (_key) {
    'udp-over-tcp-version' || 'udp-over-stream-version' => true,
    _ => false,
  };
  bool get packetRelay => _key == 'udp-relay-mode';
  bool get packetEncoding => _key == 'packet-encoding';

  String? packetLabel(PacketText t) => switch (_key) {
    'udp-relay-mode' => t('UDP 转发模式', 'UDP relay mode'),
    'udp' => 'UDP',
    'packet-encoding' => t('数据包编码', 'Packet encoding'),
    'packet-addr' => 'PacketAddr',
    'xudp' => 'XUDP',
    'udp-over-tcp' => t('通过 TCP 转发', 'UDP over TCP'),
    'udp-over-stream' => t('UoS 封装', 'UDP over stream'),
    'udp-over-tcp-version' ||
    'udp-over-stream-version' => t('封装版本', 'Framing version'),
    _ => switch ((parent, _owner(root, path, 'type'), path.last)) {
      ('proxies/*', 'vmess' || 'vless', 'uuid') => 'UUID',
      ('proxies/*', 'vmess', 'alterId') => t('额外 ID 数', 'Alter ID count'),
      ('proxies/*', 'vmess' || 'ss', 'cipher') => t('加密方式', 'Cipher'),
      ('proxies/*', 'vmess' || 'vless' || 'tuic' || 'ss', 'ip-version') => t(
        'IP 版本',
        'IP version',
      ),
      _ => null,
    },
  };
  String? packetChoiceLabel(String value, PacketText t) {
    if (packetVersion) {
      return switch (value) {
        '0' => t('默认 · v1', 'Default · v1'),
        '1' || '2' => 'v$value',
        _ => null,
      };
    }
    if (packetRelay) {
      return switch (value) {
        'native' => t('QUIC 数据报', 'QUIC datagrams'),
        'quic' => t('每包一条 QUIC 单向流', 'One QUIC stream per packet'),
        _ => null,
      };
    }
    if (!packetEncoding) return null;
    return switch (value) {
      '' => t('自动', 'Auto'),
      'xudp' => 'XUDP',
      'packetaddr' => 'PacketAddr',
      'packet' => t('PacketAddr（兼容拼写）', 'PacketAddr (alias)'),
      _ => null,
    };
  }

  bool get packetFlag => const {
    'udp',
    'xudp',
    'packet-addr',
    'udp-over-stream',
    'udp-over-tcp',
  }.contains(_key);

  String? packetNotice(PacketText t) {
    if (_key == null) return null;
    final base = path.sublist(0, path.length - 1);
    final row = valueAt(root, base);
    if (row is! Map) return null;
    return _packetHint(row, root, base, t);
  }

  String? _packetNote(PacketText t) {
    final key = _key;
    if (key == null) return null;
    final row = valueAt(root, path.take(path.length - 1));
    if (row is! Map) return null;
    final match = decoderKey(row, key);
    if (match.ambiguous) {
      return t('存在多个兼容键名，取值未核实。', 'Multiple aliases. Value unverified.');
    }
    if (match.key != null &&
        path.last != match.key &&
        row.containsKey(path.last)) {
      return t('已优先使用标准键名。', 'The exact field name takes precedence.');
    }
    final value = row[match.key];
    if (packetVersion) {
      if (_packetSelection(row, root, path) != ProviderSelection.candidate) {
        return t(
          '保留原值，是否采用取决于提供方。',
          'Value retained. The provider determines whether it is used.',
        );
      }
      if (packetVersionNumber(value) == null) {
        return t(
          '仅支持默认、v1 或 v2。关闭时也会校验。',
          'Use default, v1 or v2. The core checks this even when off.',
        );
      }
      if (!_packetStream(row, _providerAt(root, path))) {
        return t(
          '未启用流式封装，保留此版本。',
          'Stream framing is off. This version is retained.',
        );
      }
      if (value == null) return t('未设置时使用 v1。', 'Defaults to v1.');
    }
    if (key == 'udp-relay-mode' && _enabled(_decoded(row, 'udp-over-stream'))) {
      return t('通过流转发时不使用此模式。', 'Unused while UDP over stream is on.');
    }
    if (key == 'udp-over-tcp' && _decoded(row, 'plugin') == 'kcptun') {
      return t('kcptun 强制开启此项。', 'kcptun forces this on.');
    }
    if (key == 'xudp' &&
        row['type'] == 'vless' &&
        value != null &&
        !_enabled(value)) {
      return t(
        '仅关闭此项不会停用 XUDP。',
        'Turning this off alone does not disable XUDP.',
      );
    }
    if (packetEncoding && value != null && !choices!.contains(value)) {
      return t(
        '未识别此编码，按其他开关判断。',
        'Unknown encoding. Other switches determine the mode.',
      );
    }
    return null;
  }
}

extension RuntimePacketGroup on RuntimeProtocolDraft {
  ({String title, String hint, List<String> keys})? packetGroup(PacketText t) {
    if (pattern != 'proxies/*') return null;
    final names = packetFields[row['type']];
    if (names == null) return null;
    final keys = <String>[];
    for (final key in names) {
      final match = decoderKey(row, key);
      if (match.ambiguous) {
        keys.addAll(row.keys.where((k) => _packetKey(k, row['type']) == key));
      } else {
        keys.add(match.key ?? key);
      }
    }
    return (
      title: t('UDP 传输', 'UDP transport'),
      hint: _packetHint(row, root, path, t),
      keys: keys,
    );
  }
}

Map? _providerAt(Document root, List<String> path) {
  if (path.length < 4 ||
      path.first != 'proxy-providers' ||
      path[2] != 'payload') {
    return null;
  }
  final provider = valueAt(root, path.take(2));
  return provider is Map ? provider : null;
}

ProviderSelection _packetSelection(Map row, Document root, List<String> path) {
  final source = _providerAt(root, path);
  if (source == null) return ProviderSelection.candidate;
  final index = int.tryParse(path[3]);
  if (index == null || index < 0) return ProviderSelection.uncertain;
  final selection = providerSelectionAt(source, index, row);
  if (selection == ProviderSelection.excluded) return selection;
  return packetOverride(source).unknown
      ? ProviderSelection.uncertain
      : selection;
}

bool _packetStream(Map row, Map? provider) {
  if (row['type'] == 'tuic') return _enabled(_decoded(row, 'udp-over-stream'));
  if (_decoded(row, 'plugin') == 'kcptun') return true;
  final overrides = packetOverride(provider).values;
  final replacement = overrides == null
      ? null
      : overrides[decoderKey(
          overrides,
          'udp-over-tcp',
          replaceUnderscores: false,
        ).key];
  return _enabled(replacement ?? _decoded(row, 'udp-over-tcp'));
}

bool _packetAvailable(Map row, String key, Document root, List<String> path) {
  final names = packetFields[row['type']];
  if (names == null || !names.contains(key)) return true;
  final match = decoderKey(row, key);
  if (match.ambiguous || match.key != null && match.key != key) return false;
  if (key == packetVersionKey(row['type'])) {
    return _packetStream(row, _providerAt(root, path));
  }
  if (key == 'udp-relay-mode') {
    return !_enabled(_decoded(row, 'udp-over-stream'));
  }
  return true;
}

// Mirror adapter/parser.go, adapter/provider/override.go and the four
// adapter constructors. This describes a draft, never a live observation.
String _packetHint(Map row, Document root, List<String> path, PacketText t) {
  final type = row['type'];
  final provider = packetOverride(_providerAt(root, path));
  final selection = _packetSelection(row, root, path);
  if (selection == ProviderSelection.excluded) {
    return t(
      '提供方已按类型或同名规则排除此节点。',
      'Excluded by provider type or duplicate name.',
    );
  }
  if (selection == ProviderSelection.uncertain) {
    return t(
      '提供方筛选或覆写可能改变结果，UDP 方式待核实。',
      'Provider filters or overrides apply. UDP mode is unverified.',
    );
  }
  final aliases = t(
    '存在多个兼容键名，UDP 方式待核实。',
    'Multiple aliases. UDP mode is unverified.',
  );
  final invalid = t('请核对 UDP 字段类型。', 'Check the UDP field types.');
  final values = <String, dynamic>{};
  final replaced = <String>{};
  for (final key in [...packetFields[type]!, if (type == 'ss') 'plugin']) {
    if ((key == 'udp' || key == 'udp-over-tcp') && provider.values != null) {
      final m = decoderKey(provider.values!, key, replaceUnderscores: false);
      if (m.ambiguous) return aliases;
      final value = provider.values![m.key];
      if (value != null) {
        values[key] = value;
        replaced.add(key);
      }
    }
    if (!replaced.contains(key)) {
      final m = decoderKey(row, key);
      if (m.ambiguous) return aliases;
      values[key] = row[m.key];
    }
    final value = values[key];
    if (value == null) continue;
    if (key == packetVersionKey(type)) {
      if (packetVersionNumber(value) == null) {
        return t(
          '封装版本无效，关闭时也会校验。',
          'Invalid framing version. Checked even when off.',
        );
      }
    } else if (const {
      'packet-encoding',
      'plugin',
      'udp-relay-mode',
    }.contains(key)) {
      if (value is! String && value is! num) return invalid;
    } else if (value is! bool && value is! int) {
      return invalid;
    }
  }
  // The wrapper is selected only by the exact smux map. Keys *inside*
  // the map are decoded by the same weak decoder as adapter fields.
  final mux = row['smux'];
  if (mux is Map) {
    for (final key in ['enabled', 'only-tcp']) {
      if (decoderKey(mux, key).ambiguous) return aliases;
      final v = _decoded(mux, key);
      if (v != null && v is! bool && v is! int) return invalid;
    }
    if (_enabled(_decoded(mux, 'enabled')) &&
        !_enabled(_decoded(mux, 'only-tcp'))) {
      return t(
        '预计由多路复用接管 UDP，以下为节点预设。',
        'Multiplexing is expected to handle UDP. Node settings are retained.',
      );
    }
  }
  if (type != 'tuic' && !_enabled(values['udp'])) {
    if (replaced.contains('udp')) {
      return t(
        '提供方未开启 UDP，以下为节点预设。',
        'UDP is off in the provider override. Node settings are retained.',
      );
    }
    return t('此节点未开启 UDP，以下为预设。', 'UDP is off. Settings are retained.');
  }
  final enc = values['packet-encoding'];
  final force = enc == 'packetaddr' || enc == 'packet';
  final addr = _enabled(values['packet-addr']);
  final x = _enabled(values['xudp']);
  final useX = type == 'vless' ? !force && (x || !addr) : x || enc == 'xudp';
  final version = packetVersionNumber(values[packetVersionKey(type)]) == 2
      ? 'v2'
      : 'v1';
  if (type == 'tuic' &&
      !_enabled(values['udp-over-stream']) &&
      values['udp-relay-mode'] == 'quic') {
    return t(
      '预计每包使用一条 QUIC 单向流。',
      'Expected to use unidirectional QUIC streams, one per packet.',
    );
  }
  final String mode = switch (type) {
    'vmess' || 'vless' =>
      useX
          ? 'XUDP'
          : addr || force
          ? 'PacketAddr'
          : t('常规 UDP', 'standard UDP'),
    'tuic' =>
      _enabled(values['udp-over-stream'])
          ? t('UoS 封装 $version', 'stream framing $version')
          : t('QUIC 数据报', 'QUIC datagrams'),
    _ =>
      _enabled(values['udp-over-tcp']) || values['plugin'] == 'kcptun'
          ? 'UDP over TCP $version'
          : t('原生 UDP', 'native UDP'),
  };
  if (replaced.isNotEmpty) {
    return t('提供方覆写后预计使用 $mode。', 'Expected after provider overrides · $mode.');
  }
  return t('预计使用 $mode。', 'Expected transport is $mode.');
}
