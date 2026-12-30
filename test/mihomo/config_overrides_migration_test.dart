import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('globalOverrideWhitelist keeps only truly global Mihomo keys', () {
    expect(
      globalOverrideWhitelist,
      unorderedEquals([
        'mode',
        'mixed-port',
        'allow-lan',
        'external-controller',
      ]),
    );
  });

  test('hasLegacyGlobalKeys ignores whitelisted keys and detects others', () {
    const clean = ConfigOverrides.empty();
    expect(clean.hasLegacyGlobalKeys, isFalse);

    final onlyGlobal = clean
        .setField('mode', 'global')
        .setField('mixed-port', 7891)
        .setField('allow-lan', true)
        .setField('external-controller', '127.0.0.1:9090');
    expect(onlyGlobal.hasLegacyGlobalKeys, isFalse);
    expect(
      onlyGlobal.migrateLegacyGlobalToScopes(['1:a']),
      same(onlyGlobal),
    );

    final legacy = onlyGlobal.setField('ipv6', true);
    expect(legacy.hasLegacyGlobalKeys, isTrue);
  });

  test(
    'migrateLegacyGlobalToScopes preserves whitelisted global keys, profile overrides, and yamlPatch paths',
    () {
      final before = const ConfigOverrides.empty()
          .setField('mode', 'global')
          .setField('mixed-port', 17890)
          .setField('allow-lan', true)
          .setField('external-controller', '127.0.0.1:9090')
          .setField('ipv6', true)
          .setField('dns.enable', false)
          .setField('sniffer.enable', true)
          .setField('log-level', 'debug')
          .setField('ipv6', false, scope: '1:a')
          .setYamlPatch('2:b', 'dns:\n  enable: true\n');

      // With no target scopes available yet, keep legacy global values intact.
      expect(before.migrateLegacyGlobalToScopes(const []), same(before));

      final migrated = before.migrateLegacyGlobalToScopes(['1:a', '2:b', '1:a']);
      expect(migrated.hasLegacyGlobalKeys, isFalse);
      expect(migrated.global, {
        'mode': 'global',
        'mixed-port': 17890,
        'allow-lan': true,
        'external-controller': '127.0.0.1:9090',
      });

      // Profile 1:a keeps its explicit ipv6=false while receiving the rest.
      expect(migrated.profiles['1:a']!.fields, {
        'ipv6': false,
        'dns.enable': false,
        'sniffer.enable': true,
        'log-level': 'debug',
      });

      // Profile 2:b skips dns.enable because yamlPatch already owns it.
      expect(migrated.profiles['2:b']!.fields, {
        'ipv6': true,
        'sniffer.enable': true,
        'log-level': 'debug',
      });
      expect(migrated.profiles['2:b']!.yamlPatch, 'dns:\n  enable: true\n');

      // Idempotent on subsequent launches.
      expect(
        migrated.migrateLegacyGlobalToScopes(['1:a', '2:b']),
        same(migrated),
      );
    },
  );

  test(
    'stripLegacyGlobalKeys removes non-whitelist global keys while preserving whitelist and profiles',
    () {
      final before = const ConfigOverrides.empty()
          .setField('mode', 'direct')
          .setField('mixed-port', 7891)
          .setField('ipv6', true)
          .setField('log-level', 'debug')
          .setField('dns.ipv6', true, scope: '1:a');

      final stripped = before.stripLegacyGlobalKeys();
      expect(stripped.hasLegacyGlobalKeys, isFalse);
      expect(stripped.global, {'mode': 'direct', 'mixed-port': 7891});
      expect(stripped.profiles['1:a']!.fields, {'dns.ipv6': true});
      expect(stripped.stripLegacyGlobalKeys(), same(stripped));
    },
  );
}
