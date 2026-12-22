import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/services/agent/agent_service.dart';
import 'package:fl_clash/services/agent/mcp_http_server.dart';
import 'package:fl_clash/services/agent/mcp_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late HttpClient client;
  late int port;
  late AgentService agent;

  setUp(() async {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    port = socket.port;
    await socket.close();
    client = HttpClient()..findProxy = (_) => 'DIRECT';
    agent = AgentService(config: McpServerConfig(port: port));
  });

  tearDown(() async {
    client.close(force: true);
    await agent.stop();
  });

  Future<({int status, JsonMap? body})> send({
    String method = 'POST',
    String path = '/mcp',
    String? auth,
    String? origin,
    Object? data,
    bool chunked = false,
  }) async {
    final req = await client.openUrl(method, Uri.http('127.0.0.1:$port', path));
    if (auth != null) req.headers.set('Authorization', auth);
    if (origin != null) req.headers.set('Origin', origin);
    if (method == 'POST') {
      req.headers.contentType = ContentType.json;
      final body = utf8.encode(
        data is String
            ? data
            : jsonEncode(data ?? {'jsonrpc': '2.0', 'id': 1, 'method': 'ping'}),
      );
      if (!chunked) req.contentLength = body.length;
      req.add(body);
    }
    final res = await req.close();
    final text = await utf8.decoder.bind(res).join();
    if (res.statusCode == 200) {
      expect(res.headers.contentType?.mimeType, 'application/json');
    }
    return (
      status: res.statusCode,
      body: text.isEmpty ? null : jsonDecode(text) as JsonMap,
    );
  }

  Future<JsonMap> rpc(String method, [JsonMap params = const {}]) async {
    final response = await send(
      data: {'jsonrpc': '2.0', 'id': 'abc', 'method': method, 'params': params},
    );
    expect(response.status, 200);
    expect(response.body!['id'], 'abc');
    expect(response.body!['jsonrpc'], '2.0');
    return response.body!;
  }

  test(
    'default-off, local, token-free HTTP handshake through tools and prompts',
    () async {
      const defaults = McpServerConfig();
      expect(defaults.host, '127.0.0.1');
      expect(defaults.port, 17899);
      expect(defaults.bearerToken, isEmpty);
      expect(agent.running, isFalse);
      expect(agent.logs.capturing, isFalse);
      expect(agent.protocol.toolTimeout, const Duration(seconds: 20));
      await agent.start();
      for (final version in ['2025-03-26', '2024-11-05', 'unknown']) {
        final result = (await rpc('initialize', {
          'protocolVersion': version,
        }))['result'];
        expect(
          result['protocolVersion'],
          version == 'unknown' ? '2025-03-26' : version,
        );
        expect(result['serverInfo']['name'], 'slclash-mcp');
        expect(result['serverInfo']['version'], isNotEmpty);
        expect(result['capabilities'], {'tools': {}, 'prompts': {}});
      }
      final notification = await send(
        data: {'jsonrpc': '2.0', 'method': 'notifications/initialized'},
      );
      expect(notification.status, 202);
      expect(notification.body, isNull);
      expect((await rpc('ping'))['result'], isEmpty);
      final tools = (await rpc('tools/list'))['result']['tools'] as List;
      expect(tools, hasLength(13));
      for (final tool in tools) {
        final write = tool['name'] == 'apply_config_override';
        final control = write || tool['name'] == 'control_runtime';
        final probe = const {
          'select_or_benchmark_proxy',
          'probe_media_node',
        }.contains(tool['name']);
        expect(tool['inputSchema']['type'], 'object');
        expect(tool['inputSchema']['properties'], isMap);
        expect(tool['annotations'], {
          'readOnlyHint': !control && !probe,
          'destructiveHint': write,
          'idempotentHint': !control && !probe,
          'openWorldHint':
              probe ||
              tool['name'] == 'run_full_checkup' ||
              tool['name'] == 'trace_target',
        });
      }
      final call = (await rpc('tools/call', {'name': 'get_logs'}))['result'];
      expect(call['isError'], isFalse);
      expect(call['content'].single['type'], 'text');
      expect(jsonDecode(call['content'].single['text'])['capturing'], true);
      expect((await rpc('prompts/list'))['result']['prompts'], hasLength(4));
      final prompt = (await rpc('prompts/get', {
        'name': 'slclash_diagnose_issue',
      }))['result'];
      expect(prompt['messages'].single['role'], 'user');
      expect(
        prompt['messages'].single['content']['text'],
        contains('run_full_checkup'),
      );
    },
  );

  test('requires exact Bearer header when configured', () async {
    agent = AgentService(
      config: McpServerConfig(port: port, bearerToken: 'secret'),
    );
    await agent.start();
    for (final token in [
      null,
      'secret',
      'Bearer Secret',
      'Bearer secre',
      'Bearer secret1',
    ]) {
      expect((await send(auth: token)).status, 401);
    }
    expect((await send(auth: 'Bearer secret')).status, 200);
  });

  test(
    'route, origin, method and byte cap for fixed and streamed bodies',
    () async {
      await agent.start();
      expect((await send(method: 'GET')).status, 405);
      expect((await send(method: 'PUT')).status, 405);
      expect((await send(method: 'OPTIONS')).status, 204);
      expect((await send(path: '/mcp/')).status, 404);
      expect((await send(origin: 'https://other.invalid')).status, 403);
      const cap = 256 * 1024;
      final exact = '{"jsonrpc":"2.0","id":1,"method":"ping"}'.padRight(cap);
      expect((await send(data: exact)).status, 200);
      for (final chunked in [false, true]) {
        expect((await send(data: '$exact ', chunked: chunked)).status, 413);
      }
      expect((await rpc('ping'))['result'], isEmpty);
    },
  );

  test('strict request and argument errors preserve ids', () async {
    await agent.start();
    expect((await send(data: '{')).body!['error']['code'], -32700);
    for (final data in [
      [],
      {},
      {'jsonrpc': '1.0', 'method': 'ping'},
      for (final id in [null, true, 1.5, {}])
        {'id': id, 'jsonrpc': '2.0', 'method': 'ping'},
    ]) {
      expect((await send(data: data)).body!['error']['code'], -32600);
    }
    expect((await rpc('unknown'))['error']['code'], -32601);
    expect(
      (await rpc('prompts/get', {'name': 'unknown'}))['error']['code'],
      -32602,
    );
    for (final params in [
      {'name': 'missing'},
      {'name': 'get_logs', 'arguments': []},
      {
        'name': 'get_logs',
        'arguments': {'limit': -1},
      },
      {
        'name': 'get_health_checkup',
        'arguments': {'hours': 48},
      },
      {
        'name': 'get_effective_config',
        'arguments': {'includeSecrets': 'true'},
      },
      {
        'name': 'run_full_checkup',
        'arguments': {'probeNetwork': 1},
      },
      {
        'name': 'get_logs',
        'arguments': {'extra': 1},
      },
    ]) {
      expect((await rpc('tools/call', params))['error']['code'], -32602);
    }
  });

  test(
    'tool timeout and exception return MCP errors, service stays responsive',
    () async {
      final server = McpHttpServer(
        McpProtocol(
          tools: [
            McpTool(
              'wait',
              'wait',
              const {},
              (_) => Completer<JsonMap>().future,
            ),
            McpTool(
              'fail',
              'fail',
              const {},
              (_) async => throw StateError('private'),
            ),
          ],
          prompts: const [],
          toolTimeout: const Duration(milliseconds: 30),
        ),
        config: McpServerConfig(port: port),
      );
      addTearDown(server.stop);
      await server.start();
      for (final name in ['wait', 'fail']) {
        final result = (await rpc('tools/call', {'name': name}))['result'];
        expect(result['isError'], true);
        expect(result['content'].single['type'], 'text');
        expect(result.toString(), isNot(contains('private')));
        if (name == 'wait') expect(result.toString(), contains('timeout'));
      }
      expect((await rpc('ping'))['result'], isEmpty);
    },
  );

  test('concurrent starts and stops, occupied port and release', () async {
    await Future.wait([agent.start(), agent.start()]);
    final other = AgentService(config: McpServerConfig(port: port));
    addTearDown(other.stop);
    await expectLater(
      other.start(),
      throwsA(
        isA<SocketException>().having(
          (e) => e.message,
          'message',
          contains('$port'),
        ),
      ),
    );
    expect(other.logs.capturing, isFalse);
    await Future.wait([agent.stop(), agent.stop()]);
    expect(agent.logs.capturing, isFalse);
    await expectLater(
      Socket.connect('127.0.0.1', port),
      throwsA(isA<SocketException>()),
    );
    await other.start();
    expect((await send()).status, 200);
  });
}
