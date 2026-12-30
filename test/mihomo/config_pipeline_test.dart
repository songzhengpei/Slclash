import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/services/mihomo_config/source_config.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const empty = ConfigOverrides.empty();
  test(
    'legacy owner is read-only for preview and repaired on first write',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final file = profileOwnerFile(dir.path, 1);
      expect(await readProfileOwner(dir.path, 1), isNull);
      expect(await file.exists(), isFalse);
      final first = await captureProfileOwner(dir.path, 1);
      expect(first, matches(r'^[a-f0-9]{32}$'));
      expect(await readProfileOwner(dir.path, 1), first);
      await file.writeAsBytes(List.filled(32, 255));
      expect(await readProfileOwner(dir.path, 1), isNull);
      final next = await captureProfileOwner(dir.path, 1);
      expect(next, isNot(first));
      expect(await captureProfileOwner(dir.path, 1), next);
    },
  );
  test(
    'absent collections are safe and invalid scalar types report format errors',
    () {
      final result = synthesizeEffectiveConfig(
        source: {
          'dns': {'enable': true},
        },
      );
      for (final key in ['fallback', 'proxy-server-nameserver']) {
        expect(result.field<List<String>>(['dns', key]).value, isEmpty);
      }
      expect(
        result.field<Map<String, dynamic>>(['dns', 'nameserver-policy']).value,
        isEmpty,
      );
      for (final key in ['ipv6', 'external-controller', 'mixed-port']) {
        expect(
          () => synthesizeEffectiveConfig(source: {key: []}),
          throwsFormatException,
        );
      }
    },
  );
  test('DNS policies report YAML origin without relabeling siblings', () {
    final edits = ConfigOverrides(
      global: {'dns.prefer-h3': true, 'dns.use-system-hosts': false},
    ).setYamlPatch('a', 'dns: {nameserver-policy: {example.org: 1.1.1.1}}');
    final result = synthesizeEffectiveConfig(
      source: {
        'dns': {
          'enable': true,
          'nameserver-policy': {'kept.org': '8.8.8.8'},
        },
      },
      overrides: edits,
      scopeKey: 'a',
    );
    expect(
      result.field(['dns', 'nameserver-policy']).source,
      FieldSource.profileOverride,
    );
    expect(result.field(['dns']).source, FieldSource.profileOverride);
    expect(
      result.field(['dns', 'nameserver-policy', 'kept.org']).source,
      FieldSource.profile,
    );
    expect(result.field(['dns', 'enable']).source, FieldSource.profile);
    expect(result.field(['dns', 'prefer-h3']).value, true);
    expect(result.field(['dns', 'use-system-hosts']).value, false);
    expect(edits.setField('dns.prefer-h3', 1).global, edits.global);
  });
  test('only necessary DNS additions are marked as app defaults', () {
    final minimal = synthesizeEffectiveConfig(source: {});
    final complete = synthesizeEffectiveConfig(source: {
      'dns': {'enable': true, 'nameserver': ['9.9.9.9']},
    });
    for (final name in [
      'enable',
      'enhanced-mode',
      'nameserver',
      'default-nameserver',
    ]) {
      expect(minimal.field(['dns', name]).source, FieldSource.appDefault);
      expect(
        complete.field(['dns', name]).source,
        name == 'enhanced-mode' ? FieldSource.appDefault : isNot(FieldSource.appDefault),
      );
    }
    for (final name in [
      'ipv6',
      'respect-rules',
      'prefer-h3',
      'use-hosts',
      'use-system-hosts',
      'fallback',
      'proxy-server-nameserver',
    ]) {
      for (final config in [minimal, complete]) {
        expect(
          config.field(['dns', name]).source,
          FieldSource.coreDefault,
          reason: name,
        );
      }
    }
    expect(
      minimal.field(['dns', 'fake-ip-filter']).source,
      FieldSource.appDefault,
    );
    expect(
      complete.field(['dns', 'fake-ip-filter']).source,
      FieldSource.coreDefault,
    );
    expect(minimal.field<List<String>>(['dns', 'default-nameserver']).value, [
      '223.5.5.5',
      '119.29.29.29',
    ]);
    expect(minimal.field<List<String>>(['dns', 'nameserver']).value, [
      'https://doh.pub/dns-query',
      'https://dns.alidns.com/dns-query',
    ]);
    expect(
      minimal.field<Map<String, dynamic>>(['dns', 'nameserver-policy']).value,
      {
        'geosite:cn': ['https://doh.pub/dns-query'],
      },
    );
    expect(
      minimal.field<List<String>>(['dns', 'fake-ip-filter']).value,
      containsAll([
        '+.lan',
        '+.local',
        'time.*.com',
        'ntp.*.com',
        'connect.rom.miui.com',
        'connectivitycheck.gstatic.com',
        'captive.apple.com',
        'localhost.ptlogin2.qq.com',
      ]),
    );
    final emptyList = synthesizeEffectiveConfig(
      source: {
        'dns': {'enable': true, 'nameserver': []},
      },
    );
    expect(
      emptyList.field(['dns', 'nameserver']).source,
      FieldSource.appDefault,
    );
    final disabled = synthesizeEffectiveConfig(source: {
      'dns': {'enable': false, 'enhanced-mode': 'redir-host', 'nameserver': ['1.1.1.1']},
    });
    expect(disabled.field(['dns', 'enable']).source, FieldSource.appDefault);
    expect(
      disabled.field(['dns', 'enhanced-mode']).source,
      FieldSource.profile,
    );
    expect(disabled.field(['dns', 'nameserver']).source, FieldSource.profile);
  });

  for (final key in explicitDnsChoices) {
    test('$key inherits without injecting a default and requires booleans', () {
      final name = key.split('.').last;
      final config = synthesizeEffectiveConfig(source: {});
      expect(config.resolved['dns'], isNot(contains(name)));
      for (final scope in [null, '9:owner']) {
        expect(empty.setField(key, 'false', scope: scope), empty);
        final explicit = empty.setField(key, false, scope: scope);
        expect(ConfigOverrides.fromJson(explicit.toJson()), explicit);
        final applied = synthesizeEffectiveConfig(
          source: {'dns': {name: true}},
          scopeKey: '9:owner',
          overrides: explicit,
        );
        expect(applied.resolved['dns'][name], false);
      }
    });
  }

  test('shared DNS lists and maps round trip as typed overrides', () {
    final shared = {
      'dns.fake-ip-range': '198.18.0.1/16',
      'dns.fake-ip-filter': ['*.lan'],
      'dns.fake-ip-disable-mapping': false,
      'dns.fallback-lazy-query': true,
      'dns.proxy-server-nameserver': ['tls://1.1.1.1'],
      'dns.nameserver-policy': {
        '+.example.org': ['8.8.8.8'],
        'a.cn': '1.1.1.1',
      },
      'dns.fallback-filter.geoip': false,
      'dns.fallback-filter.geoip-code': 'US',
      'dns.fallback-filter.geosite': ['cn'],
      'dns.fallback-filter.ipcidr': ['240.0.0.0/4'],
      'dns.fallback-filter.domain': ['+.example.com'],
      'hosts': {
        'test.local': ['192.0.2.1'],
        'other.local': '192.0.2.2',
      },
    };
    final overrides = ConfigOverrides.fromJson({'global': shared});
    expect(overrides.global, shared);
    final config = synthesizeEffectiveConfig(source: {}, overrides: overrides);
    for (final entry in shared.entries) {
      final field = config.field(entry.key.split('.'));
      expect(field.configuredValue, entry.value);
      expect(field.source, FieldSource.globalOverride);
    }
  });

  test(
    'shared import and writes reject nested credentials and malformed values',
    () {
      void reject(String key, dynamic value) {
        expect(
          ConfigOverrides.fromJson({
            'global': {key: value},
          }).global,
          isEmpty,
          reason: key,
        );
        expect(
          const ConfigOverrides.empty().setField(key, value).global,
          isEmpty,
          reason: key,
        );
      }

      for (final text in [
        'user@example.org',
        '?ToKen=p',
        '?password=x',
        '?x=1&secret=a',
        '?key=a',
        '?%74oken=x',
        'user%40example.org',
      ]) {
        for (final key in [
          'dns.proxy-server-nameserver',
          'dns.fake-ip-filter',
          'dns.fallback-filter.geosite',
          'dns.fallback-filter.domain',
          'dns.fallback-filter.ipcidr',
        ]) {
          reject(key, [text]);
        }
        for (final key in ['hosts', 'dns.nameserver-policy']) {
          reject(key, {text: 'a'});
          reject(key, {'a': text});
          reject(key, {
            'a': ['b', text],
          });
        }
      }
      for (final value in [
        '::1/64',
        '192.0.2.3/33',
        '192.0.2.3',
        'bad/24',
        true,
      ]) {
        reject('dns.fake-ip-range', value);
      }
      reject('dns.nameserver-policy', {
        'example.org': {'secret': 'x'},
      });
      reject('hosts', {
        'example.org': [true],
      });
      reject('dns.fallback-filter.geoip', 'true');
      reject('dns.fallback-filter.geoip-code', false);
      reject('dns.proxy-server-nameserver', [1]);
    },
  );

  final a = profileScopeKey(1, 'a');
  final b = profileScopeKey(2, 'b');
  const original = Config(themeProps: defaultThemeProps);

  test(
    'same snapshot retains explicit values and leaves bytes untouched',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/source.yaml');
      final bytes = utf8.encode('''# original
mode: direct
mixed-port: 17890
ipv6: true
dns:
  enable: true
  nameserver: [1.1.1.1]
  enhanced-mode: redir-host
  ipv6: true
  future: 5
sniffer: {enable: true}
tcp-concurrent: false
unified-delay: false
find-process-mode: strict
log-level: warning
keep-alive-interval: 42
global-ua: custom
geodata-loader: standard
geox-url: {mmdb: custom}
hosts: {test.example: 1.2.3.4}
''');
      await file.writeAsBytes(bytes);
      final parts = await loadMihomoSnapshotParts(
        loadSnapshot: file.readAsBytes,
        normalizeSnapshot: (data) async {
          expect(data, bytes);
          return {
            'dns': {'enable': true},
            'mode': 'direct',
          };
        },
      );
      final config = synthesizeEffectiveConfig(
        source: parts.source,
        normalized: parts.normalized,
      );
      for (final key in parts.source.keys) {
        expect(config.field([key]).source, FieldSource.profile, reason: key);
        if (parts.source[key] is Map) {
          for (final sub in (parts.source[key] as Map).keys) {
            final field = config.field([key, sub]);
            expect(field.value, parts.source[key][sub]);
            expect(field.source, FieldSource.profile);
          }
        } else {
          expect(config.resolved[key], parts.source[key]);
        }
      }
      expect(config.isMinimalNoRules, isFalse);
      expect(parseMihomoSourceConfig(config.yaml)['mode'], 'direct');
      expect(await file.readAsBytes(), bytes);
    },
  );

  test('normalizer defaults are not authored, auto port skips listeners', () {
    final config = synthesizeEffectiveConfig(
      source: {'proxies': []},
      normalized: {
        'mixed-port': 0,
        'mode': 'global',
        'ipv6': true,
        'dns': {'enable': false, 'enhanced-mode': 'normal'},
      },
    );
    expect(config.isMinimalNoRules, isTrue);
    for (final key in [
      'dns.enable',
      'dns.enhanced-mode',
      'dns.nameserver',
      'mixed-port',
      'ipv6',
    ]) {
      expect(config.field(key.split('.')).source, FieldSource.appDefault);
    }
    expect(config.resolved['dns']['nameserver'], [
      'https://doh.pub/dns-query',
      'https://dns.alidns.com/dns-query',
    ]);
    expect(config.resolved['dns']['enhanced-mode'], 'fake-ip');
    expect(config.resolved['mixed-port'], 7890);
    final ports = synthesizeEffectiveConfig(
      source: {
        'mixed-port': 0,
        'port': 7890,
        'socks-port': 7891,
        'dns': {'listen': '127.0.0.1:7892'},
        'external-controller': '127.0.0.1:7893',
        'listeners': [
          {'port': 7894},
        ],
      },
    );
    expect(ports.resolved['mixed-port'], 7895);
    expect(settingsVpnOptions(original, document: ports.yaml).port, 7895);
    expect(original.patchClashConfig.mixedPort, defaultMixedPort);
  });

  test(
    'global import, writes and mutable aliases cannot smuggle credentials',
    () {
      final sensitive = {
        'authentication': ['user:pw'],
        'proxies': [],
        'secret': 'pw',
        'listeners': [],
        'hosts': {
          'example.org': ['https://test.org?key=pw'],
        },
        'dns.nameserver': ['https://user:pw@example.com'],
      };
      final input = {'ipv6': true, ...sensitive};
      final imported = ConfigOverrides.fromJson({'global': input});
      input['secret'] = 'changed';
      expect(imported.global, {'ipv6': true});
      expect(globalAllowedKeys, hasLength(45));
      for (final entry in sensitive.entries) {
        expect(empty.setField(entry.key, entry.value).global, isEmpty);
      }
      expect(() => imported.global['secret'] = 'pw', throwsUnsupportedError);
      final old = jsonDecode(jsonEncode(original)) as Map<String, dynamic>;
      old.remove('configOverrides');
      expect(Config.fromJson(old).configOverrides, empty);
      final edited = imported
          .setField('secret', 'local', scope: a)
          .setYamlPatch(a, 'mode: direct');
      expect(
        Config.fromJson(
          jsonDecode(jsonEncode(original.copyWith(configOverrides: edited))),
        ).configOverrides,
        edited,
      );
    },
  );

  test(
    'refresh retains edits, replacement isolates, clear restores following',
    () {
      final edits = empty
          .setField('mode', 'global')
          .setField('mode', 'direct', scope: a);
      EffectiveField mode(String scope, ConfigOverrides input, String value) =>
          synthesizeEffectiveConfig(
            source: {'mode': value},
            scopeKey: scope,
            overrides: input,
          ).field(['mode']);
      for (final other in [b, profileScopeKey(1, 'new')]) {
        expect(mode(other, edits, 'rule').source, FieldSource.globalOverride);
        expect(mode(other, edits, 'rule').value, 'global');
      }
      expect(mode(a, edits, 'rule').value, 'direct');
      expect(mode(a, edits, 'global').source, FieldSource.profileOverride);
      final cleared = edits.clearField('mode', scope: a);
      expect(mode(a, cleared, 'rule').value, 'global');
      expect(mode(a, cleared.clearScope(), 'rule').source, FieldSource.profile);
      expect(edits.clearScope(a), cleared);
      final withTwoProfiles = edits.setField('mode', 'direct', scope: b);
      final afterRotate = withTwoProfiles.pruneProfileOwners(
        1,
        keepScope: profileScopeKey(1, 'new'),
      );
      expect(afterRotate.profiles.containsKey(a), isFalse);
      expect(afterRotate.profiles.containsKey(b), isTrue);
      expect(afterRotate.pruneProfileOwners(2).profiles, isEmpty);
    },
  );

  test('editing HTTP/3 does not override untouched subscription keys', () {
    final config = synthesizeEffectiveConfig(
      source: {
        'dns': {
          'enable': true,
          'nameserver': ['1.1.1.1:53'],
          'enhanced-mode': 'redir-host',
        },
      },
      overrides: empty.setField('dns.prefer-h3', true, scope: a),
      scopeKey: a,
    );
    final servers = config.field<List<String>>(['dns', 'nameserver']);
    expect(servers.value, ['1.1.1.1:53']);
    expect(servers.source, FieldSource.profile);
    expect(config.resolved['dns']['enhanced-mode'], 'redir-host');
    expect(config.resolved['dns']['prefer-h3'], isTrue);
  });

  test('YAML wins locally, locks survive and IPv6 intent returns', () {
    final edits = empty.setField('dns.ipv6', false, scope: a).setYamlPatch(
      a,
      '''
dns: {ipv6: true}
external-ui: forbidden
profile: {store-selected: true}
tun: {enable: true, mtu: 1400}
''',
    );
    EffectiveConfig resolve(bool enabled) => synthesizeEffectiveConfig(
      source: {
        'ipv6': enabled,
        'dns': {
          'enable': true,
          'nameserver': ['system://', '1.1.1.1'],
        },
      },
      scopeKey: a,
      overrides: edits,
      appendSystemDns: true,
    );
    final off = resolve(false);
    final legacy = original.copyWith.vpnProps(ipv6: true);
    expect(settingsVpnOptions(legacy, document: off.yaml).ipv6, isFalse);
    expect(settingsVpnOptions(original, document: resolve(true).yaml).ipv6, isTrue);
    final v6 = off.field<bool>(['dns', 'ipv6']);
    expect(v6.source, FieldSource.profileOverride);
    expect(v6.value, isFalse);
    expect(v6.configuredValue, isTrue);
    expect(v6.constraint, isNotEmpty);
    expect(off.resolved['external-ui'], '');
    expect(off.resolved['profile']['store-selected'], isFalse);
    expect(off.resolved['tun']['enable'], defaultTun.enable);
    expect(off.resolved['tun']['mtu'], 1400);
    expect(off.resolved['dns']['nameserver'], ['1.1.1.1', 'system://']);
    expect(resolve(true).field(['dns', 'ipv6']).value, isTrue);
    final src = {
      'ipv6': false,
      'dns': {'enable': true, 'ipv6': true},
    };
    final field = synthesizeEffectiveConfig(source: src).field(['dns', 'ipv6']);
    expect(field.sourceValue, isTrue);
    expect(field.value, isFalse);
    expect((src['dns'] as Map)['ipv6'], isTrue);
  });

  test(
    'invalid YAML rolls back the attempted leaf and retains newer edits',
    () {
      final before = original.copyWith(
        configOverrides: empty.setField('ipv6', true),
      );
      final attempt = before.copyWith(
        configOverrides: before.configOverrides.setYamlPatch(a, 'dns: ['),
      );
      expect(settingsApplyKind(before, attempt), SettingsApplyKind.reload);
      expect(
        () => synthesizeEffectiveConfig(
          source: {},
          scopeKey: a,
          overrides: attempt.configOverrides,
        ),
        throwsA(anything),
      );
      final now = attempt.copyWith(
        configOverrides: attempt.configOverrides.setField(
          'mode',
          'direct',
          scope: a,
        ),
      );
      final result = rollbackSettings(before, attempt, now);
      expect(
        result.configOverrides,
        before.configOverrides.setField('mode', 'direct', scope: a),
      );
      expect(rollbackSettings(before, attempt, attempt), before);
    },
  );

  test(
    'empty, default and legacy GeoX URLs do not overwrite subscription geox-url',
    () {
      const legacyGeoIp =
          'https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geoip.dat';
      const customAsn = 'https://mirror.example/GeoLite2-ASN.mmdb';
      final withSource = synthesizeEffectiveConfig(
        source: {
          'geox-url': {
            'mmdb': 'https://sub.example/Country.mmdb',
            'geoip': 'https://sub.example/geoip.dat',
            'geosite': 'https://sub.example/geosite.dat',
            'asn': 'https://sub.example/asn.mmdb',
            'custom-extra': 'keep',
          },
        },
        patch: const PatchClashConfig(
          geoXUrl: GeoXUrl(
            mmdb: '   ',
            geoip: legacyGeoIp,
            asn: '  $customAsn  ',
          ),
        ),
      );
      final geoX = withSource.resolved['geox-url'] as Map;
      expect(geoX['mmdb'], 'https://sub.example/Country.mmdb');
      expect(withSource.field(['geox-url', 'mmdb']).source, FieldSource.profile);
      expect(geoX['geoip'], 'https://sub.example/geoip.dat');
      expect(withSource.field(['geox-url', 'geoip']).source, FieldSource.profile);
      expect(geoX['geosite'], 'https://sub.example/geosite.dat');
      expect(
        withSource.field(['geox-url', 'geosite']).source,
        FieldSource.profile,
      );
      expect(geoX['asn'], customAsn);
      expect(
        withSource.field(['geox-url', 'asn']).source,
        FieldSource.globalOverride,
      );
      expect(geoX['custom-extra'], 'keep');

      final withoutSource = synthesizeEffectiveConfig(
        source: const {},
        patch: const PatchClashConfig(
          geoXUrl: GeoXUrl(mmdb: '', geoip: legacyGeoIp, asn: customAsn),
        ),
      );
      final fallbackGeoX = withoutSource.resolved['geox-url'] as Map;
      expect(fallbackGeoX['mmdb'], defaultGeoXUrl.mmdb);
      expect(fallbackGeoX['geoip'], defaultGeoXUrl.geoip);
      expect(fallbackGeoX['geosite'], defaultGeoXUrl.geosite);
      expect(fallbackGeoX['asn'], customAsn);
    },
  );
}
