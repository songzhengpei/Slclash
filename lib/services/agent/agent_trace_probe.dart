import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/network_diagnostics_http.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/event.dart';
import 'package:fl_clash/core/event_lease.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';

import 'mcp_protocol.dart';

bool matchesTraceCidr(InternetAddress address, String cidr) {
  final parts = cidr.split('/');
  if (parts.length != 2) return false;
  final base = InternetAddress.tryParse(parts.first);
  final bits = int.tryParse(parts.last);
  final bytes = address.rawAddress;
  if (base == null ||
      base.type != address.type ||
      bits == null ||
      bits < 0 ||
      bits > bytes.length * 8) {
    return false;
  }
  final network = base.rawAddress;
  for (var i = 0; i * 8 < bits; i++) {
    final skip = (8 - (bits - i * 8)).clamp(0, 8);
    if (bytes[i] >> skip != network[i] >> skip) return false;
  }
  return true;
}

bool publicTraceAddress(InternetAddress address) {
  if (address.type == InternetAddressType.IPv6) {
    // Only global unicast. Exclude transition and documentation prefixes.
    return matchesTraceCidr(address, '2000::/3') &&
        ![
          '2001::/23',
          '2001:db8::/32',
          '2002::/16',
          '3fff::/20',
        ].any((net) => matchesTraceCidr(address, net));
  }
  return !const [
    '0.0.0.0/8',
    '10.0.0.0/8',
    '100.64.0.0/10',
    '127.0.0.0/8',
    '169.254.0.0/16',
    '172.16.0.0/12',
    '192.0.0.0/24',
    '192.0.2.0/24',
    '192.88.99.0/24',
    '192.168.0.0/16',
    '198.18.0.0/15',
    '198.51.100.0/24',
    '203.0.113.0/24',
    '224.0.0.0/3',
  ].any((net) => matchesTraceCidr(address, net));
}

bool publicTraceHost(String host) {
  final literal = InternetAddress.tryParse(host);
  if (literal != null) return publicTraceAddress(literal);
  final labels = host.split('.');
  return host.length <= 253 &&
      labels.length >= 2 &&
      !const {
        'localhost',
        'local',
        'internal',
        'lan',
        'home',
        'invalid',
        'test',
        'arpa',
        'onion',
      }.contains(labels.last) &&
      RegExp(r'^[a-z]{2,}$|^xn--').hasMatch(labels.last) &&
      labels.every(
        (s) => RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$').hasMatch(s),
      );
}

class _TraceCapture with CoreEventListener {
  _TraceCapture(this.uri);
  final Uri uri;
  final armed = DateTime.now();
  final hit = Completer<TrackerInfo?>();

  bool _matches(TrackerInfo item) {
    if (item.start.isBefore(armed.subtract(const Duration(seconds: 1)))) {
      return false;
    }
    final m = item.metadata;
    final port = uri.port.toString();
    if (m.destinationPort.isNotEmpty && m.destinationPort != port) return false;
    final host = uri.host.toLowerCase();
    final remote = m.remoteDestination.toLowerCase();
    return [m.host.toLowerCase(), m.destinationIP, remote].contains(host) ||
        remote == '$host:$port' ||
        remote == '[$host]:$port';
  }

  @override
  void onRequest(TrackerInfo item) {
    if (!hit.isCompleted && _matches(item)) hit.complete(item);
  }

  void matchLiveConnections(List<TrackerInfo> connections) {
    if (hit.isCompleted) return;
    TrackerInfo? newest;
    for (final item in connections) {
      if (_matches(item) &&
          (newest == null || item.start.isAfter(newest.start))) {
        newest = item;
      }
    }
    if (newest != null) hit.complete(newest);
  }
}

Future<JsonMap> probeTraceTarget(
  Uri uri, {
  Future<SettingsFence?> Function()? readFence,
  Future<List<TrackerInfo>> Function()? listConnections,
  Future<List<InternetAddress>> Function(String) lookup =
      InternetAddress.lookup,
  Future<DiagnosticsHttpResponse?> Function({
        required Uri uri,
        required Duration timeout,
        int? mixedPort,
        InternetAddress? pinnedAddress,
        DiagnosticsOnHeaders? onHeaders,
      })
      httpGet =
      diagnosticsHttpGet,
}) async {
  const budget = Duration(seconds: 3);
  final clock = Stopwatch()..start();
  Duration left() => budget - clock.elapsed;
  bool viaProxy = false;
  JsonMap failure(String reason) => {'viaProxy': viaProxy, 'error': reason};
  try {
    final fence = await (readFence ?? service?.freshSettingsFence)
        ?.call()
        .timeout(left());
    if (fence == null) return failure('Unconfirmed VPN state');
    viaProxy = fence.state == 'RUNNING';
    final port = viaProxy ? (fence.vpn?['port']) : null;
    if (viaProxy && (port is! int || port <= 0 || port > 65535)) {
      return failure('Unconfirmed VPN mixed port');
    }
    // The mixed port resolves the original host. Local DNS may return a
    // synthetic Fake-IP that is neither the proxy's target nor a direct pin.
    InternetAddress? pinnedAddress;
    if (!viaProxy) {
      final literal = InternetAddress.tryParse(uri.host);
      final addresses = literal == null
          ? await lookup(uri.host).timeout(left())
          : [literal];
      if (addresses.isEmpty || !addresses.every(publicTraceAddress)) {
        return failure('Non-public DNS answer');
      }
      pinnedAddress = addresses.first;
    }
    if (left() <= Duration.zero) return failure('Probe timeout');
    final capture = _TraceCapture(uri);
    final routeClock = Stopwatch();
    Duration routeWait() => Duration(
      milliseconds: (300 - routeClock.elapsedMilliseconds).clamp(
        0,
        left().inMilliseconds.clamp(0, 300),
      ),
    );
    coreEventManager.addListener(capture);
    try {
      CoreEventTypeLease.acquire(CoreEventType.request, capture);
      final reply = await httpGet(
        uri: uri,
        timeout: left(),
        mixedPort: port,
        pinnedAddress: pinnedAddress,
        onHeaders: (_) async {
          // Some cores never emit request events. Snapshot before the HTTP
          // client drains the response and closes the mixed-port connection.
          if (!viaProxy || capture.hit.isCompleted || left() <= Duration.zero) {
            return;
          }
          routeClock.start();
          try {
            final connections =
                await (listConnections ?? coreController.getConnections)()
                    .timeout(routeWait());
            capture.matchLiveConnections(connections);
          } catch (_) {
            // Keep the HTTP result and allow a late request event.
          } finally {
            routeClock.stop();
          }
        },
      ).timeout(left());
      if (reply == null) return failure('No HTTP response');
      final route = await capture.hit.future.timeout(
        routeWait(),
        onTimeout: () => null,
      );
      return {
        'viaProxy': viaProxy,
        'statusCode': reply.statusCode,
        'headerMs': reply.headerMs,
        if (route == null)
          'routeError': 'No matching request event'
        else ...{
          'rule': route.rule,
          'rulePayload': route.rulePayload,
          'chains': route.chains,
          'destinationIP': route.metadata.destinationIP,
        },
      };
    } finally {
      coreEventManager.removeListener(capture);
      CoreEventTypeLease.release(CoreEventType.request, capture);
    }
  } on TimeoutException {
    return failure('Probe timeout');
  } catch (_) {
    return failure('DNS lookup or HTTP probe failed');
  }
}
