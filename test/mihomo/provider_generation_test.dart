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
  test('materialized providers and local lookups use the same generation', () async {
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
    expect(old.allowConfiguredPath('http'), isTrue);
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
          },
          'rule-providers': {
            'rules': {'type': 'http', 'url': url},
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
    expect(config['proxy-providers']['remote']['path'],
        cache.file('proxies', url.toMd5()));
    expect(config['rule-providers']['rules']['path'],
        cache.file('rules', url.toMd5()));
    await marker.writeAsString('../previous');
    await expectLater(ProviderCache.read(profiles, 42), throwsStateError);
    await marker.delete();
    await Directory(p.join(home.path, '.restore-pending')).create();
    await expectLater(ProviderCache.read(profiles, 42), throwsStateError);
  });
}
