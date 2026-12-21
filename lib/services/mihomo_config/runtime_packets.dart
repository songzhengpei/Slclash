import 'decoder_key.dart';
import 'runtime_provider_selection.dart';

const packetFields = {
  'vmess': ['udp', 'packet-encoding', 'packet-addr', 'xudp'],
  'vless': ['udp', 'packet-encoding', 'packet-addr', 'xudp'],
  'ss': ['udp', 'udp-over-tcp', 'udp-over-tcp-version'],
  'tuic': ['udp-over-stream', 'udp-over-stream-version', 'udp-relay-mode'],
};

String? packetVersionKey(Object? type) => switch (type) {
  'ss' => 'udp-over-tcp-version',
  'tuic' => 'udp-over-stream-version',
  _ => null,
};

// structure.Decoder uses ParseInt(base 0) for strings, and truncates floats.
// Only 0, 1 and 2 are accepted by NewShadowSocks and NewTuic. The spelling
// stays in the draft, including base prefixes and quoted leading zeroes.
int? packetVersionNumber(Object? value) {
  if (value == null) return 0;
  if (value is num && value.isFinite) {
    final n = value.toInt();
    return n >= 0 && n <= 2 ? n : null;
  }
  if (value is! String ||
      !RegExp(
        r'^[+-]?(?:0[bB]_?[01](?:_?[01])*|0[xXoO]_?[0-2](?:_?[0-2])*|[0-2](?:_?[0-2])*)$',
      ).hasMatch(value)) {
    return null;
  }
  final s = value
      .toLowerCase()
      .replaceFirst(RegExp(r'^[+-]'), '')
      .replaceAll('_', '');
  final binary = s.startsWith('0b');
  final digits = s
      .replaceFirst(RegExp(r'^0[box]'), '')
      .replaceFirst(RegExp(r'^0+'), '');
  if (digits.isEmpty) return 0;
  if (value.startsWith('-')) return null;
  if (digits == '1') return 1;
  return digits == (binary ? '10' : '2') ? 2 : null;
}

String? packetVersionIssue(Map row) {
  final field = packetVersionKey(row['type']);
  if (field == null) return null;
  final match = decoderKey(row, field);
  if (match.ambiguous) return field;
  return packetVersionNumber(row[match.key]) == null ? field : null;
}

// A provider override expression runs before ParseProxy and can change even
// the protocol. Do not execute it or claim to have evaluated its output.
({Map? values, bool unknown}) packetOverride(Map? provider) {
  if (provider == null) return (values: null, unknown: false);
  final match = decoderKey(provider, 'override', replaceUnderscores: false);
  final values = provider[match.key];
  if (match.ambiguous || values != null && values is! Map) {
    return (values: null, unknown: true);
  }
  if (values is! Map) return (values: null, unknown: false);
  final expr = decoderKey(values, 'override-expr', replaceUnderscores: false);
  final v = values[expr.key];
  return (
    values: values,
    unknown: expr.ambiguous || v != null && (v is! List || v.isNotEmpty),
  );
}

String? packetPreflightIssue(Map doc) {
  String? check(dynamic list, String section, [Map? provider]) {
    final selection = provider == null
        ? null
        : ProviderSelectionCheck(provider);
    if (list is! List) return null;
    for (final (index, row) in list.indexed) {
      if (row is! Map) continue;
      if (selection != null &&
          selection.next(row) != ProviderSelection.candidate) {
        continue;
      }
      final issue = packetVersionIssue(row);
      if (issue != null) return '$section[$index].$issue';
    }
    return null;
  }

  final direct = check(doc['proxies'], 'proxies');
  if (direct != null) return direct;
  final sources = doc['proxy-providers'];
  if (sources is Map) {
    for (final (i, source) in sources.values.indexed) {
      if (source is! Map || packetOverride(source).unknown) continue;
      final issue = check(
        source['payload'],
        'proxy-providers[$i].payload',
        source,
      );
      if (issue != null) return issue;
    }
  }
  return null;
}
