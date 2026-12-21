import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/basic_preview.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/runtime_editor.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

String formatNetworkRouteLog(Uri url, {required bool proxy}) =>
    'network-route host=${url.host} scheme=${url.scheme} proxy=$proxy';

class ProxyUnavailable extends HttpException {
  const ProxyUnavailable()
    : super('Proxy listener not confirmed. Retry later.');
}

/// A verified socket destination belongs to one acknowledgement. Pending
/// preferences and a preview (even for the same profile) are not receipts.
Future<int> confirmedHttpPort(ProviderContainer container) async {
  final record = container.read(runtimeRecordProvider);
  final revision = record?.configRevision;
  if (record == null ||
      revision == null ||
      revision.isEmpty ||
      record.document == null ||
      record.yaml.isEmpty) {
    throw const ProxyUnavailable();
  }
  try {
    final (status, data) = await container.read(basicReadbackProvider)(
      record,
    );
    final live = data['live'];
    final port = live is Map ? live['mixed-port'] : null;
    // Mihomo fixes non-LAN bindings to IPv4 loopback. When LAN is on, a
    // separately bound address need not own the same port on loopback.
    final loopback =
        live is Map &&
        (live['allow-lan'] == false ||
            live['allow-lan'] == true &&
                const {
                  '*',
                  '0.0.0.0',
                  '127.0.0.1',
                }.contains(live['bind-address']));
    if (status == InspectionStatus.received &&
        loopback &&
        port is int &&
        port > 0 &&
        port <= 65535 &&
        port == record.document!.submitted['mixed-port'] &&
        identical(container.read(runtimeRecordProvider), record) &&
        container.read(isStartProvider) &&
        !container.read(suspendProvider)) {
      return port;
    }
  } catch (_) {
    // Do not reveal the target URL or service error in a route failure.
  }
  throw const ProxyUnavailable();
}

class FlClashHttpOverrides extends HttpOverrides {
  static final _destination = Object();

  static String handleFindProxy(Uri url) {
    if (url.host == localhost) return 'DIRECT';
    final container = globalState.container;
    final destination = Zone.current[_destination];
    if (destination is (SettingsRuntimeRecord, int)) {
      if (!identical(container.read(runtimeRecordProvider), destination.$1) ||
          !container.read(isStartProvider) ||
          container.read(suspendProvider)) {
        throw const ProxyUnavailable();
      }
      return 'PROXY 127.0.0.1:${destination.$2}';
    }
    if (!container.read(isStartProvider) || container.read(suspendProvider)) {
      return 'DIRECT';
    }
    throw const ProxyUnavailable();
  }

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _RoutedClient(super.createHttpClient(context));
}

/// dart:io's findProxy is synchronous. Verify before every open (including
/// reuse of pooled connections) and scope the answer to this request only.
class _RoutedClient implements HttpClient {
  _RoutedClient(this._client) {
    _client.findProxy = FlClashHttpOverrides.handleFindProxy;
  }
  final HttpClient _client;
  String Function(Uri)? _explicit;

  @override
  set findProxy(String Function(Uri)? value) {
    _explicit = value == FlClashHttpOverrides.handleFindProxy ? null : value;
  }

  Future<HttpClientRequest> _open(
    Uri uri,
    Future<HttpClientRequest> Function() start,
  ) async {
    if (uri.host == localhost) return start();
    final container = globalState.container;
    if (!container.read(isStartProvider) || container.read(suspendProvider)) {
      if (_explicit?.call(uri).startsWith('PROXY ') == true) {
        throw const ProxyUnavailable();
      }
      return start();
    }
    final record = container.read(runtimeRecordProvider);
    final port = await confirmedHttpPort(container);
    return runZoned(
      start,
      zoneValues: {FlClashHttpOverrides._destination: (record!, port)},
    );
  }

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      _open(url, () => _client.openUrl(method, url));
  @override
  Future<HttpClientRequest> open(
    String method,
    String host,
    int port,
    String path,
  ) => _open(
    Uri(scheme: 'http', host: host, port: port),
    () => _client.open(method, host, port, path),
  );
  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('get', url);
  @override
  Future<HttpClientRequest> get(String host, int port, String path) =>
      open('get', host, port, path);
  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('post', url);
  @override
  Future<HttpClientRequest> post(String host, int port, String path) =>
      open('post', host, port, path);
  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => openUrl('delete', url);
  @override
  Future<HttpClientRequest> delete(String host, int port, String path) =>
      open('delete', host, port, path);
  @override
  Future<HttpClientRequest> headUrl(Uri url) => openUrl('head', url);
  @override
  Future<HttpClientRequest> head(String host, int port, String path) =>
      open('head', host, port, path);
  @override
  Future<HttpClientRequest> patchUrl(Uri url) => openUrl('patch', url);
  @override
  Future<HttpClientRequest> patch(String host, int port, String path) =>
      open('patch', host, port, path);
  @override
  Future<HttpClientRequest> putUrl(Uri url) => openUrl('put', url);
  @override
  Future<HttpClientRequest> put(String host, int port, String path) =>
      open('put', host, port, path);
  @override
  Duration get idleTimeout => _client.idleTimeout;
  @override
  set idleTimeout(Duration value) => _client.idleTimeout = value;
  @override
  Duration? get connectionTimeout => _client.connectionTimeout;
  @override
  set connectionTimeout(Duration? value) => _client.connectionTimeout = value;
  @override
  int? get maxConnectionsPerHost => _client.maxConnectionsPerHost;
  @override
  set maxConnectionsPerHost(int? value) =>
      _client.maxConnectionsPerHost = value;
  @override
  bool get autoUncompress => _client.autoUncompress;
  @override
  set autoUncompress(bool value) => _client.autoUncompress = value;
  @override
  String? get userAgent => _client.userAgent;
  @override
  set userAgent(String? value) => _client.userAgent = value;
  @override
  set authenticate(Future<bool> Function(Uri, String, String?)? f) =>
      _client.authenticate = f;
  @override
  void addCredentials(
    Uri url,
    String realm,
    HttpClientCredentials credentials,
  ) => _client.addCredentials(url, realm, credentials);
  @override
  set authenticateProxy(
    Future<bool> Function(String, int, String, String?)? f,
  ) => _client.authenticateProxy = f;
  @override
  void addProxyCredentials(
    String host,
    int port,
    String realm,
    HttpClientCredentials credentials,
  ) => _client.addProxyCredentials(host, port, realm, credentials);
  @override
  set connectionFactory(
    Future<ConnectionTask<Socket>> Function(Uri, String?, int?)? f,
  ) => _client.connectionFactory = f;
  @override
  set badCertificateCallback(bool Function(X509Certificate, String, int)? f) =>
      _client.badCertificateCallback = f;
  @override
  set keyLog(Function(String)? f) => _client.keyLog = f;
  @override
  void close({bool force = false}) => _client.close(force: force);
}
