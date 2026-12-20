import 'dart:convert';

import 'package:fl_clash/common/task.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/source_config.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:flutter_test/flutter_test.dart';

Future<RuntimeDocument> materialize(
  Document source,
  Document store, {
  bool script = false,
}) async {
  final normalized = <String, dynamic>{
    'mode': 'rule',
    'mixed-port': 0,
    'log-level': 'info',
    ...source,
  };
  final base = mergeSourceWithNormalized(source, normalized);
  if (script) base['mode'] = 'global';
  late RuntimeDocument document;
  final out = await makeRealProfileTask(
    MakeRealProfileState(
      profilesPath: 'runtime/profiles',
      profileId: 42,
      rawConfig: base,
      realPatchConfig: const PatchClashConfig(
        mode: Mode.direct,
        mixedPort: 9999,
        globalUa: 'old',
        allowLan: true,
      ),
      overrideDns: false,
      appendSystemDns: false,
      proxyGroups: [],
      rules: [],
      addedRules: [],
      defaultUA: 'fixture',
    ),
    input: RuntimeInput(
      (source: source, normalized: normalized),
      store,
      '42/owner',
      script: script,
    ),
    onDocument: (value) => document = value,
  );
  expect(parseMihomoSourceConfig(out.a)['mode'], document.submitted['mode']);
  return document;
}

void main() {
  test(
    'subscription, platform constraints, automatic port and typed projection',
    () async {
      final src = <String, dynamic>{
        'mode': 'Rule',
        'port': 7890,
        'socks-port': 7891,
        'allow-lan': true,
        'external-controller': '0.0.0.0:9999',
        'ipv6': true,
        'find-process-mode': 'strict',
        'dns': {
          'enable': true,
          'ipv6': true,
          'nameserver': ['system://'],
        },
        'future': {'x': 42},
      };
      final frozen = jsonEncode(src);
      final doc = await materialize(src, {});
      final patch = projectPatch(doc.submitted, defaultClashConfig);
      expect(patch.mode, Mode.rule);
      expect(patch.mixedPort, 7892);
      expect(patch.globalUa, 'fixture');
      expect(patch.findProcessMode, FindProcessMode.strict);
      expect(patch.allowLan, false);
      expect(doc.submitted['external-controller'], '');
      expect(doc.submitted['future'], {'x': 42});
      expect(doc.submitted['dns']['ipv6'], true);
      expect(jsonEncode(src), frozen);
    },
  );
  test(
    'script, global, owner, restore identity, reset and legacy migration',
    () async {
      final base = await materialize({}, {}, script: true);
      expect(base.submitted['mode'], 'global');
      final g = makeEdits(base.inherited, {
        ...base.inherited,
        'mode': 'direct',
        'ipv6': true,
      });
      final current = makeEdits({'mode': 'direct'}, {'mode': 'rule'});
      final store = {globalScope: g, '42/owner': current};
      expect(
        (await materialize({}, store, script: true)).submitted['mode'],
        'rule',
      );
      expect(base.resolve(store)['ipv6'], true);
      expect(
        base.resolve({globalScope: g, '42/new': current})['mode'],
        'direct',
      );
      expect(base.resolve(putEdits(store, '42/owner', {}))['mode'], 'direct');
      expect((await materialize({}, {})).submitted['mode'], 'rule');
      expect(
        () => base.resolve({
          globalScope: makeEdits({}, {'mixed-port': 70000}),
        }),
        throwsFormatException,
      );
    },
  );
  test(
    'node refresh follows name, missing names and stale rules are not resurrected',
    () {
      final base = <String, dynamic>{
        'proxies': [
          {'name': 'a', 'port': 1, 'server': 'before'},
        ],
        'rules': ['MATCH,a'],
      };
      final next = <String, dynamic>{
        'proxies': [
          {'name': 'a', 'port': 2, 'server': 'before'},
        ],
        'rules': ['MATCH,b'],
      };
      final edits = makeEdits(base, next);
      expect(jsonEncode(edits), isNot(contains('before')));
      final skipped = <String>{};
      final newer = overlayEdits(
        {
          'proxies': [
            {'name': 'b'},
            {'name': 'a', 'port': 1, 'server': 'after'},
          ],
          'rules': ['MATCH,c'],
        },
        edits,
        conflicts: skipped,
      );
      expect(newer['proxies'][1], {'name': 'a', 'port': 2, 'server': 'after'});
      expect(newer['rules'], ['MATCH,c']);
      expect(skipped, contains('["rules"]'));
      expect(
        overlayEdits({'proxies': []}, edits, conflicts: skipped)['proxies'],
        isEmpty,
      );
      expect(skipped, contains('["proxies"]'));
    },
  );
  test('persist, retry and rollback only the failed edit', () {
    const before = Config(
      themeProps: ThemeProps(),
      appSettingProps: AppSettingProps(),
    );
    final attempted = before.copyWith(
      runtimeOverrides: {
        globalScope: makeEdits({}, {'mode': 'global'}),
      },
    );
    expect(Config.fromJson(jsonDecode(jsonEncode(attempted))), attempted);
    expect(settingsApplyKind(before, attempted), SettingsApplyKind.reload);
    final current = attempted.copyWith(
      runtimeOverrides: {
        globalScope: makeEdits({}, {'mode': 'direct'}),
      },
    );
    expect(rollbackSettings(before, attempted, current), current);
    expect(rollbackSettings(before, attempted, attempted), before);
  });
}
