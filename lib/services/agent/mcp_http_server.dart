import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'mcp_protocol.dart';

class McpServerConfig {
  const McpServerConfig({
    this.host = '127.0.0.1',
    this.port = 17899,
    this.bearerToken = '',
  });

  final String host;
  final int port;
  final String bearerToken;

  bool get isWildcardLan => host == '0.0.0.0' || host == '::';
  bool get allowSecrets => !isWildcardLan || bearerToken.isNotEmpty;
}

class McpHttpServer {
  McpHttpServer(this.protocol, {this.config = const McpServerConfig()});

  static const maxBodyBytes = 256 * 1024;
  final McpServerConfig config;
  final McpProtocol protocol;
  HttpServer? _server;
  bool get running => _server != null;
  Future<void> _pending = Future.value();

  Future<void> _serialize(Future<void> Function() action) {
    final next = _pending.then((_) => action());
    _pending = next.catchError((Object _) {});
    return next;
  }

  Future<void> start() => _serialize(() async {
    if (running) return;
    if (config.port < 1024 || config.port > 65535) {
      throw RangeError.range(config.port, 1024, 65535, 'port');
    }
    try {
      final server = await HttpServer.bind(config.host, config.port);
      _server = server;
      server.listen(_handle, onError: (Object _) {});
    } on SocketException catch (error) {
      throw SocketException(
        'Cannot bind MCP at ${config.host}:${config.port}. Check address and port availability.',
        osError: error.osError,
      );
    }
  });

  Future<void> stop() => _serialize(() async {
    final server = _server;
    _server = null;
    if (server == null) return;
    // Stop pending uploads and keep-alive clients along with the listener.
    await server.close(force: true);
  });

  bool _authorized(HttpHeaders headers) {
    if (config.bearerToken.isEmpty) return true;
    final values = headers[HttpHeaders.authorizationHeader];
    if (values == null || values.length != 1) return false;
    final actual = values.single;
    final expected = 'Bearer ${config.bearerToken}';
    var diff = actual.length ^ expected.length;
    for (var i = 0; i < expected.length; i++) {
      final byte = i < actual.length ? actual.codeUnitAt(i) : 0;
      diff |= byte ^ expected.codeUnitAt(i);
    }
    return diff == 0;
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      await _route(request);
    } catch (_) {
      // Abort incomplete uploads and responses on transport failure.
      try {
        response.statusCode = HttpStatus.badRequest;
      } catch (_) {}
    } finally {
      try {
        await response.close();
      } catch (_) {
        // The peer may have disconnected during a tool call.
      }
    }
  }

  Future<void> _route(HttpRequest request) async {
    final response = request.response;
    void respond(int code) => response.statusCode = code;
    if (request.uri.path != '/mcp') return respond(HttpStatus.notFound);
    if (!_authorized(request.headers)) {
      response.headers.set(HttpHeaders.wwwAuthenticateHeader, 'Bearer');
      return respond(HttpStatus.unauthorized);
    }
    // Native MCP clients do not need cross-origin access.
    if (request.headers['origin'] != null) return respond(HttpStatus.forbidden);
    if (request.method != 'POST') {
      response.headers.set(HttpHeaders.allowHeader, 'POST, OPTIONS');
      return respond(
        request.method == 'OPTIONS'
            ? HttpStatus.noContent
            : HttpStatus.methodNotAllowed,
      );
    }
    final chunks = StreamIterator(request.timeout(const Duration(seconds: 10)));
    final body = BytesBuilder(copy: false);
    try {
      if (request.contentLength > maxBodyBytes) {
        return await _rejectUpload(response, chunks);
      }
      while (await chunks.moveNext()) {
        if (body.length + chunks.current.length > maxBodyBytes) {
          return await _rejectUpload(response, chunks);
        }
        body.add(chunks.current);
      }
    } on TimeoutException {
      return respond(HttpStatus.requestTimeout);
    } finally {
      await chunks.cancel();
    }
    final reply = await protocol.handleBytes(body.takeBytes());
    if (reply == null) return respond(HttpStatus.accepted);
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(reply));
  }

  Future<void> _rejectUpload(
    HttpResponse response,
    StreamIterator<List<int>> chunks,
  ) async {
    // Subscribe before flushing or HttpResponse will wait for the entire upload.
    // Briefly drain in-flight bytes without storing them to avoid a TCP reset.
    Future<void> discard() async {
      while (await chunks.moveNext()) {}
    }

    final draining = discard().catchError((Object _) {});
    response.statusCode = HttpStatus.requestEntityTooLarge;
    response.persistentConnection = false;
    response.contentLength = 2;
    response.write('{}');
    await response.flush();
    await draining.timeout(const Duration(milliseconds: 250), onTimeout: () {});
  }
}
