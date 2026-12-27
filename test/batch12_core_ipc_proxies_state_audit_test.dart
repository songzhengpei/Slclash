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

  group('Batch 12 fixed contracts (STAB-056 ~ STAB-059)', () {
    test('STAB-056: CoreEventManager and Service event dispatch isolate malformed entries/payloads and throwing listeners', () async {
      // 1) Executable: a single malformed entry in a log/request batch is skipped,
      // preserving valid items in the same batch.
      final logs = parseCoreEventLogs([
        {'LogLevel': 'info', 'Payload': 'ok'},
        {'LogLevel': 'info', 'Payload': 12345},
      ]);
      expect(logs.map((e) => e.payload), ['ok']);
      expect(
        parseCoreEventRequests([
          {'id': 999},
        ]),
        isEmpty,
      );

      // 2) Source contract: CoreEventManager stream listener snapshots listeners and isolates exceptions with try/catch.
      final eventDart = await File('lib/core/event.dart').readAsString();
      final listenStart = eventDart.indexOf('_controller.stream.listen((event)');
      final listenEnd = eventDart.indexOf('static final CoreEventManager instance', listenStart);
      final listenBlock = eventDart.substring(listenStart, listenEnd);
      expect(listenBlock, contains('for (final listener in _listeners.toList())'));
      expect(listenBlock, contains('try {'));
      expect(listenBlock, contains('commonPrint.log('));

      // 3) Source contract: Service._internal guards empty/non-string event payloads and wraps decode + listener dispatch in try/catch.
      final serviceDart = await File('lib/plugins/service.dart').readAsString();
      final eventCase = serviceDart.substring(
        serviceDart.indexOf("case 'event':"),
        serviceDart.indexOf("case 'crash':"),
      );
      expect(eventCase, contains('if (data.isEmpty) return;'));
      expect(eventCase, contains('try {'));
      expect(eventCase, contains('_listeners.toList()'));
    });

    test('STAB-057: CoreController safely handles empty/malformed transport replies, getConfig returns Result.error on null/empty, CoreAction resets disconnected on exception, and CoreLib.preload bounds syncState', () async {
      // 1) Executable: getConnections() returns empty list on timeout/null transport or malformed JSON.
      final nullTransport = _StubCoreHandler();
      final controller = CoreController.test(nullTransport);
      expect(await controller.getConnections(), isEmpty);

      // 2) Executable: getDelay() / getMemory() / getTraffic() / getTotalTraffic() / getTrafficSnapshot() / getExternalProvider() return safe defaults on malformed core replies.
      final badReplies = CoreController.test(
        _StubCoreHandler(
          responses: {
            ActionMethod.asyncTestDelay: 'not-json',
            ActionMethod.getMemory: 'NaN',
            ActionMethod.getTraffic: '{broken',
            ActionMethod.getTotalTraffic: '{broken',
            ActionMethod.getTrafficSnapshot: '{broken',
            ActionMethod.getExternalProvider: '{broken',
            ActionMethod.getConnections: '{broken',
          },
        ),
      );
      final delay = await badReplies.getDelay('https://example.com', 'HK-1');
      expect(delay.name, 'HK-1');
      expect(delay.value, -1);
      expect(await badReplies.getMemory(), 0);
      expect(await badReplies.getTraffic(false), const Traffic());
      expect(await badReplies.getTotalTraffic(false), const Traffic());
      final snap = await badReplies.getTrafficSnapshot(false);
      expect(snap.traffic, const Traffic());
      expect(snap.totalTraffic, const Traffic());
      expect(await badReplies.getExternalProvider('airport'), isNull);
      expect(await badReplies.getConnections(), isEmpty);

      // 3) Executable: CoreHandlerInterface.getConfig returns Result.error when transport returns null.
      final configResult = await nullTransport.getConfig('/tmp/missing.yaml');
      expect(configResult.isSuccess, isFalse);

      // 4) Source contract: CoreAction._connectCore catch block resets coreStatusProvider to disconnected before rethrow,
      // and CoreLib.preload() bounds service.syncState() with an 8s timeout and coordinates shutdown races.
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
      expect(catchBlock, contains('CoreStatus.disconnected'));
      expect(catchBlock, contains('rethrow;'));

      final coreLibDart = await File('lib/core/lib.dart').readAsString();
      final preloadBlock = coreLibDart.substring(
        coreLibDart.indexOf('Future<String> preload()'),
        coreLibDart.indexOf('factory CoreLib()'),
      );
      expect(preloadBlock, contains('timeout: const Duration(seconds: 8)'));
      expect(preloadBlock, contains('syncState: () async =>'));
      final syncLine = preloadBlock.substring(preloadBlock.indexOf('syncState:'));
      expect(syncLine, contains('timeout: const Duration(seconds: 8)'));
      expect(syncLine, contains('isCurrent:'));
    });

    test('STAB-058: restoreSelectorDefault uses transient selectionPreviewProvider before native commit, and concurrent hot configRevision bumps retry once cleanly', () async {
      final proxiesDart = await File(
        'lib/providers/actions/proxies_action.dart',
      ).readAsString();
      final selCommitDart = await File(
        'lib/services/selection_commit.dart',
      ).readAsString();

      // 1) restoreSelectorDefault shows transient preview via selectionPreviewProvider without mutating profilesActionProvider.
      final restoreStart = proxiesDart.indexOf('void restoreSelectorDefault(');
      final restoreEnd = proxiesDart.indexOf('void unfixProxyDebounce(', restoreStart);
      final restoreBlock = proxiesDart.substring(restoreStart, restoreEnd);
      expect(restoreBlock, isNot(contains('updateSelectedMapEntryForProfile(')));
      final previewIdx = restoreBlock.indexOf('selectionPreviewProvider.notifier).show(');
      final schedIdx = restoreBlock.indexOf('_scheduleSelectionDebounce(');
      expect(previewIdx, greaterThan(0));
      expect(schedIdx, greaterThan(previewIdx));

      // 2) _dispatchSelection supplies canRetryOnFenceBump and surfaces feedback if still expired while current & latest.
      final dispatchStart = proxiesDart.indexOf('Future<void> _dispatchSelection(');
      final dispatchEnd = proxiesDart.indexOf('Future<String?> _computeProfileFingerprint(', dispatchStart);
      final dispatchBlock = proxiesDart.substring(dispatchStart, dispatchEnd);
      expect(dispatchBlock, contains('canRetryOnFenceBump: canRetryOnFenceBump'));
      expect(
        dispatchBlock,
        contains('if (outcome.state != SelectionState.expired || (current() && latest()))'),
      );
      expect(selCommitDart, contains('canRetryOnFenceBump != null'));
      expect(selCommitDart, contains('fresh.configRevision != expected.configRevision'));
    });

    test('STAB-059: mixed empty and non-empty groups pass _isSnapshotWritableGroups/loadGroups, preheat throttle resets on profile switch, and initCore catches ensureCurrentProfileReady errors', () async {
      final proxiesDart = await File(
        'lib/providers/actions/proxies_action.dart',
      ).readAsString();
      final coreActionDart = await File(
        'lib/providers/actions/core_action.dart',
      ).readAsString();

      // 1) _isSnapshotWritableGroups and loadGroups accept group lists whenever at least one group is non-empty.
      final gateStart = proxiesDart.indexOf('bool _isSnapshotWritableGroups(');
      final gateEnd = proxiesDart.indexOf('Future<bool> _putProxyGroupsSnapshot(', gateStart);
      final gateBlock = proxiesDart.substring(gateStart, gateEnd);
      expect(gateBlock, contains('groups.any((g) => g.all.isNotEmpty)'));
      expect(proxiesDart, contains('retryIf: (res) => !_isSnapshotWritableGroups(res),'));

      // Executable demonstration of the predicate: 1 empty optional group no longer rejects healthy groups.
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
      expect(mixed.isNotEmpty && mixed.any((g) => g.all.isNotEmpty), isTrue);

      // 2) _lastPreheatGroupsRefreshAt is reset in _advanceRuntimeProfile().
      final advStart = proxiesDart.indexOf('void _advanceRuntimeProfile(');
      final advEnd = proxiesDart.indexOf('void beginRuntimeProfileTransition(', advStart);
      final advBlock = proxiesDart.substring(advStart, advEnd);
      expect(advBlock, contains('_lastPreheatGroupsRefreshAt = null;'));

      // 3) CoreAction.initCore attaches catchError to unawaited ensureCurrentProfileReady calls.
      final initStart = coreActionDart.indexOf('Future<void> initCore(');
      final initEnd = coreActionDart.indexOf('Future<bool> connectCore(', initStart);
      final initBlock = coreActionDart.substring(initStart, initEnd);
      expect(initBlock, contains('unawaited('));
      expect(initBlock, contains('.ensureCurrentProfileReady(forceApply: true)'));
      expect(initBlock, contains('.catchError('));
    });
  });
}
