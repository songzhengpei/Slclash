import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:fl_clash/common/javascript.dart';
import 'package:fl_clash/common/task.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/services/mihomo_config/source_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('stacked_overwrite_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    '3-layer stack merges JS script diff, added rules (profile > global ASC), and yamlPatch in precedence order',
    () async {
      const scope = '1:deadbeefdeadbeefdeadbeefdeadbeef';
      final sourceBytes = utf8.encode('''
mode: rule
log-level: info
x-unknown-top: keep-me
dns:
  enable: true
  nameserver: [1.1.1.1]
rules:
  - DOMAIN,sub.example.invalid,DIRECT
  - MATCH,DIRECT
''');
      final normalized = <String, dynamic>{
        'mode': 'rule',
        'log-level': 'info',
        'dns': {
          'enable': true,
          'nameserver': ['1.1.1.1'],
        },
        'rules': ['DOMAIN,sub.example.invalid,DIRECT', 'MATCH,DIRECT'],
      };

      // Layer 1: simulate JS script transform on normalized copy.
      final scriptBase = await resolveScriptSnapshotRuntimeBase(
        loadSnapshot: () async => sourceBytes,
        normalizeSnapshot: (_) async => normalized,
        fallbackNormalized: () async => normalized,
        mergeBase: profileBase,
        evaluateScript: (input) async {
          input['mode'] = 'global';
          input['log-level'] = 'debug';
          input['rules'] = [
            'DOMAIN,layer1-script.invalid,DIRECT',
            ...(input['rules'] as List),
          ];
          return input;
        },
      );

      // Layer 2: added rules (already ordered profile > global, order ASC).
      final addedRules = [
        Rule.parse('DOMAIN,layer2-profile-1.invalid,DIRECT', id: 1),
        Rule.parse('DOMAIN,layer2-profile-2.invalid,REJECT', id: 2),
        Rule.parse('DOMAIN,layer2-global-1.invalid,DIRECT', id: 3),
        Rule.parse('DOMAIN,layer2-global-2.invalid,REJECT', id: 4),
      ];

      // Layer 3a: yamlPatch without top-level rules overrides scalars while
      // preserving Layer 1 mode/unknown field/rule and Layer 2 prepended rules.
      final patchScalars = const ConfigOverrides.empty().setYamlPatch(
        scope,
        'log-level: warning\nunified-delay: false\ntcp-concurrent: false\n',
      );
      final stackedResult = await makeRealProfileTask(
        MakeRealProfileState(
          profilesPath: tempDir.path,
          profileId: 1,
          rawConfig: scriptBase,
          realPatchConfig: defaultClashConfig,
          appendSystemDns: false,
          addedRules: addedRules,
          rules: const [],
          proxyGroups: const [],
          defaultUA: 'SlClash/test',
        ),
        overrides: patchScalars,
        scopeKey: scope,
      );
      final stacked = parseMihomoSourceConfig(stackedResult.a);
      expect(stacked['x-unknown-top'], 'keep-me');
      expect(stacked['mode'], 'global');
      expect(stacked['log-level'], 'warning');
      expect(stacked['unified-delay'], isFalse);
      expect(stacked['tcp-concurrent'], isFalse);
      expect(stacked['rules'], [
        'DOMAIN,layer2-profile-1.invalid,DIRECT',
        'DOMAIN,layer2-profile-2.invalid,REJECT',
        'DOMAIN,layer2-global-1.invalid,DIRECT',
        'DOMAIN,layer2-global-2.invalid,REJECT',
        'DOMAIN,layer1-script.invalid,DIRECT',
        'DOMAIN,sub.example.invalid,DIRECT',
        'MATCH,DIRECT',
      ]);

      // Layer 3b: yamlPatch with top-level rules overrides Layer 1 & Layer 2.
      final patchRules = const ConfigOverrides.empty().setYamlPatch(
        scope,
        'rules:\n  - DOMAIN,layer3-yaml.invalid,DIRECT\n  - MATCH,DIRECT\n',
      );
      expect(patchRules.hasYamlPatchPath(scope, const ['rules']), isTrue);
      final overriddenResult = await makeRealProfileTask(
        MakeRealProfileState(
          profilesPath: tempDir.path,
          profileId: 1,
          rawConfig: scriptBase,
          realPatchConfig: defaultClashConfig,
          appendSystemDns: false,
          addedRules: addedRules,
          rules: const [],
          proxyGroups: const [],
          defaultUA: 'SlClash/test',
        ),
        overrides: patchRules,
        scopeKey: scope,
      );
      final overridden = parseMihomoSourceConfig(overriddenResult.a);
      expect(overridden['rules'], [
        'DOMAIN,layer3-yaml.invalid,DIRECT',
        'MATCH,DIRECT',
      ]);
      expect(overridden['mode'], 'global');
    },
  );

  test(
    'legacy OverwriteType.custom preserves custom rules when present and stacks added rules when empty',
    () async {
      final db = Database(NativeDatabase.memory());
      addTearDown(db.close);
      const profileId = 42;
      const scriptId = 99;
      await db.scripts.put(
        Script(
          id: scriptId,
          label: 'BoundScript',
          lastUpdateTime: DateTime(2026),
        ).toCompanion(),
      );
      await db.profiles.put(
        const Profile(
          id: profileId,
          label: 'Legacy',
          url: 'https://example.invalid/sub',
          autoUpdateDuration: Duration(hours: 1),
          overwriteType: OverwriteType.custom,
          scriptId: scriptId,
        ).toCompanion(),
      );
      await db.rulesDao.putProfileAddedRule(
        profileId,
        const Rule(
          id: 10,
          ruleAction: RuleAction.DOMAIN,
          content: 'added.invalid',
          ruleTarget: 'DIRECT',
          order: 'a0',
        ),
      );
      await db.rulesDao.putProfileCustomRule(
        profileId,
        const Rule(
          id: 11,
          ruleAction: RuleAction.DOMAIN,
          content: 'legacy-custom.invalid',
          ruleTarget: 'REJECT',
          order: 'a0',
        ),
      );

      final loadedScript = await db.scriptsDao
          .get(scriptId)
          .getSingleOrNull();
      final loadedAdded = await db.rulesDao.queryAddedRules(profileId).get();
      final loadedCustom = await db.rulesDao
          .queryProfileCustomRules(profileId)
          .get();
      expect(loadedScript?.id, scriptId);
      expect(loadedAdded.map((r) => r.content).toList(), ['added.invalid']);
      expect(loadedCustom.map((r) => r.content).toList(), [
        'legacy-custom.invalid',
      ]);

      final withLegacy = await makeRealProfileTask(
        MakeRealProfileState(
          profilesPath: tempDir.path,
          profileId: profileId,
          rawConfig: {
            'mode': 'rule',
            'rules': ['MATCH,DIRECT'],
          },
          realPatchConfig: defaultClashConfig,
          appendSystemDns: false,
          addedRules: loadedAdded,
          rules: loadedCustom,
          proxyGroups: const [],
          defaultUA: 'SlClash/test',
        ),
      );
      expect(parseMihomoSourceConfig(withLegacy.a)['rules'], [
        'DOMAIN,legacy-custom.invalid,REJECT',
      ]);

      final afterClear = await makeRealProfileTask(
        MakeRealProfileState(
          profilesPath: tempDir.path,
          profileId: profileId,
          rawConfig: {
            'mode': 'rule',
            'rules': ['MATCH,DIRECT'],
          },
          realPatchConfig: defaultClashConfig,
          appendSystemDns: false,
          addedRules: loadedAdded,
          rules: const [],
          proxyGroups: const [],
          defaultUA: 'SlClash/test',
        ),
      );
      expect(parseMihomoSourceConfig(afterClear.a)['rules'], [
        'DOMAIN,added.invalid,DIRECT',
        'MATCH,DIRECT',
      ]);
    },
  );

  test('formatScriptError extracts only script failures', () {
    expect(
      formatScriptError(const ScriptEvaluationException('boom')),
      'boom',
    );
    expect(
      formatScriptError(TimeoutException('Script timed out after 8s')),
      'Script timed out after 8s',
    );
    expect(
      formatScriptError(
        const FormatException('Script main() must return a config Map'),
      ),
      'Script main() must return a config Map',
    );
    expect(formatScriptError(const FormatException('Invalid dns')), isNull);
    expect(formatScriptError(StateError('other')), isNull);
  });
}
