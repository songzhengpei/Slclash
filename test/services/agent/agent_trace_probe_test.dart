import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/network_diagnostics_http.dart';
import 'package:fl_clash/core/event.dart';
import 'package:fl_clash/core/event_lease.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/services/agent/agent_trace_probe.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final target = Uri.parse('https://example.org/check');
  final fakeIp = InternetAddress('198.18.0.23');
  final publicIp = InternetAddress('1.1.1.1');
  late List<InternetAddress> answers;
  final lookups = <String>[];
  final requests = <(Uri, int?, InternetAddress?)>[];
  var snapshots = 0;
  var responseOpen = false;

  TrackerInfo tracker() => TrackerInfo(
    id: 'probe',
    start: DateTime.now(),
    metadata: Metadata(
      host: target.host,
      destinationPort: '443',
      destinationIP: publicIp.address,
    ),
    chains: const ['node', 'group'],
    rule: 'RuleSet',
    rulePayload: 'example',
  );

  setUp(() {
    answers = [fakeIp];
    lookups.clear();
    requests.clear();
    snapshots = 0;
  });

  tearDown(() {
    expect(CoreEventTypeLease.hasOwner(CoreEventType.request), isFalse);
  });

  Future<Map<String, dynamic>> probe({
    required bool running,
    int? port,
    Uri? uri,
    Future<List<TrackerInfo>> Function()? connections,
    bool sendEvent = false,
  }) => probeTraceTarget(
    uri ?? target,
    readFence: () async => SettingsFence(
      sessionId: 1,
      state: running ? 'RUNNING' : 'STOPPED',
      epoch: 'epoch',
      configRevision: 'revision',
      vpn: port == null ? null : {'port': port},
    ),
    lookup: (host) async {
      lookups.add(host);
      return answers;
    },
    listConnections: () async {
      snapshots++;
      if (!responseOpen) throw StateError('connection already closed');
      return connections == null ? [] : await connections();
    },
    httpGet:
        ({
          required uri,
          required timeout,
          mixedPort,
          pinnedAddress,
          onHeaders,
        }) async {
          requests.add((uri, mixedPort, pinnedAddress));
          if (sendEvent) {
            final event = tracker();
            coreEventManager.sendEvent(
              CoreEvent(
                type: CoreEventType.request,
                data: {...event.toJson(), 'metadata': event.metadata.toJson()},
              ),
            );
            await Future<void>.delayed(Duration.zero);
          }
          const response = DiagnosticsHttpResponse(
            headerMs: 7,
            statusCode: 204,
          );
          responseOpen = true;
          await onHeaders?.call(response);
          responseOpen = false;
          return response;
        },
  );

  test('headers match the newest live route without request events', () async {
    final result = await probe(
      running: true,
      port: 7892,
      connections: () async {
        final hit = tracker();
        return [
          hit.copyWith(
            start: hit.start.subtract(const Duration(milliseconds: 500)),
            rule: 'older',
          ),
          hit.copyWith(
            metadata: hit.metadata.copyWith(
              host: '',
              remoteDestination: 'EXAMPLE.ORG:443',
            ),
          ),
          hit.copyWith(
            start: hit.start.add(const Duration(milliseconds: 1)),
            metadata: hit.metadata.copyWith(host: 'api.example.org'),
            rule: 'wrong host',
          ),
          hit.copyWith(
            start: hit.start.add(const Duration(milliseconds: 2)),
            metadata: hit.metadata.copyWith(destinationPort: '80'),
            rule: 'wrong port',
          ),
        ];
      },
    );
    expect(snapshots, 1);
    expect(result, {
      'viaProxy': true,
      'statusCode': 204,
      'headerMs': 7,
      'rule': 'RuleSet',
      'rulePayload': 'example',
      'chains': ['node', 'group'],
      'destinationIP': publicIp.address,
    });
  });

  test('a matching event skips the live snapshot', () async {
    final result = await probe(running: true, port: 7892, sendEvent: true);
    expect(result['rule'], 'RuleSet');
    expect(snapshots, 0);
  });

  test(
    'stale, failed and stalled snapshots preserve the HTTP response',
    () async {
      for (final connections in <Future<List<TrackerInfo>> Function()>[
        () async => [tracker().copyWith(start: DateTime(2000))],
        () async => throw StateError('unavailable'),
        () => Completer<List<TrackerInfo>>().future,
      ]) {
        final result = await probe(
          running: true,
          port: 7892,
          connections: connections,
        );
        expect(result['statusCode'], 204);
        expect(result['routeError'], isNotEmpty);
        expect(result, isNot(contains('chains')));
      }
      expect(snapshots, 3);
    },
  );

  test(
    'confirmed mixed port skips local Fake-IP DNS and forwards the unpinned hostname',
    () async {
      expect(publicTraceHost(target.host), isTrue);
      expect(publicTraceAddress(fakeIp), isFalse);
      final result = await probe(running: true, port: 7892);
      expect(lookups, isEmpty);
      expect(requests, [(target, 7892, null)]);
      expect(result['viaProxy'], isTrue);
      expect(result['statusCode'], 204);
    },
  );

  test(
    'running without a confirmed port never falls back to direct DNS',
    () async {
      final result = await probe(running: true);
      expect(result['error'], 'Unconfirmed VPN mixed port');
      expect(lookups, isEmpty);
      expect(requests, isEmpty);
    },
  );

  test(
    'direct probes reject empty, Fake-IP, private and mixed DNS answers',
    () async {
      for (final records in <List<InternetAddress>>[
        [],
        [fakeIp],
        [InternetAddress('192.168.1.1')],
        [publicIp, InternetAddress.loopbackIPv6],
      ]) {
        answers = records;
        final result = await probe(running: false);
        expect(result['viaProxy'], isFalse);
        expect(result['error'], 'Non-public DNS answer');
      }
      expect(lookups, List.filled(4, target.host));
      expect(requests, isEmpty);
    },
  );

  test(
    'direct probes pin the first verified address and never resolve literals',
    () async {
      answers = [publicIp, InternetAddress('8.8.8.8')];
      final result = await probe(running: false);
      expect(result['statusCode'], 204);
      expect(result['viaProxy'], isFalse);
      final literal = Uri.parse('https://1.1.1.1/');
      await probe(running: false, uri: literal);
      expect(lookups, [target.host]);
      expect(requests, [(target, null, publicIp), (literal, null, publicIp)]);
      expect(snapshots, 0);
    },
  );
}
