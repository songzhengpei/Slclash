import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fl_clash/common/media_check_data.dart';
import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:fl_clash/services/providers/manual_media_target.dart';
import 'package:fl_clash/services/providers/media_probe_batch.dart';
import 'package:flutter_test/flutter_test.dart';

class _Wire extends CoreHandlerInterface {
  final requests = <Map<String, dynamic>>[];
  final methods = <ActionMethod>[];
  String? reply;
  @override
  final completer = Completer<bool>();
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
    methods.add(method);
    requests.add(jsonDecode(data as String) as Map<String, dynamic>);
    return reply as T?;
  }
}

class _Store extends MediaCheckCacheStore {
  _Store() : super.isolated();
  var cache = const MediaCheckCache(entries: {});
  var writes = 0;
  @override
  Future<MediaCheckCache> loadForObservation() async => cache;
  @override
  Future<bool> saveForObservation(MediaCheckCache next) async {
    writes++;
    cache = next;
    return true;
  }
}

String _health(String name) => jsonEncode({
  'batchId': 'a',
  'name': name,
  'checked-at': DateTime.now().millisecondsSinceEpoch,
  'chatgpt': {'status': 'skipped'},
  'youtube': {'status': 'skipped'},
  'https': {
    'total': 3,
    'success': 3,
    'delay': 10,
    'values': [9, 10, 11],
  },
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  AppPath.useDirectoryForTesting(Directory.systemTemp);
  tearDownAll(AppPath.resetForTesting);
  late _Wire wire;
  late CoreController core;
  late _Store store;
  late MediaProbeStats stats;
  const opened = '{"batchId":"a","proxyNames":["N","provider"]}';
  const yaml = 'proxies: []';
  setUp(() {
    wire = _Wire()..reply = opened;
    core = CoreController.test(wire);
    store = _Store();
    stats = MediaProbeStats();
  });
  Future<MediaProbeBatch?> open() => MediaProbeBatch.open(
    core: core,
    runtimeYaml: yaml,
    isCurrent: () => true,
  );

  test('cold manual listing prepares the core once without probing', () async {
    var prepares = 0;
    final batch = await openReadyManualMediaBatch(
      core: core,
      offlineProfileId: 7,
      isCurrent: () => true,
      ensureReady: () async {
        prepares++;
        wire.completer.complete(true);
        return true;
      },
    );
    expect(prepares, 1);
    expect(wire.requests.single['batchOp'], 'open');
    expect(
      wire.requests.single['profile-path'],
      await appPath.getProfilePath('7'),
    );
    await batch!.close();
    expect(wire.requests.map((r) => r['batchOp']), ['open', 'close']);
    final live = await openReadyManualMediaBatch(
      core: core,
      runtimeYaml: yaml,
      isCurrent: () => true,
      ensureReady: () async {
        prepares++;
        return false;
      },
    );
    expect(prepares, 1);
    expect(live, isNotNull);
    await live!.close();
  });

  test('stale manual listing cannot open a batch after readiness', () async {
    final ready = Completer<bool>();
    var generation = 1;
    final pending = openReadyManualMediaBatch(
      core: core,
      offlineProfileId: 7,
      isCurrent: () => generation == 1,
      ensureReady: () => ready.future,
    );
    generation++;
    wire.completer.complete(true);
    ready.complete(true);
    expect(await pending, isNull);
    expect(wire.requests, isEmpty);
  });

  test(
    'manual readiness times out and never dispatches after late success',
    () async {
      final ready = Completer<bool>();
      final pending = openReadyManualMediaBatch(
        core: core,
        offlineProfileId: 7,
        isCurrent: () => true,
        ensureReady: () => ready.future,
        timeout: Duration.zero,
      );
      expect(await pending, isNull);
      wire.completer.complete(true);
      ready.complete(true);
      await Future<void>.delayed(Duration.zero);
      expect(wire.requests, isEmpty);
      expect(
        await openReadyManualMediaBatch(
          core: core,
          offlineProfileId: 7,
          isCurrent: () => true,
          ensureReady: () async => false,
        ),
        isNull,
      );
      expect(wire.requests, isEmpty);
    },
  );

  test(
    'runtime checks use only applied YAML digest and frozen provider names',
    () async {
      wire.completer.complete(true);
      final batch = (await open())!;
      expect(batch.names, ['N', 'provider']);
      final request = wire.requests.single;
      expect(request['digest'], sha256.convert(utf8.encode(yaml)).toString());
      expect(request.containsKey('profile-path'), isFalse);
      expect(await batch.check('unknown', 'health'), isEmpty);
      for (final mode in ['gpt', 'youtube', 'health']) {
        wire.reply = '{"batchId":"a"}';
        await batch.check('provider', mode);
        final check = wire.requests.last;
        expect(check['batchId'], 'a');
        expect(check['proxy-name'], 'provider');
        expect(check['mode'], mode);
        expect(check['health-only'], mode == 'health');
        expect(check.containsKey('profile-path'), isFalse);
      }
      expect(await batch.verify(), isTrue);
      await batch.close();
      await batch.close();
      expect(batch.current, isFalse);
      expect(wire.methods, everyElement(ActionMethod.mediaCheck));
      expect(wire.requests.map((r) => r['batchOp']), [
        'open',
        'check',
        'check',
        'check',
        'verify',
        'close',
      ]);
    },
  );

  test(
    'offline open sends only the selected source and never falls back',
    () async {
      wire.completer.complete(true);
      wire.reply = '{"error":"batchUnavailable"}';
      expect(
        await MediaProbeBatch.open(
          core: core,
          offlineProfileId: 7,
          isCurrent: () => true,
        ),
        isNull,
      );
      final request = wire.requests.single;
      expect(request['profile-path'], await appPath.getProfilePath('7'));
      expect(request.containsKey('digest'), isFalse);
      expect(
        await MediaProbeBatch.open(
          core: core,
          offlineProfileId: 7,
          runtimeYaml: yaml,
          isCurrent: () => true,
        ),
        isNull,
      );
      expect(wire.requests, hasLength(1));
    },
  );

  test(
    'activation lost while waiting for transport prevents dispatch',
    () async {
      var current = true;
      final request = MediaProbeBatch.open(
        core: core,
        runtimeYaml: yaml,
        isCurrent: () => current,
      );
      current = false;
      wire.completer.complete(true);
      expect(await request, isNull);
      expect(wire.requests, isEmpty);
    },
  );

  test(
    'empty, ambiguous and legacy core replies never authorize probes',
    () async {
      wire.completer.complete(true);
      for (final raw in [
        '',
        _health('N').replaceFirst('"batchId":"a",', ''),
        '{"batchId":"a","proxyNames":["N","N"]}',
        '{"batchId":"a","proxyNames":[]}',
      ]) {
        wire.reply = raw;
        expect(await open(), isNull);
      }
      expect(wire.requests.where((r) => r['batchOp'] == 'check'), isEmpty);
    },
  );

  Future<MediaProbeOutcome> run({
    required Future<String> Function(String) check,
    required Future<bool> Function() verify,
    bool Function()? current,
    Completer<void>? stop,
  }) => runMediaProbeBatch(
    profileId: 7,
    profileLabel: 'B',
    mode: 'health',
    proxyNames: const ['N', 'provider', 'next'],
    cacheStore: store,
    readWorkerCount: (_) async => 1,
    isCurrent: current ?? () => true,
    check: check,
    verify: verify,
    revision: store.revision,
    stats: stats,
    stop: stop,
  );

  test(
    'a stale reply cancels dispatch and drops earlier valid results',
    () async {
      wire.completer.complete(true);
      final batch = (await open())!;
      final result = await run(
        check: (name) {
          wire.reply = name == 'N'
              ? _health(name)
              : '{"error":"batchUnavailable"}';
          return batch.check(name, 'health');
        },
        verify: batch.verify,
        current: () => batch.current,
      );
      expect(result.skipReason, 'profileChanged');
      expect(stats.attempted, 2);
      expect(stats.valid, 1);
      expect(store.writes, 0);
      await batch.close();
    },
  );

  test(
    'count one outcome per dispatched probe batch, not one per node',
    () async {
      final events = <DiagnosticEvent>[];
      BetaDiagnostics.observerForTesting = (event, _) => events.add(event);
      addTearDown(() => BetaDiagnostics.observerForTesting = null);
      await run(check: (_) async => '', verify: () async => true);
      await run(
        check: (name) async => _health(name),
        verify: () async => false,
      );
      await run(check: (name) async => _health(name), verify: () async => true);
      expect(
        events.where(
          (event) => {
            DiagnosticEvent.probeFailed,
            DiagnosticEvent.probeCancelled,
            DiagnosticEvent.probeFinished,
          }.contains(event),
        ),
        [
          DiagnosticEvent.probeFailed,
          DiagnosticEvent.probeCancelled,
          DiagnosticEvent.probeFinished,
        ],
      );
      expect(
        events.where((e) => e == DiagnosticEvent.probeNoSamples),
        hasLength(1),
      );
      expect(
        events.where((e) => e == DiagnosticEvent.probeHealthValid),
        hasLength(1),
      );
      expect(
        events.where((e) => e == DiagnosticEvent.probeHealthPassed),
        hasLength(1),
      );
      expect(events, isNot(contains(DiagnosticEvent.probeNonePassed)));
    },
  );

  test('preparation failure, mode, skip and cancellation are separate', () {
    final events = <DiagnosticEvent>[];
    BetaDiagnostics.observerForTesting = (event, _) => events.add(event);
    addTearDown(() => BetaDiagnostics.observerForTesting = null);
    ProbeDiagnostics('gpt', automatic: false)
      ..preparationFailed()
      ..cancel();
    ProbeDiagnostics('youtube', automatic: false)
      ..cancel()
      ..preparationFailed();
    ProbeDiagnostics('health', automatic: true)
      ..preparationFailed()
      ..cancel();
    expect(events, [
      DiagnosticEvent.probePreparationFailed,
      DiagnosticEvent.probeGpt,
      DiagnosticEvent.probeManual,
      DiagnosticEvent.probeFailed,
      DiagnosticEvent.probePreparationFailed,
      DiagnosticEvent.probeHealth,
      DiagnosticEvent.probeAutomatic,
      DiagnosticEvent.probeFailed,
    ]);
  });

  test('provider refresh during commit invalidates accepted samples', () async {
    wire.completer.complete(true);
    final batch = (await open())!;
    wire.reply = '{"batchId":"new"}';
    final result = await run(
      check: (name) async => _health(name),
      verify: batch.verify,
      current: () => batch.current,
    );
    expect(stats.valid, 3);
    expect(result.skipReason, 'profileChanged');
    expect(stats.saved, isFalse);
    expect(store.writes, 0);
    await batch.close();
  });

  test(
    'manual stop commits only completed results and drains late replies',
    () async {
      final stop = Completer<void>();
      final lateReply = Completer<String>();
      final started = Completer<void>();
      final pending = run(
        check: (name) async {
          if (name == 'N') return _health(name);
          started.complete();
          return lateReply.future;
        },
        verify: () async => true,
        stop: stop,
      );
      await started.future;
      stop.complete();
      expect((await pending).success, isTrue);
      lateReply.complete(_health('provider'));
      await Future<void>.delayed(Duration.zero);
      expect(stats.attempted, 2);
      expect(stats.valid, 1);
      expect(stats.successful, 1);
      expect(stats.saved, isTrue);
      expect(store.cache.entries.keys, ['7::N']);
      expect(store.writes, 1);
    },
  );

  test(
    'page disposal stops callbacks but the owner still fences the final write',
    () async {
      wire.completer.complete(true);
      final batch = (await open())!;
      final stop = Completer<void>();
      final inFlight = Completer<void>();
      final late = Completer<String>();
      final ui = <String>[];
      var mounted = true;
      wire.reply = '{"batchId":"a"}';
      final pending = runMediaProbeBatch(
        profileId: 7,
        profileLabel: 'B',
        mode: 'health',
        proxyNames: batch.names,
        cacheStore: store,
        readWorkerCount: (_) async => 1,
        isCurrent: () => batch.current,
        check: (name) async {
          if (name == 'N') return _health(name);
          inFlight.complete();
          return late.future;
        },
        verify: batch.verify,
        revision: store.revision,
        stats: stats,
        stop: stop,
        onFinish: (name, _) {
          expect(mounted, isTrue);
          ui.add(name);
        },
      );
      await inFlight.future;
      stop.complete();
      mounted = false;
      expect((await pending).success, isTrue);
      expect(wire.requests.last['batchOp'], 'verify');
      await batch.close();
      late.complete(_health('provider'));
      await Future<void>.delayed(Duration.zero);
      expect(ui, ['N']);
      expect(store.cache.entries.keys, ['7::N']);
      expect(store.writes, 1);
    },
  );

  test('non-probes are counted separately and never create history', () async {
    final result = await run(
      check: (name) async => switch (name) {
        'N' => _health(name),
        'provider' => '{"name":"provider","error":"not found"}',
        _ => throw TimeoutException('transport'),
      },
      verify: () async => true,
    );
    expect(result.success, isTrue);
    expect(stats.attempted, 3);
    expect(stats.valid, 1);
    expect(stats.unavailable, 1);
    expect(stats.successful, 1);
    expect(stats.saved, isTrue);
    expect(store.cache.entries.keys, ['7::N']);
  });
}
