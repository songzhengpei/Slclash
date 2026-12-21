import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/runtime_packets.dart';
import 'package:fl_clash/views/config/runtime_field_spec.dart';
import 'package:flutter_test/flutter_test.dart';

String _en(String zh, String en) => en;

RuntimeProtocolDraft _draft(
  String type,
  Document values, {
  Document? provider,
}) {
  final row = <String, dynamic>{
    'name': 'sample',
    'type': type,
    'port': 443,
    'server': '127.0.0.1',
    'udp': true,
    if (type == 'ss') ...{'cipher': 'aes-128-gcm', 'password': 'local-pass'},
    if (type == 'tuic') 'token': 'local-token',
    ...values,
  };
  if (provider == null) {
    return RuntimeProtocolDraft(
      {
        'proxies': [row],
      },
      ['proxies', '0'],
    );
  }
  return RuntimeProtocolDraft(
    {
      'proxy-providers': {
        'a/b': {
          'type': 'inline',
          ...provider,
          'payload': [row],
        },
      },
    },
    ['proxy-providers', 'a/b', 'payload', '0'],
  );
}

String _hint(RuntimeProtocolDraft d) => d.packetGroup(_en)!.hint;

void main() {
  final fixtures =
      jsonDecode(
            File('core/testdata/runtime_packet_modes.json').readAsStringSync(),
          )
          as List;
  test('packet mode fixture inventory', () => expect(fixtures, hasLength(28)));
  for (final (index, row) in fixtures.indexed) {
    test('constructor fixture $index · ${row['type']}', () {
      for (final provider in <Document?>[null, {}]) {
        final d = _draft(row['type'], row['options'], provider: provider);
        final original = jsonEncode(d.row);
        final hint = _hint(d);
        final field = d.field(packetFields[d.row['type']]!.first);
        expect(field.packetNotice(_en), hint);
        if (row['expected'] == 'invalid') {
          expect(hint, contains('Invalid'));
          expect(d.validate()?.field, packetVersionKey(row['type']));
          expect(
            packetPreflightIssue(d.root),
            endsWith(packetVersionKey(row['type'])!),
          );
        } else {
          expect(hint, contains(row['expected']));
          expect(packetPreflightIssue(d.root), isNull);
        }
        expect(jsonEncode(d.row), original);
      }
    });
  }
  test('versions match weak integer decoding without changing the source', () {
    for (final (raw, version) in <(dynamic, int?)>[
      (null, 0),
      (0, 0),
      (1, 1),
      (2, 2),
      (2.1, 2),
      ('02', 2),
      ('+0b_10', 2),
      ('-0', 0),
      ('0x0_2', 2),
      ('0o1', 1),
      ('0x00000000000000000001', 1),
      ('01_0', null),
      ('0b2', null),
      ('', null),
      (' 2', null),
      ('0__2', null),
      ('2_', null),
      ('1.0', null),
      (true, null),
      ('3', null),
      ('-1', null),
      ('0xffffffffffffffff', null),
    ]) {
      expect(packetVersionNumber(raw), version, reason: '$raw');
    }
  });
  test('provider overrides precede encoding without replacing node fields', () {
    final d = _draft(
      'ss',
      {'udp': false, 'udp-over-tcp': false},
      provider: {
        'Override': {'udp': 1, 'UDP-OVER-TCP': true},
      },
    );
    expect(_hint(d), contains('UDP over TCP v1'));
    expect(d.available('udp-over-tcp-version'), isTrue);
    expect(d.row['udp-over-tcp'], false);
    final hidden = _draft(
      'ss',
      {'udp-over-tcp': true},
      provider: {
        'override': {'udp': false, 'udp_over_tcp': false},
      },
    );
    expect(_hint(hidden), contains('UDP is off'));
    expect(hidden.available('udp-over-tcp-version'), isTrue);
    final expr = _draft(
      'ss',
      {'udp-over-tcp-version': 5},
      provider: {
        'override': {
          'override-expr': ['PRIVATE'],
        },
      },
    );
    expect(_hint(expr), contains('unverified'));
    expect(_hint(expr), isNot(contains('PRIVATE')));
    expect(packetPreflightIssue(expr.root), isNull);
    expect(expr.validate(), isNull);
  });
  test(
    'ambiguous aliases stay unverified and canonical input takes priority',
    () {
      final d = _draft('vmess', {
        'PACKET_ENCODING': 'PRIVATE',
        'packet_encoding': 'xudp',
      });
      expect(_hint(d), contains('unverified'));
      expect(_hint(d), isNot(contains('PRIVATE')));
      expect(d.available('packet-encoding'), false);
      expect(
        d.packetGroup(_en)!.keys,
        containsAll(['PACKET_ENCODING', 'packet_encoding']),
      );
      d.row['packet-encoding'] = 'packet';
      expect(_hint(d), contains('PacketAddr'));
      expect(
        d.field('packet_encoding').decoderNote(_en),
        contains('precedence'),
      );
    },
  );
  test('do not create a competing UDP selector for an existing alias', () {
    final d = _draft('ss', {'UDP_OVER_TCP': 1, 'udp_over_tcp_version': '02'});
    final names = runtimeSuggestedFields(d.root, d.path).toList();
    expect(names, isNot(contains('udp-over-tcp')));
    expect(names, isNot(contains('udp-over-tcp-version')));
    expect(d.packetGroup(_en)!.keys, contains('udp_over_tcp_version'));
    expect(_hint(d), contains('v2'));
  });
  test(
    'inactive relay mode remains in the row and returns after disabling UoT',
    () {
      final d = _draft('tuic', {
        'udp-over-stream': true,
        'udp-relay-mode': 'quic',
      });
      expect(d.available('udp-relay-mode'), false);
      expect(d.field('udp-relay-mode').decoderNote(_en), contains('Unused'));
      expect(_hint(d), contains('v1'));
      d.row['udp-over-stream'] = false;
      expect(_hint(d), contains('unidirectional'));
      expect(d.row['udp-relay-mode'], 'quic');
    },
  );
  test(
    'invalid flag and SMUX aliases never produce a transport prediction',
    () {
      expect(_hint(_draft('vmess', {'udp': 'PRIVATE'})), contains('types'));
      expect(
        _hint(
          _draft('ss', {
            'smux': {'Enabled': 1, 'ENABLED': 0},
          }),
        ),
        contains('unverified'),
      );
    },
  );
  for (final (key, value) in [
    ('filter', '^visible'),
    ('exclude-filter', 'sample'),
    ('Exclude-TYPE', 'dns|SS'),
  ]) {
    test('defer unselected provider version $key to the core', () {
      final d = _draft(
        'ss',
        {'udp-over-tcp-version': 3},
        provider: {key: value},
      );
      expect(
        _hint(d),
        contains(key == 'Exclude-TYPE' ? 'Excluded' : 'unverified'),
      );
      expect(d.validate(), isNull);
      expect(packetPreflightIssue(d.root), isNull);
      expect(
        d.field('udp-over-tcp-version').decoderNote(_en),
        contains('provider'),
      );
    });
  }
  test('shadowed duplicate keeps first selected row after type exclusions', () {
    const invalid = {'name': 'same', 'type': 'ss', 'udp-over-tcp-version': 3};
    for (final type in ['inline', 'http', 'file']) {
      final p = <String, dynamic>{
        'type': type,
        'payload': [
          {'name': 'same', 'type': 'http'},
          invalid,
        ],
      };
      final doc = {
        'proxy-providers': {'PRIVATE': p},
      };
      expect(packetPreflightIssue(doc), isNull);
      p['exclude-type'] = 'HTTP';
      expect(
        packetPreflightIssue(doc),
        'proxy-providers[0].payload[1].udp-over-tcp-version',
      );
      p.remove('exclude-type');
      p['exclude_type'] = 'HTTP';
      expect(packetPreflightIssue(doc), isNull);
    }
  });
}
