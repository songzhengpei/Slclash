import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/network_diagnostics_parsers.dart';
import 'package:fl_clash/models/models.dart';

class DiagnosticsHttpResponse {
  const DiagnosticsHttpResponse({
    required this.headerMs,
    required this.statusCode,
    this.body = '',
    this.method = 'GET',
  });

  final int headerMs;
  final int statusCode;
  final String body;
  final String method;
}

typedef DiagnosticsOnHeaders =
    FutureOr<void> Function(DiagnosticsHttpResponse headers);

typedef DiagnosticsHttpGet =
    Future<DiagnosticsHttpResponse?> Function({
      required Uri uri,
      required Duration timeout,
      int? mixedPort,
      Map<String, String> headers,
      bool readBody,
      DiagnosticsOnHeaders? onHeaders,
    });

Future<DiagnosticsHttpResponse?> diagnosticsHttpGet({
  required Uri uri,
  required Duration timeout,
  int? mixedPort,
  InternetAddress? pinnedAddress,
  Map<String, String> headers = const {},
  bool readBody = false,
  DiagnosticsOnHeaders? onHeaders,
}) async {
  final client = HttpClient()..connectionTimeout = timeout;
  if (mixedPort != null && mixedPort > 0) {
    client.findProxy = (uri) => 'PROXY 127.0.0.1:$mixedPort';
  } else if (pinnedAddress != null) {
    // Connect to the vetted address without a second lookup. Preserve the
    // original URI for the Host header and TLS certificate verification.
    client.findProxy = (_) => 'DIRECT';
    client.connectionFactory = (target, _, _) async {
      final task = await Socket.startConnect(pinnedAddress, target.port);
      if (!target.isScheme('https')) return task;
      // Supplying a factory replaces HttpClient's normal TLS handshake too.
      final secure = task.socket.then(
        (socket) => SecureSocket.secure(socket, host: target.host),
      );
      return ConnectionTask.fromSocket(secure, task.cancel);
    };
  }
  final watch = Stopwatch()..start();
  HttpClientResponse? response;
  try {
    final request = await client.openUrl('GET', uri).timeout(timeout);
    request.followRedirects = false;
    request.maxRedirects = 0;
    request.headers.set(HttpHeaders.userAgentHeader, 'FlClash');
    headers.forEach(request.headers.set);
    response = await request.close().timeout(timeout);
    watch.stop();
    final headersResult = DiagnosticsHttpResponse(
      headerMs: watch.elapsedMilliseconds,
      statusCode: response.statusCode,
      method: 'GET',
    );
    if (onHeaders != null) {
      await onHeaders(headersResult);
    }
    var body = '';
    if (readBody) {
      final remaining = timeout - watch.elapsed;
      final wait = remaining.isNegative
          ? const Duration(milliseconds: 200)
          : remaining;
      body = await response
          .transform(const Utf8Decoder())
          .join()
          .timeout(wait, onTimeout: () => '');
    } else {
      await response.drain<void>().timeout(
        const Duration(milliseconds: 400),
        onTimeout: () {},
      );
    }
    return DiagnosticsHttpResponse(
      headerMs: headersResult.headerMs,
      statusCode: headersResult.statusCode,
      body: body,
      method: 'GET',
    );
  } catch (_) {
    watch.stop();
    return null;
  } finally {
    client.close(force: true);
  }
}

class ExplicitIpGeoLookup {
  ExplicitIpGeoLookup({this.httpGet = diagnosticsHttpGet});

  final DiagnosticsHttpGet httpGet;

  static const timeout = Duration(seconds: 3);
  static final _isoCountryRe = RegExp(r'^[A-Za-z]{2}$');

  static String? _normalizeCountryCode(String? raw) {
    final code = raw?.trim();
    if (code == null || !_isoCountryRe.hasMatch(code)) return null;
    return code.toUpperCase();
  }

  Future<IpInfo?> lookupCountryForIp(
    String ip, {
    required int generation,
    required int Function() currentGeneration,
    int? mixedPort,
    Future<String?> Function(String ip)? coreLookup,
  }) async {
    if (!isPlausibleIp(ip)) return null;
    if (generation != currentGeneration()) return null;
    final core = coreLookup;
    if (core != null) {
      String? code;
      try {
        code = await core(ip);
      } catch (_) {
        code = null;
      }
      if (generation != currentGeneration()) return null;
      final normalized = _normalizeCountryCode(code);
      if (normalized != null) {
        return IpInfo(ip: ip, countryCode: normalized);
      }
    }
    final urls = [
      Uri.parse('https://ipapi.co/$ip/json'),
      Uri.parse('https://ipinfo.io/$ip/json'),
      Uri.parse('https://ipwho.is/$ip'),
      Uri.parse('https://api.ip.sb/geoip/$ip'),
    ];
    for (final url in urls) {
      if (generation != currentGeneration()) return null;
      final res = await httpGet(
        uri: url,
        timeout: timeout,
        mixedPort: mixedPort,
        headers: const {},
        readBody: true,
      );
      if (generation != currentGeneration()) return null;
      if (res == null || res.statusCode != HttpStatus.ok || res.body.isEmpty) {
        continue;
      }
      try {
        final json = jsonDecode(res.body);
        if (json is! Map) continue;
        final map = Map<String, dynamic>.from(json);
        if (map['status'] == 'fail' || map['success'] == false) continue;
        final code = _normalizeCountryCode(
          (map['countryCode'] ?? map['country_code'] ?? map['country'])
              ?.toString(),
        );
        if (code != null) {
          return IpInfo(ip: ip, countryCode: code);
        }
      } catch (_) {
        continue;
      }
    }
    return null;
  }
}
