import 'dart:convert';

import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/services/mihomo_config/source_config.dart';
import 'package:flutter_test/flutter_test.dart';

const _switches = ['override-destination', 'force-dns-mapping', 'parse-pure-ip'];
const _lists = ['skip-domain', 'force-domain', 'skip-src-address', 'skip-dst-address'];
const _scope = '9:owner';
const _empty = ConfigOverrides.empty();
const _sniff = ['sniffer', 'sniff'];
const _http = {
  'ports': ['80', '8080-8880'],
  'override-destination': false,
};

void _reject(String field, dynamic value) {
  final key = 'sniffer.$field';
  final imported = ConfigOverrides.fromJson({
    'global': {key: value},
  });
  expect(imported.global, isEmpty, reason: '$key: $value');
  expect(_empty.setField(key, value), same(_empty), reason: '$key: $value');
}

void main() {
  test('virtual core defaults stay out of minimal YAML and never override false', () {
    final minimal = synthesizeEffectiveConfig(
      source: {},
      normalized: {
        'sniffer': {
          'override-destination': false,
          'skip-domain': ['ignored'],
        },
      },
    );
    expect(parseMihomoSourceConfig(minimal.yaml)['sniffer'], {'enable': false});
    expect(minimal.field<bool>(['sniffer', 'enable']).value, isFalse);
    for (final name in _switches) {
      final path = ['sniffer', name];
      final field = minimal.field<bool>(path);
      expect(field.value, isTrue);
      expect(field.configuredValue, isTrue);
      expect(field.source, FieldSource.coreDefault);
      expect(field.sourceValue, isNull);
      expect(field.appDefaultValue, isNull);
      expect(minimal.field<dynamic>(path).configuredValue, isTrue);
      final overridden = synthesizeEffectiveConfig(
        source: {},
        overrides: _empty.setField('sniffer.$name', false),
      );
      expect(overridden.field<bool>(path).value, isFalse);
      expect(overridden.field<bool>(path).source, FieldSource.globalOverride);
      expect(parseMihomoSourceConfig(overridden.yaml)['sniffer'], {'enable': false, name: false});
    }
    for (final name in _lists) {
      final field = minimal.field<List<String>>(['sniffer', name]);
      expect(field.value, isEmpty);
      expect(field.source, FieldSource.coreDefault);
    }
    expect(minimal.field<Map<String, dynamic>>(_sniff).value, isEmpty);
  });

  test('all eight fields round trip through frozen shared settings and typed previews', () {
    final shared = <String, dynamic>{
      for (final name in _switches) 'sniffer.$name': false,
      'sniffer.skip-domain': ['+.example.org', 'geosite:cn'],
      'sniffer.force-domain': ['*.test', 'rule-set:office'],
      'sniffer.skip-src-address': ['10.0.0.0/8', '::/0'],
      'sniffer.skip-dst-address': ['192.0.2.1/32', '2001:db8::1/128'],
      'sniffer.sniff': {
        'HTTP': _http,
        'TLS': {
          'ports': ['443'],
        },
        'QUIC': {
          'ports': ['443', '8443'],
        },
      },
    };
    final edits = ConfigOverrides.fromJson(jsonDecode(jsonEncode({'global': shared})));
    expect(edits.global, shared);
    final config = synthesizeEffectiveConfig(source: {}, overrides: edits);
    final output = parseMihomoSourceConfig(config.yaml)['sniffer'];
    for (final entry in shared.entries) {
      final path = entry.key.split('.');
      final field = config.field<dynamic>(path);
      expect(field.source, FieldSource.globalOverride);
      expect(field.configuredValue, entry.value);
      expect(output[path.last], entry.value);
    }
    for (final name in _lists) {
      expect(config.field<List<String>>(['sniffer', name]).configuredValue, shared['sniffer.$name']);
    }
    final protocols = config.field<Map<String, dynamic>>(_sniff).configuredValue;
    expect(protocols['HTTP'], isA<Map<String, dynamic>>());
    expect(protocols['HTTP']['ports'], isA<List<String>>());
    expect(config.field<bool>([..._sniff, 'HTTP', 'override-destination']).value, isFalse);
    expect(() => edits.global['sniffer.sniff']['HTTP']['ports'].add('443'), throwsUnsupportedError);
  });

  test('structured sniff edits remove omitted protocols without mutating the source or shared map', () {
    const source = {
      'sniffer': {
        'enable': true,
        'force-dns-mapping': false,
        'skip-domain': ['+.local'],
        'sniff': <dynamic, dynamic>{
          'HTTP': {
            'ports': [80, '8080-8880'],
            'override-destination': false,
          },
          'TLS': {
            'ports': [443],
          },
        },
      },
    };
    EffectiveConfig resolve(ConfigOverrides edits) =>
        synthesizeEffectiveConfig(source: source, overrides: edits, scopeKey: _scope);
    final original = resolve(_empty);
    final raw = original.field<Map<String, dynamic>>(_sniff);
    expect(raw.source, FieldSource.profile);
    expect(raw.value['HTTP'], _http);
    expect(raw.sourceValue!['HTTP']['ports'], [80, '8080-8880']);
    final ports = original.field<List<String>>([..._sniff, 'HTTP', 'ports']);
    expect(ports.sourceValue, ['80', '8080-8880']);
    expect(ports.value, ports.sourceValue);
    expect(original.field<bool>(['sniffer', 'force-dns-mapping']).value, isFalse);
    final shared = _empty.setField('sniffer.sniff', {
      'HTTP': _http,
      'QUIC': {
        'ports': [443],
      },
    });
    final sharedMap = resolve(shared).field<Map<String, dynamic>>(_sniff);
    expect(sharedMap.source, FieldSource.globalOverride);
    expect(sharedMap.value.keys, ['HTTP', 'QUIC']);
    expect(sharedMap.value['QUIC']['ports'], ['443']);
    expect(shared.global['sniffer.sniff']['QUIC']['ports'], [443]);
    final local = shared.setField('sniffer.sniff', {'HTTP': _http}, scope: _scope);
    final result = resolve(local);
    expect(result.field<Map<String, dynamic>>(_sniff).source, FieldSource.profileOverride);
    expect(parseMihomoSourceConfig(result.yaml)['sniffer']['sniff'], {'HTTP': _http});
    expect(result.field<List<String>>(['sniffer', 'skip-domain']).source, FieldSource.profile);
    final cleared = resolve(shared.setField('sniffer.sniff', {}));
    expect(parseMihomoSourceConfig(cleared.yaml)['sniffer']['sniff'], isEmpty);
    expect(resolve(local.clearScope(_scope)).field(_sniff).value, sharedMap.value);
    expect(source['sniffer']!['sniff'], raw.sourceValue);
  });

  test('shared fields reject credentials, whitespace, malformed CIDRs and wrong types', () {
    for (final name in _switches) {
      for (final invalid in ['false', 1, null, []]) {
        _reject(name, invalid);
      }
    }
    for (final name in _lists) {
      _reject(name, 'example.org');
      _reject(name, [1]);
      _reject(name, [null]);
      expect(_empty.setField('sniffer.$name', []).global, contains('sniffer.$name'));
    }
    for (final name in ['force-domain', 'skip-domain']) {
      for (final invalid in ['', ' a', 'a b', 'a\nb', 'a%20b', 'a@b', 'a%40b', '?token=x', 'https://a']) {
        _reject(name, ['+.example.org', invalid]);
      }
    }
    for (final name in ['skip-src-address', 'skip-dst-address']) {
      for (final invalid in ['::/129', '10.0.0.1/33', '10.0.0.1', '::/-1', '::/a', 'bad/32', '::/64 ']) {
        _reject(name, ['10.0.0.0/8', invalid]);
      }
    }
  });

  test('shared protocols allow only known fields and valid decimal port ranges', () {
    for (final port in ['1', '65535', '1-65535', '80-80']) {
      expect(isSniffPort(port), isTrue);
    }
    for (final port in [
      '',
      '0',
      '65536',
      '9-8',
      '0-1',
      '1-65536',
      '1--9',
      '1.5',
      '-1',
      ' 9',
      '80\n',
      '0xff',
    ]) {
      expect(isSniffPort(port), isFalse, reason: port);
      _reject('sniff', {
        'TLS': {
          'ports': [443, port],
        },
      });
    }
    for (final invalid in [
      null,
      true,
      [_http],
      {'http': _http},
      {'HTTP': _http, 'SSH': _http},
      {'HTTP': '80'},
      {'HTTP': {}},
      {
        'HTTP': {'ports': '80'},
      },
      {
        'HTTP': {'ports': []},
      },
      {
        'HTTP': {
          'ports': [80.0],
        },
      },
      {
        'TLS': {
          'ports': [true],
        },
      },
      {
        'QUIC': {
          'ports': [0],
        },
      },
      {
        'HTTP': {..._http, 'override-destination': 'true'},
      },
      {
        'HTTP': {..._http, 'override-destination': null},
      },
      {
        'HTTP': {..._http, 'secret': 'credential'},
      },
    ]) {
      _reject('sniff', invalid);
    }
  });
}
