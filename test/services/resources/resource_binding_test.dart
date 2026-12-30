import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/task.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/resources/resource_update_binding.dart';
import 'package:fl_clash/services/resources/resource_update_plan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yaml/yaml.dart';

class _Core extends CoreHandlerInterface {
  final waiting = Completer<void>();
  final ready = Completer<void>();
  final started = Completer<void>();
  final result = Completer<String?>();
  final calls = <ActionMethod>[];
  final payloads = <dynamic>[];

  @override
  Completer<void> get completer {
    if (!waiting.isCompleted) waiting.complete();
    return ready;
  }

  @override
  Future<T?> invoke<T>({
    required ActionMethod method,
    dynamic data,
    Duration? timeout,
  }) async {
    calls.add(method);
    payloads.add(data);
    if (!started.isCompleted) started.complete();
    return (await result.future) as T?;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError(invocation.memberName.toString());
}

ResourceUpdatePlan _plan(Map<String, String> data) => ResourceUpdatePlan(
  read: (key) async => data[key],
  write: (key, value) async {
    data[key] = value;
    return true;
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final disable in [true, false]) {
    test(
      'cancel while awaiting core readiness: ${disable ? 'off' : 'dispose'}',
      () async {
        var mounted = true;
        final core = _Core();
        final data = <String, String>{};
        final binding = ResourceUpdateBinding(
          plan: _plan(data),
          update: CoreController.test(core).updateGeoDataIfCurrent,
        );
        final opening = binding.checkAutomatic(() => mounted);
        await core.waiting.future;
        if (disable) {
          await binding.setMode('off');
        } else {
          mounted = false;
        }
        core.ready.complete();
        await opening;
        expect(core.calls, isEmpty);
        expect(binding.updating.value, isEmpty);
        expect(data, {if (disable) 'resource_auto_update_mode': 'off'});
      },
    );
  }

  for (final result in ['', null]) {
    test(
      'off after dispatch retains ${result == null ? 'unconfirmed' : 'success'}',
      () async {
        final core = _Core()..ready.complete();
        final data = <String, String>{};
        final binding = ResourceUpdateBinding(
          plan: _plan(data),
          update: CoreController.test(core).updateGeoDataIfCurrent,
        );
        final opening = binding.checkAutomatic(() => true);
        await core.started.future;
        await binding.setMode('off');
        core.result.complete(result);
        await opening;
        expect(core.calls, [ActionMethod.updateGeoData]);
        final history = jsonDecode(data['resource_update_history_v1']!) as Map;
        expect(history.keys, ['geoip']);
        final record = history['geoip'] as Map;
        expect(record['attemptedAt'], greaterThan(0));
        if (result == null) {
          expect(record['failure'], 'unconfirmed');
          expect(record['successAt'], 0);
          expect(record['retryAt'], greaterThan(record['attemptedAt'] as int));
        } else {
          expect(record['failure'], isNull);
          expect(record['successAt'], greaterThan(0));
          expect(record['retryAt'], 0);
        }
      },
    );
  }

  test(
    'app preferences, manual and automatic routes share exact core targets',
    () async {
      SharedPreferences.setMockInitialValues({
        'resource_auto_update_mode': 'off',
        'resource_auto_update_last_run': DateTime.now().millisecondsSinceEpoch,
      });
      final calls = <String>[];
      Future<String> update(
        UpdateGeoDataParams params,
        bool Function() _,
      ) async {
        calls.add('${params.geoType}/${params.geoName}');
        return '';
      }

      final binding = ResourceUpdateBinding(update: update);
      await binding.checkAutomatic(() => true);
      expect(binding.mode.value, 'off');
      expect(calls, isEmpty);
      await binding.manual(() => true, key: 'mmdb');
      expect(calls, ['MMDB/GEOIP.metadb']);
      await binding.setMode('everyThreeDays');
      expect(calls, hasLength(1));

      final reopened = ResourceUpdateBinding(update: update);
      await reopened.checkAutomatic(() => true);
      expect(reopened.mode.value, 'everyThreeDays');
      expect(calls, [
        'MMDB/GEOIP.metadb',
        'GEOIP/GEOIP.dat',
        'GEOSITE/GEOSITE.dat',
        'ASN/ASN.mmdb',
      ]);
      await reopened.checkAutomatic(() => true);
      expect(calls, hasLength(4));
      await reopened.manual(() => true);
      expect(calls.skip(4), [
        'GEOIP/GEOIP.dat',
        'GEOSITE/GEOSITE.dat',
        'MMDB/GEOIP.metadb',
        'ASN/ASN.mmdb',
      ]);
    },
  );

  test(
    'leaving during an update releases progress without continuing the batch',
    () async {
      var mounted = true;
      final started = Completer<void>();
      final pending = Completer<String>();
      final calls = <String>[];
      final binding = ResourceUpdateBinding(
        plan: _plan({}),
        update: (params, _) async {
          calls.add(params.geoType);
          if (!started.isCompleted) {
            started.complete();
            return pending.future;
          }
          return '';
        },
      );
      final first = binding.checkAutomatic(() => mounted);
      await started.future;
      expect(binding.updating.value, {'geoip'});
      mounted = false;
      await binding.checkAutomatic(() => true);
      await expectLater(binding.manual(() => true), throwsStateError);
      expect(calls, ['GEOIP']);
      pending.complete('');
      await first;
      expect(calls, ['GEOIP']);
      expect(binding.updating.value, isEmpty);
      await binding.checkAutomatic(() => true);
      expect(calls, ['GEOIP', 'GEOSITE', 'MMDB', 'ASN']);
    },
  );

  test(
    'a late opening read cannot overwrite a subsequent mode change',
    () async {
      final reading = Completer<void>();
      final pending = Completer<String>();
      var mode = 'daily';
      var calls = 0;
      final binding = ResourceUpdateBinding(
        plan: ResourceUpdatePlan(
          read: (key) async {
            if (!reading.isCompleted) {
              reading.complete();
              return pending.future;
            }
            return mode;
          },
          write: (key, value) async {
            mode = value;
            return true;
          },
        ),
        update: (_, _) async {
          calls++;
          return '';
        },
      );
      final opening = binding.checkAutomatic(() => true);
      await reading.future;
      final change = binding.setMode('everySevenDays');
      pending.complete('daily');
      await Future.wait([opening, change]);
      expect(binding.mode.value, 'everySevenDays');
      expect(calls, 0);
    },
  );

  test(
    'hourly source fields survive reloads without enabling the app plan',
    () async {
      final data = {'resource_auto_update_mode': 'off'};
      var calls = 0;
      final binding = ResourceUpdateBinding(
        plan: _plan(data),
        update: (_, _) async {
          calls++;
          return '';
        },
      );
      for (final (enabled, hours) in [(true, 3), (true, 5), (false, 5)]) {
        final output = await makeRealProfileTask(
          MakeRealProfileState(
            profilesPath: 'runtime/profiles',
            profileId: 42,
            rawConfig: {
              'geo-auto-update': enabled,
              'geo-update-interval': hours,
            },
            realPatchConfig: const PatchClashConfig(),
            appendSystemDns: false,
            proxyGroups: const [],
            rules: const [],
            addedRules: const [],
            defaultUA: 'Slclash-test-UA',
          ),
        );
        final config = loadYaml(output.a) as YamlMap;
        expect(config['geo-auto-update'], enabled);
        expect(config['geo-update-interval'], hours);
        await binding.checkAutomatic(() => true);
        expect(binding.mode.value, 'off');
        expect(calls, 0);
      }
      expect(data, {'resource_auto_update_mode': 'off'});
    },
  );

  test(
    'updateGeoDataIfCurrent encodes trimmed geo-url and omits blank url',
    () async {
      final core = _Core()
        ..ready.complete()
        ..result.complete('');
      final binding = ResourceUpdateBinding(
        plan: _plan({}),
        update: CoreController.test(core).updateGeoDataIfCurrent,
        resolveUrl: (key) => key == 'geoip'
            ? '  https://mirror.example.com/geoip.dat  '
            : '   ',
      );
      await binding.manual(() => true, key: 'geoip');
      expect(core.calls, [ActionMethod.updateGeoData]);
      final first = jsonDecode(core.payloads.single as String) as Map;
      expect(first, {
        'geo-type': 'GEOIP',
        'geo-name': 'GEOIP.dat',
        'geo-url': 'https://mirror.example.com/geoip.dat',
      });

      await binding.manual(() => true, key: 'mmdb');
      final second = jsonDecode(core.payloads.last as String) as Map;
      expect(second, {
        'geo-type': 'MMDB',
        'geo-name': 'GEOIP.metadb',
      });
      expect(second.containsKey('geo-url'), isFalse);
    },
  );

  test(
    'resolveEffectiveGeoXUrl falls back from effective config to patch and default',
    () {
      const patch = GeoXUrl(
        geoip: 'https://patch.example.com/geoip.dat',
        mmdb: '',
      );
      expect(
        resolveEffectiveGeoXUrl(key: 'geoip', patchGeoXUrl: patch),
        'https://patch.example.com/geoip.dat',
      );
      expect(
        resolveEffectiveGeoXUrl(key: 'mmdb', patchGeoXUrl: patch),
        defaultGeoXUrl.mmdb,
      );
    },
  );
}
