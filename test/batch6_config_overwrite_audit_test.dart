import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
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

  group('Batch 6 defect reproductions (STAB-031 ~ STAB-034)', () {
    test('STAB-031: javascript.dart allocates QuickJS runtime without dispose and lacks non-Map guard', () async {
      final source = await File('lib/common/javascript.dart').readAsString();
      expect(source, contains('getJavascriptRuntime()'));
      // Bug: runtime.dispose() is never called on success or error paths.
      expect(source, isNot(contains('.dispose(')));
      // Bug: rawResult is passed straight into Map<String, dynamic>.from without type guard.
      expect(source, contains('Map<String, dynamic>.from(res.rawResult)'));

      // Also verify resolveScriptSnapshotRuntimeBase propagates script TypeError directly.
      await expectLater(
        () => resolveScriptSnapshotRuntimeBase(
          loadSnapshot: () async => 'mode: rule\nrules: []\n'.codeUnits,
          normalizeSnapshot: (_) async => {'mode': 'rule', 'rules': const []},
          fallbackNormalized: () async => {'mode': 'rule', 'rules': const []},
          evaluateScript: (_) async => Map<String, dynamic>.from('not-a-map' as dynamic),
        ),
        throwsA(isA<TypeError>()),
      );
    });

    test('STAB-032: synthesizeEffectiveConfig throws raw TypeError/NoSuchMethodError on malformed YAML types', () async {
      // 1) dns is a scalar bool instead of a Map -> NoSuchMethodError on base['dns']?['enable']
      expect(
        () => synthesizeEffectiveConfig(
          source: {'mode': 'rule', 'dns': false, 'rules': const []},
          patch: defaultClashConfig,
          appendSystemDns: false,
          defaultUA: 'SlClash/test',
          providerDirectory: tempDir.path,
        ),
        throwsA(isA<NoSuchMethodError>()),
      );

      // 2) dns.nameserver is a String instead of a List -> TypeError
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
        throwsA(isA<TypeError>()),
      );

      // 3) proxy-providers contains a null entry (empty YAML key) -> TypeError
      expect(
        () => synthesizeEffectiveConfig(
          source: {
            'mode': 'rule',
            'proxy-providers': {'empty_sub': null},
            'rules': const [],
          },
          patch: defaultClashConfig,
          appendSystemDns: false,
          defaultUA: 'SlClash/test',
          providerDirectory: tempDir.path,
        ),
        throwsA(isA<TypeError>()),
      );

      // 4) sniffer.sniff contains a null protocol block -> NoSuchMethodError
      expect(
        () => synthesizeEffectiveConfig(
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
        ),
        throwsA(isA<NoSuchMethodError>()),
      );

      // 5) listeners contains a non-Map entry with mixed-port: 0 -> TypeError
      expect(
        () => synthesizeEffectiveConfig(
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
        ),
        throwsA(isA<TypeError>()),
      );

      // 6) makeRealProfileTask rawConfig['rules'] with non-string entry throws TypeError
      // instead of FormatException('Invalid mode or rules').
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
        throwsA(isA<TypeError>()),
      );
    });

    test('STAB-033: updateProfiles aborts remaining profiles on first failure and finally clobbers loading state', () async {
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

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      final requestedPaths = <String>[];
      final slowHold = Completer<void>();
      server.listen((req) async {
        requestedPaths.add(req.uri.path);
        if (req.uri.path == '/fail') {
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

      // Part A: updateProfiles() stops at p1 and never requests p2.
      await expectLater(
        () => container.read(profilesActionProvider.notifier).updateProfiles(),
        throwsA(anything),
      );
      expect(requestedPaths, ['/fail']);
      expect(requestedPaths, isNot(contains('/second')));

      // Part B: concurrent updateProfile(showLoading: true) gets its loading flag
      // cleared prematurely by an older superseded update's unconditional finally.
      final p3Fail = Profile(
        id: 903,
        label: 'RaceSub',
        url: '$baseUrl/fail',
        autoUpdateDuration: defaultUpdateDuration,
      );
      container.read(profilesProvider.notifier).resetFromRestore([p3]);
      final sub = container.listen(
        isUpdatingProvider(p3.updatingKey),
        (_, _) {},
      );
      addTearDown(sub.close);

      // Start update #1 (will block on /slow, then fail after being superseded)
      final first = container
          .read(profilesActionProvider.notifier)
          .updateProfile(p3, showLoading: true, publishInput: false);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(container.read(isUpdatingProvider(p3.updatingKey)), isTrue);

      // Start update #2 (supersedes update #1) with showLoading: true,
      // while #2 is still in flight on /slow.
      final second = container
          .read(profilesActionProvider.notifier)
          .updateProfile(p3, showLoading: true, publishInput: false);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(container.read(isUpdatingProvider(p3.updatingKey)), isTrue);

      // Now even a separate showLoading: false update finishing on the same key
      // clears isUpdatingProvider to false!
      final silent = container
          .read(profilesActionProvider.notifier)
          .updateProfile(p3Fail, showLoading: false, publishInput: true);
      await expectLater(silent, throwsA(anything));
      // Bug: loading spinner for the active in-flight update is now falsely false.
      expect(container.read(isUpdatingProvider(p3.updatingKey)), isFalse);

      slowHold.complete();
      final r1 = await first;
      final r2 = await second;
      expect(r1, ProfileSourceMutationOutcome.superseded);
      expect(r2, ProfileSourceMutationOutcome.superseded);
    });

    test('STAB-034: addedRules with MATCH placeholder retains invalid literal MATCH target when profile lacks MATCH rule', () async {
      final res = await makeRealProfileTask(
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
            // No MATCH fallback rule in subscription.
            'rules': ['DOMAIN,a.com,DIRECT'],
          },
          addedRules: [Rule.parse('DOMAIN,custom.example.com,MATCH')],
        ),
      );

      // Bug: 'MATCH' is emitted verbatim as the proxy target, which Mihomo rejects.
      expect(res.a, contains('DOMAIN,custom.example.com,MATCH'));
    });
  });
}
