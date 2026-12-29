import 'dart:async';
import 'dart:io';
import 'dart:ui' show Locale;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/services/mihomo_config/source_config.dart';
import 'package:fl_clash/services/profile_source_mutation.dart';
import 'package:fl_clash/services/settings/settings_commit.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

MakeRealProfileState _makeState({
  required String profilesPath,
  required Map<String, dynamic> rawConfig,
  List<Rule> addedRules = const [],
  List<Rule> rules = const [],
}) {
  return MakeRealProfileState(
    profilesPath: profilesPath,
    profileId: 1,
    rawConfig: rawConfig,
    realPatchConfig: defaultClashConfig,
    appendSystemDns: false,
    addedRules: addedRules,
    rules: rules,
    proxyGroups: const [],
    defaultUA: 'SlClash/test',
  );
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('batch6_audit_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Batch 6 baseline — config synthesis, overwrite and settings contract', () {
    test('synthesizeEffectiveConfig applies defaults, overrides and yamlPatch', () {
      const scope = '1:deadbeefdeadbeefdeadbeefdeadbeef';
      final effective = synthesizeEffectiveConfig(
        source: {
          'mode': 'rule',
          'mixed-port': 7890,
          'proxies': const [],
          'proxy-groups': const [],
          'rules': ['DOMAIN,example.com,DIRECT', 'MATCH,DIRECT'],
        },
        patch: defaultClashConfig,
        appendSystemDns: true,
        defaultUA: 'SlClash/test',
        providerDirectory: tempDir.path,
        scopeKey: scope,
        overrides: ConfigOverrides(
          global: const {'log-level': 'debug'},
          profiles: {
            scope: ProfileOverrideEntry(
              fields: const {'allow-lan': true},
              yamlPatch: 'unified-delay: true\n',
            ),
          },
        ),
      );

      expect(effective.resolved['log-level'], 'debug');
      expect(effective.resolved['allow-lan'], true);
      expect(effective.resolved['unified-delay'], true);
      expect(
        (effective.resolved['dns'] as Map)['nameserver'] as List,
        contains('system://'),
      );
    });

    test('makeRealProfileTask resolves MATCH placeholder when subscription has MATCH rule', () async {
      final res = await makeRealProfileTask(
        _makeState(
          profilesPath: tempDir.path,
          rawConfig: {
            'mode': 'rule',
            'rules': ['DOMAIN,a.com,DIRECT', 'MATCH,Proxy'],
          },
          addedRules: [Rule.parse('DOMAIN,added.example.com,MATCH')],
        ),
      );

      expect(res.a, contains('DOMAIN,added.example.com,Proxy'));
      expect(res.a, isNot(contains('DOMAIN,added.example.com,MATCH')));
    });

    test('settingsApplyKind and hotSettingsDelta classify scalar edit as hot', () {
      const base = Config(
        currentProfileId: 1,
        themeProps: ThemeProps(),
        patchClashConfig: PatchClashConfig(allowLan: false),
      );
      final next = base.copyWith(
        patchClashConfig: base.patchClashConfig.copyWith(allowLan: true),
      );
      expect(settingsApplyKind(base, next), SettingsApplyKind.hot);

      final beforeDoc = yaml.encode({'allow-lan': false, 'mode': 'rule'});
      final afterDoc = yaml.encode({'allow-lan': true, 'mode': 'rule'});
      final delta = hotSettingsDelta(
        SettingsRuntimeRecord(base, beforeDoc, configRevision: 'rev-1'),
        next,
        afterDoc,
      );
      expect(delta, {'allow-lan': true});
    });
  });

  group('Batch 6 defect fixes (STAB-031 ~ STAB-034)', () {
    test('STAB-031: javascript.dart disposes QuickJS runtime in finally and guards non-Map returns with FormatException', () async {
      final source = await File('lib/common/javascript.dart').readAsString();
      expect(source, contains('getJavascriptRuntime()'));
      expect(source, contains('defaultScriptTimeout'));
      expect(source, contains('.timeout('));
      expect(source, contains('ScriptEvaluationException'));
      expect(source, contains('finally'));
      expect(source, contains('runtime.dispose()'));

      expect(() => parseScriptEvalResult('not-a-map'), throwsFormatException);
      expect(() => parseScriptEvalResult(null), throwsFormatException);
      expect(() => parseScriptEvalResult([1, 2]), throwsFormatException);
      expect(parseScriptEvalResult({'mode': 'direct'}), {'mode': 'direct'});

      await expectLater(
        () => resolveScriptSnapshotRuntimeBase(
          loadSnapshot: () async => 'mode: rule\nrules: []\n'.codeUnits,
          normalizeSnapshot: (_) async => {'mode': 'rule', 'rules': const []},
          fallbackNormalized: () async => {'mode': 'rule', 'rules': const []},
          evaluateScript: (_) async => parseScriptEvalResult('not-a-map'),
        ),
        throwsFormatException,
      );
    });

    test('STAB-032: synthesizeEffectiveConfig and makeRealProfileTask handle malformed YAML types cleanly', () async {
      // 1) dns is a scalar bool instead of a Map -> FormatException
      expect(
        () => synthesizeEffectiveConfig(
          source: {'mode': 'rule', 'dns': false, 'rules': const []},
          patch: defaultClashConfig,
          appendSystemDns: false,
          defaultUA: 'SlClash/test',
          providerDirectory: tempDir.path,
        ),
        throwsFormatException,
      );

      // 2) dns.nameserver is a String instead of a List -> FormatException
      expect(
        () => synthesizeEffectiveConfig(
          source: {
            'mode': 'rule',
            'dns': {'enable': true, 'nameserver': '223.5.5.5'},
            'rules': const [],
          },
          patch: defaultClashConfig,
          appendSystemDns: false,
          defaultUA: 'SlClash/test',
          providerDirectory: tempDir.path,
        ),
        throwsFormatException,
      );

      // 3) proxy-providers contains a null entry (empty YAML key) -> safely ignored
      final nullProviderConfig = synthesizeEffectiveConfig(
        source: {
          'mode': 'rule',
          'proxy-providers': {'empty_sub': null},
          'rules': const [],
        },
        patch: defaultClashConfig,
        appendSystemDns: false,
        defaultUA: 'SlClash/test',
        providerDirectory: tempDir.path,
      );
      expect(nullProviderConfig.resolved['mode'], 'rule');

      // 4) sniffer.sniff contains a null protocol block -> safely ignored
      final nullSniffConfig = synthesizeEffectiveConfig(
        source: {
          'mode': 'rule',
          'sniffer': {
            'sniff': {'HTTP': null},
          },
          'rules': const [],
        },
        patch: defaultClashConfig,
        appendSystemDns: false,
        defaultUA: 'SlClash/test',
        providerDirectory: tempDir.path,
      );
      expect(nullSniffConfig.resolved['sniffer'], isA<Map>());

      // 5) listeners contains a non-Map entry with mixed-port: 0 -> safely ignored
      final badListenerConfig = synthesizeEffectiveConfig(
        source: {
          'mode': 'rule',
          'mixed-port': 0,
          'listeners': ['bad-entry'],
          'rules': const [],
        },
        patch: defaultClashConfig,
        appendSystemDns: false,
        defaultUA: 'SlClash/test',
        providerDirectory: tempDir.path,
      );
      expect(badListenerConfig.resolved['mixed-port'], isA<int>());

      // 6) makeRealProfileTask rawConfig['rules'] with non-string entry throws FormatException
      await expectLater(
        () => makeRealProfileTask(
          _makeState(
            profilesPath: tempDir.path,
            rawConfig: {
              'mode': 'rule',
              'rules': [12345],
            },
          ),
        ),
        throwsFormatException,
      );
    });

    test('STAB-033: updateProfiles isolates per-profile errors and concurrent updateProfile preserves active loading state', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final prevOverrides = HttpOverrides.current;
      final prevUa = request.userAgent;
      HttpOverrides.global = null;
      request.userAgent = 'SlClash/test';
      addTearDown(() {
        HttpOverrides.global = prevOverrides;
        request.userAgent = prevUa;
      });
      globalState.packageInfo = PackageInfo(
        appName: 'SlClash',
        packageName: 'com.follow.clash',
        version: '0.0.1',
        buildNumber: '1',
      );

      await AppLocalizations.load(const Locale('en'));
      AppPath.useDirectoryForTesting(tempDir);
      addTearDown(AppPath.resetForTesting);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      final requestedPaths = <String>[];
      final slowHold = Completer<void>();
      server.listen((req) async {
        requestedPaths.add(req.uri.path);
        if (req.uri.path == '/fail' || req.uri.path == '/second') {
          req.response.statusCode = HttpStatus.internalServerError;
          await req.response.close();
          return;
        }
        if (req.uri.path == '/slow') {
          await slowHold.future;
          req.response.statusCode = HttpStatus.internalServerError;
          await req.response.close();
          return;
        }
        req.response.statusCode = HttpStatus.ok;
        req.response.write('mode: rule\nrules: []\n');
        await req.response.close();
      });

      final baseUrl = 'http://127.0.0.1:${server.port}';
      final p1 = Profile(
        id: 901,
        label: 'FailSub',
        url: '$baseUrl/fail',
        autoUpdateDuration: defaultUpdateDuration,
      );
      final p2 = Profile(
        id: 902,
        label: 'SecondSub',
        url: '$baseUrl/second',
        autoUpdateDuration: defaultUpdateDuration,
      );
      final p3 = Profile(
        id: 903,
        label: 'RaceSub',
        url: '$baseUrl/slow',
        autoUpdateDuration: defaultUpdateDuration,
      );

      final container = ProviderContainer(
        overrides: [
          profilesStreamProvider.overrideWith((ref) => const Stream.empty()),
        ],
      );
      addTearDown(container.dispose);
      globalState.container = container;
      container.read(profilesProvider.notifier).resetFromRestore([p1, p2, p3]);

      // Part A: updateProfiles() isolates p1 failure and still requests p2.
      slowHold.complete();
      await container.read(profilesActionProvider.notifier).updateProfiles();
      expect(requestedPaths, containsAllInOrder(['/fail', '/second']));

      // Part B: concurrent updateProfile(showLoading: true) keeps loading state active
      // even when a separate showLoading: false update finishes with an error.
      final nextHold = Completer<void>();
      final server2 = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server2.close(force: true));
      server2.listen((req) async {
        if (req.uri.path == '/fail') {
          req.response.statusCode = HttpStatus.internalServerError;
          await req.response.close();
          return;
        }
        await nextHold.future;
        req.response.statusCode = HttpStatus.internalServerError;
        await req.response.close();
      });
      final baseUrl2 = 'http://127.0.0.1:${server2.port}';
      final p3Slow = p3.copyWith(url: '$baseUrl2/slow');
      final p3Fail = p3.copyWith(url: '$baseUrl2/fail');
      container.read(profilesProvider.notifier).resetFromRestore([p3Slow]);
      final sub = container.listen(
        isUpdatingProvider(p3Slow.updatingKey),
        (_, _) {},
      );
      addTearDown(sub.close);

      final first = container
          .read(profilesActionProvider.notifier)
          .updateProfile(p3Slow, showLoading: true, publishInput: false);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(container.read(isUpdatingProvider(p3Slow.updatingKey)), isTrue);

      final second = container
          .read(profilesActionProvider.notifier)
          .updateProfile(p3Slow, showLoading: true, publishInput: false);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(container.read(isUpdatingProvider(p3Slow.updatingKey)), isTrue);

      final silent = container
          .read(profilesActionProvider.notifier)
          .updateProfile(p3Fail, showLoading: false, publishInput: true);
      await expectLater(silent, throwsA(anything));
      expect(container.read(isUpdatingProvider(p3Slow.updatingKey)), isTrue);

      nextHold.complete();
      final r1 = await first;
      final r2 = await second;
      expect(r1, ProfileSourceMutationOutcome.superseded);
      expect(r2, ProfileSourceMutationOutcome.superseded);
      expect(container.read(isUpdatingProvider(p3Slow.updatingKey)), isFalse);
    });

    test('STAB-034: addedRules with MATCH placeholder falls back to first select group or DIRECT when profile lacks MATCH rule', () async {
      final withSelectGroup = await makeRealProfileTask(
        _makeState(
          profilesPath: tempDir.path,
          rawConfig: {
            'mode': 'rule',
            'proxies': const [],
            'proxy-groups': [
              {
                'name': 'Proxy',
                'type': 'select',
                'proxies': ['DIRECT'],
              },
            ],
            'rules': ['DOMAIN,a.com,DIRECT'],
          },
          addedRules: [Rule.parse('DOMAIN,custom.example.com,MATCH')],
        ),
      );

      expect(withSelectGroup.a, contains('DOMAIN,custom.example.com,Proxy'));
      expect(withSelectGroup.a, isNot(contains('DOMAIN,custom.example.com,MATCH')));

      final withoutGroups = await makeRealProfileTask(
        _makeState(
          profilesPath: tempDir.path,
          rawConfig: {
            'mode': 'rule',
            'proxies': const [],
            'proxy-groups': const [],
            'rules': ['DOMAIN,a.com,DIRECT'],
          },
          addedRules: [Rule.parse('DOMAIN,custom.example.com,MATCH')],
        ),
      );

      expect(withoutGroups.a, contains('DOMAIN,custom.example.com,DIRECT'));
      expect(withoutGroups.a, isNot(contains('DOMAIN,custom.example.com,MATCH')));
    });
  });
}
