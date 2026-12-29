import 'dart:async';

import 'package:fl_clash/common/network_diagnostics_capture.dart';
import 'package:fl_clash/common/network_diagnostics_country.dart';
import 'package:fl_clash/common/network_diagnostics_http.dart';
import 'package:fl_clash/common/network_diagnostics_match.dart';
import 'package:fl_clash/common/network_diagnostics_models.dart';
import 'package:fl_clash/common/network_diagnostics_parsers.dart';
import 'package:fl_clash/common/network_diagnostics_revision.dart';
import 'package:fl_clash/common/network_diagnostics_session.dart';
import 'package:fl_clash/common/network_diagnostics_store.dart';
import 'package:fl_clash/common/proxy_group_selection.dart';
import 'package:fl_clash/core/event.dart';
import 'package:fl_clash/core/event_lease.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

TrackerInfo _tracker({
  required String host,
  List<String> chains = const ['DIRECT'],
  DateTime? start,
}) {
  return TrackerInfo(
    id: 't-$host',
    start: start ?? DateTime.now(),
    metadata: Metadata(host: host),
    chains: chains,
    rule: 'DOMAIN',
    rulePayload: host,
  );
}

class _FakeCapture extends CoreRouteCapture {
  _FakeCapture([this.preset]);
  final TrackerInfo? preset;
  TrackerInfo? _live;

  @override
  TrackerInfo? get hit => _live;

  @override
  void start({
    required NetworkDiagnosticTarget target,
    required DateTime armedAt,
  }) {
    _live = preset != null && trackerMatchesTarget(preset!, target)
        ? preset
        : null;
  }

  @override
  void stop() {}
}

DiagnosticsHttpGet _scriptedHttp(
  List<Uri> uris, {
  int evidenceStatus = 200,
  String youtubeIp = '8.8.8.8',
  String chatgptBody = 'ip=1.1.1.1\nloc=SG\ncolo=SIN\n',
}) {
  return ({
    required Uri uri,
    required Duration timeout,
    int? mixedPort,
    Map<String, String> headers = const {},
    bool readBody = false,
    DiagnosticsOnHeaders? onHeaders,
  }) async {
    uris.add(uri);
    final s = uri.toString();
    late DiagnosticsHttpResponse res;
    if (s.contains('github.com/favicon.ico')) {
      expect(headers['range'] ?? headers['Range'], 'bytes=0-0');
      res = const DiagnosticsHttpResponse(
        headerMs: 42,
        statusCode: 200,
        method: 'GET',
      );
    } else if (s.contains('youtube.com/generate_204')) {
      res = const DiagnosticsHttpResponse(
        headerMs: 74,
        statusCode: 204,
        method: 'GET',
      );
    } else if (s.contains('cdn-cgi/trace')) {
      res = DiagnosticsHttpResponse(
        headerMs: 96,
        statusCode: evidenceStatus,
        body: chatgptBody,
        method: 'GET',
      );
    } else if (s.contains('report_mapping')) {
      res = DiagnosticsHttpResponse(
        headerMs: 10,
        statusCode: evidenceStatus,
        body: '$youtubeIp => google AS15169',
        method: 'GET',
      );
    } else if (uri.host == 'ipapi.co') {
      expect(uri.scheme, 'https');
      expect(s.contains(youtubeIp), isTrue);
      res = const DiagnosticsHttpResponse(
        headerMs: 5,
        statusCode: 200,
        body: '{"country_code":"US","ip":"8.8.8.8"}',
        method: 'GET',
      );
    } else {
      res = const DiagnosticsHttpResponse(
        headerMs: 5,
        statusCode: 200,
        body: '{}',
        method: 'GET',
      );
    }
    await onHeaders?.call(
      DiagnosticsHttpResponse(
        headerMs: res.headerMs,
        statusCode: res.statusCode,
        method: res.method,
      ),
    );
    return res;
  };
}

void main() {
  setUp(() {
    NetworkDiagnosticsRevision.resetForTest();
    CoreEventTypeLease.resetForTest();
  });

  group('parsers', () {
    test('ChatGPT trace parser reads ip loc colo', () {
      final trace = parseCloudflareTrace(
        'fl=123\n'
        'ip=203.0.113.9\n'
        'loc=JP\n'
        'colo=NRT\n',
      );
      expect(trace.ip, '203.0.113.9');
      expect(trace.loc, 'JP');
      expect(trace.colo, 'NRT');
    });

    test('malformed or missing trace fields stay unknown', () {
      expect(parseCloudflareTrace('').loc, isNull);
      expect(parseCloudflareTrace('ip=\nloc=\n').loc, isNull);
      expect(parseCloudflareTrace('ip=1.1.1.1\ncolo=SIN').loc, isNull);
      expect(parseCloudflareTrace('loc=JAPAN').loc, isNull);
    });

    test('Google report_mapping parser takes left-side public IP', () {
      final parsed = parseGoogleReportMapping(
        '203.0.113.10 => 74.125.0.0/16',
      );
      expect(parsed.ip, '203.0.113.10');
    });

    test('malformed Google mapping yields no IP', () {
      expect(parseGoogleReportMapping('').ip, isNull);
      expect(parseGoogleReportMapping('no arrow here').ip, isNull);
      expect(parseGoogleReportMapping('=> 1.2.3.4').ip, isNull);
      expect(parseGoogleReportMapping('dead => 1.2.3.4').ip, isNull);
    });

    test('Google report_mapping parser accepts IPv6 with or without brackets', () {
      expect(
        parseGoogleReportMapping('2a00:1450:4001:828::200e => tzfraa-cd').ip,
        '2a00:1450:4001:828::200e',
      );
      expect(
        parseGoogleReportMapping('[2606:4700:4700::1111] => google').ip,
        '2606:4700:4700::1111',
      );
    });
  });

  group('explicit IP GeoIP', () {
    test('looks up the explicit IP and first valid country wins', () async {
      final hits = <Uri>[];
      final geo = ExplicitIpGeoLookup(
        httpGet: ({
          required Uri uri,
          required Duration timeout,
          int? mixedPort,
          Map<String, String> headers = const {},
          bool readBody = false,
          DiagnosticsOnHeaders? onHeaders,
        }) async {
          hits.add(uri);
          if (uri.host == 'ipapi.co') {
            expect(uri.scheme, 'https');
            return const DiagnosticsHttpResponse(
              headerMs: 3,
              statusCode: 200,
              body: '{"country_code":"HK"}',
            );
          }
          fail('must not continue after first valid country');
        },
      );
      final info = await geo.lookupCountryForIp(
        '9.9.9.9',
        generation: 1,
        currentGeneration: () => 1,
      );
      expect(info?.countryCode, 'HK');
      expect(hits.single.toString(), contains('9.9.9.9'));
    });

    test(
      'does not trust a redirect body and falls back only to HTTPS',
      () async {
        final hits = <Uri>[];
        final geo = ExplicitIpGeoLookup(
          httpGet:
              ({
                required Uri uri,
                required Duration timeout,
                int? mixedPort,
                Map<String, String> headers = const {},
                bool readBody = false,
                DiagnosticsOnHeaders? onHeaders,
              }) async {
                hits.add(uri);
                return uri.host == 'ipapi.co'
                    ? const DiagnosticsHttpResponse(
                        headerMs: 2,
                        statusCode: 302,
                        body: '{"country_code":"CN"}',
                      )
                    : const DiagnosticsHttpResponse(
                        headerMs: 3,
                        statusCode: 200,
                        body: '{"country":"JP"}',
                      );
              },
        );
        final info = await geo.lookupCountryForIp(
          '9.9.9.9',
          generation: 1,
          currentGeneration: () => 1,
        );
        expect(info?.countryCode, 'JP');
        expect(hits.map((url) => url.toString()), [
          'https://ipapi.co/9.9.9.9/json',
          'https://ipinfo.io/9.9.9.9/json',
        ]);
      },
    );

    test('cancels when generation becomes stale', () async {
      final geo = ExplicitIpGeoLookup(
        httpGet: ({
          required Uri uri,
          required Duration timeout,
          int? mixedPort,
          Map<String, String> headers = const {},
          bool readBody = false,
          DiagnosticsOnHeaders? onHeaders,
        }) async {
          fail('stale generation must not HTTP');
        },
      );
      final info = await geo.lookupCountryForIp(
        '1.1.1.1',
        generation: 10,
        currentGeneration: () => 11,
      );
      expect(info, isNull);
    });

    test(
      'survives core lookup error/tag and falls back past 429 rate limits',
      () async {
        final hits = <String>[];
        final geo = ExplicitIpGeoLookup(
          httpGet: ({
            required Uri uri,
            required Duration timeout,
            int? mixedPort,
            Map<String, String> headers = const {},
            bool readBody = false,
            DiagnosticsOnHeaders? onHeaders,
          }) async {
            hits.add(uri.host);
            if (uri.host == 'ipapi.co' || uri.host == 'ipinfo.io') {
              return const DiagnosticsHttpResponse(
                headerMs: 5,
                statusCode: 429,
                body: '{"error":true}',
              );
            }
            if (uri.host == 'ipwho.is') {
              return const DiagnosticsHttpResponse(
                headerMs: 5,
                statusCode: 200,
                body: '{"success":false,"message":"limit"}',
              );
            }
            if (uri.host == 'api.ip.sb') {
              return const DiagnosticsHttpResponse(
                headerMs: 5,
                statusCode: 200,
                body: '{"country_code":"tw"}',
              );
            }
            return null;
          },
        );
        final info = await geo.lookupCountryForIp(
          '34.80.1.1',
          generation: 1,
          currentGeneration: () => 1,
          coreLookup: (_) async => throw StateError('ipc error'),
        );
        expect(info?.countryCode, 'TW');
        expect(hits, ['ipapi.co', 'ipinfo.io', 'ipwho.is', 'api.ip.sb']);
      },
    );
  });

  group('store / generation', () {
    test('refresh preserves previous visible result', () {
      final store = NetworkDiagnosticsStore();
      store.commitLatency(
        target: 'GitHub',
        generation: 0,
        latencyMs: 92,
        measuredAt: DateTime.now(),
      );
      store.commitRoute(
        target: 'GitHub',
        generation: 0,
        countryCode: 'JP',
        countrySource: NetworkDiagnosticCountrySource.coreChainHeuristic,
        countryConfidence: NetworkDiagnosticConfidence.medium,
        measuredAt: DateTime.now(),
      );
      store.beginRefresh(routeChange: false);
      expect(store.states['GitHub']!.latencyMs, 92);
      expect(store.states['GitHub']!.countryCode, 'JP');
      expect(store.states['GitHub']!.refreshing, isTrue);
    });

    test('stale generation result is discarded', () {
      final store = NetworkDiagnosticsStore();
      store.beginRefresh(routeChange: true);
      expect(store.generation, 1);
      store.beginRefresh(routeChange: true);
      expect(store.generation, 2);
      expect(
        store.commitLatency(
          target: 'GitHub',
          generation: 2,
          latencyMs: 11,
          measuredAt: DateTime.now(),
        ),
        isTrue,
      );
      expect(
        store.commitLatency(
          target: 'GitHub',
          generation: 1,
          latencyMs: 10,
          measuredAt: DateTime.now(),
        ),
        isFalse,
      );
      expect(store.states['GitHub']!.latencyMs, 11);
      expect(store.discarded, 1);
    });

    test('latency can commit before route', () {
      final store = NetworkDiagnosticsStore();
      final gen = store.beginRefresh(routeChange: false);
      expect(
        store.commitLatency(
          target: 'YouTube',
          generation: gen,
          latencyMs: 74,
          measuredAt: DateTime.now(),
        ),
        isTrue,
      );
      expect(store.states['YouTube']!.latencyMs, 74);
      expect(store.states['YouTube']!.countryCode, isNull);
      store.commitRoute(
        target: 'YouTube',
        generation: gen,
        countryCode: 'JP',
        countrySource: NetworkDiagnosticCountrySource.googleReportMapping,
        countryConfidence: NetworkDiagnosticConfidence.medium,
        measuredAt: DateTime.now(),
      );
      expect(store.states['YouTube']!.countryCode, 'JP');
    });
  });

  group('session probes', () {
    test('GitHub uses GET favicon only, YouTube uses generate_204 GET, no HEAD', () async {
      final uris = <Uri>[];
      final session = NetworkDiagnosticsSession(
        httpGet: _scriptedHttp(uris),
        capture: () => _FakeCapture(),
      );
      await session.refresh(
        mixedPort: null,
        routeChange: false,
        reason: 'test',
      );
      expect(uris.any((u) => u.toString().contains('github.com/favicon.ico')), isTrue);
      expect(
        uris.any((u) => u.toString().contains('youtube.com/generate_204')),
        isTrue,
      );
      expect(uris.any((u) => u.toString().contains('cdn-cgi/trace')), isTrue);
      expect(uris.any((u) => u.path.toUpperCase().contains('HEAD')), isFalse);
      expect(session.store.states['GitHub']!.latencyMs, 42);
      expect(session.store.states['YouTube']!.latencyMs, 74);
      expect(session.store.states['ChatGPT']!.latencyMs, 96);
    });

    for (final status in [302, 403]) {
      test('HTTP $status keeps latency but cannot supply region or mapping', () async {
        final uris = <Uri>[];
        var lookups = 0;
        final session = NetworkDiagnosticsSession(
          httpGet: _scriptedHttp(uris, evidenceStatus: status),
          capture: () => _FakeCapture(),
          coreCountryLookup: (_) async {
            lookups++;
            return null;
          },
        );
        await session.refresh(
          mixedPort: null,
          routeChange: false,
          reason: 'invalid_evidence',
        );
        expect(session.store.states['ChatGPT']!.latencyMs, 96);
        expect(session.store.states['YouTube']!.latencyMs, 74);
        for (final target in ['ChatGPT', 'YouTube']) {
          final state = session.store.states[target]!;
          expect(state.countryCode, isNull);
          expect(state.egressIp, isNull);
          expect(state.countrySource, NetworkDiagnosticCountrySource.unknown);
        }
        expect(uris.any((uri) => uri.path.contains('report_mapping')), isTrue);
        expect(lookups, 0);
        expect(uris.where((uri) => uri.path.contains('8.8.8.8')), isEmpty);
      });
    }

    test('Core OFF does not reuse a global country as target country', () async {
      final session = NetworkDiagnosticsSession(
        httpGet: _scriptedHttp([]),
        capture: () => _FakeCapture(),
      );
      await session.refresh(
        mixedPort: null,
        routeChange: false,
        reason: 'core_off',
      );
      expect(session.store.states['GitHub']!.countryCode, isNull);
      expect(
        session.store.states['GitHub']!.countrySource,
        NetworkDiagnosticCountrySource.unknown,
      );
      expect(session.store.states['ChatGPT']!.countryCode, 'SG');
      expect(
        session.store.states['ChatGPT']!.countrySource,
        NetworkDiagnosticCountrySource.chatgptTrace,
      );
      expect(session.store.states['YouTube']!.countryCode, 'US');
      expect(
        session.store.states['YouTube']!.countrySource,
        NetworkDiagnosticCountrySource.googleReportMapping,
      );
    });

    test('successful latency is visible before delayed live snapshot', () async {
      final snapshotGate = Completer<void>();
      final session = NetworkDiagnosticsSession(
        httpGet: _scriptedHttp([]),
        capture: () => _FakeCapture(),
        listConnections: () async {
          await snapshotGate.future;
          return [_tracker(host: 'github.com', chains: ['🇯🇵 JP-01'])];
        },
      );
      final done = session.refresh(
        mixedPort: 7890,
        routeChange: false,
        reason: 'order',
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(session.store.states['GitHub']!.latencyMs, 42);
      expect(session.store.states['GitHub']!.countryCode, isNull);
      snapshotGate.complete();
      await done;
      expect(session.store.states['GitHub']!.latencyMs, 42);
      expect(session.store.states['GitHub']!.countryCode, 'JP');
    });

    test('event miss uses at most one getConnections snapshot per target', () async {
      var calls = 0;
      final session = NetworkDiagnosticsSession(
        httpGet: _scriptedHttp([]),
        capture: () => _FakeCapture(),
        listConnections: () async {
          calls += 1;
          return [_tracker(host: 'github.com', chains: ['🇭🇰 HK-1'])];
        },
      );
      await session.refresh(
        mixedPort: 7890,
        routeChange: false,
        reason: 'fallback',
      );
      expect(session.getConnectionsCalls, lessThanOrEqualTo(3));
      expect(session.getConnectionsCalls, calls);
      expect(session.snapshotFallbacks, session.getConnectionsCalls);
      expect(calls, isNonZero);
      expect(calls, lessThan(18));
    });

    test('YouTube disagreement keeps Google country and Mihomo routeName', () async {
      final session = NetworkDiagnosticsSession(
        httpGet: _scriptedHttp([]),
        capture: () => _FakeCapture(
          _tracker(
            host: 'www.youtube.com',
            chains: ['🇯🇵 JP-Node', 'YouTube'],
          ),
        ),
        coreCountryLookup: (ip) async => 'US',
      );
      await session.refresh(
        mixedPort: 7890,
        routeChange: false,
        reason: 'yt',
      );
      final yt = session.store.states['YouTube']!;
      expect(yt.countryCode, 'US');
      expect(yt.routeName, '🇯🇵 JP-Node');
      expect(yt.countryConfidence, NetworkDiagnosticConfidence.medium);
      expect(
        yt.countrySource,
        NetworkDiagnosticCountrySource.googleReportMapping,
      );
    });

    test(
      'YouTube falls back to core chain heuristic when mapping fails over proxy',
      () async {
        final session = NetworkDiagnosticsSession(
          httpGet: _scriptedHttp([], evidenceStatus: 503),
          capture: () => _FakeCapture(
            _tracker(
              host: 'www.youtube.com',
              chains: ['🇯🇵 JP-Node', 'YouTube'],
            ),
          ),
        );
        await session.refresh(
          mixedPort: 7890,
          routeChange: false,
          reason: 'yt_fallback',
        );
        final yt = session.store.states['YouTube']!;
        expect(yt.latencyMs, 74);
        expect(yt.countryCode, 'JP');
        expect(yt.routeName, '🇯🇵 JP-Node');
        expect(
          yt.countrySource,
          NetworkDiagnosticCountrySource.coreChainHeuristic,
        );
        expect(yt.countryConfidence, NetworkDiagnosticConfidence.low);
      },
    );

    test(
      'YouTube does not fabricate heuristic flag when probe timed out or direct',
      () async {
        final session = NetworkDiagnosticsSession(
          httpGet: ({
            required Uri uri,
            required Duration timeout,
            int? mixedPort,
            Map<String, String> headers = const {},
            bool readBody = false,
            DiagnosticsOnHeaders? onHeaders,
          }) async {
            if (uri.toString().contains('youtube.com/generate_204') ||
                uri.toString().contains('report_mapping')) {
              return null;
            }
            return _scriptedHttp([])(
              uri: uri,
              timeout: timeout,
              mixedPort: mixedPort,
              headers: headers,
              readBody: readBody,
              onHeaders: onHeaders,
            );
          },
          capture: () => _FakeCapture(
            _tracker(
              host: 'www.youtube.com',
              chains: ['🇯🇵 JP-Node', 'YouTube'],
            ),
          ),
        );
        await session.refresh(
          mixedPort: 7890,
          routeChange: false,
          reason: 'yt_timeout',
        );
        final yt = session.store.states['YouTube']!;
        expect(yt.latencyMs, isNull);
        expect(yt.countryCode, isNull);
        expect(yt.countrySource, NetworkDiagnosticCountrySource.unknown);
      },
    );

    test('live snapshot runs after headers and before HTTP release', () async {
      final order = <String>[];
      final session = NetworkDiagnosticsSession(
        httpGet: ({
          required Uri uri,
          required Duration timeout,
          int? mixedPort,
          Map<String, String> headers = const {},
          bool readBody = false,
          DiagnosticsOnHeaders? onHeaders,
        }) async {
          if (!uri.toString().contains('github.com/favicon.ico')) {
            final other = _scriptedHttp([]);
            return other(
              uri: uri,
              timeout: timeout,
              mixedPort: mixedPort,
              headers: headers,
              readBody: readBody,
              onHeaders: onHeaders,
            );
          }
          order.add('headers');
          await onHeaders?.call(
            const DiagnosticsHttpResponse(
              headerMs: 42,
              statusCode: 200,
              method: 'GET',
            ),
          );
          order.add('released');
          return const DiagnosticsHttpResponse(
            headerMs: 42,
            statusCode: 200,
            method: 'GET',
          );
        },
        capture: () => _FakeCapture(),
        listConnections: () async {
          expect(order.contains('released'), isFalse);
          order.add('snapshot');
          return [_tracker(host: 'github.com', chains: ['🇭🇰 HK-1'])];
        },
      );
      await session.refresh(
        mixedPort: 7890,
        routeChange: false,
        reason: 'live',
      );
      expect(order.first, 'headers');
      expect(order.last, 'released');
      expect(order.contains('snapshot'), isTrue);
      expect(order.indexOf('snapshot'), lessThan(order.indexOf('released')));
      expect(order.where((step) => step == 'snapshot').length, 3);
      expect(session.store.states['GitHub']!.latencyMs, 42);
      expect(session.store.states['GitHub']!.countryCode, 'HK');
      expect(session.getConnectionsCalls, lessThanOrEqualTo(3));
    });

    test('event hit skips getConnections snapshot for that target', () async {
      var snapshots = 0;
      final session = NetworkDiagnosticsSession(
        httpGet: _scriptedHttp([]),
        capture: () => _FakeCapture(
          _tracker(host: 'github.com', chains: ['🇯🇵 JP-01']),
        ),
        listConnections: () async {
          snapshots += 1;
          return [];
        },
      );
      await session.refresh(
        mixedPort: 7890,
        routeChange: false,
        reason: 'event',
      );
      expect(session.store.states['GitHub']!.countryCode, 'JP');
      expect(session.getConnectionsCalls, snapshots);
      expect(session.getConnectionsCalls, 2);
    });

    test('api.github.com live snapshot is not used as GitHub probe', () async {
      final session = NetworkDiagnosticsSession(
        httpGet: _scriptedHttp([]),
        capture: () => _FakeCapture(),
        listConnections: () async => [
          _tracker(host: 'api.github.com', chains: ['🇭🇰 HK-1']),
        ],
      );
      await session.refresh(
        mixedPort: 7890,
        routeChange: false,
        reason: 'api',
      );
      expect(session.store.states['GitHub']!.countryCode, isNull);
      expect(
        session.store.states['GitHub']!.countrySource,
        NetworkDiagnosticCountrySource.unknown,
      );
    });
  });

  group('core tracker match / events', () {
    test('exact github.com tracker matches; api.github.com does not', () {
      final github = _tracker(host: 'github.com');
      final api = _tracker(host: 'api.github.com');
      final raw = _tracker(host: 'raw.githubusercontent.com');
      final other = _tracker(host: 'example.com');
      expect(trackerMatchesTarget(github, NetworkDiagnosticTarget.github), isTrue);
      expect(trackerMatchesTarget(api, NetworkDiagnosticTarget.github), isFalse);
      expect(trackerMatchesTarget(raw, NetworkDiagnosticTarget.github), isFalse);
      expect(trackerMatchesTarget(other, NetworkDiagnosticTarget.github), isFalse);
      expect(
        trackerMatchesTarget(
          _tracker(host: 'github.com:443'),
          NetworkDiagnosticTarget.github,
        ),
        isTrue,
      );
    });

    test('request-event hit path completes capture', () async {
      final cap = CoreRouteCapture();
      final armed = cap.arm(
        target: NetworkDiagnosticTarget.github,
        armedAt: DateTime.now(),
        wait: const Duration(seconds: 1),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      coreEventManager.sendEvent(
        CoreEvent(
          type: CoreEventType.request,
          data: {
            'id': 'evt-1',
            'start': DateTime.now().toIso8601String(),
            'metadata': {'host': 'github.com'},
            'chains': ['🇯🇵 JP-01'],
            'rule': 'DOMAIN',
            'rulePayload': 'github.com',
          },
        ),
      );
      final hit = await armed;
      expect(hit, isNotNull);
      expect(hit!.metadata.host, 'github.com');
      expect(cap.eventHits, 1);
    });

    test('event miss plus bounded fallback picks recent matching snapshot', () {
      final armedAt = DateTime.now();
      final picked = pickFallbackConnection(
        connections: [
          _tracker(
            host: 'github.com',
            start: armedAt.subtract(const Duration(minutes: 5)),
          ),
          _tracker(host: 'api.github.com', start: armedAt),
          _tracker(host: 'github.com', start: armedAt),
        ],
        target: NetworkDiagnosticTarget.github,
        armedAt: armedAt,
      );
      expect(picked?.metadata.host, 'github.com');
      expect(
        picked?.start.isBefore(armedAt.subtract(const Duration(seconds: 2))),
        isFalse,
      );
    });

    test('historical github.com connection is ignored when older than arm', () {
      final armedAt = DateTime.now();
      final picked = pickFallbackConnection(
        connections: [
          _tracker(
            host: 'github.com',
            start: armedAt.subtract(const Duration(minutes: 5)),
          ),
        ],
        target: NetworkDiagnosticTarget.github,
        armedAt: armedAt,
      );
      expect(picked, isNull);
    });
  });

  group('revision / 4C gate', () {
    test('route revision bump is what diagnostics listen to', () {
      expect(NetworkDiagnosticsRevision.value, 0);
      NetworkDiagnosticsRevision.bump(reason: 'selection_success');
      expect(NetworkDiagnosticsRevision.value, 1);
    });

    test('failed selection result is not treated as success', () {
      expect(isCoreSelectionSuccess(''), isTrue);
      expect(isCoreSelectionSuccess('unable to find proxy xxx'), isFalse);
    });
  });

  test('chain heuristic is medium-confidence name parsing, not ground truth', () {
    final parsed = chainHeuristic(['SELECT', '🇯🇵 Tokyo-01']);
    expect(parsed.country, 'JP');
    expect(parsed.routeName, '🇯🇵 Tokyo-01');
    expect(extractCountryFromProxyName('DIRECT'), isNull);
  });
}
