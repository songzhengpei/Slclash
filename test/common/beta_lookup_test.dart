import 'dart:async';
import 'dart:io';
import 'dart:ui' show Locale;

import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:fl_clash/common/exit_lookup_plan.dart';
import 'package:fl_clash/common/request.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/models/profile.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';

class _LookupAdapter implements HttpClientAdapter {
  final hosts = <String>[];
  final calls = <Completer<ResponseBody>>[];
  // Create the first dispatch signal in the lookup's timer zone, not setUp.
  late var _dispatched = Completer<void>();

  Future<void> waitForCalls(int count) async {
    while (calls.length < count) {
      await _dispatched.future.timeout(const Duration(seconds: 3));
    }
    expect(calls, hasLength(count));
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    final call = Completer<ResponseBody>();
    hosts.add(options.uri.host);
    calls.add(call);
    _dispatched.complete();
    _dispatched = Completer<void>();
    // Simulate a transport that keeps delivering after a cancellation.
    return call.future;
  }

  @override
  void close({bool force = false}) {}

  void reply(int index, {bool valid = true, String? body}) {
    calls[index].complete(
      ResponseBody.fromString(
        body ??
            (valid
                ? '{"ip":"192.0.2.11","country":"US","country_code":"US","cc":"US"}'
                : '{"untrusted":"https://secret.invalid/token"}'),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      ),
    );
  }
}

class _SubscriptionClient extends Fake implements HttpClient {
  final dispatched = Completer<Uri>();
  final response = Completer<HttpClientRequest>();

  @override
  set findProxy(String Function(Uri)? proxy) {}

  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    dispatched.complete(url);
    return response.future;
  }
}

// Drive Dio dispatch, the 160 ms metadata window and the 300 ms fallback
// on one clock. CPU contention must not dispatch the second wave before a
// scripted first-wave reply. A stalled script must still fail the test.
void _lookupTest(String name, Future<void> Function() script) {
  test(name, () {
    fakeAsync((clock) {
      var completed = false;
      unawaited(script().then<void>((_) => completed = true));
      clock.elapse(const Duration(seconds: 1));
      expect(completed, isTrue, reason: 'Lookup script did not complete');
    });
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final events = <DiagnosticEvent>[];
  late _LookupAdapter adapter;
  late Request api;
  Future<void> flush() => Future<void>.delayed(Duration.zero);

  setUp(() {
    events.clear();
    BetaDiagnostics.observerForTesting = (event, ms) => events.add(event);
    adapter = _LookupAdapter();
    api = Request()..dio.httpClientAdapter = adapter;
  });

  tearDown(() {
    BetaDiagnostics.observerForTesting = null;
    api.dio.close(force: true);
  });

  List<MethodCall> captureChannel() {
    const channel = MethodChannel('slclash/beta_diagnostics');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    BetaDiagnostics.overrideAvailableForTesting = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method != 'clear' && call.method != 'setEnabled') return null;
      final enabled = call.method == 'clear' || call.arguments == true;
      return {
        'version': '9.9.9',
        'build': 10,
        'enabled': enabled,
        'nowMs': 1000,
        'sinceMs': enabled ? 1000 : 0,
        'lost': 0,
        'rows': [],
      };
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      BetaDiagnostics.overrideAvailableForTesting = null;
    });
    return calls;
  }

  for (final reset in ['clear', 'disable-enable']) {
    test('$reset suppresses late source and lookup results', () async {
      final calls = captureChannel();
      final pending = api.checkIp();
      await adapter.waitForCalls(6);
      expect(calls.single.method, 'begin');
      if (reset == 'clear') {
        await BetaDiagnostics.clear();
      } else {
        await BetaDiagnostics.setEnabled(false);
        await BetaDiagnostics.setEnabled(true);
      }
      calls.clear();
      for (var i = 0; i < 6; i++) {
        adapter.reply(i, valid: false);
      }
      expect((await pending).data, isNull);
      await flush();
      expect(events, isEmpty);
      expect(calls, isEmpty);
      final fresh = api.checkIp();
      await adapter.waitForCalls(12);
      for (var i = 6; i < 12; i++) {
        adapter.reply(i);
      }
      expect((await fresh).data, isNotNull);
      expect(events, [DiagnosticEvent.ipWinner4, DiagnosticEvent.ipSuccess]);
      expect(calls.map((c) => c.method), ['begin', 'record', 'finish']);
      expect((calls[1].arguments as Map)['event'], 'ipWinner4');
    });
  }

  test(
    'clear suppresses pending subscription failure without hiding it',
    () async {
      final calls = captureChannel();
      await AppLocalizations.load(const Locale('en'));
      final agent = request.userAgent;
      request.userAgent = 'test';
      addTearDown(() => request.userAgent = agent);
      final client = _SubscriptionClient();
      final profile = Profile.normal(
        label: 'test',
        url: 'https://test.invalid/file',
      );
      final container = ProviderContainer(
        overrides: [
          profilesProvider.overrideWithBuild((_, _) => [profile]),
        ],
      );
      addTearDown(container.dispose);
      final refresh = HttpOverrides.runZoned(
        () => container
            .read(profilesActionProvider.notifier)
            .updateProfile(profile, publishInput: false),
        createHttpClient: (_) => client,
      );
      final rejected = expectLater(
        refresh,
        throwsA(AppLocalizations.current.networkException),
      );
      final uri = await client.dispatched.future.timeout(
        const Duration(seconds: 3),
      );
      expect(uri.toString(), profile.url);
      await BetaDiagnostics.clear();
      client.response.completeError(const SocketException('simulated failure'));
      await rejected;
      expect(calls.map((c) => c.method), ['begin', 'clear']);
      expect(events, isEmpty);
    },
  );

  test(
    'two successful rounds with four source failures and late replies',
    () async {
      for (final failures in [3, 1]) {
        final offset = adapter.calls.length;
        final pending = api.checkIp();
        await adapter.waitForCalls(offset + 6);
        for (var index = 0; index < failures; index++) {
          adapter.reply(offset + index, valid: false);
        }
        await flush();
        adapter.reply(offset + failures);
        final result = await pending;
        expect(result.data?.countryCode, 'US');
        for (var index = failures + 1; index < 6; index++) {
          adapter.reply(offset + index, valid: false);
        }
        await flush();
      }
      expect(events, [
        DiagnosticEvent.ipSource4,
        DiagnosticEvent.ipSourceInvalid,
        DiagnosticEvent.ipSource6,
        DiagnosticEvent.ipSourceInvalid,
        DiagnosticEvent.ipSource2,
        DiagnosticEvent.ipSourceInvalid,
        DiagnosticEvent.ipWinner1,
        DiagnosticEvent.ipPartial,
        DiagnosticEvent.ipSource4,
        DiagnosticEvent.ipSourceInvalid,
        DiagnosticEvent.ipWinner6,
        DiagnosticEvent.ipPartial,
      ]);
    },
  );

  _lookupTest(
    'exit metadata stays on the winning address without extra queries',
    () async {
      final pending = api.checkIp();
      await adapter.waitForCalls(6);
      adapter.reply(0);
      await flush();
      adapter.reply(
        2,
        body:
            '{"ip":"192.0.2.12","cc":"JP","country_code":"JP","org":"Wrong"}',
      );
      adapter.reply(
        3,
        body:
            '{"ip":"192.0.2.11","country_code":"US","connection":{"org":"Oracle Corporation","asn":31898}}',
      );
      final info = (await pending).data!;
      expect(info.ip, '192.0.2.11');
      expect(info.organization, 'Oracle Corporation');
      expect(info.asn, 'AS31898');
      expect(adapter.calls, hasLength(6));
      expect(events, [DiagnosticEvent.ipWinner4, DiagnosticEvent.ipSuccess]);
    },
  );

  test('AS prefix is separated, missing organization stays absent', () async {
    final pending = api.checkIp();
    await adapter.waitForCalls(6);
    adapter.reply(
      1,
      body:
          '{"ip":"192.0.2.11","country":"GB","org":"AS64500 Example Network"}',
    );
    final info = (await pending).data!;
    expect(info.organization, 'Example Network');
    expect(info.asn, 'AS64500');
  });

  test('exit time zone preserves fractional offsets and IANA names', () {
    IpInfo parse(Object zone) => IpInfo.fromIpWhoIsJson({
      'ip': '192.0.2.11',
      'country_code': 'US',
      'timezone': zone,
    });
    expect(parse({'utc': '-03:30'}).timeZoneLabel, 'UTC-3:30');
    expect(parse({'offset': 20700}).timeZoneLabel, 'UTC+5:45');
    expect(parse({'offset': 0}).timeZoneLabel, 'UTC');
    expect(parse('America/Los_Angeles').timeZoneLabel, 'America/Los_Angeles');
    expect(parse({'id': 'Asia/Tokyo'}).timeZoneLabel, 'Asia/Tokyo');
    expect(parse('+14:15').timeZoneLabel, isNull);
    expect(parse('unknown').timeZoneLabel, isNull);
    expect(IpInfo.fromIpApiCoJson({
      'ip': '192.0.2.11',
      'country_code': 'JP',
      'timezone': 'Asia/Tokyo',
      'utc_offset': '+0900',
    }).timeZoneLabel, 'UTC+9');
  });

  test('ident accepts city, AS owner and time zone, not an inferred name', () {
    final info = IpInfo.fromIdentMeJson({
      'cc': 'JP',
      'ip': '192.0.2.11',
      'city': ' Tokyo ',
      'aso': 'Example, Inc.',
      'asn': 'AS135600',
      'tz': 'Asia/Tokyo',
    });
    expect(info.city, 'Tokyo');
    expect(info.organization, 'Example, Inc.');
    expect(info.asn, 'AS135600');
    expect(info.timeZoneLabel, 'Asia/Tokyo');
  });

  _lookupTest('same address requires matching country to supply missing city', () async {
    final pending = api.checkIp();
    await adapter.waitForCalls(2);
    adapter.reply(0);
    await flush();
    adapter.reply(1, body:
        '{"ip":"192.0.2.11","country":"JP","city":"Tokyo","org":"Wrong","timezone":"Asia/Tokyo"}');
    final winner = (await pending).data!;
    expect(winner.countryCode, 'US');
    expect(winner.city, isNull);
    expect(winner.timeZoneLabel, isNull);
    expect(winner.organization, isNull);
    expect(adapter.calls, hasLength(2));
  });

  _lookupTest('same address and country supply city in the initial lookup', () async {
    final pending = api.checkIp();
    await adapter.waitForCalls(2);
    adapter.reply(0);
    await flush();
    adapter.reply(1, body:
        '{"ip":"192.0.2.11","country":"us","city":"Seattle","org":"Example","timezone":"America/Los_Angeles"}');
    final winner = (await pending).data!;
    expect(winner.countryCode, 'US');
    expect(winner.city, 'Seattle');
    expect(winner.timeZoneLabel, 'America/Los_Angeles');
    expect(winner.organization, 'Example');
    expect(adapter.calls, hasLength(2));
  });

  test('first reply wins, no error from cancelling the losers', () async {
    final pending = api.checkIp();
    await adapter.waitForCalls(6);
    for (var index = 0; index < 6; index++) {
      adapter.reply(index);
    }
    expect((await pending).data, isNotNull);
    await flush();
    expect(events, [DiagnosticEvent.ipWinner4, DiagnosticEvent.ipSuccess]);
  });

  test('cooldown demotes repeated failures without dropping any source', () {
    final plan = ExitLookupPlan();
    plan.failed(3, rateLimited: false);
    expect(plan.isCooling(3), isFalse);
    expect(plan.order().take(2), [3, 5]);
    plan.failed(3, rateLimited: false);
    plan.failed(5, rateLimited: true);
    expect(plan.isCooling(3), isTrue);
    expect(plan.isCooling(5), isTrue);
    expect(plan.order().take(2), [1, 0]);
    expect(plan.plan().active, [1, 0, 2, 4]);
    expect(plan.plan().cooling, [3, 5]);
    expect(plan.order(), [...plan.plan().active, ...plan.plan().cooling]);
    expect(plan.order().toSet(), {0, 1, 2, 3, 4, 5});
    plan.succeeded(3);
    expect(plan.isCooling(3), isFalse);
    expect(plan.order().first, 3);
  });

  test('exponential backoff escalates 5m -> 30m -> 2h and resets on success', () {
    var now = Duration.zero;
    final plan = ExitLookupPlan(elapsed: () => now);

    // Normal failure: 1st is grace, 2nd cools for 5 min.
    plan.failed(0, rateLimited: false);
    expect(plan.isCooling(0), isFalse);
    plan.failed(0, rateLimited: false);
    expect(plan.isCooling(0), isTrue);
    now += const Duration(minutes: 4, seconds: 59);
    expect(plan.isCooling(0), isTrue);
    now += const Duration(seconds: 1);
    expect(plan.isCooling(0), isFalse);

    // Recovering failure escalates immediately to 30 min.
    plan.failed(0, rateLimited: false);
    expect(plan.isCooling(0), isTrue);
    now += const Duration(minutes: 29, seconds: 59);
    expect(plan.isCooling(0), isTrue);
    now += const Duration(seconds: 1);
    expect(plan.isCooling(0), isFalse);

    // Next recovering failure escalates to 2 hours and caps there.
    plan.failed(0, rateLimited: false);
    now += const Duration(hours: 1, minutes: 59, seconds: 59);
    expect(plan.isCooling(0), isTrue);
    now += const Duration(seconds: 1);
    expect(plan.isCooling(0), isFalse);

    plan.failed(0, rateLimited: false);
    now += const Duration(hours: 2);
    expect(plan.isCooling(0), isFalse);

    // Success clears backoff tier so 1st failure gets grace again.
    plan.succeeded(0);
    plan.failed(0, rateLimited: false);
    expect(plan.isCooling(0), isFalse);
    plan.failed(0, rateLimited: false);
    now += const Duration(minutes: 5);
    expect(plan.isCooling(0), isFalse);

    // Rate-limited (429) enters 30 min immediately, then 2 hours on repeat.
    plan.failed(2, rateLimited: true);
    now += const Duration(minutes: 29, seconds: 59);
    expect(plan.isCooling(2), isTrue);
    now += const Duration(seconds: 1);
    expect(plan.isCooling(2), isFalse);

    plan.failed(2, rateLimited: true);
    now += const Duration(hours: 1, minutes: 59, seconds: 59);
    expect(plan.isCooling(2), isTrue);
    now += const Duration(seconds: 1);
    expect(plan.isCooling(2), isFalse);
  });

  test('unanswered first wave dispatches four more sources at 300 ms', () {
    fakeAsync((clock) {
      final token = CancelToken();
      var cancelled = false;
      unawaited(
        api.checkIp(cancelToken: token).then<void>((result) {
          cancelled = result.isError;
        }),
      );
      clock.elapse(const Duration(milliseconds: 299));
      expect(adapter.calls, hasLength(2));
      clock.elapse(const Duration(milliseconds: 1));
      expect(adapter.calls, hasLength(6));
      token.cancel();
      clock.elapse(Duration.zero);
      expect(cancelled, isTrue);
    });
  });

  test('300 ms fallback skips cooling sources while active sources run', () {
    fakeAsync((clock) {
      final plan = ExitLookupPlan();
      for (final index in [0, 2, 4, 5]) {
        plan.failed(index, rateLimited: true);
      }
      final scopedApi = Request(lookupPlan: plan)
        ..dio.httpClientAdapter = adapter;
      addTearDown(() => scopedApi.dio.close(force: true));

      Result<IpInfo?>? outcome;
      unawaited(scopedApi.checkIp().then((value) => outcome = value));
      clock.elapse(const Duration(milliseconds: 500));
      expect(adapter.hosts, ['ident.me', 'api.myip.com']);
      expect(adapter.calls, hasLength(2));

      adapter.reply(
        0,
        body:
            '{"ip":"192.0.2.11","cc":"US","city":"Seattle","aso":"Example","tz":"America/Los_Angeles"}',
      );
      clock.elapse(Duration.zero);
      expect(outcome?.data?.ip, '192.0.2.11');
      expect(adapter.calls, hasLength(2));
      expect(events, [DiagnosticEvent.ipWinner4, DiagnosticEvent.ipSuccess]);
    });
  });

  test(
    'cooling sources are dispatched as last-resort fallback when all active fail',
    () {
      fakeAsync((clock) {
        final plan = ExitLookupPlan();
        for (final index in [0, 2, 4, 5]) {
          plan.failed(index, rateLimited: true);
        }
        final scopedApi = Request(lookupPlan: plan)
          ..dio.httpClientAdapter = adapter;
        addTearDown(() => scopedApi.dio.close(force: true));

        Result<IpInfo?>? outcome;
        unawaited(scopedApi.checkIp().then((value) => outcome = value));
        clock.elapse(const Duration(milliseconds: 350));
        expect(adapter.hosts, ['ident.me', 'api.myip.com']);

        // First active source fails: second active source is still in flight.
        adapter.reply(0, valid: false);
        clock.elapse(Duration.zero);
        expect(adapter.calls, hasLength(2));

        // Second active source fails: cooling sources now run as last resort.
        adapter.reply(1, valid: false);
        clock.elapse(Duration.zero);
        expect(adapter.calls, hasLength(6));
        expect(
          adapter.hosts.skip(2),
          ['ipinfo.io', 'ipwho.is', 'ipapi.co', 'api.ip.sb'],
        );

        // One cooling source recovers and clears its cooldown.
        adapter.reply(
          2,
          body:
              '{"ip":"192.0.2.11","country":"US","city":"Dallas","org":"AS64500 Example","timezone":"America/Chicago"}',
        );
        clock.elapse(Duration.zero);
        expect(outcome?.data?.ip, '192.0.2.11');
        expect(plan.isCooling(5), isFalse);
        expect(events.last, DiagnosticEvent.ipPartial);
      });
    },
  );

  test(
    'total outage with cooling fallback finishes cleanly without hanging',
    () {
      fakeAsync((clock) {
        final plan = ExitLookupPlan();
        for (final index in [0, 2, 4, 5]) {
          plan.failed(index, rateLimited: true);
        }
        final scopedApi = Request(lookupPlan: plan)
          ..dio.httpClientAdapter = adapter;
        addTearDown(() => scopedApi.dio.close(force: true));

        Result<IpInfo?>? outcome;
        unawaited(scopedApi.checkIp().then((value) => outcome = value));
        clock.elapse(const Duration(milliseconds: 350));
        expect(adapter.calls, hasLength(2));

        adapter.reply(0, valid: false);
        adapter.reply(1, valid: false);
        clock.elapse(Duration.zero);
        expect(adapter.calls, hasLength(6));

        for (var i = 2; i < 6; i++) {
          adapter.reply(i, valid: false);
        }
        clock.elapse(Duration.zero);
        expect(outcome?.isSuccess, isTrue);
        expect(outcome?.data, isNull);
        expect(events.last, DiagnosticEvent.ipFailed);
      });
    },
  );

  _lookupTest('fast reply cancels the second wave and preserves organization', () async {
    final pending = api.checkIp();
    await adapter.waitForCalls(2);
    expect(adapter.hosts, ['ident.me', 'ipinfo.io']);
    adapter.reply(1, body: '{"ip":"192.0.2.11","country":"US","org":"Example"}');
    expect((await pending).data!.organization, 'Example');
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(adapter.calls, hasLength(2));
    expect(events, [DiagnosticEvent.ipWinner6, DiagnosticEvent.ipSuccess]);
  });

  _lookupTest('metadata throttling changes priority without changing a successful lookup', () async {
    final pending = api.checkIp();
    await adapter.waitForCalls(2);
    adapter.reply(0);
    await flush();
    adapter.calls[1].complete(ResponseBody.fromString('', 429));
    expect((await pending).data!.ip, '192.0.2.11');
    expect(events, [DiagnosticEvent.ipWinner4, DiagnosticEvent.ipSuccess]);
    final token = CancelToken();
    final next = api.checkIp(cancelToken: token);
    await adapter.waitForCalls(4);
    expect(adapter.hosts.skip(2), ['ident.me', 'ipwho.is']);
    token.cancel();
    await next;
  });

  _lookupTest('late throttling after cancellation does not demote live endpoints', () async {
    final token = CancelToken();
    final pending = api.checkIp(cancelToken: token);
    await adapter.waitForCalls(2);
    token.cancel();
    await pending;
    adapter.calls[1].complete(ResponseBody.fromString('', 429));
    await flush();
    final stop = CancelToken();
    final next = api.checkIp(cancelToken: stop);
    await adapter.waitForCalls(4);
    expect(adapter.hosts.skip(2), ['ident.me', 'ipinfo.io']);
    stop.cancel();
    await next;
  });

  _lookupTest('rate limit advances fallback and demotes only that endpoint', () async {
    final pending = api.checkIp();
    await adapter.waitForCalls(2);
    adapter.calls[0].complete(ResponseBody.fromString('', 429));
    await adapter.waitForCalls(3);
    adapter.reply(1, body: '{"ip":"192.0.2.11","country":"US","org":"Example"}');
    await pending;
    expect(events, contains(DiagnosticEvent.ipSourceRateLimit));
    final token = CancelToken();
    final next = api.checkIp(cancelToken: token);
    await adapter.waitForCalls(5);
    expect(adapter.hosts.skip(3), ['api.myip.com', 'ipinfo.io']);
    token.cancel();
    await next;
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(adapter.calls, hasLength(5));
  });

  test('cancellation before dispatch sends no requests', () async {
    final token = CancelToken()..cancel();
    expect((await api.checkIp(cancelToken: token)).isError, isTrue);
    expect(adapter.calls, isEmpty);
    expect(events, [DiagnosticEvent.ipCancelled]);
  });

  test(
    'caller cancellation ends the round and ignores late failures',
    () async {
      final token = CancelToken();
      final pending = api.checkIp(cancelToken: token);
      await adapter.waitForCalls(6);
      token.cancel();
      for (var index = 0; index < 6; index++) {
        adapter.reply(index, valid: false);
      }
      expect((await pending).isError, isTrue);
      await flush();
      expect(events, [DiagnosticEvent.ipCancelled]);
    },
  );

  for (final timeout in [false, true]) {
    test('all sources fail once, timeout=$timeout', () async {
      final pending = api.checkIp();
      await adapter.waitForCalls(6);
      for (var index = 0; index < 6; index++) {
        if (timeout) {
          adapter.calls[index].completeError(
            DioException(
              requestOptions: RequestOptions(path: '/private'),
              type: DioExceptionType.receiveTimeout,
            ),
          );
        } else {
          adapter.reply(index, valid: false);
        }
      }
      final result = await pending;
      expect(result.data, isNull);
      expect(result.isSuccess, isTrue); // Existing empty-result contract.
      expect(events, hasLength(13));
      expect(
        events.last,
        timeout ? DiagnosticEvent.ipTimeout : DiagnosticEvent.ipFailed,
      );
    });
  }
}
