import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../mihomo/runtime_document_test.dart' show materialize;

void main() {
  test(
    'R4 basic configuration never seeds a cold port from preferences',
    () async {
      const raw = PatchClashConfig(mixedPort: 7890);
      final edits = makeEdits({'mixed-port': 7892}, {'mixed-port': 8190});
      final store = {'42/owner': edits};
      final config = Config(
        currentProfileId: 42,
        themeProps: const ThemeProps(),
        patchClashConfig: raw,
        runtimeOverrides: store,
      );
      final c = ProviderContainer(
        overrides: [
          ...buildConfigOverrides(config),
          activeScopeProvider.overrideWithValue('42/owner'),
        ],
      );
      addTearDown(() {
        c.dispose();
        settingsRuntimeRecord.value = null;
      });
      final doc = await materialize({
        'mixed-port': 7892,
        'tun': {'mtu': 1400},
      }, store);
      final before = c.read(effectivePatchProvider).mixedPort;
      settingsRuntimeRecord.value = SettingsRuntimeRecord(
        config,
        '',
        profileOwner: 'owner',
        document: doc,
      );
      final after = c.read(effectivePatchProvider).mixedPort;
      expect(doc.submitted['mixed-port'], 8190);
      expect(after, 8190);
      expect(before, anyOf(isNull, 8190));
    },
  );
}
