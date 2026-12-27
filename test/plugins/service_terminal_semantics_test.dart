import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/core/command_outcome.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:fl_clash/services/selection_commit.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.follow.clash/service');
  final service = Service();

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => null);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('only an explicit manual resume requests VPN preparation', () async {
    final calls = <Object?>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'smartResume');
          calls.add(call.arguments);
          return false;
        });
    expect(await service.smartResume(), isFalse);
    expect(await service.smartResume(manual: true), isFalse);
    expect(calls, [false, true]);
  });

  group('core invocation deadline', () {
    const action = Action(
      id: 'action',
      method: ActionMethod.getMemory,
      data: '',
    );
    const confirmed = {
      'id': 'action',
      'method': 'getMemory',
      'code': 0,
      'data': '',
    };
    late FutureOr<String?> Function(Map request) respond;

    setUp(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            expect(call.method, 'invokeAction');
            final request = call.arguments as String;
            expect(request, startsWith('{"timeout-ms":'));
            return respond(jsonDecode(request));
          });
    });

    test(
      'keeps the existing action payload and transmits its method budget',
      () async {
        respond = (request) {
          expect(request, {'timeout-ms': 6000, ...action.toJson()});
          return jsonEncode(confirmed);
        };
        expect((await service.invokeAction(action))?.data, '');
        respond = (request) {
          expect(request['timeout-ms'], 180000);
          return jsonEncode({...confirmed, 'code': -1, 'data': 'rejected'});
        };
        final result = await service.invokeAction(
          action,
          timeout: const Duration(minutes: 8),
        );
        expect(result?.code, ResultType.error);
        expect(result?.data, 'rejected');
      },
    );

    test('dashboard runtime uses the short read budget and one reply', () async {
      const runtime = Action(
        id: 'sample',
        method: ActionMethod.getDashboardRuntime,
        data: null,
      );
      const data = {'connections': 0, 'memoryBytes': 1024};
      respond = (request) {
        expect(request, {'timeout-ms': 6000, ...runtime.toJson()});
        expect(request['method'], 'getDashboardRuntime');
        return jsonEncode({...runtime.toJson(), 'code': 0, 'data': data});
      };
      expect((await service.invokeAction(runtime))?.data, data);
    });

    test('transport and non-correlated receipts stay unconfirmed', () async {
      for (final data in [
        '',
        'truncated{',
        jsonEncode({...confirmed, 'id': 'old'}),
        jsonEncode({...confirmed, 'method': 'crash'}),
        jsonEncode({...confirmed, 'code': -1, 'data': null}),
        jsonEncode({...confirmed, 'code': null}),
      ]) {
        respond = (_) => data;
        expect(await service.invokeAction(action), isNull);
      }
      respond = (_) => throw PlatformException(code: 'binder');
      expect(await service.invokeAction(action), isNull);
    });

    testWidgets('timeout has one terminal even if the receipt arrives late', (
      tester,
    ) async {
      final late = Completer<String>();
      respond = (request) {
        expect(request['timeout-ms'], 75);
        return late.future;
      };
      final replies = <ActionResult?>[];
      final future = service
          .invokeAction(action, timeout: const Duration(milliseconds: 75))
          .then(replies.add);
      await tester.pump(const Duration(milliseconds: 76));
      await future;
      late.complete(jsonEncode(confirmed));
      await tester.pump();
      expect(replies, [null]);
    });
  });

  test('init transport null remains unconfirmed', () async {
    final result = await service.init();

    expect(result, isNull);
    expect(
      CoreCommandOutcome.fromInvoke(result),
      CoreCommandOutcome.unconfirmed,
    );
  });

  test('syncState transport null remains unconfirmed', () async {
    const state = SharedState(
      stopTip: '',
      startTip: '',
      currentProfileName: '',
      stopText: '',
      onlyStatisticsProxy: false,
    );

    final result = await service.syncState(state);

    expect(result, isNull);
    expect(
      CoreCommandOutcome.fromInvoke(result),
      CoreCommandOutcome.unconfirmed,
    );
  });

  const fence = SettingsFence(
    sessionId: 7,
    state: 'RUNNING',
    epoch: 'session:1',
    configRevision: 'config-a',
  );

  test(
    'restore requires a correlated receipt and fresh native revision',
    () async {
      var stage = 'restorePrepared';
      var revision = 'B';
      var latest = 'B';
      late int reads;
      late int writes;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'freshSettingsFence') {
              return jsonEncode({
                'fence': {
                  ...fence.toJson(),
                  if (reads++ != 0) 'configRevision': latest,
                },
              });
            }
            writes++;
            final request = jsonDecode(call.arguments as String);
            expect(request['operation'], 'prepareRestore');
            expect(request['data'], fence.configRevision);
            return jsonEncode({
              'fence': {...fence.toJson(), 'configRevision': revision},
              'message': '',
              'stage': stage,
              'operationId': request['data'],
            });
          });
      Future<void> prepare() async {
        reads = 0;
        writes = 0;
        await service.prepareRestore();
        expect(writes, 1);
      }

      await prepare();
      latest = 'C';
      await expectLater(prepare(), throwsStateError);
      latest = revision = fence.configRevision;
      await expectLater(prepare(), throwsStateError);
      latest = revision = 'B';
      stage = 'unconfirmed';
      await expectLater(prepare(), throwsStateError);
    },
  );

  group('confirmed proxy selection', () {
    late SettingsFence active;
    late List<String> calls;
    late List<String> saved;
    late ProviderContainer container;
    late bool databaseFails;
    late bool current;
    late bool latest;
    late FutureOr<String?> Function(String operation, Map data) respond;

    SelectionAttempt attempt(String choice) => SelectionAttempt(
      profileId: 41,
      group: 'G',
      choice: choice,
      fence: Future.value(fence),
      owner: Future.value('owner'),
    );

    String selected(
      Map data, {
      String? id,
      String? selection,
      bool degraded = false,
    }) => jsonEncode({
      'degraded': degraded,
      'fence': active,
      'stage': 'selected',
      'message': '',
      'operationId': id ?? data['id'],
      'selection': selection ?? data['choice'],
    });

    String reject(Map data) => jsonEncode({
      'fence': active,
      'stage': 'rejected',
      'message': 'missing',
      'operationId': data['id'],
    });

    Future<SelectionOutcome> apply(SelectionAttempt op) => submitSelection(
      attempt: op,
      channel: service,
      current: () => current,
      latest: () => latest,
      confirmed: (owner, choice) async {
        expect(owner, 'owner');
        if (databaseFails) throw StateError('SQLite unavailable');
        saved.add(choice);
        container.read(unmirroredSelectionsProvider.notifier).clear(op.group);
      },
      runtimeConfirmed: (choice) => container
          .read(runtimeSelectionsProvider.notifier)
          .show(op.group, choice),
      unmirrored: (choice) => container
          .read(unmirroredSelectionsProvider.notifier)
          .show(op.group, choice),
    );

    setUp(() {
      active = fence;
      current = true;
      latest = true;
      calls = [];
      saved = [];
      databaseFails = false;
      container = ProviderContainer(
        overrides: [
          currentProfileProvider.overrideWith(
            (ref) => const Profile(
              id: 41,
              label: 'complete',
              url: 'https://a.invalid',
              autoUpdateDuration: Duration(hours: 24),
              selectedMap: {'G': 'A'},
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      respond = (_, data) => selected(data);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'freshSettingsFence') {
              return jsonEncode({'fence': active});
            }
            final request = jsonDecode(call.arguments as String);
            final operation = request['operation'] as String;
            calls.add(operation);
            expect(request['expected'], fence.toJson());
            expect(request['profileId'], 41);
            expect(request['profileOwner'], 'owner');
            return respond(operation, jsonDecode(request['data']));
          });
    });

    for (final choice in ['B', '']) {
      test(
        'lost write receipt reconciles without replaying "$choice"',
        () async {
          final op = attempt(choice);
          respond = (operation, data) {
            expect(data, jsonDecode(op.data));
            return operation == 'selection' ? null : selected(data);
          };
          expect((await apply(op)).state, SelectionState.selected);
          expect(calls, ['selection', 'selectionStatus']);
          expect(saved, [choice]);
        },
      );
    }

    test('selector reset retains its intent when reconciling a lost receipt', () async {
      final op = SelectionAttempt(
        profileId: 41,
        group: 'G',
        choice: '',
        restoreDefault: true,
        fence: Future.value(fence),
        owner: Future.value('owner'),
      );
      expect(jsonDecode(attempt('').data), isNot(contains('restoreDefault')));
      respond = (operation, data) {
        expect(data['restoreDefault'], isTrue);
        expect(data['choice'], '');
        return operation == 'selection' ? null : selected(data);
      };
      expect((await apply(op)).state, SelectionState.selected);
      expect(calls, ['selection', 'selectionStatus']);
      expect(saved, ['']);
    });

    test('only an explicit rejection permits rollback', () async {
      respond = (_, data) => reject(data);
      expect((await apply(attempt('B'))).state, SelectionState.rejected);
      expect(calls, ['selection', 'selectionSnapshot']);
      expect(saved, isEmpty);
      for (final invalid in [
        (Map data) => selected(data, id: 'other'),
        (Map data) => selected(data, selection: 'other'),
        (Map _) => null,
      ]) {
        respond = (_, data) => invalid(data);
        expect((await apply(attempt('B'))).state, SelectionState.unconfirmed);
      }
      expect(saved, isEmpty);
    });

    test(
      'expired same-name group cannot mutate a newer configuration',
      () async {
        active = const SettingsFence(
          sessionId: 7,
          state: 'RUNNING',
          epoch: 'session:1',
          configRevision: 'config-b',
        );
        expect((await apply(attempt('B'))).state, SelectionState.expired);
        expect(calls, isEmpty);
        active = fence;
        respond = (_, data) {
          current = false;
          return selected(data);
        };
        expect((await apply(attempt('B'))).state, SelectionState.expired);
        expect(saved, isEmpty);
      },
    );

    test(
      'hot settings configRevision bump retries once when caller confirms same active group/proxy',
      () async {
        const bumped = SettingsFence(
          sessionId: 7,
          state: 'RUNNING',
          epoch: 'session:1',
          configRevision: 'config-b',
        );
        active = bumped;
        final expectedFences = <Map<String, dynamic>>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              if (call.method == 'freshSettingsFence') {
                return jsonEncode({'fence': active});
              }
              final request = jsonDecode(call.arguments as String);
              expectedFences.add(request['expected'] as Map<String, dynamic>);
              calls.add(request['operation'] as String);
              return selected(jsonDecode(request['data'] as String));
            });

        final outcome = await submitSelection(
          attempt: attempt('B'),
          channel: service,
          current: () => current,
          latest: () => latest,
          canRetryOnFenceBump: () => true,
          confirmed: (_, choice) async => saved.add(choice),
          runtimeConfirmed: (_) {},
          unmirrored: (_) {},
        );
        expect(outcome.state, SelectionState.selected);
        expect(calls, ['selection']);
        expect(expectedFences, [bumped.toJson()]);
        expect(saved, ['B']);
      },
    );

    test(
      'session or state change does not retry even when canRetryOnFenceBump is true',
      () async {
        active = const SettingsFence(
          sessionId: 0,
          state: 'STOPPED',
          epoch: 'session:2',
          configRevision: 'config-b',
        );
        final outcome = await submitSelection(
          attempt: attempt('B'),
          channel: service,
          current: () => current,
          latest: () => latest,
          canRetryOnFenceBump: () => true,
          confirmed: (_, choice) async => saved.add(choice),
          runtimeConfirmed: (_) {},
          unmirrored: (_) {},
        );
        expect(outcome.state, SelectionState.expired);
        expect(calls, isEmpty);
        expect(saved, isEmpty);
      },
    );

    test('a matching receipt delivered after stop cannot publish', () async {
      respond = (_, data) {
        final late = selected(data);
        active = const SettingsFence(
          sessionId: 0,
          state: 'STOPPED',
          epoch: 'session:2',
          configRevision: 'config-a',
        );
        return late;
      };
      expect((await apply(attempt('B'))).state, SelectionState.expired);
      expect(calls, ['selection']);
      expect(saved, isEmpty);
    });

    test('a newer tap cannot lose a confirmed B when C is rejected', () async {
      final b = attempt('B');
      final c = attempt('C');
      expect(c.seq, greaterThan(b.seq));
      expect(b.id, isNot(c.id));
      final release = Completer<void>();
      final started = Completer<void>();
      respond = (operation, data) async {
        if (operation == 'selectionSnapshot') return null;
        if (data['choice'] == 'C') return reject(data);
        started.complete();
        await release.future;
        return selected(data);
      };
      final first = apply(b);
      await started.future;
      latest = false;
      release.complete();
      expect((await first).state, SelectionState.selected);
      expect((await apply(b)).state, SelectionState.expired);
      latest = true;
      expect((await apply(c)).state, SelectionState.rejected);
      expect(saved, ['B']);
      expect(calls, ['selection', 'selection', 'selectionSnapshot']);
    });

    for (final newerTap in [false, true]) {
      test('lost B ends only its own preview (newerTap=$newerTap)', () async {
        final preview = container.read(selectionPreviewProvider.notifier);
        preview.show('G', 'B');
        respond = (operation, data) {
          if (operation != 'selectionSnapshot') return null;
          if (newerTap) {
            latest = false;
            preview.show('G', 'C');
          }
          return selected(data, selection: jsonEncode({'G': 'A'}));
        };
        final outcome = await apply(attempt('B'));
        expect(outcome.state, SelectionState.unconfirmed);
        expect(
          preview.finish('G', current: current, latest: latest),
          !newerTap,
        );
        expect(container.read(selectedMapProvider), {
          'G': newerTap ? 'C' : 'A',
        });
        expect(saved, ['A']);
        expect(calls, ['selection', 'selectionStatus', 'selectionSnapshot']);
      });
    }

    test('a missing snapshot also expires the unknown preview', () async {
      final preview = container.read(selectionPreviewProvider.notifier);
      preview.show('G', 'B');
      respond = (_, _) => null;
      expect((await apply(attempt('B'))).state, SelectionState.unconfirmed);
      expect(preview.finish('G', current: current, latest: latest), isTrue);
      expect(container.read(selectedMapProvider), {'G': 'A'});
      expect(saved, isEmpty);
    });

    for (final degraded in [false, true]) {
      test(
        'rejection repairs a lost B baseline (degraded=$degraded)',
        () async {
          final b = attempt('B');
          final c = attempt('C');
          var snapshots = 0;
          respond = (operation, data) {
            if (operation == 'selectionSnapshot') {
              if (++snapshots == 1) return null;
              return selected(
                data,
                selection: jsonEncode({'G': 'B', 'other': 'ignored'}),
                degraded: degraded,
              );
            }
            return data['choice'] == 'C' ? reject(data) : null;
          };
          expect((await apply(b)).state, SelectionState.unconfirmed);
          expect(saved, isEmpty);
          expect((await apply(c)).state, SelectionState.rejected);
          expect(saved, degraded ? isEmpty : equals(['B']));
          expect(
            container.read(runtimeSelectionsProvider),
            degraded ? {'G': 'B'} : null,
          );
          expect(calls, [
            'selection',
            'selectionStatus',
            'selectionSnapshot',
            'selection',
            'selectionSnapshot',
          ]);
        },
      );
    }

    test(
      'SQLite failure retains B under a newer tap and retries on rejection',
      () async {
        databaseFails = true;
        expect((await apply(attempt('B'))).state, SelectionState.selected);
        expect(container.read(selectedMapProvider), {'G': 'B'});
        expect(container.read(currentProfileProvider)?.selectedMap, {'G': 'A'});
        final preview = container.read(selectionPreviewProvider.notifier);
        preview.show('G', 'C');
        respond = (operation, data) => operation == 'selectionSnapshot'
            ? selected(data, selection: jsonEncode({'G': 'B'}))
            : reject(data);
        expect((await apply(attempt('C'))).state, SelectionState.rejected);
        expect(container.read(selectedMapProvider), {'G': 'C'});
        preview.clear('G');
        expect(container.read(selectedMapProvider), {'G': 'B'});
        expect(saved, isEmpty);
        databaseFails = false;
        expect((await apply(attempt('D'))).state, SelectionState.rejected);
        expect(saved, ['B']);
        expect(container.read(unmirroredSelectionsProvider), isEmpty);
      },
    );

    test('late rejection snapshot cannot mirror across a stop', () async {
      respond = (operation, data) {
        if (operation != 'selectionSnapshot') return reject(data);
        final reply = selected(data, selection: jsonEncode({'G': 'B'}));
        active = const SettingsFence(
          sessionId: 0,
          state: 'STOPPED',
          epoch: 'session:2',
          configRevision: 'config-a',
        );
        return reply;
      };
      expect((await apply(attempt('C'))).state, SelectionState.rejected);
      expect(saved, isEmpty);
      expect(container.read(runtimeSelectionsProvider), isNull);
    });

    Future<Map<String, String>?> read() => readConfirmedSelections(
      channel: service,
      profileId: 41,
      owner: 'owner',
      expected: fence,
      runtimeConfirmed: container
          .read(runtimeSelectionsProvider.notifier)
          .replace,
    );

    for (final lost in [false, true]) {
      test(
        'degraded activation keeps recovery A intact (lost=$lost)',
        () async {
          respond = (operation, data) => lost && operation == 'selection'
              ? null
              : selected(data, degraded: true);
          expect((await apply(attempt('B'))).state, SelectionState.selected);
          expect(saved, isEmpty);
          expect(container.read(selectedMapProvider), {'G': 'B'});
          final preview = container.read(selectionPreviewProvider.notifier);
          preview.show('G', 'C');
          expect(container.read(selectedMapProvider), {'G': 'C'});
          respond = (_, data) => reject(data);
          expect((await apply(attempt('C'))).state, SelectionState.rejected);
          preview.clear('G');
          expect(container.read(selectedMapProvider), {'G': 'B'});
          expect(container.read(currentProfileProvider)?.selectedMap, {
            'G': 'A',
          });
          container.read(runtimeSelectionsProvider.notifier).replace(null);
          expect(container.read(selectedMapProvider), {'G': 'A'});
          expect(saved, isEmpty);
        },
      );
    }

    test('degraded snapshot only replaces the runtime projection', () async {
      const choices = {'G': 'B', 'pin': ''};
      respond = (_, data) =>
          selected(data, degraded: true, selection: jsonEncode(choices));
      expect(await read(), isEmpty);
      expect(container.read(selectedMapProvider), choices);
      expect(container.read(currentProfileProvider)?.selectedMap, {'G': 'A'});
      expect(calls, ['selectionSnapshot']);
    });

    test(
      'snapshot accepts only native choices from this exact fence',
      () async {
        final floor = attempt('A').seq + 10000000;
        respond = (_, data) => jsonEncode({
          'fence': active,
          'stage': 'selected',
          'message': '',
          'sequenceFloor': floor,
          'selection': jsonEncode({'G': 'B', 'pin': ''}),
        });
        expect(await read(), {'G': 'B', 'pin': ''});
        expect(attempt('C').seq, greaterThan(floor));
        active = const SettingsFence(
          sessionId: 8,
          state: 'RUNNING',
          epoch: 'session:2',
          configRevision: 'config-a',
        );
        expect(await read(), isNull);
        expect(calls, ['selectionSnapshot', 'selectionSnapshot']);
      },
    );
  });

  test('settings reads never use the cached startup snapshot', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getSessionSnapshot') return fence.toJson();
          if (call.method == 'freshSettingsFence') return null;
          throw MissingPluginException();
        });
    expect(await service.getSessionSnapshot(), fence.toJson());
    expect(await service.freshSettingsFence(), isNull);
    final result = await service.conditionalSettingsWrite(fence, 'sync', '{}');
    expect(result.message, isNotEmpty);
    expect(result.fence, isNull);
  });

  test(
    'settings forward the original fence and require a complete reply',
    () async {
      MethodCall? captured;
      var reply = jsonEncode({'fence': fence, 'message': ''});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            captured = call;
            return reply;
          });
      expect(await service.freshSettingsFence(), fence);
      expect(captured?.method, 'freshSettingsFence');
      final write = await service.conditionalSettingsWrite(
        fence,
        'setupConfig',
        '{}',
        stagedName: 'candidate',
        expectedSha256: 'new',
        currentSha256: 'old',
      );
      expect(write.fence, fence);
      expect(captured?.method, 'conditionalSettingsWrite');
      expect(jsonDecode(captured!.arguments as String), {
        'expected': fence.toJson(),
        'operation': 'setupConfig',
        'data': '{}',
        'stagedName': 'candidate',
        'expectedSha256': 'new',
        'currentSha256': 'old',
      });
      reply = '{"message":""}';
      final incomplete = await service.conditionalSettingsWrite(
        fence,
        'sync',
        '{}',
      );
      expect(incomplete.message, isNotEmpty);
      expect(incomplete.fence, isNull);
    },
  );

  test(
    'profile receipts carry the owner and distinguish degraded success',
    () async {
      const stopped = SettingsFence(
        sessionId: 0,
        state: 'STOPPED',
        epoch: 'remote:2:3',
        configRevision: 'candidate-b',
      );
      MethodCall? captured;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            captured = call;
            if (call.method == 'freshSettingsFence') {
              return jsonEncode({
                'fence': stopped,
                'listenerFailureRevision': stopped.configRevision,
              });
            }
            return jsonEncode({
              'fence': fence,
              'message': '',
              'stage': 'applied',
              'rollback': 'none',
              'degraded': true,
            });
          });
      final retry = await service.freshSettingsFence();
      expect(retry?.listenerFailureRevision, stopped.configRevision);
      expect(retry?.toJson(), stopped.toJson());
      final receipt = await service.conditionalSettingsWrite(
        retry!,
        'profileFallback',
        '{}',
        profileId: 12,
        profileOwner: 'owner-a',
      );
      expect(jsonDecode(captured!.arguments as String), {
        'expected': stopped.toJson(),
        'operation': 'profileFallback',
        'data': '{}',
        'profileId': 12,
        'profileOwner': 'owner-a',
      });
      expect(receipt.stage, 'applied');
      expect(receipt.rollback, 'none');
      expect(receipt.degraded, isTrue);
    },
  );

  test('shutdown transport null fails closed', () async {
    expect(await service.shutdown(), isFalse);
  });

  test('smart pause sends independent application and network lists', () async {
    MethodCall? captured;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          captured = call;
          return true;
        });
    expect(
      await service.updateSmartPauseConfig(
        enabled: true,
        trustedNetworks: const [],
        triggerApplications: const ['app.a', 'app.b'],
        closeConnections: true,
      ),
      isTrue,
    );
    expect(captured?.method, 'updateSmartPauseConfig');
    expect(captured?.arguments, {
      'enabled': true,
      'trustedNetworks': <String>[],
      'triggerApplications': ['app.a', 'app.b'],
      'closeConnections': true,
    });
  });

  test('missing usage permission response is not treated as granted', () async {
    expect(await service.hasUsageAccess(), isFalse);
    expect(await service.openUsageAccessSettings(), isFalse);
  });

  test('malformed or empty event channel payload is ignored without throwing', () async {
    final received = <CoreEvent>[];
    final listener = _RecordingServiceListener(received.add);
    service.addListener(listener);
    addTearDown(() => service.removeListener(listener));

    const codec = StandardMethodCodec();
    for (final args in <Object?>[null, '', '{broken', '[]', jsonEncode({'method': 'startListener', 'data': 'not-a-map'})]) {
      final bytes = codec.encodeMethodCall(MethodCall('event', args));
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage('com.follow.clash/service', bytes, (_) {});
    }
    expect(received, isEmpty);
  });
}

class _RecordingServiceListener with ServiceListener {
  _RecordingServiceListener(this._onEvent);
  final void Function(CoreEvent) _onEvent;

  @override
  void onServiceEvent(CoreEvent event) => _onEvent(event);
}
