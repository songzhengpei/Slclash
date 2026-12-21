import 'dart:convert';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:flutter_test/flutter_test.dart';

Document _source(
  String type,
  String mode, {
  String password = 'old',
  bool udp = false,
}) => {
  'proxies': [
    {
      'type': type,
      'name': 'A',
      'server': '127.0.0.1',
      'port': 443,
      'udp': udp,
      if (type == 'ss') 'plugin': mode,
      if (type == 'snell')
        'obfs-opts': {
          'mode': mode,
          'host': 'example.invalid',
          'password': password,
        }
      else
        'plugin-opts': {'host': 'example.invalid', 'password': password},
    },
  ],
};

void main() {
  test('decoder aliases for credentials never become shared values', () {
    for (final name in ['paſſword', 'PASSWORD', 'short_id', 'private_Key']) {
      expect(privateOptionName(name), isTrue);
      final source = _source('ss', 'jls');
      final next = _source('ss', 'jls');
      next['proxies'][0]['plugin-opts'][name] = 'secret';
      final parts = splitNamedEdits(makeEdits(source, next).values.single)!;
      expect(parts.shared, isEmpty);
      expect(parts.restricted, isNotEmpty);
    }
  });
  for (final type in ['ss', 'snell']) {
    test(
      '$type local and restricted overrides require a known branch and decoded endpoint',
      () {
        for (final field in ['Server', 'PORT']) {
          Document withAlias(String password) {
            final doc = _source(type, 'jls', password: password);
            final row = doc['proxies'][0] as Map;
            row[field] = row.remove(field.toLowerCase());
            return doc;
          }

          final base = withAlias('old');
          final next = withAlias('new');
          final delta = makeEdits(base, next);
          final key = delta.keys.single;
          final parts = splitNamedEdits(delta[key])!;
          expect(parts.shared, isEmpty);
          final store = putEdits({}, restrictedScope('owner'), {
            key: {
              ...parts.restricted,
              'owners': ['owner'],
            },
          });
          expect(globalFor(store, 'other'), isEmpty);
          final global = globalFor(store, 'owner');
          final redirected = withAlias('old');
          redirected['proxies'][0][field] = field == 'Server'
              ? '192.0.2.3'
              : 8443;
          final ambiguous = withAlias('old');
          ambiguous['proxies'][0][field == 'Server' ? 'SERVER' : 'Port'] =
              'other';
          for (final entry in [delta, global]) {
            final shared = identical(entry, global);
            expect(
              overlayEdits(base, entry, global: shared, ownerScope: 'owner'),
              next,
            );
            for (final source in [redirected, ambiguous]) {
              final bad = <String>{};
              expect(
                overlayEdits(
                  source,
                  entry,
                  global: shared,
                  ownerScope: 'owner',
                  conflicts: bad,
                ),
                source,
              );
              expect(bad, isNotEmpty);
            }
          }
          final legacy = jsonDecode(jsonEncode(delta)) as Document;
          legacy[key]['identities']['A'].remove('pluginIdentity');
          final blocked = <String>{};
          expect(overlayEdits(base, legacy, conflicts: blocked), base);
          expect(blocked, isNotEmpty);
        }
      },
    );
    test('$type plugin password only follows the same transport', () {
      final base = _source(type, 'jls');
      final delta = makeEdits(base, _source(type, 'jls', password: 'new'));
      expect(overlayEdits(base, delta), _source(type, 'jls', password: 'new'));
      expect(
        overlayEdits(_source(type, 'jls', udp: true), delta),
        _source(type, 'jls', udp: true, password: 'new'),
      );
      final next = _source(type, 'restls');
      final conflicts = <String>{};
      expect(overlayEdits(next, delta, conflicts: conflicts), next);
      expect(conflicts, isNotEmpty);
      expect(jsonEncode(conflicts.toList()), isNot(contains('new')));
    });
  }
  test('a Snell mode switch cannot collect new upstream credentials', () {
    final source = _source('snell', 'jls');
    final replacement = _source('snell', 'tls');
    replacement['proxies'][0]['obfs-opts'] = {'mode': 'tls'};
    final delta = makeEdits(source, replacement);
    expect(overlayEdits(source, delta), replacement);
    final fresh = _source('snell', 'jls');
    fresh['proxies'][0]['obfs-opts']['username'] = 'additional';
    final conflicts = <String>{};
    expect(overlayEdits(fresh, delta, conflicts: conflicts), fresh);
    expect(conflicts, isNotEmpty);
    expect(jsonEncode(delta), isNot(contains('old')));
  });
}
