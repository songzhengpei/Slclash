import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/core/command_outcome.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class MockCoreHandlerInterface extends Mock implements CoreHandlerInterface {}

class FakeCompleter extends Fake implements Completer<dynamic> {
  @override
  bool get isCompleted => true;
}

void main() {
  late MockCoreHandlerInterface mock;
  late CoreController controller;

  setUpAll(() {
    registerFallbackValue(
      const SetupParams(selectedMap: {}, testUrl: 'http://x.com'),
    );
    registerFallbackValue(const InitParams(homeDir: '.', version: 1));
    registerFallbackValue(
      const UpdateParams(
        tun: Tun(),
        mixedPort: 7890,
        allowLan: true,
        findProcessMode: FindProcessMode.off,
        mode: Mode.rule,
        logLevel: LogLevel.info,
        ipv6: false,
        tcpConcurrent: false,
        externalController: ExternalControllerStatus.close,
        unifiedDelay: false,
      ),
    );
      registerFallbackValue(
        const UnfixProxyParams(groupName: 'G'),
      );
    registerFallbackValue(
      const UpdateGeoDataParams(geoType: 't', geoName: 'n'),
    );
  });

  setUp(() {
    mock = MockCoreHandlerInterface();
    CoreController.resetInstance();
    controller = CoreController.test(mock);
  });

  tearDown(() {
    CoreController.resetInstance();
  });

  group('CoreController singleton', () {
    test('test constructor injects mock interface', () {
      expect(controller, isA<CoreController>());
    });

    test('resetInstance allows fresh construction', () {
      CoreController.resetInstance();
      final instance = CoreController.test(mock);
      expect(instance, isA<CoreController>());
    });
  });

  group('lifecycle methods', () {
    test('preload delegates to interface', () async {
      when(() => mock.preload()).thenAnswer((_) async => 'ready');
      final result = await controller.preload();
      expect(result, 'ready');
      verify(() => mock.preload()).called(1);
    });

    test('shutdown delegates to interface', () async {
      when(() => mock.shutdown(true)).thenAnswer((_) async => true);
      await controller.shutdown(true);
      verify(() => mock.shutdown(true)).called(1);
    });

    test('isInit delegates to interface', () async {
      when(() => mock.isInit).thenAnswer((_) async => true);
      final result = await controller.isInit;
      expect(result, true);
    });
  });

  group('config methods', () {
    test('validateConfig delegates to interface', () async {
      when(() => mock.validateConfig('/path')).thenAnswer((_) async => 'ok');
      final result = await controller.validateConfig('/path');
      expect(result, 'ok');
      verify(() => mock.validateConfig('/path')).called(1);
    });

    test('getConfigAtPath canonicalizes rule -> rules', () async {
      when(() => mock.getConfig('/snapshot.yaml')).thenAnswer(
        (_) async => Result.success({
          'mode': 'rule',
          'rule': ['MATCH,DIRECT'],
        }),
      );
      final result = await controller.getConfigAtPath('/snapshot.yaml');
      expect(result['rules'], ['MATCH,DIRECT']);
      expect(result, isNot(contains('rule')));
      expect(result['mode'], 'rule');
    });

    test('getConfigAtPath throws when Core returns an empty result', () async {
      // CoreLib.invoke can return null on timeout, which the interface
      // fakes as Result.success({}). The controller must treat that as a
      // normalization failure so snapshot preservation falls back instead
      // of overlaying an empty normalized config.
      when(
        () => mock.getConfig(any()),
      ).thenAnswer((_) async => Result.success({}));
      await expectLater(
        controller.getConfigAtPath('/snapshot.yaml'),
        throwsA(isA<StateError>()),
      );
    });

    test('getConfigAtPath throws the Core error message on failure', () async {
      when(
        () => mock.getConfig(any()),
      ).thenAnswer((_) async => Result.error('parse failed'));
      await expectLater(
        controller.getConfigAtPath('/snapshot.yaml'),
        throwsA('parse failed'),
      );
    });

    test(
      'setupConfig preloads TUN only after an empty success message',
      () async {
        const params = SetupParams(selectedMap: {}, testUrl: 'http://x.com');
        const setupState = SetupState(
          profileId: null,
          profileLastUpdateDate: null,
          overwriteType: OverwriteType.standard,
          rules: [],
          proxyGroups: [],
          addedRules: [],
          script: null,
          overrideDns: false,
          dns: Dns(),
        );
        when(() => mock.setupConfig(params)).thenAnswer((_) async => '');
        var preloaded = false;
        final message = await controller.setupConfig(
          params: params,
          setupState: setupState,
          preloadInvoke: () async {
            preloaded = true;
          },
        );
        expect(message, isEmpty);
        expect(preloaded, isTrue);
      },
    );

    test('setupConfig skips TUN preload when setupConfig fails', () async {
      const params = SetupParams(selectedMap: {}, testUrl: 'http://x.com');
      const setupState = SetupState(
        profileId: null,
        profileLastUpdateDate: null,
        overwriteType: OverwriteType.standard,
        rules: [],
        proxyGroups: [],
        addedRules: [],
        script: null,
        overrideDns: false,
        dns: Dns(),
      );
      when(
        () => mock.setupConfig(params),
      ).thenAnswer((_) async => 'invalid config');
      var preloaded = false;
      final message = await controller.setupConfig(
        params: params,
        setupState: setupState,
        preloadInvoke: () async {
          preloaded = true;
        },
      );
      expect(message, 'invalid config');
      expect(preloaded, isFalse);
    });

    test('setupConfig skips TUN preload when transport is unconfirmed', () async {
      const params = SetupParams(selectedMap: {}, testUrl: 'http://x.com');
      const setupState = SetupState(
        profileId: null,
        profileLastUpdateDate: null,
        overwriteType: OverwriteType.standard,
        rules: [],
        proxyGroups: [],
        addedRules: [],
        script: null,
        overrideDns: false,
        dns: Dns(),
      );
      when(() => mock.setupConfig(params)).thenAnswer(
        (_) async => CoreCommandOutcome.unconfirmed,
      );
      var preloaded = false;
      final message = await controller.setupConfig(
        params: params,
        setupState: setupState,
        preloadInvoke: () async {
          preloaded = true;
        },
      );
      expect(message, CoreCommandOutcome.unconfirmed);
      expect(preloaded, isFalse);
    });

    test('shouldPreloadVpnAfterSetup is true only for empty messages', () {
      expect(CoreController.shouldPreloadVpnAfterSetup(''), isTrue);
      expect(CoreController.shouldPreloadVpnAfterSetup('is empty'), isFalse);
      expect(
        CoreController.shouldPreloadVpnAfterSetup(CoreCommandOutcome.unconfirmed),
        isFalse,
      );
    });

    test('updateConfig delegates to interface', () async {
      const params = UpdateParams(
        tun: Tun(enable: false),
        mixedPort: 7890,
        allowLan: true,
        findProcessMode: FindProcessMode.off,
        mode: Mode.rule,
        logLevel: LogLevel.info,
        ipv6: false,
        tcpConcurrent: false,
        externalController: ExternalControllerStatus.close,
        unifiedDelay: false,
      );
      when(() => mock.updateConfig(params)).thenAnswer((_) async => 'ok');
      final result = await controller.updateConfig(params);
      expect(result, 'ok');
    });
  });

  group('proxy methods', () {
    test('unfixProxy delegates to interface', () async {
      const params = UnfixProxyParams(groupName: 'G1');
      when(() => mock.unfixProxy(params)).thenAnswer((_) async => '');
      final result = await controller.unfixProxy(params);
      expect(result, '');
      verify(() => mock.unfixProxy(params)).called(1);
    });
  });

  group('connection methods', () {
    test('getConnections parses JSON response', () async {
      when(() => mock.getConnections()).thenAnswer(
        (_) async => json.encode({
          'connections': [
            {
              'id': '1',
              'metadata': {'network': 'tcp'},
              'upload': 0,
              'download': 0,
              'start': '2024-01-01',
              'chains': ['Proxy'],
              'rule': 'DIRECT',
              'rulePayload': '',
            },
          ],
        }),
      );
      final result = await controller.getConnections();
      expect(result.length, 1);
      expect(result.first.id, '1');
    });

    test('getConnections handles empty connections', () async {
      when(
        () => mock.getConnections(),
      ).thenAnswer((_) async => json.encode({'connections': []}));
      final result = await controller.getConnections();
      expect(result, isEmpty);
    });

    test('closeConnection delegates', () async {
      when(() => mock.closeConnection('id1')).thenAnswer((_) async => true);
      await controller.closeConnection('id1');
      verify(() => mock.closeConnection('id1')).called(1);
    });
  });

  group('external providers', () {
    test('getExternalProviders parses JSON', () async {
      when(() => mock.getExternalProviders()).thenAnswer(
        (_) async => json.encode([
          {
            'name': 'provider1',
            'type': 'Proxy',
            'count': 5,
            'vehicle-type': 'HTTP',
            'update-at': DateTime.now().toIso8601String(),
          },
        ]),
      );
      final result = await controller.getExternalProviders();
      expect(result.length, 1);
      expect(result.first.name, 'provider1');
    });

    test('getExternalProviders handles empty string', () async {
      when(() => mock.getExternalProviders()).thenAnswer((_) async => '');
      final result = await controller.getExternalProviders();
      expect(result, isEmpty);
      await expectLater(
        controller.getExternalProviders(requireResponse: true),
        throwsStateError,
      );
      when(() => mock.getExternalProviders()).thenAnswer((_) async => '[]');
      expect(await controller.getExternalProviders(requireResponse: true), isEmpty);
    });

    test('getExternalProvider returns null on empty', () async {
      when(() => mock.getExternalProvider(any())).thenAnswer((_) async => '');
      final result = await controller.getExternalProvider('test');
      expect(result, isNull);
    });
  });

  group('traffic methods', () {
    test('getTraffic handles empty string', () async {
      when(() => mock.getTraffic(false)).thenAnswer((_) async => '');
      final result = await controller.getTraffic(false);
      expect(result.up, 0);
      expect(result.down, 0);
    });

    test('getTotalTraffic handles empty string', () async {
      when(() => mock.getTotalTraffic(false)).thenAnswer((_) async => '');
      final result = await controller.getTotalTraffic(false);
      expect(result.up, 0);
      expect(result.down, 0);
    });

    test('getTrafficSnapshot parses speed and total traffic', () async {
      when(() => mock.getTrafficSnapshot(false)).thenAnswer(
        (_) async => json.encode({
          'up': 10,
          'down': 20,
          'totalUp': 100,
          'totalDown': 200,
        }),
      );
      final result = await controller.getTrafficSnapshot(false);
      expect(result.traffic.up, 10);
      expect(result.traffic.down, 20);
      expect(result.totalTraffic.up, 100);
      expect(result.totalTraffic.down, 200);
    });

    test('getTrafficSnapshot handles empty string', () async {
      when(() => mock.getTrafficSnapshot(false)).thenAnswer((_) async => '');
      final result = await controller.getTrafficSnapshot(false);
      expect(result.traffic.up, 0);
      expect(result.traffic.down, 0);
      expect(result.totalTraffic.up, 0);
      expect(result.totalTraffic.down, 0);
    });

    test('dashboard rejects incomplete traffic but accepts reported zero', () async {
      for (final raw in [
        '',
        'not json',
        '[]',
        '{"up":0,"down":0,"totalUp":0}',
        '{"up":"0","down":0,"totalUp":0,"totalDown":0}',
        '{"up":0,"down":0,"totalUp":-1,"totalDown":0}',
      ]) {
        when(() => mock.getTrafficSnapshot(true)).thenAnswer((_) async => raw);
        expect(await controller.getDashboardTrafficSnapshot(true), isNull);
      }
      when(() => mock.getTrafficSnapshot(false)).thenAnswer(
        (_) async => '{"up":0,"down":0,"totalUp":0,"totalDown":0}',
      );
      final zero = await controller.getDashboardTrafficSnapshot(false);
      expect(zero?.traffic, const Traffic());
      expect(zero?.totalTraffic, const Traffic());
    });

    test('dashboard runtime preserves real zeros and optional RSS', () async {
      when(() => mock.getDashboardRuntime()).thenAnswer(
        (_) async => {'connections': 3, 'memoryBytes': 1 << 33},
      );
      expect(await controller.getDashboardRuntime(), (
        connections: 3,
        memoryBytes: 1 << 33,
      ));
      for (final data in [
        {'connections': 0},
        {'connections': 0, 'memoryBytes': 0},
        {'connections': 0, 'memoryBytes': 'invalid'},
      ]) {
        when(() => mock.getDashboardRuntime()).thenAnswer((_) async => data);
        expect(await controller.getDashboardRuntime(), (
          connections: 0,
          memoryBytes: null,
        ));
      }
      verifyNever(() => mock.getConnections());
    });

    test('dashboard runtime rejects missing or invalid counts', () async {
      for (final data in [
        null,
        'unavailable',
        {'memoryBytes': 1024},
        {'connections': -1},
        {'connections': 0.5},
      ]) {
        when(() => mock.getDashboardRuntime()).thenAnswer((_) async => data);
        expect(await controller.getDashboardRuntime(), isNull);
      }
      when(() => mock.getDashboardRuntime()).thenThrow(Exception());
      expect(await controller.getDashboardRuntime(), isNull);
    });

    test('getMemory handles empty string', () async {
      when(() => mock.getMemory()).thenAnswer((_) async => '');
      final result = await controller.getMemory();
      expect(result, 0);
    });
  });

  group('misc methods', () {
    test('getCountryCode returns null on empty string', () async {
      when(() => mock.getCountryCode(any())).thenAnswer((_) async => '');
      final result = await controller.getCountryCode('8.8.8.8');
      expect(result, isNull);
    });

    test('getDelay parses JSON response', () async {
      when(() => mock.asyncTestDelay(any(), any())).thenAnswer(
        (_) async =>
            json.encode({'name': 'P1', 'value': 100, 'url': 'test.com'}),
      );
      final result = await controller.getDelay('test.com', 'P1');
      expect(result.name, 'P1');
      expect(result.value, 100);
    });

    test('startListener delegates', () async {
      when(() => mock.startListener()).thenAnswer((_) async => true);
      final result = await controller.startListener();
      expect(result, true);
    });

    test('stopListener delegates', () async {
      when(() => mock.stopListener()).thenAnswer((_) async => false);
      final result = await controller.stopListener();
      expect(result, false);
    });

    test('stopCoreListenerOnly delegates without using full stop', () async {
      when(() => mock.stopCoreListenerOnly()).thenAnswer((_) async => true);
      final result = await controller.stopCoreListenerOnly();
      expect(result, true);
      verify(() => mock.stopCoreListenerOnly()).called(1);
      verifyNever(() => mock.stopListener());
    });

    test('updateGeoData delegates', () async {
      const params = UpdateGeoDataParams(geoType: 'mmdb', geoName: 'Country');
      when(() => mock.updateGeoData(params)).thenAnswer((_) async => 'ok');
      final result = await controller.updateGeoData(params);
      expect(result, 'ok');
    });

    test('requestGc delegates to forceGc', () async {
      when(() => mock.forceGc()).thenAnswer((_) async => true);
      await controller.requestGc();
      verify(() => mock.forceGc()).called(1);
    });

    test('deleteFile delegates', () async {
      when(() => mock.deleteFile('/tmp/x')).thenAnswer((_) async => 'ok');
      final result = await controller.deleteFile('/tmp/x');
      expect(result, 'ok');
    });
  });
}
