import 'dart:async';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'a cold mode preview restores the inherited value and preserves other settings',
    () async {
      final initial = const ConfigOverrides.empty()
          .setField('ipv6', false)
          .setField('mode', 'global');
      final preview = Completer<void>();
      final c = ProviderContainer(
        overrides: [
          currentProfileProvider.overrideWith(
            (_) => const Profile(id: 9, autoUpdateDuration: Duration.zero),
          ),
          configOverridesProvider.overrideWithBuild((_, _) => initial),
          effectiveConfigProvider.overrideWith((ref) async {
            final overrides = ref.watch(configOverridesProvider);
            await preview.future;
            return synthesizeEffectiveConfig(
              source: const {'mode': 'DIRECT'},
              scopeKey: '9:owner',
              overrides: overrides,
            );
          }),
        ],
      );
      addTearDown(c.dispose);
      final setup = c.read(setupActionProvider.notifier);
      final first = setup.changeMode(Mode.rule);
      final last = setup.changeMode(Mode.direct);
      await c.pump();
      expect(c.read(configOverridesProvider), initial);
      preview.complete();
      await Future.wait([first, last]);
      expect(c.read(configOverridesProvider), initial.clearField('mode'));
      expect(c.read(checkIpNumProvider), 1);
    },
  );
}
