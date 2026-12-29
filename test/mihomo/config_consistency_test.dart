import 'dart:convert';

import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';
import 'package:yaml_edit/yaml_edit.dart';

void main() {
  test('v2.2.8 preferences cannot silently open LAN or inject private DNS', () {
    final legacy = defaultClashConfig.copyWith(
      allowLan: true,
      mixedPort: 18888,
      ipv6: true,
      hosts: {'private.test': '192.0.2.1'},
      dns: defaultDns.copyWith(nameserver: ['https://legacy.test/private']),
      tun: defaultTun.copyWith(routeAddress: ['10.0.0.0/8']),
    );
    final settings = Config.realFromJson({
      'patchClashConfig': jsonDecode(jsonEncode(legacy)),
      'overrideDns': false,
    });
    expect(settings.configOverrides, const ConfigOverrides.empty());
    final actual = synthesizeEffectiveConfig(
      source: const {},
      patch: settings.patchClashConfig,
      overrides: settings.configOverrides,
    );
    final clean = synthesizeEffectiveConfig(source: const {});
    for (final key in ['allow-lan', 'dns', 'mixed-port', 'ipv6', 'hosts']) {
      expect(actual.resolved[key], clean.resolved[key], reason: key);
    }
    expect(actual.resolved['allow-lan'], false);
    expect(actual.resolved['tun']['route-address'], ['10.0.0.0/8']);
    expect(actual.yaml, isNot(contains('legacy.test')));
  });

  test(
    'mobile defaults fill missing tuning values and preserve explicit source choices',
    () {
      final result = synthesizeEffectiveConfig(
        source: {
          'dns': {
            'enable': true,
            'nameserver': ['9.9.9.9'],
          },
        },
      );
      for (final entry in const {
        'tcp-concurrent': true,
        'unified-delay': true,
        'log-level': 'warning',
      }.entries) {
        final field = result.field<dynamic>([entry.key]);
        expect(field.value, entry.value);
        expect(field.source, FieldSource.appDefault);
      }
      final processMode = result.field<dynamic>(['find-process-mode']);
      expect(processMode.value, 'strict');
      expect(processMode.source, FieldSource.coreDefault);
      final mode = result.field<String>(['dns', 'enhanced-mode']);
      expect(mode.value, 'fake-ip');
      expect(mode.source, FieldSource.appDefault);

      final explicit = synthesizeEffectiveConfig(
        source: {
          'tcp-concurrent': false,
          'unified-delay': false,
          'log-level': 'info',
        },
      );
      for (final entry in const {
        'tcp-concurrent': false,
        'unified-delay': false,
        'log-level': 'info',
      }.entries) {
        final field = explicit.field<dynamic>([entry.key]);
        expect(field.value, entry.value);
        expect(field.source, FieldSource.profile);
      }
    },
  );

  test('shared DNS accepts public resolvers, IP ports and safe fragments', () {
    const servers = [
      '223.5.5.5',
      '1.1.1.1:53',
      '2001:4860:4860::8888',
      '[::1]:53',
      'system://',
      'dhcp://',
      'dhcp://wlan0',
      'https://dns.alidns.com/dns-query#h3=true',
      'https://doh.pub/dns-query',
      'https://dns.google/dns-query#PROXY',
      'https://cloudflare-dns.com/dns-query',
      'tls://dns.quad9.net:853',
      'h3://dns.google/dns-query',
      'quic://dns.adguard-dns.com',
      'udp://1.1.1.1:53',
      'tcp://9.9.9.9',
      'http://example.org/',
    ];
    for (final server in servers) {
      expect(isSafeSharedDnsServer(server), true, reason: server);
    }
    final shared = {
      'dns.nameserver': servers,
      'dns.nameserver-policy': {
        'geosite:cn': servers,
        '+.example.org': '1.1.1.1',
      },
      'dns.fake-ip-filter': ['+.example.org', 'geosite:cn'],
      'hosts': {'local.test': 'other.test'},
    };
    expect(ConfigOverrides(global: shared).global, shared);
  });

  test('personal DNS stays local on writes, import and profile switches', () {
    for (final server in [
      'https://dns.example/dns-query?access_token=demo',
      'https://dns.example/dns-query?custom=x',
      'https://dns.example/dns-query#key=x',
      'https://user@dns.example/dns-query',
      'https://dns.example/%3Ftoken',
      'https://dns.nextdns.io/abc',
      'https://dns.controld.com/dns-query/abc',
      'tls://abc.dns.nextdns.io',
      'quic://abc.dns.controld.com',
      'https://ABC.d.adguard-dns.com./dns-query',
      'tls://abc.d.adguard-dns.com',
      'https://example.org/private/../dns-query',
      'sdns://AQID',
      'tcp://1.1.1.1/private',
      'dhcp://wlan0?abc',
      '1.1.1.1:65536',
    ]) {
      expect(isSafeSharedDnsServer(server), false, reason: server);
      for (final key in sharedDnsServerKeys) {
        final value = key == 'dns.nameserver-policy'
            ? {
                'a.com': server,
                'b.com': ['9.9.9.9', server],
              }
            : [server];
        expect(
          ConfigOverrides.fromJson({
            'global': {key: value},
          }).global,
          isEmpty,
        );
        expect(
          const ConfigOverrides.empty().setField(key, value).global,
          isEmpty,
        );
      }
    }
    const url = 'https://dns.example/dns-query?access_token=demo';
    final edits = const ConfigOverrides.empty()
        .setField('dns.nameserver', [url])
        .setField('dns.nameserver', [url], scope: '1:a');
    String doc(String owner) => synthesizeEffectiveConfig(
      source: const {},
      scopeKey: owner,
      overrides: edits,
    ).yaml;
    expect(doc('1:a'), contains(url));
    expect(doc('1:b'), isNot(contains(url)));
    expect(doc('2:c'), isNot(contains(url)));
  });

  test(
    'YAML removal prunes empty parents and preserves siblings and comments',
    () {
      const original =
          '# note\ndns:\n  fallback-filter:\n    geoip: false\n  ipv6: true\nprofile: {store-fake-ip: true} # keep\n';
      final edits = const ConfigOverrides.empty().setYamlPatch('a', original);
      const path = ['dns', 'fallback-filter', 'geoip'];
      expect(edits.hasYamlPatchPath('a', path), true);
      expect(edits.hasYamlPatchPath('b', path), false);
      final next = edits.withoutYamlPatchPath('a', path);
      final yaml = next.profiles['a']!.yamlPatch!;
      expect(yaml, contains('# note'));
      expect(yaml, contains('profile: {store-fake-ip: true} # keep'));
      expect(loadYaml(yaml)['dns'], {'ipv6': true});
      final last = next.withoutYamlPatchPath('a', ['dns', 'ipv6']);
      expect(last.hasYamlPatchPath('a', ['dns']), false);
      expect(
        last.withoutYamlPatchPath('a', ['profile', 'store-fake-ip']).profiles,
        isEmpty,
      );
      expect(edits.profiles['a']!.yamlPatch, original);
    },
  );

  test('a YAML alias conflict cannot remove a shared value', () {
    final original = const ConfigOverrides.empty().setYamlPatch(
      'a',
      'dns: &base {ipv6: true}\nother: *base\n',
    );
    expect(
      () => original.withoutYamlPatchPath('a', ['dns', 'ipv6']),
      throwsA(isA<AliasException>()),
    );
    expect(
      () => original.withoutYamlPatchPath('a', ['other', 'ipv6']),
      throwsA(isA<AliasException>()),
    );
  });
}
