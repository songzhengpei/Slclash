import 'dart:async';
import 'package:fl_clash/core/command_outcome.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/core/lib.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/core.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _InitWire extends CoreHandlerInterface {
  _InitWire(this.reply);

  final bool? reply;

  @override
  final completer = Completer<bool>()..complete(true);

  @override
  FutureOr<bool> destroy() => true;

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
    expect(method, ActionMethod.initClash);
    return reply as T?;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('slclash/beta_diagnostics');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;
  setUp(() {
    calls = [];
    BetaDiagnostics.overrideAvailableForTesting = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'clear') {
        return {
          'version': '9.9.9',
          'build': 12,
          'nowMs': 1000,
          'sinceMs': 1000,
          'enabled': true,
          'lost': 0,
          'rows': [],
        };
      }
      return true;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    BetaDiagnostics.overrideAvailableForTesting = null;
  });
  test(
    'a core transport gap is not a rejection and does not inspect successful payloads',
    () {
      ActionResult fail(String data) => ActionResult(
        method: ActionMethod.getTraffic,
        data: data,
        code: ResultType.error,
      );
      expect(coreReplyIncident(null), DiagnosticEvent.coreTransportUnknown);
      expect(
        coreReplyIncident(fail(CoreCommandOutcome.unconfirmed)),
        DiagnosticEvent.coreTransportUnknown,
      );
      expect(
        coreReplyIncident(
          fail('unconfirmed: handler returned without a result'),
        ),
        DiagnosticEvent.coreTransportUnknown,
      );
      expect(
        coreReplyIncident(fail('private.example')),
        DiagnosticEvent.coreRejected,
      );
      expect(
        coreReplyIncident(
          const ActionResult(
            method: ActionMethod.getTraffic,
            data: 'private.example',
          ),
        ),
        isNull,
      );
    },
  );
  test(
    'invalid and missing service replies have distinct terminal signals',
    () async {
      final transport = Service();
      const action = Action(id: 'a', method: ActionMethod.getMemory, data: '');
      addTearDown(
        () => messenger.setMockMethodCallHandler(transport.methodChannel, null),
      );
      for (final (input, expected) in <(Object?, DiagnosticEvent)>[
        ('{bad', DiagnosticEvent.coreParseFailed),
        ('[]', DiagnosticEvent.coreParseFailed),
        (42, DiagnosticEvent.coreParseFailed),
        (
          '{"id":"a","method":"getMemory","code":"wrong"}',
          DiagnosticEvent.coreParseFailed,
        ),
        (
          '{"id":"stale","method":"getMemory","code":0}',
          DiagnosticEvent.coreTransportUnknown,
        ),
        ('', DiagnosticEvent.coreTransportUnknown),
        (null, DiagnosticEvent.coreTransportUnknown),
      ]) {
        messenger.setMockMethodCallHandler(
          transport.methodChannel,
          (_) async => input,
        );
        var parseFailures = 0;
        final result = await transport.invokeAction(
          action,
          onMalformedReply: () => parseFailures++,
        );
        expect(result, isNull);
        expect(
          parseFailures,
          expected == DiagnosticEvent.coreParseFailed ? 1 : 0,
        );
        expect(
          coreReplyIncident(result, malformed: parseFailures != 0),
          expected,
        );
      }
    },
  );

  test(
    'core initialization reports false and missing confirmation only',
    () async {
      const params = InitParams(homeDir: 'private.example', version: 1);
      for (final reply in <bool?>[false, null, true]) {
        expect(await _InitWire(reply).init(params), reply == true);
      }
      expect(calls.map((c) => c.arguments['event']), [
        'coreInitFailed',
        'coreInitFailed',
      ]);
      expect(calls.toString(), isNot(contains('private.example')));
    },
  );

  test('core and framework bursts do not flood or cross a clear', () async {
    final scope = BetaDiagnostics.scope();
    for (var i = 0; i < 250; i++) {
      scope.recordIncident(DiagnosticEvent.appFrameworkError);
      scope.recordIncident(DiagnosticEvent.coreParseFailed);
    }
    expect(calls, hasLength(2));
    expect(calls.map((c) => c.arguments['event']), [
      'appFrameworkError',
      'coreParseFailed',
    ]);
    await BetaDiagnostics.clear();
    scope.recordIncident(DiagnosticEvent.appFrameworkError);
    BetaDiagnostics.scope().recordIncident(DiagnosticEvent.coreParseFailed);
    expect(calls.map((c) => c.method), ['record', 'record', 'clear', 'record']);
    await Future<void>.delayed(Duration.zero);
  });
  test(
    'shared attach reports one initialization result, with no exception text',
    () async {
      final gate = Completer<void>();
      var attempts = 0;
      final instance = GlobalState.test(
        () => ++attempts == 1 ? gate.future : Future<void>.value(),
      );
      final first = expectLater(instance.attach(), throwsStateError);
      final second = expectLater(instance.attach(), throwsStateError);
      gate.completeError(StateError('private.example'));
      await Future.wait([first, second]);
      expect(instance.isAttach, isFalse);
      await instance.attach();
      await instance.attach();
      expect(calls.map((c) => c.arguments['event']), [
        'appInitFailed',
        'appReady',
      ]);
      expect(calls.every((c) => c.arguments['durationMs'] is int), isTrue);
      expect(calls.toString(), isNot(contains('private.example')));
    },
  );
  test(
    'clearing during startup preserves the caller but suppresses its late result',
    () async {
      final gate = Completer<void>();
      final instance = GlobalState.test(() => gate.future);
      final starting = instance.attach();
      await BetaDiagnostics.clear();
      gate.complete();
      await starting;
      expect(instance.isAttach, isTrue);
      expect(calls.single.method, 'clear');
    },
  );
}
