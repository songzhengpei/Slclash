import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const empty = ConfigOverrides.empty();
  const owner = '9:owner';
  test(
    'both structured scopes validate ranges, enum names and UA credentials',
    () {
      for (final entry in {
        for (final key in ['mixed-port', 'port', 'socks-port'])
          key: [-1, 80, 1023, 65536, '1234'],
        'external-controller': [
          '0.0.0.0:9090',
          '127.0.0.1:0',
          '127.0.0.1:65536',
          '127.0.0.1:99999',
        ],
        'keep-alive-interval': [-1, 3601, 1.5, '30'],
        'log-level': ['warn', 'DEBUG', true],
        'geodata-loader': ['memory', 'default', 1],
        'find-process-mode': ['on', 'never', false],
        'global-ua': [
          ' ',
          'abc\r',
          'a\nb',
          'a%0Ab',
          'x%40host',
          'user:pass',
          'Basic YWJj',
          'secret=abc',
          'token%3Dabc',
        ],
      }.entries) {
        for (final invalid in entry.value) {
          expect(empty.setField(entry.key, invalid), same(empty));
          expect(empty.setField(entry.key, invalid, scope: owner), same(empty));
          expect(
            ConfigOverrides.fromJson({
              'global': {entry.key: invalid},
            }),
            empty,
          );
        }
      }
      for (final entry in {
        for (final key in ['mixed-port', 'port', 'socks-port'])
          key: [0, 1024, 65535],
        'external-controller': ['', '127.0.0.1:1', '127.0.0.1:65535'],
        'keep-alive-interval': [0, 3600],
        'log-level': ['silent', 'error', 'warning', 'info', 'debug'],
        'geodata-loader': ['memconservative', 'standard'],
        'find-process-mode': ['strict', 'always', 'off'],
        'global-ua': [
          'SlClash',
          'clash.meta',
          'clash-verge/v2.4.2',
          'Custom/1.0 (+https://example.org)',
        ],
      }.entries) {
        for (final value in entry.value) {
          expect(empty.setField(entry.key, value).global[entry.key], value);
          expect(
            empty
                .setField(entry.key, value, scope: owner)
                .profiles[owner]!
                .fields[entry.key],
            value,
          );
        }
      }
    },
  );

  test(
    'invalid auth collections never reach the ports preview or offline save',
    () {
      for (final invalid in [
        'text',
        [1],
        [
          {'user': 'foo'},
        ],
      ]) {
        expect(
          empty.setField('authentication', invalid, scope: owner),
          same(empty),
        );
        expect(
          () => synthesizeEffectiveConfig(source: {'authentication': invalid}),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'invalid source controller is constrained without changing the configured address',
    () {
      final config = synthesizeEffectiveConfig(
        source: const {'external-controller': '127.0.0.1:99999'},
      );
      final field = config.field<String>(['external-controller']);
      expect(field.value, isEmpty);
      expect(field.configuredValue, '127.0.0.1:99999');
      expect(field.constraint, isNotNull);
    },
  );
}
