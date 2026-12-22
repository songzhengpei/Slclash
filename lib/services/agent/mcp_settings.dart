import 'dart:convert';

import 'package:fl_clash/common/preferences.dart';

import 'mcp_http_server.dart';

class McpSettings {
  const McpSettings({
    this.enabled = false,
    this.allowLan = false,
    this.port = 17899,
    this.bearerToken = '',
  });

  final bool enabled;
  final bool allowLan;
  final int port;
  final String bearerToken;

  static bool validPort(int port) => port >= 1024 && port <= 65535;

  // Header values must survive HTTP transport without trimming or folding.
  static bool validToken(String token) =>
      token.trim() == token &&
      token.codeUnits.every((unit) => unit >= 32 && unit <= 126);

  void validate() {
    if (!validPort(port)) throw RangeError.range(port, 1024, 65535, 'port');
    if (!validToken(bearerToken)) {
      throw const FormatException('Invalid Bearer token');
    }
  }

  String get host => allowLan ? '0.0.0.0' : '127.0.0.1';

  McpServerConfig get serverConfig =>
      McpServerConfig(host: host, port: port, bearerToken: bearerToken);

  McpSettings copyWith({
    bool? enabled,
    bool? allowLan,
    int? port,
    String? bearerToken,
  }) => McpSettings(
    enabled: enabled ?? this.enabled,
    allowLan: allowLan ?? this.allowLan,
    port: port ?? this.port,
    bearerToken: bearerToken ?? this.bearerToken,
  );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'allowLan': allowLan,
    'port': port,
    'bearerToken': bearerToken,
  };

  factory McpSettings.fromJson(Object? value) {
    // A partial or corrupt record must never silently open an unauthenticated
    // listener, even when its enabled flag happens to be intact.
    if (value case {
      'enabled': final bool enabled,
      'allowLan': final bool allowLan,
      'port': final int port,
      'bearerToken': final String bearerToken,
    }) {
      return McpSettings(
        enabled: enabled,
        allowLan: allowLan,
        port: port,
        bearerToken: bearerToken,
      )..validate();
    }
    throw const FormatException('Incomplete MCP settings');
  }

  String urlFor(String address) =>
      Uri(scheme: 'http', host: address, port: port, path: '/mcp').toString();

  String clientConfig(String address) =>
      const JsonEncoder.withIndent('  ').convert({
        'mcpServers': {
          'slclash': {
            'type': 'http',
            'url': urlFor(address),
            if (bearerToken.isNotEmpty)
              'headers': {'Authorization': 'Bearer $bearerToken'},
          },
        },
      });
}

/// Device-only preferences, separate from Config and unified backup payloads.
class McpSettingsStore {
  McpSettingsStore({
    Future<String?> Function(String)? read,
    Future<bool> Function(String, String)? write,
  }) : _read = read ?? preferences.getString,
       _write = write ?? preferences.setString;

  static const _key = 'slclash_mcp_settings_v1';
  final Future<String?> Function(String) _read;
  final Future<bool> Function(String, String) _write;

  Future<McpSettings> load() async {
    final raw = await _read(_key);
    return raw == null
        ? const McpSettings()
        : McpSettings.fromJson(jsonDecode(raw));
  }

  Future<void> save(McpSettings settings) async {
    settings.validate();
    if (!await _write(_key, jsonEncode(settings))) {
      throw StateError('MCP settings were not saved');
    }
  }
}
