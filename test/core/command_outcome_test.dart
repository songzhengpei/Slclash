import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/core/command_outcome.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';

class FakeCoreHandler extends CoreHandlerInterface {
  FakeCoreHandler({this.invokeResult});

  String? invokeResult;
  Duration? lastTimeout;
  ActionMethod? lastMethod;
  dynamic lastData;

  final Completer<bool> _completer = Completer<bool>()..complete(true);

  @override
  Completer get completer => _completer;

  @override
  FutureOr<bool> destroy() async => true;

  @override
  Future<bool> shutdown(bool isUser) async => true;

  @override
  Future<String> preload() async => '';

  @override
  Future<T?> invoke<T>({
    required ActionMethod method,
    dynamic data,
    Duration? timeout,
  }) async {
    lastMethod = method;
    lastData = data;
    lastTimeout = timeout;
    return invokeResult as T?;
  }
}

class _WatchedCore extends FakeCoreHandler {
  _WatchedCore({super.invokeResult, this.dispatchError, this.readyError});

  final Object? dispatchError;
  final Object? readyError;

  @override
  bool get watchCoreInvocations => true;

  @override
  Completer get completer {
    if (readyError == null) return super.completer;
    return Completer<void>()..completeError(readyError!);
  }

  @override
  Future<T?> invoke<T>({
    required ActionMethod method,
    dynamic data,
    Duration? timeout,
  }) {
    if (dispatchError != null) throw dispatchError!;
    return super.invoke<T>(method: method, data: data, timeout: timeout);
  }
}

void main() {
  test('debug invocation logs omit request, reply and both errors', () async {
    final previous = debugPrint;
    final lines = <String>[];
    debugPrint = (message, {wrapWidth}) => lines.add(message ?? '');
    addTearDown(() => debugPrint = previous);
    const path = 'https://example.invalid/合成?token=SECRET-request';
    const reply = 'SECRET-reply';
    final error = StateError('SECRET-dispatch');
    expect(await _WatchedCore(invokeResult: reply).validateConfig(path), reply);
    expect(
      await _WatchedCore().validateConfig(path),
      CoreCommandOutcome.unconfirmed,
    );
    await expectLater(
      _WatchedCore(dispatchError: error).validateConfig(path),
      throwsA(same(error)),
    );
    final waiting = _WatchedCore(readyError: StateError('SECRET-ready'));
    expect(await waiting.validateConfig(path), CoreCommandOutcome.unconfirmed);
    expect(waiting.lastMethod, isNull);
    expect(lines.join('\n'), isNot(contains('SECRET')));
    final calls = lines
        .where((l) => l.contains('Invoke validateConfig'))
        .toList();
    expect(calls, hasLength(4));
    for (final action in ['returned', 'no_reply', 'exception', 'not_ready']) {
      expect(
        calls.where((l) => l.contains('result=$action ms=')),
        hasLength(1),
      );
    }
    expect(calls.take(3), everyElement(endsWith('utf16=${path.length}')));
  });

  final provider = ExternalProvider(
    name: 'p',
    type: 'Proxy',
    generation: 'activation-A',
    count: 1,
    vehicleType: 'HTTP',
    updateAt: DateTime.utc(2026),
  );

  test('provider commands carry the original card identity', () async {
    final core = FakeCoreHandler(invokeResult: '');
    final controller = CoreController.test(core);
    final card = ExternalProvider.fromJson(provider.toJson());
    final target = {
      'providerName': 'p',
      'type': 'Proxy',
      'generation': 'activation-A',
    };
    expect(await controller.updateExternalProvider(card), '');
    expect(core.lastMethod, ActionMethod.updateExternalProvider);
    expect(jsonDecode(core.lastData as String), target);
    expect(
      await controller.sideLoadExternalProvider(provider: card, data: 'x'),
      '',
    );
    expect(core.lastMethod, ActionMethod.sideLoadExternalProvider);
    expect(jsonDecode(core.lastData as String), {...target, 'data': 'x'});
  });

  test('legacy provider cards are readable but cannot submit a write', () async {
    final core = FakeCoreHandler(invokeResult: '');
    final card = ExternalProvider.fromJson(provider.toJson()..remove('generation'));
    expect(card.generation, isNull);
    expect(await core.updateExternalProvider(card), isNotEmpty);
    expect(
      await core.sideLoadExternalProvider(provider: card, data: 'x'),
      isNotEmpty,
    );
    expect(core.lastMethod, isNull);
  });
  const setupParams = SetupParams(selectedMap: {}, testUrl: 'http://x.com');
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
  const updateParams = UpdateParams(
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
  );

  test('Core empty string remains confirmed success', () async {
    final core = FakeCoreHandler(invokeResult: '');
    expect(await core.validateConfig('/p'), '');
    expect(await core.setupConfig(setupParams), '');
    expect(
      await core.changeProxy(
        const ChangeProxyParams(groupName: 'G', proxyName: 'A'),
      ),
      '',
    );
    expect(
      await core.unfixProxy(const UnfixProxyParams(groupName: 'G')),
      '',
    );
    expect(await core.updateConfig(updateParams), '');
    expect(CoreCommandOutcome.isConfirmedSuccess(''), isTrue);
  });

  test('Core nonempty error is preserved', () async {
    const error = 'Must be a Selector';
    final core = FakeCoreHandler(invokeResult: error);
    expect(await core.validateConfig('/p'), error);
    expect(await core.setupConfig(setupParams), error);
    expect(
      await core.changeProxy(
        const ChangeProxyParams(groupName: 'G', proxyName: 'A'),
      ),
      error,
    );
    expect(
      await core.unfixProxy(const UnfixProxyParams(groupName: 'G')),
      error,
    );
    expect(await core.updateConfig(updateParams), error);
  });

  test('transport null becomes nonempty unconfirmed for command APIs', () async {
    final core = FakeCoreHandler(invokeResult: null);
    const expected = CoreCommandOutcome.unconfirmed;
    expect(await core.validateConfig('/p'), expected);
    expect(await core.setupConfig(setupParams), expected);
    expect(
      await core.changeProxy(
        const ChangeProxyParams(groupName: 'G', proxyName: 'A'),
      ),
      expected,
    );
    expect(
      await core.unfixProxy(const UnfixProxyParams(groupName: 'G')),
      expected,
    );
    expect(await core.updateConfig(updateParams), expected);
    expect(
      await core.updateGeoData(
        const UpdateGeoDataParams(geoType: 'mmdb', geoName: 'Country'),
      ),
      expected,
    );
    expect(
      await core.sideLoadExternalProvider(provider: provider, data: 'x'),
      expected,
    );
    expect(await core.updateExternalProvider(provider), expected);
    expect(await core.deleteFile('/tmp/x'), expected);
    expect(expected, isNotEmpty);
    expect(CoreCommandOutcome.isConfirmedSuccess(expected), isFalse);
  });

  test('read paths still fail-soft on null', () async {
    final core = FakeCoreHandler(invokeResult: null);
    expect(await core.getConnections(), '');
    expect(await core.getMemory(), '');
    expect(await core.getTrafficSnapshot(false), '');
    expect(await core.getDashboardRuntime(), isNull);
    expect(core.lastMethod, ActionMethod.getDashboardRuntime);
    expect(await core.getExternalProviders(), '');
  });

  test('setupConfig transport null does not preload TUN', () async {
    CoreController.resetInstance();
    final core = FakeCoreHandler(invokeResult: null);
    final controller = CoreController.test(core);
    var preloads = 0;
    final message = await controller.setupConfig(
      params: setupParams,
      setupState: setupState,
      preloadInvoke: () {
        preloads += 1;
      },
    );
    expect(message, CoreCommandOutcome.unconfirmed);
    expect(preloads, 0);
    expect(CoreController.shouldPreloadVpnAfterSetup(message), isFalse);
    CoreController.resetInstance();
  });

  test('asyncTestDelay still uses the declared 6s timeout', () async {
    final core = FakeCoreHandler(invokeResult: '{"name":"A","value":1}');
    await core.asyncTestDelay('http://x', 'A');
    expect(core.lastTimeout, const Duration(seconds: 6));
    expect(core.lastMethod, ActionMethod.asyncTestDelay);
  });

  test('materializeProfileSnapshot still uses the declared 30s timeout', () async {
    final core = FakeCoreHandler(invokeResult: null);
    await core.materializeProfileSnapshot(
      profilePath: '/p',
      selectedMap: const {},
      defaultTestUrl: 'http://x',
    );
    expect(core.lastTimeout, const Duration(seconds: 30));
  });
}
