import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/media_check_data.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/services/providers/media_probe_batch.dart';
import 'package:flutter_test/flutter_test.dart';

class _Store extends MediaCheckCacheStore {
  _Store() : super.isolated();

  @override
  Future<MediaCheckCache> loadForObservation() async =>
      const MediaCheckCache(entries: {});
}

class _Wire extends CoreHandlerInterface {
  final actions = <String>[];
  final check = Completer<String>();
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
    final op = jsonDecode(data as String)['batchOp'] as String;
    actions.add(op);
    if (op == 'check') return await check.future as T;
    return '{"batchId":"x","drained":true,"proxyNames":["N"]}' as T;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<MediaProbeOutcome> run({
    int count = 1,
    int slots = 10,
    bool observe = true,
    Completer<void>? stop,
    required Future<String> Function(String name) check,
  }) => runMediaProbeBatch(
    profileId: 1,
    profileLabel: 'fixture',
    mode: observe ? 'health' : 'youtube',
    proxyNames: List.generate(count, (i) => 'N$i'),
    cacheStore: _Store(),
    readWorkerCount: (_) async => slots,
    isCurrent: () => true,
    check: check,
    verify: () async => true,
    revision: 0,
    stats: MediaProbeStats(),
    observe: observe,
    stop: stop,
  );

  test(
    'manual gets the next slot while background probes share the same cap',
    () async {
      final active = <Completer<String>>[];
      final order = <String>[];
      var concurrent = 0;
      Future<String> hold(String source) {
        order.add(source);
        concurrent++;
        final c = Completer<String>();
        active.add(c);
        return c.future.whenComplete(() => concurrent--);
      }

      final background = run(count: 12, check: (_) => hold('background'));
      await Future<void>.delayed(Duration.zero);
      expect(concurrent, 10);
      final manual = run(
        count: 1,
        observe: false,
        check: (_) => hold('manual'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(order, hasLength(10));
      active.first.complete('');
      await Future<void>.delayed(Duration.zero);
      expect(order.last, 'manual');
      expect(concurrent, 10);
      while (active.any((c) => !c.isCompleted)) {
        for (final c in active.where((c) => !c.isCompleted)) {
          c.complete('');
        }
        await Future<void>.delayed(Duration.zero);
      }
      await Future.wait([background, manual]);
      expect(order.where((s) => s == 'background'), hasLength(12));
      expect(concurrent, 0);
    },
  );

  test(
    'a queued observation disabled while waiting never dispatches',
    () async {
      final hold = Completer<String>();
      final manual = run(count: 10, observe: false, check: (_) => hold.future);
      await Future<void>.delayed(Duration.zero);
      var started = 0;
      for (var i = 0; i < 25; i++) {
        final stop = Completer<void>();
        final pending = run(
          count: 15,
          stop: stop,
          check: (_) async {
            started++;
            return '';
          },
        );
        await Future<void>.delayed(Duration.zero);
        expect(queuedMediaProbeCount, 10);
        stop.complete();
        await pending;
        expect(queuedMediaProbeCount, 0);
      }
      hold.complete('');
      await manual;
      expect(started, 0);
    },
  );

  testWidgets('a stalled probe frees its slot after fifteen seconds', (
    tester,
  ) async {
    var started = 0;
    final pending = run(
      count: 2,
      slots: 1,
      check: (_) async {
        started++;
        if (started == 1) return Completer<String>().future;
        return '';
      },
    );
    await tester.pump();
    expect(started, 1);
    await tester.pump(const Duration(seconds: 15));
    expect(started, 2);
    expect((await pending).skipReason, 'noValidSamples');
  });

  test('a zero worker budget starts no probes', () async {
    final outcome = await run(
      slots: 0,
      check: (_) => fail('must not dispatch'),
    );
    expect(outcome.skipReason, 'observationPaused');
  });

  test(
    'stop drains in-flight probes while keeping the final verification fence',
    () async {
      final wire = _Wire();
      final batch = (await MediaProbeBatch.open(
        core: CoreController.test(wire),
        runtimeYaml: 'fixture',
        isCurrent: () => true,
      ))!;
      final check = batch.check('N', 'health');
      await Future<void>.delayed(Duration.zero);
      expect(await batch.verify(), isTrue);
      expect(await batch.check('N', 'health'), isEmpty);
      wire.check.complete('{"batchId":"x"}');
      expect(await check, isEmpty);
      await batch.close();
      expect(wire.actions, ['open', 'check', 'cancel', 'verify', 'close']);
    },
  );

  test(
    'manual health probes ignore observation freshness skip even with intervalMinutes',
    () async {
      final now = DateTime.utc(2026, 1, 1, 12);
      final store = _FreshStore(
        MediaCheckCache(
          entries: {
            '1::N0': MediaCheckCacheEntry(
              key: '1::N0',
              profileId: 1,
              profileLabel: 'fixture',
              proxyName: 'N0',
              samples: const [],
              modeTimes: {
                'health': now
                    .subtract(const Duration(minutes: 5))
                    .millisecondsSinceEpoch,
              },
            ),
          },
        ),
      );
      var checked = 0;
      await runMediaProbeBatch(
        profileId: 1,
        profileLabel: 'fixture',
        mode: 'health',
        proxyNames: const ['N0'],
        cacheStore: store,
        readWorkerCount: (_) async => 1,
        isCurrent: () => true,
        check: (_) async {
          checked++;
          return '';
        },
        verify: () async => true,
        revision: 0,
        stats: MediaProbeStats(),
        observe: false,
        intervalMinutes: 60,
        now: now,
      );
      expect(checked, 1);
    },
  );
}

class _FreshStore extends MediaCheckCacheStore {
  _FreshStore(this._cache) : super.isolated();
  final MediaCheckCache _cache;

  @override
  Future<MediaCheckCache> loadForObservation() async => _cache;
}
