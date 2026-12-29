import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/phase4_smoke_helper.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/source_config.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:fl_clash/state.dart';

/// End-to-end Android smoke verification for profile overwrite, added rule
/// ordering, QuickJS execution, yamlPatch, custom geox-url and global-ua.
class Phase4OverwriteSmoke {
  Phase4OverwriteSmoke._();

  static const _ruleIds = [990101, 990102, 990103, 990104];
  static const _scriptId = 990110;
  static const _smokeUa = 'SlClash-Smoke-UA/1.0';
  static const _smokeGeoIpUrl = 'https://mirror.example.invalid/geoip.dat';

  static Future<Map<String, Object?>> run() async {
    await Phase4SmokeHelper.seedSmokeProfile('a');
    final container = globalState.container;
    final profileId = container.read(currentProfileIdProvider);
    final originalProfile = profileId == null
        ? null
        : container.read(profileProvider(profileId));
    if (profileId == null || originalProfile == null) {
      final res = <String, Object?>{'ok': false, 'error': 'missing_profile'};
      StartupTrace.mark('smoke_overwrite_result', extras: res);
      return res;
    }

    final originalOverrides = container.read(configOverridesProvider);
    final originalPatch = container.read(patchClashConfigProvider);
    final home = await appPath.homeDirPath;
    final scriptFile = File(await appPath.getScriptPath('$_scriptId'));
    final errors = <String>[];

    var rulesOrderOk = false;
    var quickjsOk = false;
    var quickjsErrorOk = false;
    var stackedOk = false;
    var yamlPatchOk = false;
    var geoxOk = false;
    var globalUaOk = false;

    try {
      await _cleanupSmokeRows(scriptFile);
      final scope = profileScopeKey(
        profileId,
        await captureProfileOwner(home, profileId),
      );

      // 1) Verify added rules runtime order: profile before global, order ASC.
      const globalFirst = Rule(
        id: 990101,
        ruleAction: RuleAction.DOMAIN,
        content: 'global-first.smoke.invalid',
        ruleTarget: 'DIRECT',
        order: '000a',
      );
      const globalSecond = Rule(
        id: 990102,
        ruleAction: RuleAction.DOMAIN,
        content: 'global-second.smoke.invalid',
        ruleTarget: 'REJECT',
        order: '000b',
      );
      const profileFirst = Rule(
        id: 990103,
        ruleAction: RuleAction.DOMAIN,
        content: 'profile-first.smoke.invalid',
        ruleTarget: 'DIRECT',
        order: '000a',
      );
      const profileSecond = Rule(
        id: 990104,
        ruleAction: RuleAction.DOMAIN,
        content: 'profile-second.smoke.invalid',
        ruleTarget: 'REJECT',
        order: '000b',
      );
      await database.rulesDao.putGlobalRule(globalFirst);
      await database.rulesDao.putGlobalRule(globalSecond);
      await database.rulesDao.putProfileAddedRule(profileId, profileFirst);
      await database.rulesDao.putProfileAddedRule(profileId, profileSecond);
      container.read(profilesProvider.notifier).put(
        originalProfile.copyWith(overwriteType: OverwriteType.standard),
      );
      final standardYaml = await _materialize(profileId);
      final standardConfig = parseMihomoSourceConfig(standardYaml);
      final standardRules = (standardConfig['rules'] as List).cast<String>();
      const expectedLead = [
        'DOMAIN,profile-first.smoke.invalid,DIRECT',
        'DOMAIN,profile-second.smoke.invalid,REJECT',
        'DOMAIN,global-first.smoke.invalid,DIRECT',
        'DOMAIN,global-second.smoke.invalid,REJECT',
      ];
      final standardValidation = await coreController.validateConfigWithData(
        standardYaml,
      );
      final leadMatches =
          standardRules.length >= 4 &&
          List.generate(4, (i) => standardRules[i] == expectedLead[i])
              .every((ok) => ok);
      rulesOrderOk = leadMatches && standardValidation.isEmpty;
      if (!rulesOrderOk) {
        errors.add(
          'rules_order lead=${standardRules.take(5).join("|")} val=$standardValidation',
        );
      }

      // 2) Verify Android QuickJS script execution and error propagation.
      await scriptFile.parent.create(recursive: true);
      await scriptFile.writeAsString('''
function main(config) {
  config['mode'] = 'global';
  config['log-level'] = 'debug';
  config['rules'] = [
    'DOMAIN,quickjs-smoke.invalid,DIRECT',
    ...(config['rules'] || [])
  ];
  return config;
}
''', flush: true);
      await database.scripts.put(
        Script(
          id: _scriptId,
          label: 'CI QuickJS Smoke',
          lastUpdateTime: DateTime.now(),
        ).toCompanion(),
      );
      container.read(profilesProvider.notifier).put(
        originalProfile.copyWith(
          overwriteType: OverwriteType.script,
          scriptId: _scriptId,
        ),
      );
      final scriptYaml = await _materialize(profileId);
      final scriptConfig = parseMihomoSourceConfig(scriptYaml);
      final scriptRules = (scriptConfig['rules'] as List).cast<String>();
      final scriptValidation = await coreController.validateConfigWithData(
        scriptYaml,
      );
      quickjsOk =
          scriptConfig['mode'] == 'global' &&
          scriptConfig['log-level'] == 'debug' &&
          scriptRules.contains('DOMAIN,quickjs-smoke.invalid,DIRECT') &&
          scriptValidation.isEmpty;
      if (!quickjsOk) {
        errors.add(
          'quickjs mode=${scriptConfig['mode']} log=${scriptConfig['log-level']} val=$scriptValidation',
        );
      }

      try {
        await handleEvaluate(
          "function main(config) { throw new Error('smoke-js-boom'); }",
          {'mode': 'rule', 'rules': const <String>[]},
        );
        errors.add('quickjs_error expected ScriptEvaluationException');
      } on ScriptEvaluationException catch (error) {
        quickjsErrorOk = error.message.contains('smoke-js-boom');
        if (!quickjsErrorOk) errors.add('quickjs_error msg=${error.message}');
      }

      // 3) Verify all three layers stacked simultaneously even with
      // overwriteType == standard: JS script + added rules (profile > global,
      // order ASC) + yamlPatch (log-level/unified-delay/tcp-concurrent).
      container.read(profilesProvider.notifier).put(
        originalProfile.copyWith(
          overwriteType: OverwriteType.standard,
          scriptId: _scriptId,
        ),
      );
      container.read(configOverridesProvider.notifier).value = originalOverrides
          .setField('global-ua', _smokeUa, scope: scope)
          .setYamlPatch(
            scope,
            'log-level: warning\nunified-delay: false\ntcp-concurrent: false\n',
          );
      container.read(patchClashConfigProvider.notifier).value = originalPatch
          .copyWith
          .geoXUrl(geoip: _smokeGeoIpUrl);
      final stackedYaml = await _materialize(profileId);
      final stackedConfig = parseMihomoSourceConfig(stackedYaml);
      final stackedRules = (stackedConfig['rules'] as List).cast<String>();
      final stackedValidation = await coreController.validateConfigWithData(
        stackedYaml,
      );
      final stackedLeadMatches =
          stackedRules.length >= 5 &&
          List.generate(4, (i) => stackedRules[i] == expectedLead[i])
              .every((ok) => ok);
      final jsRuleIndex = stackedRules.indexOf(
        'DOMAIN,quickjs-smoke.invalid,DIRECT',
      );
      stackedOk =
          stackedLeadMatches &&
          jsRuleIndex >= 4 &&
          stackedConfig['mode'] == 'global' &&
          stackedConfig['log-level'] == 'warning' &&
          stackedConfig['unified-delay'] == false &&
          stackedConfig['tcp-concurrent'] == false &&
          stackedValidation.isEmpty;
      if (!stackedOk) {
        errors.add(
          'stacked lead=${stackedRules.take(6).join("|")} jsIdx=$jsRuleIndex mode=${stackedConfig['mode']} log=${stackedConfig['log-level']} ud=${stackedConfig['unified-delay']} tc=${stackedConfig['tcp-concurrent']} val=$stackedValidation',
        );
      }

      // 4) Verify yamlPatch final override of top-level rules, custom geox-url,
      // and unified globalState.ua.
      container.read(configOverridesProvider.notifier).value = originalOverrides
          .setField('global-ua', _smokeUa, scope: scope)
          .setYamlPatch(
            scope,
            'log-level: warning\nunified-delay: false\ntcp-concurrent: false\n'
            'rules:\n  - DOMAIN,yaml-wins.smoke.invalid,DIRECT\n  - MATCH,DIRECT\n',
          );
      final patchYaml = await _materialize(profileId);
      final patchConfig = parseMihomoSourceConfig(patchYaml);
      final patchRules = (patchConfig['rules'] as List).cast<String>();
      final patchValidation = await coreController.validateConfigWithData(
        patchYaml,
      );
      yamlPatchOk =
          patchConfig['log-level'] == 'warning' &&
          patchConfig['unified-delay'] == false &&
          patchConfig['tcp-concurrent'] == false &&
          patchRules.length == 2 &&
          patchRules.first == 'DOMAIN,yaml-wins.smoke.invalid,DIRECT' &&
          patchValidation.isEmpty;
      if (!yamlPatchOk) {
        errors.add(
          'yaml_patch log=${patchConfig['log-level']} ud=${patchConfig['unified-delay']} tc=${patchConfig['tcp-concurrent']} rules=${patchRules.join("|")} val=$patchValidation',
        );
      }
      final geoX = patchConfig['geox-url'];
      geoxOk = geoX is Map && geoX['geoip'] == _smokeGeoIpUrl;
      if (!geoxOk) errors.add('geox=$geoX');
      globalUaOk = globalState.ua == _smokeUa;
      if (!globalUaOk) errors.add('global_ua=${globalState.ua}');
    } catch (error) {
      errors.add('exception=${error.runtimeType}:$error');
    } finally {
      container.read(configOverridesProvider.notifier).value =
          originalOverrides;
      container.read(patchClashConfigProvider.notifier).value = originalPatch;
      container.read(profilesProvider.notifier).put(originalProfile);
      await _cleanupSmokeRows(scriptFile);
      container.invalidate(setupStateProvider(profileId));
    }

    final ok =
        rulesOrderOk &&
        quickjsOk &&
        quickjsErrorOk &&
        stackedOk &&
        yamlPatchOk &&
        geoxOk &&
        globalUaOk;
    final result = <String, Object?>{
      'ok': ok,
      'rules_order_ok': rulesOrderOk,
      'quickjs_ok': quickjsOk,
      'quickjs_error_ok': quickjsErrorOk,
      'stacked_ok': stackedOk,
      'yaml_patch_ok': yamlPatchOk,
      'geox_ok': geoxOk,
      'global_ua_ok': globalUaOk,
      if (errors.isNotEmpty) 'errors': errors.join('; '),
    };
    StartupTrace.mark('smoke_overwrite_result', extras: result);
    return result;
  }

  static Future<String> _materialize(int profileId) async {
    final container = globalState.container;
    container.invalidate(setupStateProvider(profileId));
    final setup = await container.read(setupStateProvider(profileId).future);
    final res = await container
        .read(setupActionProvider.notifier)
        .getProfile(
          setupState: setup,
          patchConfig: container
              .read(patchClashConfigProvider)
              .copyWith
              .tun(enable: false),
          preview: true,
        );
    return res.a;
  }

  static Future<void> _cleanupSmokeRows(File scriptFile) async {
    await database.profileRuleLinks.remove((t) => t.ruleId.isIn(_ruleIds));
    await database.rulesDao.delRules(_ruleIds);
    await database.scripts.remove((t) => t.id.equals(_scriptId));
    if (await scriptFile.exists()) {
      await scriptFile.delete();
    }
  }
}
