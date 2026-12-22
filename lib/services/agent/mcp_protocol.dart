import 'dart:async';
import 'dart:convert';

typedef JsonMap = Map<String, dynamic>;

bool _boundedObject(JsonMap value, int maxKeys) {
  var keys = 0;
  var nodes = 0;
  bool visit(Object? node, int depth) {
    if (++nodes > 10000) return false;
    if (node is List) {
      return depth <= 6 && node.every((item) => visit(item, depth + 1));
    }
    if (node is Map) {
      keys += node.length;
      return node is JsonMap &&
          keys <= maxKeys &&
          depth <= 6 &&
          node.entries.every(
            (e) => e.key.trim().isNotEmpty && visit(e.value, depth + 1),
          );
    }
    return node == null ||
        node is String ||
        node is bool ||
        (node is num && node.isFinite);
  }

  return visit(value, 1);
}

/// A deliberately public explanation, never a raw platform exception.
class McpToolFailure implements Exception {
  const McpToolFailure(this.message);
  final String message;
}

class McpTool {
  const McpTool(
    this.name,
    this.description,
    this.properties,
    this.call, {
    this.required = const [],
    this.validArguments,
    this.readOnly = true,
    this.destructive = false,
    this.idempotent = true,
    this.openWorld = false,
  });

  final String name;
  final String description;
  final Map<String, JsonMap> properties;
  final Future<JsonMap> Function(JsonMap) call;
  final List<String> required;
  final bool Function(JsonMap)? validArguments;
  final bool readOnly;
  final bool destructive;
  final bool idempotent;
  final bool openWorld;

  JsonMap describe() => {
    'name': name,
    'description': description,
    'inputSchema': {
      'type': 'object',
      'properties': properties,
      'required': required,
      'additionalProperties': false,
    },
    'annotations': {
      'readOnlyHint': readOnly,
      'destructiveHint': destructive,
      'idempotentHint': idempotent,
      'openWorldHint': openWorld,
    },
  };

  JsonMap validate(JsonMap args) {
    if (!required.every(args.containsKey)) throw const _InvalidParameters();
    for (final entry in args.entries) {
      final schema = properties[entry.key];
      final value = entry.value;
      final valid = switch (schema?['type']) {
        'integer' =>
          value is int &&
              (schema?['minimum'] == null || value >= schema!['minimum']) &&
              (schema?['maximum'] == null || value <= schema!['maximum']),
        'boolean' => value is bool,
        'object' =>
          value is JsonMap &&
              _boundedObject(value, schema?['maxProperties'] ?? 50),
        'string' =>
          value is String && value.trim().length >= (schema?['minLength'] ?? 0),
        'array' =>
          value is List &&
              value.length >= (schema?['minItems'] ?? 0) &&
              (schema?['maxItems'] == null ||
                  value.length <= schema!['maxItems']) &&
              schema?['items']?['type'] == 'string' &&
              value.every(
                (item) =>
                    item is String &&
                    item.trim().length >= (schema?['items']['minLength'] ?? 0),
              ) &&
              (schema?['uniqueItems'] != true ||
                  value.toSet().length == value.length),
        _ => false,
      };
      if (!valid || schema?['enum']?.contains(value) == false) {
        throw const _InvalidParameters();
      }
    }
    final validated = <String, dynamic>{
      for (final p in properties.entries)
        if (p.value.containsKey('default')) p.key: p.value['default'],
      ...args,
    };
    if (validArguments?.call(validated) == false) {
      throw const _InvalidParameters();
    }
    return validated;
  }
}

class McpPrompt {
  const McpPrompt(this.name, this.description, this.arguments, this.render);

  final String name;
  final String description;
  final Map<String, String> arguments;
  final String Function(Map<String, String>) render;

  JsonMap describe() => {
    'name': name,
    'description': description,
    'arguments': [
      for (final item in arguments.entries)
        {'name': item.key, 'description': item.value, 'required': false},
    ],
  };

  JsonMap get(JsonMap args) {
    if (args.entries.any(
      (e) => !arguments.containsKey(e.key) || e.value is! String,
    )) {
      throw const _InvalidParameters();
    }
    return {
      'description': description,
      'messages': [
        {
          'role': 'user',
          'content': {
            'type': 'text',
            'text': render(args.cast<String, String>()),
          },
        },
      ],
    };
  }
}

class _InvalidParameters implements Exception {
  const _InvalidParameters();
}

JsonMap _error(Object? id, int code, String message) => {
  'jsonrpc': '2.0',
  'id': id,
  'error': {'code': code, 'message': message},
};

JsonMap _content(JsonMap payload, {bool error = false}) => {
  'content': [
    {'type': 'text', 'text': jsonEncode(payload)},
  ],
  'isError': error,
};

class McpProtocol {
  McpProtocol({
    required Iterable<McpTool> tools,
    required Iterable<McpPrompt> prompts,
    this.allowSecrets = false,
    this.toolTimeout = const Duration(seconds: 20),
  }) : _tools = {for (final t in tools) t.name: t},
       _prompts = {for (final p in prompts) p.name: p};

  final Map<String, McpTool> _tools;
  final Map<String, McpPrompt> _prompts;
  final bool allowSecrets;
  int get toolCount => _tools.length;
  int get promptCount => _prompts.length;
  final Duration toolTimeout;

  static const versions = ['2025-03-26', '2024-11-05'];

  Future<JsonMap?> handleBytes(List<int> bytes) async {
    try {
      return await handle(jsonDecode(utf8.decode(bytes)));
    } on FormatException {
      return _error(null, -32700, 'Parse error');
    }
  }

  Future<JsonMap?> handle(Object? request) async {
    if (request is! JsonMap ||
        request['jsonrpc'] != '2.0' ||
        request['method'] is! String ||
        request.containsKey('result') ||
        request.containsKey('error')) {
      return _error(null, -32600, 'Invalid Request');
    }
    final method = request['method'] as String;
    final id = request['id'];
    if (method.isEmpty ||
        (request.containsKey('params') &&
            request['params'] is! JsonMap &&
            request['params'] is! List) ||
        (request.containsKey('id') && id is! int && id is! String)) {
      return _error(null, -32600, 'Invalid Request');
    }
    // No reply and no tool side effects for notifications.
    if (id == null) return null;
    try {
      final params = _object(request, 'params');
      final JsonMap result;
      switch (method) {
        case 'initialize':
          final version = params['protocolVersion'];
          if (version is! String ||
              (params.containsKey('clientInfo') &&
                  params['clientInfo'] is! JsonMap) ||
              (params.containsKey('capabilities') &&
                  params['capabilities'] is! JsonMap)) {
            throw const _InvalidParameters();
          }
          result = {
            'protocolVersion': versions.contains(version)
                ? version
                : versions.first,
            'capabilities': {
              'tools': <String, dynamic>{},
              'prompts': <String, dynamic>{},
            },
            'serverInfo': {'name': 'slclash-mcp', 'version': '1.0.0'},
          };
        case 'ping':
          result = {};
        case 'tools/list':
          result = {
            'tools': [for (final t in _tools.values) t.describe()],
          };
        case 'tools/call':
          final tool = _tools[params['name']];
          if (tool == null) return _error(id, -32602, 'Unknown tool');
          final args = tool.validate(_object(params, 'arguments'));
          result = await _call(tool, args);
        case 'prompts/list':
          result = {
            'prompts': [for (final p in _prompts.values) p.describe()],
          };
        case 'prompts/get':
          final prompt = _prompts[params['name']];
          if (prompt == null) return _error(id, -32602, 'Unknown prompt');
          result = prompt.get(_object(params, 'arguments'));
        default:
          return _error(id, -32601, 'Method not found');
      }
      return {'jsonrpc': '2.0', 'id': id, 'result': result};
    } on _InvalidParameters {
      return _error(id, -32602, 'Invalid params');
    } on FormatException {
      return _error(id, -32602, 'Invalid params');
    } catch (_) {
      return _error(id, -32603, 'Internal error');
    }
  }

  JsonMap _object(JsonMap parent, String key) {
    if (!parent.containsKey(key)) return {};
    final value = parent[key];
    if (value is! JsonMap) throw const _InvalidParameters();
    return value;
  }

  Future<JsonMap> _call(McpTool tool, JsonMap args) async {
    try {
      if (!allowSecrets && args['includeSecrets'] == true) {
        throw const McpToolFailure('局域网免密模式不支持读取明文密钥，请先设置访问密钥或改用仅本机/ADB 转发');
      }
      return _content(await tool.call(args).timeout(toolTimeout));
    } on TimeoutException {
      return _content({'error': 'Tool timeout'}, error: true);
    } on McpToolFailure catch (failure) {
      return _content({'error': failure.message}, error: true);
    } catch (_) {
      // Native and parser errors can contain raw credentials.
      return _content({'error': 'Tool execution failed'}, error: true);
    }
  }
}
