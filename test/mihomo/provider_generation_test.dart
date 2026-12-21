import 'dart:io';

import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/common/provider_cache.dart';
import 'package:fl_clash/common/string.dart';
import 'package:fl_clash/common/task.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

void main() {
  test('scoped filenames match Go with ordered lists and Unicode', () {
    const url = 'https://example.invalid/B';
    const header = {
      'Authorization': ['test-甲'],
      'X-Values': ['a:b', '2'],
    };
    const tls = {
      'custom-certifactes': ['test-root'],
    };
    final key = ProviderCache.httpName(url, {'header': header}, tls);
    expect(
      key,
      'v1-f3d5fe85cb807d55ce6f555449d3657cc9544a647d0176cdccb0a2362eb38cb3',
    );
    expect(ProviderCache.httpName(url, {'header': header}, null), isNot(key));
    expect(
      ProviderCache.httpName(url, {
        'header': {
          ...header,
          'Authorization': ['other'],
        },
      }, tls),
      isNot(key),
    );
    expect(
      ProviderCache.httpName(url, {
        'header': {
          ...header,
          'X-Values': ['2', 'a:b'],
        },
      }, tls),
      isNot(key),
    );
    expect(
      ProviderCache.httpName(url, {'Header': header}, null),
      isNot(url.toMd5()),
    );
    expect(ProviderCache.httpName(url, {}, null), url.toMd5());
  });

  test(
    'materialized providers and local lookups use the same generation',
    () async {
      final home = await Directory.systemTemp.createTemp('cache-generation-');
      addTearDown(() => home.delete(recursive: true));
      AppPath.useDirectoryForTesting(home);
      addTearDown(AppPath.resetForTesting);
      final profiles = p.join(home.path, 'profiles');
      const generation = 'abcdefabcdefabcdefabcdefabcdefab';
      const url = 'https://provider.invalid/proxies';
      final base = p.join(profiles, 'providers', '42');
      final marker = File(p.join(home.path, '.provider-generations', '42'));
      final old = await ProviderCache.read(profiles, 42);
      expect(old.directory, base);
      expect(old.allowConfiguredPath('http'), isFalse);
      await marker.parent.create();
      await marker.writeAsString(generation);
      final cache = await ProviderCache.read(profiles, 42);
      expect(cache.directory, p.join(base, generation));
      expect(cache.allowConfiguredPath('file'), isTrue);
      expect(cache.allowConfiguredPath('http'), isFalse);
      expect((await ProviderCache.read(profiles, 1)).versioned, isFalse);
      expect(
        await AppPath().getProvidersFilePath('42', 'proxies', url),
        cache.file('proxies', url.toMd5()),
      );
      final materialized = await makeRealProfileTask(
        MakeRealProfileState(
          profilesPath: profiles,
          profileId: 42,
          rawConfig: {
            'proxy-providers': {
              'remote': {'type': 'http', 'url': url},
              'private': {
                'type': 'http',
                'url': url,
                'header': {
                  'Authorization': ['A'],
                },
              },
            },
            'rule-providers': {
              'rules': {'type': 'http', 'url': url},
              'private': {
                'type': 'http',
                'url': url,
                'header': {
                  'Authorization': ['B'],
                },
              },
            },
          },
          realPatchConfig: const PatchClashConfig(),
          overrideDns: false,
          appendSystemDns: false,
          proxyGroups: const [],
          rules: const [],
          addedRules: const [],
          defaultUA: 'test',
        ),
      );
      final config = loadYaml(materialized.a);
      expect(
        config['proxy-providers']['remote']['path'],
        cache.file('proxies', url.toMd5()),
      );
      expect(
        config['rule-providers']['rules']['path'],
        cache.file('rules', url.toMd5()),
      );
      for (final pair in [
        ('proxy-providers', 'proxies'),
        ('rule-providers', 'rules'),
      ]) {
        final source = config[pair.$1]['private'];
        expect(source['path'], cache.httpFile(pair.$2, url, source, null));
        expect(source['path'], isNot(cache.file(pair.$2, url.toMd5())));
      }
      await marker.writeAsString('../previous');
      await expectLater(ProviderCache.read(profiles, 42), throwsStateError);
      await marker.delete();
      await Directory(p.join(home.path, '.restore-pending')).create();
      await expectLater(ProviderCache.read(profiles, 42), throwsStateError);
    },
  );
}
