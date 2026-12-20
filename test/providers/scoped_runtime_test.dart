import 'dart:convert';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

void main() {
  test('scoped mode, DNS change and preset do not leak across owners', () {
    const config = Config(currentProfileId: 1, themeProps: ThemeProps());
    final container = ProviderContainer(
      overrides: buildConfigOverrides(config),
    );
    addTearDown(() {
      container.dispose();
      settingsRuntimeRecord.value = null;
    });
    void activate(String owner) {
      final base = <String, dynamic>{
        'mode': 'rule',
        'mixed-port': 7892,
        'allow-lan': false,
        'port': 7890,
      };
      final input = RuntimeInput(null, {}, profileScope(1, owner));
      settingsRuntimeRecord.value = SettingsRuntimeRecord(
        config,
        '',
        profileOwner: owner,
        document: RuntimeDocument(input, base, base, {}, false, true),
      );
    }

    activate('a');
    expect(container.read(effectivePatchProvider).mixedPort, 7892);
    container
        .read(patchClashConfigProvider.notifier)
        .update((p) => p.copyWith(mode: Mode.direct));
    container.read(overrideDnsProvider.notifier).setForProfile(true);
    container
        .read(patchClashConfigProvider.notifier)
        .update((p) => p.copyWith.dns(ipv6: true));
    expect(container.read(effectivePatchProvider).mode, Mode.direct);
    expect(container.read(effectivePatchProvider).dns.ipv6, true);
    expect(container.read(scopedOverrideDnsProvider), true);
    final store = container.read(configProvider).runtimeOverrides;
    expect(store[globalScope], isNull);
    expect(store['1/a'].length, 1);
    expect(jsonEncode(store['1/a']), isNot(contains('port')));
    activate('b');
    expect(container.read(effectivePatchProvider).mode, Mode.rule);
    expect(container.read(scopedOverrideDnsProvider), false);
    expect(container.read(effectivePatchProvider).dns.ipv6, false);
    activate('a');
    expect(container.read(scopedOverrideDnsProvider), true);
  });
  test(
    'named list edits preserve new upstream nodes and never snapshot other credentials',
    () {
      final old = {
        'proxies': [
          {'name': 'a', 'password': 'private'},
          {'name': 'b'},
        ],
      };
      final edits = makeEdits(old, {
        'proxies': [
          {'name': 'c'},
          {'name': 'a', 'password': 'private'},
        ],
      });
      expect(jsonEncode(edits), isNot(contains('private')));
      final fresh = overlayEdits({
        'proxies': [
          {'name': 'a', 'password': 'rotated'},
          {'name': 'b'},
          {'name': 'd'},
        ],
      }, edits);
      expect(fresh['proxies'], [
        {'name': 'c'},
        {'name': 'a', 'password': 'rotated'},
        {'name': 'd'},
      ]);
    },
  );
  test(
    'missing provider edits and stale rules need review, reset removes conflicts',
    () {
      final old = {
        'proxy-providers': {
          'a': {'interval': 2},
        },
        'rules': ['before'],
      };
      final store = {
        'p': makeEdits(old, {
          'proxy-providers': {
            'a': {'interval': 3},
          },
          'rules': ['after'],
        }),
      };
      final base = {
        'proxy-providers': <String, dynamic>{},
        'rules': ['changed'],
      };
      final conflicts = <String>{};
      expect(
        overlayEdits(base, editsIn(store, 'p'), conflicts: conflicts),
        base,
      );
      expect(conflicts, hasLength(2));
      final input = RuntimeInput(null, store, 'p');
      final draft = RuntimeDraft(
        RuntimeDocument(input, base, base, conflicts, false, true),
        Config(themeProps: const ThemeProps(), runtimeOverrides: store),
      );
      expect(draft.dirty, false);
      draft.reset();
      expect(draft.proposed, isEmpty);
    },
  );
}
