import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/provider_cache.dart';
import 'package:fl_clash/common/string.dart';
import 'package:fl_clash/services/unified_backup_export/profile_materializer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

void main() {
  test('HTTP export requires the matching headers and custom roots', () async {
    final home = await Directory.systemTemp.createTemp('scoped-export-');
    addTearDown(() => home.delete(recursive: true));
    final profiles = p.join(home.path, 'profiles');
    final cache = await ProviderCache.read(profiles, 7);
    const url = 'https://provider.invalid/example';
    const tls = {'custom-certifactes': ['test-ca']};
    final legacy = File(cache.file('proxies', url.toMd5()));
    await legacy.parent.create(recursive: true);
    await legacy.writeAsString('proxies: [{name: stale}]');
    Future<String> read(String header, String cert) async {
      final source = jsonEncode({
        'tls': {'custom-certifactes': [cert]},
        'proxy-providers': {
          'remote': {
            'type': 'http',
            'url': url,
            'path': legacy.path,
            'header': {'Authorization': [header]},
          },
        },
      });
      final result = await materializeProfileForUnifiedExport(
        profileId: 7,
        profilesDirectory: profiles,
        profileBytes: Uint8List.fromList(utf8.encode(source)),
      );
      return utf8.decode(result.providerSourceYaml);
    }

    final path = cache.httpFile('proxies', url, {
      'header': {'Authorization': ['owner']},
    }, tls);
    await File(path).writeAsString('proxies: [{name: owned}]');
    expect(await read('owner', 'test-ca'), contains('owned'));
    await expectLater(read('different', 'test-ca'), throwsFormatException);
    await expectLater(read('owner', 'another-ca'), throwsFormatException);
  });

  test('HTTP export cannot fall back to pre-restore cache or path', () async {
    final home = await Directory.systemTemp.createTemp('restore-export-');
    addTearDown(() => home.delete(recursive: true));
    final profiles = p.join(home.path, 'profiles');
    const url = 'https://provider.invalid/sub';
    final base = p.join(profiles, 'providers', '7');
    const generation = '1234567890abcdef1234567890abcdef';
    final marker = File(p.join(home.path, '.provider-generations', '7'));
    await marker.parent.create(recursive: true);
    await marker.writeAsString(generation);
    final old = File(p.join(base, 'proxies', url.toMd5()));
    await old.parent.create(recursive: true);
    await old.writeAsString('proxies: [{name: stale}]');
    final next = File(p.join(base, generation, 'proxies', url.toMd5()));
    Future<String> read() async {
      final result = await materializeProfileForUnifiedExport(
        profileId: 7,
        profilesDirectory: profiles,
        profileBytes: Uint8List.fromList(utf8.encode('''
proxy-providers:
  remote:
    type: http
    url: $url
    path: 'providers/7/proxies/${url.toMd5()}'
''')),
      );
      return utf8.decode(result.providerSourceYaml);
    }

    await expectLater(read(), throwsFormatException);
    await next.parent.create(recursive: true);
    await next.writeAsString('proxies: [{name: fresh}]');
    final yaml = await read();
    expect(yaml, contains('fresh'));
    expect(yaml, isNot(contains('stale')));
    await old.delete();
    expect(await read(), yaml);
  });

  test('returns an inline profile unchanged', () async {
    final bytes = Uint8List.fromList(
      utf8.encode('proxies:\n  - {name: inline, type: ss}\n'),
    );
    final result = await materializeProfileForUnifiedExport(
      profileId: 1,
      profileBytes: bytes,
      profilesDirectory: 'unused',
    );
    expect(result.yaml, bytes);
    expect(result.providerSourceYaml, bytes);
    expect(result.externalProvidersFlattened, isFalse);
  });

  test('materializes complete cached Provider nodes and group uses', () async {
    final directory = await Directory.systemTemp.createTemp('materializer-');
    addTearDown(() => directory.delete(recursive: true));
    const url = 'https://one-time.example/subscription';
    final cache = File(
      p.join(directory.path, 'providers', '7', 'proxies', url.toMd5()),
    );
    await cache.parent.create(recursive: true);
    await cache.writeAsString('''
proxies:
  - name: first
    type: ss
    server: 1.2.3.4
    port: 443
    cipher: aes-128-gcm
    password: secret
  - name: second
    type: trojan
    server: example.com
    port: 443
    password: secret-2
''');
    final source = Uint8List.fromList(
      utf8.encode('''
proxies:
  - name: inline
    type: ss
    server: 127.0.0.1
    port: 443
    cipher: aes-128-gcm
    password: local
proxy-providers:
  airport:
    type: http
    url: $url
proxy-groups:
  - name: Select
    type: select
    use: [airport]
rules: []
'''),
    );

    final result = await materializeProfileForUnifiedExport(
      profileId: 7,
      profileBytes: source,
      profilesDirectory: directory.path,
    );
    expect(result.yaml, source);
    final yaml = loadYaml(utf8.decode(result.providerSourceYaml)) as YamlMap;
    expect(result.externalProvidersFlattened, isTrue);
    expect(yaml.containsKey('proxy-providers'), isFalse);
    expect(yaml['proxies'], hasLength(3));
    expect(yaml['proxies'][1]['server'], '1.2.3.4');
    expect(yaml['proxy-groups'][0].containsKey('use'), isFalse);
    expect(yaml['proxy-groups'][0]['proxies'], ['first', 'second']);
    expect(utf8.decode(result.providerSourceYaml), isNot(contains(url)));
  });

  test('fails explicitly when declared Provider cache is unavailable', () {
    final source = Uint8List.fromList(
      utf8.encode('''
proxy-providers:
  burned:
    type: http
    url: https://expired.example/subscription
'''),
    );

    expect(
      () => materializeProfileForUnifiedExport(
        profileId: 9,
        profileBytes: source,
        profilesDirectory: 'missing',
      ),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('burned'),
        ),
      ),
    );
  });

  test(
    'normalizes a non-YAML Provider cache through the core callback',
    () async {
      final directory = await Directory.systemTemp.createTemp('normalizer-');
      addTearDown(() => directory.delete(recursive: true));
      const url = 'https://provider.example/v2ray';
      final cache = File(
        p.join(directory.path, 'providers', '3', 'proxies', url.toMd5()),
      );
      await cache.parent.create(recursive: true);
      await cache.writeAsString('encoded-v2ray-subscription');

      final result = await materializeProfileForUnifiedExport(
        profileId: 3,
        profileBytes: Uint8List.fromList(
          utf8.encode('''
proxy-providers:
  v2ray:
    type: http
    url: $url
'''),
        ),
        profilesDirectory: directory.path,
        normalizeProviderContent: (bytes) async {
          expect(utf8.decode(bytes), 'encoded-v2ray-subscription');
          return [
            {
              'name': 'normalized',
              'type': 'vmess',
              'server': 'example.com',
              'port': 443,
              'uuid': '00000000-0000-0000-0000-000000000000',
            },
          ];
        },
      );

      final yaml = loadYaml(utf8.decode(result.providerSourceYaml)) as YamlMap;
      expect(yaml['proxies'], hasLength(1));
      expect(yaml['proxies'][0]['name'], 'normalized');
    },
  );
}
