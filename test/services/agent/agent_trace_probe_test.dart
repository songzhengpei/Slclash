import 'dart:io';

import 'package:fl_clash/common/network_diagnostics_http.dart';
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

  setUp(() {
    answers = [fakeIp];
    lookups.clear();
    requests.clear();
  });

  Future<Map<String, dynamic>> probe({
    required bool running,
    int? port,
    Uri? uri,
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
    httpGet:
        ({required uri, required timeout, mixedPort, pinnedAddress}) async {
          requests.add((uri, mixedPort, pinnedAddress));
          return const DiagnosticsHttpResponse(headerMs: 7, statusCode: 204);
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
    },
  );
}
