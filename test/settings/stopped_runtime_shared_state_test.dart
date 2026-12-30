import 'dart:convert';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    settingsRuntimeRecord.value = null;
    stoppedRuntimeDocument.value = null;
  });

  tearDown(() {
    settingsRuntimeRecord.value = null;
    stoppedRuntimeDocument.value = null;
  });

  test(
    'sharedStateProvider uses stoppedRuntimeDocument for effective ipv6, mixed-port, and home routes when runtime record is null',
    () async {
      await AppLocalizations.load(const Locale('en'));
      final container = ProviderContainer(
        overrides: [
          currentProfileIdProvider.overrideWithBuild((_, _) => 9),
          currentProfileProvider.overrideWithValue(
            const Profile(
              id: 9,
              label: 'A',
              autoUpdateDuration: Duration.zero,
            ),
          ),
          vpnSettingProvider.overrideWithBuild(
            (_, _) => const VpnProps(ipv6: false),
          ),
          networkSettingProvider.overrideWithBuild(
            (_, _) => const NetworkProps(routeMode: RouteMode.bypassPrivate),
          ),
          patchClashConfigProvider.overrideWithBuild(
            (_, _) => const PatchClashConfig(mixedPort: 7890),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Baseline without runtime record or stopped document falls back to saved preferences.
      final initial = container.read(sharedStateProvider);
      expect(initial.vpnOptions!.ipv6, isFalse);
      expect(initial.vpnOptions!.port, 7890);
      expect(initial.vpnOptions!.routeAddress, isNot(contains('10.20.30.40/32')));

      // Materialized stopped document updates SharedState.vpnOptions synchronously.
      final config = container.read(configProvider);
      final synthesized = synthesizeEffectiveConfig(
        source: {'ipv6': false, 'mixed-port': 7890},
        overrides: config.configOverrides
            .setField('ipv6', true)
            .setField('mixed-port', 19234),
      );
      final homeHeader =
          '# slclash-home-v1 ${base64Url.encode(utf8.encode(jsonEncode({'targets': ['10.20.30.40/32']})))}\n';
      stoppedRuntimeDocument.update(9, '$homeHeader${synthesized.yaml}');

      final stopped = container.read(sharedStateProvider);
      expect(stopped.vpnOptions!.ipv6, isTrue);
      expect(stopped.vpnOptions!.port, 19234);
      expect(stopped.vpnOptions!.routeAddress, contains('10.20.30.40/32'));

      // Active runtime record takes precedence over stoppedRuntimeDocument.
      settingsRuntimeRecord.value = SettingsRuntimeRecord(
        config,
        'ipv6: false\nmixed-port: 18888\n',
      );
      final running = container.read(sharedStateProvider);
      expect(running.vpnOptions!.ipv6, isFalse);
      expect(running.vpnOptions!.port, 18888);

      // Clearing runtime record falls back to stoppedRuntimeDocument cleanly.
      settingsRuntimeRecord.value = null;
      final restored = container.read(sharedStateProvider);
      expect(restored.vpnOptions!.ipv6, isTrue);
      expect(restored.vpnOptions!.port, 19234);
    },
  );

  test(
    'stoppedRuntimeDocument bound to profile A never leaks into profile B',
    () async {
      await AppLocalizations.load(const Locale('en'));
      final container = ProviderContainer(
        overrides: [
          currentProfileIdProvider.overrideWithBuild((_, _) => 10),
          currentProfileProvider.overrideWithValue(
            const Profile(
              id: 10,
              label: 'B',
              autoUpdateDuration: Duration.zero,
            ),
          ),
          vpnSettingProvider.overrideWithBuild(
            (_, _) => const VpnProps(ipv6: false),
          ),
          patchClashConfigProvider.overrideWithBuild(
            (_, _) => const PatchClashConfig(mixedPort: 7890),
          ),
        ],
      );
      addTearDown(container.dispose);

      stoppedRuntimeDocument.update(9, 'ipv6: true\nmixed-port: 19999\n');

      final shared = container.read(sharedStateProvider);
      expect(shared.vpnOptions!.ipv6, isFalse);
      expect(shared.vpnOptions!.port, 7890);

      // Direct assignment without profile binding applies immediately.
      stoppedRuntimeDocument.value = 'ipv6: true\nmixed-port: 19456\n';
      final direct = container.read(sharedStateProvider);
      expect(direct.vpnOptions!.ipv6, isTrue);
      expect(direct.vpnOptions!.port, 19456);
    },
  );
}
