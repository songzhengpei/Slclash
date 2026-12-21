import 'dart:convert';

import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:flutter_test/flutter_test.dart';

Document _config(String type, Document fields) => {
  'proxies': [
    {
      'name': 'A',
      'type': type,
      'server': 'example.invalid',
      'port': 443,
      'password': 'old',
      ...fields,
    },
  ],
};

void main() {
  test(
    'legacy or ambiguous endpoint identity cannot authorize a TUIC password',
    () {
      final base = _config('tuic', {});
      final next = _config('tuic', {'password': 'local'});
      final edit = makeEdits(base, next);
      final old = makeEdits(
        _config('trojan', {}),
        _config('trojan', {'password': 'local'}),
      );
      final identity = edit.values.single['identities']['A'];
      identity['peer'] = old.values.single['identities']['A']['peer'];
      expect(overlayEdits(base, edit), base);
      final ambiguous = _config('tuic', {'IP': '192.0.2.1', 'Ip': '192.0.2.2'});
      expect(overlayEdits(ambiguous, makeEdits(base, next)), ambiguous);
    },
  );

  for (final clear in [true, false]) {
    test(
      'TUIC switching off token (clear=$clear) cannot activate new v5 credentials',
      () {
        final base = _config('tuic', {'uuid': 'one', 'token': 'x'});
        final edits = makeEdits(
          base,
          _config('tuic', {'uuid': 'one', if (clear) 'token': ''}),
        );
        edits.values.single['owners'] = ['owner'];
        final changed = _config('tuic', {
          'uuid': 'two',
          'token': 'x',
          'password': 'changed',
        });
        for (final global in [true, false]) {
          final conflicts = <String>{};
          expect(
            overlayEdits(
              changed,
              edits,
              global: global,
              ownerScope: 'owner',
              conflicts: conflicts,
            ),
            changed,
          );
          expect(conflicts, isNotEmpty);
        }
      },
    );
  }

  for (final (type, key, from, to) in <(String, String, dynamic, dynamic)>[
    for (final protocol in ['tuic', 'hysteria2']) ...[
      (protocol, 'Skip_Cert_Verify', false, true),
      (protocol, 'name-cert-verify', 'one.example', 'two.example'),
      (protocol, 'fingerprint', 'a' * 64, 'b' * 64),
    ],
    ('hysteria2', 'ports', '443-445', '8000-9000'),
    (
      'hysteria2',
      'realm-opts',
      {'enable': true, 'server-url': 'https://one.invalid', 'realm-id': 'one'},
      {'enable': true, 'server-url': 'https://two.invalid', 'realm-id': 'one'},
    ),
    ('hysteria2', 'obfs', 'gecko', 'salamander'),
    ('mieru', 'Port_Range', '443-445', '8000-9000'),
    ('mieru', 'username', 'alice', 'bob'),
    ('tuic', 'IP', '192.0.2.1', '192.0.2.2'),
    (
      'tuic',
      'uuid',
      '8d94837f-ec84-471d-ba94-de47c1efca75',
      'f42a9287-9865-4d86-a6e8-d3a331cb491c',
    ),
  ]) {
    Document config(dynamic v, [Document extra = const {}]) => _config(type, {
      if (type == 'mieru' && key != 'username') 'port': 0,
      key: v,
      ...extra,
    });
    test('$type $key changes cannot inherit a secret override', () {
      final base = config(from), next = config(from, {'password': 'local'});
      final edits = makeEdits(base, next);
      final part = splitNamedEdits(edits.values.single)!;
      expect(part.shared, isEmpty);
      expect(jsonEncode(edits), isNot(contains('one.invalid')));
      final store = putEdits({}, restrictedScope('owner'), {
        edits.keys.single: {
          ...part.restricted,
          'owners': ['owner'],
        },
      });
      expect(globalFor(store, 'other'), isEmpty);
      for (final global in [false, true]) {
        final scoped = global ? globalFor(store, 'owner') : edits;
        Document apply(Document source, Set<String> conflicts) => overlayEdits(
          source,
          scoped,
          global: global,
          ownerScope: 'owner',
          conflicts: conflicts,
        );
        expect(apply(base, {}), next);
        expect(
          apply(config(from, {'udp': true}), {}),
          config(from, {'udp': true, 'password': 'local'}),
        );
        final conflict = <String>{};
        expect(apply(config(to), conflict), config(to));
        expect(conflict, isNotEmpty);
      }
    });
    test('$type $key edits cannot redirect new upstream credentials', () {
      final base = config(from), next = config(to);
      final edits = makeEdits(base, next);
      expect(overlayEdits(base, edits), next);
      final updated = config(from, {'password': 'changed'});
      final conflict = <String>{};
      expect(overlayEdits(updated, edits, conflicts: conflict), updated);
      expect(conflict, isNotEmpty);
      final local = makeEdits(base, config(from, {'password': 'new-local'}));
      edits.values.single['owners'] = ['owner'];
      final globalValue = overlayEdits(
        base,
        edits,
        global: true,
        ownerScope: 'owner',
      );
      expect(globalValue, next);
      expect(overlayEdits(globalValue, local), next);
      final restricted = splitNamedEdits(local.values.single)!.restricted;
      final shared = splitNamedEdits(edits.values.single)!.shared;
      if (shared.isNotEmpty) {
        final combined = globalFor({
          globalScope: {edits.keys.single: shared},
          restrictedScope('owner'): {
            edits.keys.single: {
              ...restricted,
              'owners': ['owner'],
            },
          },
        }, 'owner');
        final errors = <String>{};
        expect(
          overlayEdits(
            base,
            combined,
            global: true,
            ownerScope: 'owner',
            conflicts: errors,
          ),
          base,
        );
        expect(errors, isNotEmpty);
      }
      final combined = makeEdits(base, config(to, {'password': 'local'}));
      expect(splitNamedEdits(combined.values.single)!.shared, isEmpty);
    });
  }
}
