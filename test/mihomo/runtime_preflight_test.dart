import 'package:fl_clash/services/mihomo_config/runtime_preflight.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const source = (source: <String, dynamic>{}, normalized: <String, dynamic>{});
  const input = RuntimeInput(source, {}, '1/a', version: 'first');
  test(
    'TUIC YAML trial reports only a safe path and skips invalid credentials',
    () async {
      const bad = {'type': 'tuic', 'uuid': 'PRIVATE', 'password': 'PRIVATE'};
      for (final (fields, expected) in <(Document, String)>[
        (
          {
            'proxies': [bad],
          },
          'proxies[0].uuid',
        ),
        (
          {
            'listeners': [
              {
                'type': 'tuic',
                'users': {'PRIVATE': 'x'},
              },
            ],
          },
          'listeners[0].users',
        ),
        (
          {
            'tuic-server': {
              'enable': true,
              'token': [''],
            },
          },
          'tuic-server.token',
        ),
        (
          {
            'proxy-providers': {
              'PRIVATE': {
                'type': 'inline',
                'payload': [bad],
              },
            },
          },
          'proxy-providers[0].payload[0].uuid',
        ),
      ]) {
        final preview = RuntimeDocument(input, {}, fields, {}, false, false);
        await expectLater(
          validatePreview(
            preview,
            2,
            (_) async => fail('invalid auth forwarded'),
          ),
          throwsA(
            isA<InvalidDraft>().having((e) => e.field, 'field', expected),
          ),
        );
      }
      const active = RuntimeDocument(
        input,
        {},
        {
          'proxies': [
            {...bad, 'Token': 'active'},
          ],
          'tuic-server': {
            'enable': false,
            'token': [''],
          },
        },
        {},
        false,
        false,
      );
      await validatePreview(active, 2, (_) async => '');
    },
  );
  const doc = RuntimeDocument(input, {}, {}, {}, false, false);
  const other = RuntimeDocument(
    RuntimeInput(source, {}, '2/b', version: 'second'),
    {},
    {'other': true},
    {},
    false,
    false,
  );
  test('preview reuse requires exact source, script and owner', () {
    final key = sourceVersion([1, 2], 'a');
    final original = RuntimeInput(
      source,
      {},
      '1/a',
      version: key,
      script: true,
      scriptResult: {'x': true},
    );
    expect(original.reuseScript('1/a', key)['x'], true);
    for (final (owner, version) in [
      ('1/a', sourceVersion([1, 2], 'b')),
      ('1/a', sourceVersion([2, 1], 'a')),
      ('1/b', key),
    ]) {
      expect(
        () => original.reuseScript(owner, version),
        throwsA(isA<UnverifiedScript>()),
      );
    }
  });
  test(
    'explicit DNS choice takes precedence over global and legacy fallback',
    () {
      final store = {
        dnsTemplateKey(globalScope): {'override': true},
        dnsTemplateKey('1/a'): {'override': false},
      };
      expect(useDnsTemplate(store, '1/a', true), false);
      expect(useDnsTemplate(store, '2/b', false), true);
      expect(useDnsTemplate({}, '2/b', true), true);
    },
  );
  var checks = 0;
  Future<void> run({
    String error = '',
    bool current = true,
    bool script = false,
    bool allow = false,
    RuntimeDocument second = other,
  }) async {
    checks = 0;
    await preflightProfiles(
      profiles: [1, 2],
      active: 1,
      original: doc,
      materialize: (id) async {
        if (id == 1) return doc;
        if (script) throw const UnverifiedScript();
        return second;
      },
      validate: (data) async {
        checks++;
        return data['other'] == true ? error : '';
      },
      current: (id, scope, version) async => id == 1 || current,
      acceptUnverified: (indices) async {
        expect(indices, [2]);
        return allow;
      },
    );
  }

  test(
    'second profile rejects invalid target and redacts unexpected messages',
    () async {
      for (final (input, output) in [
        ('rules[8]', 'rules[8]'),
        ('ntp.interval', 'ntp.interval'),
        ('tunnels[1].address', 'tunnels[1].address'),
        ('tunnels[2].PRIVATE', 'core'),
        ('vmess-config', 'vmess-config'),
        ('tuic-server.listen', 'tuic-server.listen'),
        ('ntp.interval.PRIVATE', 'core'),
        ('PRIVATE', 'core'),
      ]) {
        await expectLater(
          run(error: input),
          throwsA(
            isA<InvalidDraft>()
                .having((e) => e.ordinal, 'ordinal', 2)
                .having((e) => e.field, 'field', output),
          ),
        );
        expect(checks, 2);
      }
    },
  );
  test('recheck the owner and snapshot after the last profile', () async {
    await expectLater(run(current: false), throwsA(isA<StaleDraft>()));
    await run();
    expect(checks, 2);
  });
  test(
    'unavailable script requires a separate confirmation and is never run',
    () async {
      await expectLater(run(script: true), throwsA(isA<UnverifiedScript>()));
      await run(script: true, allow: true);
      expect(checks, 1);
    },
  );
  test('global edits blocked by missing provider in another profile', () async {
    final b = RuntimeDocument(other.input, {}, {}, {'provider'}, false, false);
    await expectLater(
      run(second: b),
      throwsA(isA<InvalidDraft>().having((e) => e.field, 'field', 'conflict')),
    );
  });
}
