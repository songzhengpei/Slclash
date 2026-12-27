import 'dart:async';
import 'dart:io';

import 'package:fl_clash/core/command_outcome.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/event.dart';
import 'package:fl_clash/core/event_lease.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubCoreHandler extends CoreHandlerInterface {
  _StubCoreHandler({this.responses = const {}});

  final Map<ActionMethod, Object?> responses;
  final Completer<bool> _ready = Completer<bool>()..complete(true);

  @override
  Completer get completer => _ready;

  @override
  Future<String> preload() async => '';

  @override
  FutureOr<bool> destroy() => true;

  @override
  Future<bool> shutdown(bool isUser) async => true;

  @override
  Future<T?> invoke<T>({
    required ActionMethod method,
    dynamic data,
    Duration? timeout,
  }) async {
    return responses[method] as T?;
  }
}

void main() {
  group('Batch 12 baseline — Core IPC, event lease & selection contracts', () {
    tearDown(CoreEventTypeLease.resetForTest);

    test('CoreCommandOutcome distinguishes confirmed success from null transport', () {
      expect(CoreCommandOutcome.fromInvoke(''), '');
      expect(CoreCommandOutcome.isConfirmedSuccess(''), isTrue);
      expect(
        CoreCommandOutcome.fromInvoke(null),
        CoreCommandOutcome.unconfirmed,
      );
      expect(
        CoreCommandOutcome.isConfirmedSuccess(CoreCommandOutcome.unconfirmed),
        isFalse,
      );
      expect(CoreCommandOutcome.fromInvoke('bad config'), 'bad config');
    });

    test('CoreEventTypeLease reference-counts log owners and syncs across status changes', () {
      final logEvents = <bool>[];
      const ready = true;
      CoreEventTypeLease.readyForTest = () => ready;
      CoreEventTypeLease.setLoggingForTest = logEvents.add;

      final ownerA = Object();
      final ownerB = Object();
      CoreEventTypeLease.acquire(CoreEventType.log, ownerA);
      CoreEventTypeLease.acquire(CoreEventType.log, ownerB);
      expect(logEvents, [true]);

      // Releasing one owner keeps logging active until the last owner leaves.
      CoreEventTypeLease.release(CoreEventType.log, ownerA);
      expect(logEvents, [true]);

      // Disconnecting resets internal _logging flag so reconnect restarts log stream.
      CoreEventTypeLease.syncLogStream(CoreStatus.disconnected);
      CoreEventTypeLease.syncLogStream(CoreStatus.connected);
      expect(logEvents, [true, true]);

      CoreEventTypeLease.release(CoreEventType.log, ownerB);
      expect(logEvents, [true, true, false]);
    });

    test('CoreController.getDashboardTrafficSnapshot fails safely on empty or malformed payloads', () async {
      final emptyCore = CoreController.test(
        _StubCoreHandler(responses: {ActionMethod.getTrafficSnapshot: ''}),
      );
      expect(await emptyCore.getDashboardTrafficSnapshot(false), isNull);

      final badCore = CoreController.test(
        _StubCoreHandler(responses: {ActionMethod.getTrafficSnapshot: '{bad'}),
      );
      expect(await badCore.getDashboardTrafficSnapshot(false), isNull);
    });
  });

  group('Batch 12 defect reproductions (STAB-056 ~ STAB-059)', () {
    test('STAB-056: CoreEventManager and Service event dispatch lack try/catch isolation, aborting batch/remaining listeners and throwing on empty/malformed payloads', () async {
      // 1) Executable: a single malformed entry in a log/request batch throws TypeError,
      // dropping valid items in the same batch and aborting listener dispatch.
      expect(
        () => parseCoreEventLogs([
          {'LogLevel': 'info', 'Payload': 'ok'},
          {'LogLevel': 'info', 'Payload': 12345},
        ]),
        throwsA(isA<TypeError>()),
      );
      expect(
        () => parseCoreEventRequests([
          {'id': 999},
        ]),
        throwsA(isA<TypeError>()),
      );

      // 2) Source contract: CoreEventManager stream listener has no try/catch around parsing or listener callbacks.
      final eventDart = await File('lib/core/event.dart').readAsString();
      final listenStart = eventDart.indexOf('_controller.stream.listen((event)');
      final listenEnd = eventDart.indexOf('static final CoreEventManager instance', listenStart);
      final listenBlock = eventDart.substring(listenStart, listenEnd);
      expect(listenBlock, contains('for (final CoreEventListener listener in _listeners)'));
      expect(listenBlock, contains('listener.onDelay(Delay.fromJson(event.data))'));
      expect(listenBlock, isNot(contains('try {')));

      // 3) Source contract: Service._internal decodes empty string from RemoteService failed chunk send without try/catch.
      final serviceDart = await File('lib/plugins/service.dart').readAsString();
      final eventCase = serviceDart.substring(
        serviceDart.indexOf("case 'event':"),
        serviceDart.indexOf("case 'crash':"),
      );
      expect(eventCase, contains("final data = call.arguments as String? ?? '';"));
      expect(eventCase, contains('ActionResult.fromJson(json.decode(data))'));
      expect(eventCase, isNot(contains('try {')));

      final remoteKt = await File(
        'android/service/src/main/java/com/follow/clash/service/RemoteService.kt',
      ).readAsString();
      expect(remoteKt, contains('if (!sent) eventListener.onEvent(id, null, true, null)'));
    });

    test('STAB-057: CoreController throws FormatException on empty/malformed transport replies, getConfig fakes Result.success({}), and CoreAction._connectCore leaves CoreStatus.connecting on exception', () async {
      // 1) Executable: getConnections() calls json.decode('') on timeout/null transport -> FormatException.
      final nullTransport = _StubCoreHandler();
      final controller = CoreController.test(nullTransport);
      await expectLater(controller.getConnections(), throwsFormatException);

      // 2) Executable: getDelay() / getMemory() throw FormatException on malformed core reply.
      final badReplies = CoreController.test(
        _StubCoreHandler(
          responses: {
            ActionMethod.asyncTestDelay: 'not-json',
            ActionMethod.getMemory: 'NaN',
            ActionMethod.getTraffic: '{broken',
          },
        ),
      );
      await expectLater(
        badReplies.getDelay('https://example.com', 'HK-1'),
        throwsFormatException,
      );
      await expectLater(badReplies.getMemory(), throwsFormatException);
      await expectLater(badReplies.getTraffic(false), throwsFormatException);

      // 3) Executable: CoreHandlerInterface.getConfig returns fabricated Result.success({}) when transport returns null.
      final configResult = await nullTransport.getConfig('/tmp/missing.yaml');
      expect(configResult.isSuccess, isTrue);
      expect(configResult.data, isEmpty);

      // 4) Source contract: CoreAction._connectCore catch block rethrows without resetting coreStatusProvider to disconnected,
      // and CoreLib.preload() has no timeout on service.syncState().
      final coreActionDart = await File(
        'lib/providers/actions/core_action.dart',
      ).readAsString();
      final connectStart = coreActionDart.indexOf('Future<bool> _connectCore(');
      final connectEnd = coreActionDart.indexOf('Future<Result<bool>> requestAdmin(', connectStart);
      final connectBlock = coreActionDart.substring(connectStart, connectEnd);
      final catchBlock = connectBlock.substring(
        connectBlock.indexOf('} catch (_) {'),
        connectBlock.indexOf('if (message.isNotEmpty)'),
      );
      expect(catchBlock, contains('rethrow;'));
      expect(catchBlock, isNot(contains('CoreStatus.disconnected')));

      final coreLibDart = await File('lib/core/lib.dart').readAsString();
      final preloadBlock = coreLibDart.substring(
        coreLibDart.indexOf('Future<String> preload()'),
        coreLibDart.indexOf('factory CoreLib()'),
      );
      expect(preloadBlock, contains('timeout: const Duration(seconds: 8)'));
      expect(preloadBlock, contains('syncState: () async =>'));
      final syncLine = preloadBlock.substring(preloadBlock.indexOf('syncState:'));
      expect(syncLine, isNot(contains('timeout')));
    });

    test('STAB-058: restoreSelectorDefault mutates profile selectedMap before native confirmation, expired taps drop silently, and SelectionCommit uses 1.2s Go lock timeout with order-race risk', () async {
      final proxiesDart = await File(
        'lib/providers/actions/proxies_action.dart',
      ).readAsString();
      final selCommitKt = await File(
        'android/service/src/main/java/com/follow/clash/service/SelectionCommit.kt',
      ).readAsString();
      final selGo = await File('core/selection.go').readAsString();

      // 1) restoreSelectorDefault writes '' into profilesActionProvider BEFORE dispatching native commit.
      final restoreStart = proxiesDart.indexOf('void restoreSelectorDefault(');
      final restoreEnd = proxiesDart.indexOf('void unfixProxyDebounce(', restoreStart);
      final restoreBlock = proxiesDart.substring(restoreStart, restoreEnd);
      final mutateIdx = restoreBlock.indexOf('updateSelectedMapEntryForProfile(');
      final schedIdx = restoreBlock.indexOf('_scheduleSelectionDebounce(');
      expect(mutateIdx, greaterThan(0));
      expect(schedIdx, greaterThan(mutateIdx));

      // 2) Expired selection taps (e.g. concurrent hot settings advancing configRevision) return silently with no user notice.
      final dispatchStart = proxiesDart.indexOf('Future<void> _dispatchSelection(');
      final dispatchEnd = proxiesDart.indexOf('Future<String?> _computeProfileFingerprint(', dispatchStart);
      final dispatchBlock = proxiesDart.substring(dispatchStart, dispatchEnd);
      expect(dispatchBlock, contains('if (outcome.state != SelectionState.expired) globalState.showNotifier(result);'));

      // 3) SelectionCommit.kt uses a tight 1200ms timeout while core/selection.go waits on global runLock and fences by selectionOrder.
      expect(selCommitKt, contains('withTimeoutOrNull(1_200L)'));
      expect(selCommitKt, contains('if (preceding != null && preceding.intent.seq >= intent.seq) return null'));
      expect(selGo, contains('runLock.Lock()'));
      expect(selGo, contains('req.Order <= selectionOrder'));
    });

    test('STAB-059: single empty proxy group fails entire _isSnapshotWritableGroups gate causing blank Proxies page, preheat 5s throttle survives profile switch, and initCore leaves ensureCurrentProfileReady unawaited without error handler', () async {
      final proxiesDart = await File(
        'lib/providers/actions/proxies_action.dart',
      ).readAsString();
      final coreActionDart = await File(
        'lib/providers/actions/core_action.dart',
      ).readAsString();

      // 1) _isSnapshotWritableGroups rejects the entire group list if ANY single group has g.all.isEmpty.
      final gateStart = proxiesDart.indexOf('bool _isSnapshotWritableGroups(');
      final gateEnd = proxiesDart.indexOf('Future<bool> _putProxyGroupsSnapshot(', gateStart);
      final gateBlock = proxiesDart.substring(gateStart, gateEnd);
      expect(gateBlock, contains('groups.every((g) => g.all.isNotEmpty)'));

      // Executable demonstration of the predicate: 1 empty optional group rejects 2 healthy groups.
      const healthyGroup = Group(
        name: 'Proxy',
        type: GroupType.Selector,
        all: [Proxy(name: 'HK-1', type: 'Shadowsocks')],
      );
      const emptyRegionalGroup = Group(
        name: 'JP-Optional',
        type: GroupType.URLTest,
        all: [],
      );
      final mixed = [healthyGroup, emptyRegionalGroup];
      expect(mixed.isNotEmpty && mixed.every((g) => g.all.isNotEmpty), isFalse);

      // 2) _lastPreheatGroupsRefreshAt 5s throttle is never reset in _advanceRuntimeProfile().
      final advStart = proxiesDart.indexOf('void _advanceRuntimeProfile(');
      final advEnd = proxiesDart.indexOf('void beginRuntimeProfileTransition(', advStart);
      final advBlock = proxiesDart.substring(advStart, advEnd);
      expect(advBlock, isNot(contains('_lastPreheatGroupsRefreshAt')));
      expect(proxiesDart, contains('now.difference(_lastPreheatGroupsRefreshAt!) <'));

      // 3) CoreAction.initCore calls unawaited(ensureCurrentProfileReady(forceApply: true)) with no catchError.
      final initStart = coreActionDart.indexOf('Future<void> initCore(');
      final initEnd = coreActionDart.indexOf('Future<bool> connectCore(', initStart);
      final initBlock = coreActionDart.substring(initStart, initEnd);
      expect(initBlock, contains('unawaited('));
      expect(initBlock, contains('.ensureCurrentProfileReady(forceApply: true)'));
      expect(initBlock, isNot(contains('catchError')));
    });
  });
}
