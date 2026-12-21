import 'dart:convert';

import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:flutter_test/flutter_test.dart';

Document _doc(String type, Document fields) => {
  'proxies': [
    {
      'name': 'a',
      'type': type,
      'server': 'proxy.invalid',
      'port': 443,
      'username': 'first',
      'password': 'untouched',
      ...fields,
    },
  ],
};

void main() {
  for (final type in ['http', 'socks5', 'gost-relay', 'ssh', 'trusttunnel']) {
    for (final (key, from, to) in <(String, dynamic, dynamic)>[
      ('username', 'first', 'second'),
      if (type == 'ssh') ...[
        ('host-key', ['old host'], ['new host']),
        ('private-key', 'old key', 'new key'),
      ] else ...[
        ('Skip_Cert_Verify', false, true),
        ('fingerprint', 'a' * 64, 'b' * 64),
        if (type == 'trusttunnel')
          ('quic', true, false)
        else
          ('tls', true, false),
        if (type == 'gost-relay') ('forward', false, true),
      ],
    ]) {
      test(
        '$type $key cannot move stored credentials or redirect new ones',
        () {
          final base = _doc(type, {key: from});
          final target = _doc(type, {key: to});
          final edited = _doc(type, {key: from, 'password': 'saved'});
          final local = makeEdits(base, edited);
          final switched = makeEdits(base, target);
          final legacy = jsonDecode(jsonEncode(local)) as Document;
          final old = makeEdits(
            _doc('ss', {}),
            _doc('ss', {'password': 'saved'}),
          );
          legacy.values.single['identities']['a']['peer'] =
              old.values.single['identities']['a']['peer'];
          expect(overlayEdits(base, legacy), base);
          final name = local.keys.single;
          expect(jsonEncode(local), isNot(contains('old key')));
          expect(jsonEncode(local), isNot(contains('untouched')));
          final parts = splitNamedEdits(local.values.single)!;
          expect(parts.shared, isEmpty);
          final store = putEdits({}, restrictedScope('local'), {
            name: {
              ...parts.restricted,
              'owners': ['local'],
            },
          });
          expect(globalFor(store, 'other'), isEmpty);
          final shared = splitNamedEdits(switched.values.single)!.shared;
          if (shared.isNotEmpty) {
            final combined = globalFor(
              putEdits(store, globalScope, {name: shared}),
              'local',
            );
            final errors = <String>{};
            expect(
              overlayEdits(
                base,
                combined,
                global: true,
                ownerScope: 'local',
                conflicts: errors,
              ),
              base,
            );
            expect(errors, isNotEmpty);
            final public = overlayEdits(base, {name: shared}, global: true);
            expect(public, target);
            expect(overlayEdits(public, local), target);
          }
          for (final global in [true, false]) {
            Document apply(Document source, Set<String> bad) => overlayEdits(
              source,
              global ? globalFor(store, 'local') : local,
              global: global,
              ownerScope: 'local',
              conflicts: bad,
            );
            expect(apply(base, {}), edited);
            expect(
              apply(_doc(type, {key: from, 'udp': true}), {}),
              _doc(type, {key: from, 'udp': true, 'password': 'saved'}),
            );
            final bad = <String>{};
            expect(apply(target, bad), target);
            expect(bad, isNotEmpty);
            expect(jsonEncode(bad.toList()), isNot(contains('saved')));
          }
          final changed = _doc(type, {key: from, 'password': 'updated'});
          final bad = <String>{};
          expect(overlayEdits(base, switched), target);
          expect(overlayEdits(changed, switched, conflicts: bad), changed);
          expect(bad, isNotEmpty);
          final combined = makeEdits(
            base,
            _doc(type, {key: to, 'password': 'saved'}),
          );
          expect(splitNamedEdits(combined.values.single)!.shared, isEmpty);
        },
      );
    }
  }
  test('http header overrides do not follow a switch to cleartext', () {
    final original = _doc('http', {'tls': true, 'password': ''});
    final edited = _doc('http', {
      'password': '',
      'tls': true,
      'headers': {'Proxy-Authorization': 'local-only'},
    });
    final clear = _doc('http', {'tls': false, 'password': ''});
    final edit = makeEdits(original, edited);
    expect(overlayEdits(clear, edit), clear);
    expect(overlayEdits(original, edit), edited);
  });

  for (final key in ['Proxy-Authorization', 'proxy-authorization']) {
    test('HTTP custom $key and Basic do not merge across updates', () {
      Document http(Document fields) {
        final doc = _doc('http', {'tls': true, ...fields});
        if (!fields.containsKey('password')) {
          doc['proxies'][0].remove('password');
        }
        return doc;
      }

      final empty = http({});
      final custom = http({
        'headers': {key: 'custom'},
      });
      final basic = http({'password': 'account'});
      for (final (base, target, incoming) in [
        (empty, custom, basic),
        (empty, basic, custom),
        (
          basic,
          empty,
          http({
            'headers': {key: 'new'},
            'password': 'account',
          }),
        ),
        (
          basic,
          http({'password': ''}),
          http({
            'headers': {key: 'new'},
            'password': 'account',
          }),
        ),
      ]) {
        final edits = makeEdits(base, target);
        final bad = <String>{};
        expect(overlayEdits(base, edits), target);
        expect(overlayEdits(incoming, edits, conflicts: bad), incoming);
        expect(bad, isNotEmpty);
      }
      expect(
        overlayEdits(
          http({
            'headers': {'User-Agent': 'updated'},
          }),
          makeEdits(empty, basic),
        ),
        http({
          'headers': {'User-Agent': 'updated'},
          'password': 'account',
        }),
      );
    });
  }
}
