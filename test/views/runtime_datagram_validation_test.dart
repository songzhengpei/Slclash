import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/views/config/runtime_field_spec.dart';
import 'package:flutter_test/flutter_test.dart';

RuntimeProtocolDraft _draft(
  String type,
  Document fields, {
  bool listener = false,
  bool inline = false,
}) {
  final row = <String, dynamic>{
    'name': 'A',
    'type': type,
    'port': 443,
    if (listener) ...{
      'certificate': 'cert',
      'private-key': 'key',
    } else
      'server': 'example.invalid',
    if (type == 'mieru') ...{
      'transport': 'TCP',
      if (listener)
        'users': {'test': 'x'}
      else ...{
        'username': 'alice',
        'password': 'x',
      },
    },
    ...fields,
  };
  if (inline) {
    return RuntimeProtocolDraft(
      {
        'proxy-providers': {
          'A': {
            'type': 'inline',
            'payload': [row],
          },
        },
      },
      ['proxy-providers', 'A', 'payload', '0'],
    );
  }
  final section = listener ? 'listeners' : 'proxies';
  return RuntimeProtocolDraft(
    {
      section: [row],
    },
    [section, '0'],
  );
}

void main() {
  test('Mieru listener needs at least one port', () {
    final d = _draft('mieru', {}, listener: true);
    d.row.remove('port');
    expect(d.validate()?.field, 'port');
    d.row['port'] = '8000-8002';
    expect(d.validate(), isNull);
  });
  test('TUIC authentication uses decoded aliases and normalized UUID keys', () {
    const id = 'd7dcb6ab-548a-4522-afc3-41f1c347fe23';
    final raw = id.replaceAll('-', '').toUpperCase();
    for (final uuid in [id, raw, '{$raw}', 'urn:uuid:$id']) {
      final d = _draft('tuic', {'UUID': uuid, 'password': 'x'});
      expect(d.validate(), isNull);
      d.row['Token'] = 'x';
      expect(d.validate()?.problem, ProtocolProblem.conflict);
    }
    expect(
      _draft('tuic', {'uuid': 'invalid', 'password': 'x'}).validate()?.field,
      'uuid',
    );
    expect(
      _draft('tuic', {'TOKEN': 'x', 'Token': 'y'}).validate()?.field,
      'token',
    );
    for (final users in [
      {'invalid': 'x'},
      {id: 'x', raw: 'y'},
      {id: 'x', 'urn:uuid:$id': 'y'},
    ]) {
      expect(
        _draft('tuic', {'users': users}, listener: true).validate()?.field,
        'users',
      );
    }
    for (final value in ['', null]) {
      expect(
        _draft('tuic', {
          'token': [value],
        }, listener: true).validate()?.field,
        'token',
      );
    }
  });

  for (final target in ['proxy', 'listener', 'inline']) {
    RuntimeProtocolDraft draft(Document data) => _draft(
      'hysteria2',
      data,
      listener: target == 'listener',
      inline: target == 'inline',
    );
    test(
      '$target HY2 selector keeps obfs credentials in the chosen branch',
      () {
        final d = draft({
          'obfs': 'gecko',
          'obfs-password': 'one',
          'obfs-min-packet-size': 800,
        });
        d.select('obfs', 'salamander');
        expect(d.row.containsKey('obfs-password'), isFalse);
        expect(d.row.containsKey('obfs-min-packet-size'), isFalse);
        expect(d.validate()?.field, 'obfs-password');
        d.row['obfs-password'] = 'two';
        d.select('obfs', '');
        expect(d.row['obfs'], '');
        expect(d.validate(), isNull);
        expect(d.available('obfs-password'), isFalse);
        d.select('obfs', 'gecko');
        expect(d.row, d.original);
        d.select('obfs', 'salamander');
        expect(d.row['obfs-password'], 'two');
        final alias = draft({'obfs': 'gecko', 'Obfs_Password': 'inherited'});
        expect(selectorNeedsYaml(alias.root, [...alias.path, 'obfs']), isTrue);
        alias.select('obfs', '');
        expect(alias.row, alias.original);
      },
    );
    test('$target HY2 only offers and validates active packet sizes', () {
      final d = draft({
        'obfs': 'salamander',
        'obfs-password': 'x',
        'obfs-min-packet-size': 3000,
      });
      expect(d.validate(), isNull);
      expect(
        runtimeSuggestedFields(d.root, d.path),
        isNot(contains('obfs-max-packet-size')),
      );
      expect(d.row['obfs-min-packet-size'], 3000);
      expect(
        draft({'obfs': 'other', 'obfs-password': 'x'}).validate()?.field,
        'obfs',
      );
      for (final (a, b, valid) in [
        (0, 0, true),
        (0, 511, false),
        (1201, 0, false),
        (2048, 2048, true),
        (1, 2049, false),
        (-1, 1, false),
      ]) {
        expect(
          draft({
                'obfs': 'gecko',
                'obfs-password': 'x',
                'obfs-min-packet-size': a,
                'obfs-max-packet-size': b,
              }).validate() ==
              null,
          valid,
          reason: '$a/$b',
        );
      }
    });
    test('$target HY2 active realm checks', () {
      final opts = <String, dynamic>{'enable': true};
      ProtocolIssue? check() => draft({'realm-opts': opts}).validate();
      expect(check()?.field, 'realm-opts.server-url');
      opts['server-url'] = 'https://relay.invalid';
      if (target == 'listener') {
        expect(check()?.field, 'realm-opts.realm-id');
        opts['realm-id'] = 'test';
        expect(check()?.field, 'realm-opts.stun-servers');
        opts['stun-servers'] = ['example.invalid:3478'];
      } else {
        expect(
          draft({'realm-opts': opts, 'ports': '443'}).validate()?.problem,
          ProtocolProblem.conflict,
        );
      }
      expect(check(), isNull);
    });
  }
  test('hopping ports may supplement or replace the single port', () {
    RuntimeProtocolDraft h(Document f) => _draft('hysteria2', f);
    expect(
      h({
        'port': 0,
        'ports': '443/8443-8444',
        'hop-interval': '0-30',
      }).validate(),
      isNull,
    );
    expect(h({'port': 0}).validate(), isNotNull);
    expect(
      h({'ports': '443', 'hop-interval': '10,20'}).validate()?.field,
      'hop-interval',
    );
    expect(h({'hop-interval': 'inactive'}).validate(), isNull);
    expect(h({}).available('hop-interval'), isFalse);
  });
  test(
    'Mieru zero port with range, strict enum names and listener idle timeout',
    () {
      RuntimeProtocolDraft m(Document f) => _draft('mieru', f);
      expect(m({'port': 0, 'port-range': '3000-3001'}).validate(), isNull);
      expect(
        m({'port-range': '3000-3001'}).validate()?.problem,
        ProtocolProblem.conflict,
      );
      for (final key in ['handshake-mode', 'multiplexing']) {
        expect(m({key: 'nonexistent'}).validate()?.field, key);
        expect(m({key: ''}).validate(), isNull);
      }
      for (final value in [0, 59, 60]) {
        expect(
          _draft('mieru', {
                'tcp-idle-timeout': value,
              }, listener: true).validate() ==
              null,
          value != 59,
        );
      }
    },
  );
  test(
    'TUIC validates UoT version even while dormant and keeps listener auth alternatives',
    () {
      for (final v in [0, 1, 2, 3]) {
        final d = _draft('tuic', {'token': 'x', 'udp-over-stream-version': v});
        expect(d.validate() == null, v != 3);
        expect(d.available('udp-over-stream-version'), isFalse);
        expect(d.available('request-timeout'), isTrue);
        expect(d.available('bbr-profile'), isFalse);
      }
      final l = _draft('tuic', {
        'token': ['x'],
        'users': {'c02014cd-058e-4416-8e74-92f85ac84c0a': 'x'},
      }, listener: true);
      expect(l.validate(), isNull);
      expect(l.available('bbr-profile'), isTrue);
    },
  );
}
