import 'package:fl_clash/common/http.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/override_scope.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const scope = '9:owner';
  for (final (source, edits, expected)
      in <(Map<String, dynamic>, ConfigOverrides, int)>[
        ({'mixed-port': 18180}, const ConfigOverrides.empty(), 18180),
        (
          {'port': 7890, 'socks-port': 7891},
          ConfigOverrides(global: {'mixed-port': 0}),
          7892,
        ),
        ({}, ConfigOverrides(global: {'mixed-port': 19876}), 19876),
        (
          {},
          ConfigOverrides(
            global: {'mixed-port': 9000},
          ).setField('mixed-port', 19009, scope: scope),
          19009,
        ),
        (
          {},
          ConfigOverrides(
            global: {'mixed-port': 9000},
          ).setYamlPatch(scope, 'mixed-port: 19234'),
          19234,
        ),
      ]) {
    test(
      'HTTP, dashboard, VPN and update parameters follow port $expected',
      () async {
        final c = ProviderContainer(
          overrides: [
            overrideScopeProvider.overrideWith((_) async => scope),
            currentProfileProvider.overrideWithValue(
              const Profile(
                id: 9,
                label: 'A',
                autoUpdateDuration: Duration.zero,
              ),
            ),
            isStartProvider.overrideWith((_) => true),
            configOverridesProvider.overrideWithBuild((_, _) => edits),
            effectiveConfigProvider.overrideWith(
              (ref) async => synthesizeEffectiveConfig(
                source: source,
                scopeKey: scope,
                overrides: ref.watch(configOverridesProvider),
              ),
            ),
          ],
        );
        globalState.container = c;
        addTearDown(() {
          c.dispose();
          settingsRuntimeRecord.value = null;
        });
        final sub = c.listen(modeAndPortProvider, (_, _) {});
        final doc = (await c.read(effectiveConfigProvider.future))!;
        final config = c.read(configProvider);
        expect(settingsVpnOptions(config, document: doc.yaml).port, expected);
        void check(int port) {
          expect(c.read(effectiveMixedPortProvider), port);
          expect(sub.read().$2, port);
          expect(c.read(updateParamsProvider).mixedPort, port);
          expect(
            FlClashHttpOverrides.handleFindProxy(
              Uri.parse('https://example.invalid/'),
            ),
            'PROXY localhost:$port',
          );
        }

        check(expected);
        settingsRuntimeRecord.value = SettingsRuntimeRecord(
          config,
          'mixed-port: 18888\n',
        );
        check(18888);
        settingsRuntimeRecord.value = SettingsRuntimeRecord(config, doc.yaml);
        check(expected);
        settingsRuntimeRecord.value = null;
        check(expected);
      },
    );
  }
  test(
    'before any profile loads, a shared port wins over the clean default',
    () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(effectiveMixedPortProvider), defaultMixedPort);
      c.read(configOverridesProvider.notifier).value = ConfigOverrides(
        global: {'mixed-port': 19876},
      );
      expect(c.read(effectiveMixedPortProvider), 19876);
    },
  );
}
