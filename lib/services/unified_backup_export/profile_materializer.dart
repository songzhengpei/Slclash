import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/provider_cache.dart';
import 'package:fl_clash/common/string.dart';
import 'package:fl_clash/common/yaml.dart';
import 'package:yaml/yaml.dart';

class UnifiedMaterializedProfile {
  const UnifiedMaterializedProfile({
    required this.yaml,
    required this.providerSourceYaml,
    required this.externalProvidersFlattened,
  });

  final Uint8List yaml;
  final Uint8List providerSourceYaml;
  final bool externalProvidersFlattened;
}

typedef ProviderContentNormalizer =
    Future<List<Map<String, dynamic>>> Function(List<int> bytes);

Future<UnifiedMaterializedProfile> materializeProfileForUnifiedExport({
  required int profileId,
  required Uint8List profileBytes,
  required String profilesDirectory,
  ProviderContentNormalizer? normalizeProviderContent,
  Future<Uint8List> Function(String name, String path)? readFileProvider,
}) async {
  final decoded = loadYaml(utf8.decode(profileBytes, allowMalformed: false));
  if (decoded is! YamlMap) {
    throw const FormatException('Profile YAML root must be a mapping');
  }
  final config = Map<Object?, Object?>.from(_plain(decoded) as Map);
  final definitions = config['proxy-providers'];
  if (definitions is! Map || definitions.isEmpty) {
    return UnifiedMaterializedProfile(
      yaml: profileBytes,
      providerSourceYaml: profileBytes,
      externalProvidersFlattened: false,
    );
  }

  final nodes = <Object?>[
    if (config['proxies'] case final List existing) ...existing,
  ];
  final providerNodeNames = <String, List<String>>{};
  final cache = await ProviderCache.read(profilesDirectory, profileId);
  var portable = false;

  for (final entry in definitions.entries) {
    final providerName = entry.key?.toString() ?? '';
    if (providerName.isEmpty || entry.value is! Map) {
      throw const FormatException('Profile contains an invalid proxy Provider');
    }
    final definition = Map<Object?, Object?>.from(entry.value as Map);
    final List<Object?> providerNodes;
    if (definition['type'] == 'file') {
      final path = definition['path'];
      if (readFileProvider == null || path is! String) {
        throw FormatException(
          'Provider "$providerName" requires its active local profile',
        );
      }
      final bytes = await readFileProvider(providerName, path);
      _requirePortableSource(bytes, providerName);
      final root = loadYaml(utf8.decode(bytes));
      if (root is! YamlMap ||
          root.length != 1 ||
          root['proxies'] is! YamlList ||
          (root['proxies'] as YamlList).isEmpty) {
        throw FormatException(
          'Provider "$providerName" requires a standalone proxy list',
        );
      }
      providerNodes = (root['proxies'] as YamlList).map(_plain).toList();
      // Android restores profiles/<uid>.yaml, not the flattened Worker list.
      // Embed only in the archive; never write a supplied path on restore.
      definition
        ..remove('path')
        ..['type'] = 'inline'
        ..['payload'] = providerNodes;
      definitions[entry.key] = definition;
      portable = true;
    } else {
      providerNodes = await _readProviderNodes(
        cache: cache,
        providerName: providerName,
        definition: definition,
        normalizeProviderContent: normalizeProviderContent,
      );
    }
    final names = <String>[];
    for (final node in providerNodes) {
      if (node is! Map || node.isEmpty || node['name'] is! String) {
        throw FormatException(
          'Provider "$providerName" contains an invalid proxy node',
        );
      }
      nodes.add(node);
      names.add(node['name'] as String);
    }
    providerNodeNames[providerName] = names;
  }

  if (nodes.isEmpty) {
    throw const FormatException('Profile has no materialized proxy nodes');
  }
  final restoreYaml = portable ? utf8.encode(jsonEncode(config)) : profileBytes;
  config['proxies'] = nodes;
  _materializeProxyGroups(config, providerNodeNames);
  config.remove('proxy-providers');
  final text = '${yaml.encode(config).trimRight()}\n';
  return UnifiedMaterializedProfile(
    yaml: restoreYaml,
    providerSourceYaml: Uint8List.fromList(utf8.encode(text)),
    externalProvidersFlattened: true,
  );
}

// Worker v1 expects ordinary source nodes. Never pass an encrypted cache to
// a generic subscription converter or decrypt it into the portable archive.
void _requirePortableSource(Uint8List bytes, String name) {
  const header = '-----BEGIN AGE ENCRYPTED FILE-----';
  if (bytes.length >= header.length &&
      String.fromCharCodes(bytes, 0, header.length) == header) {
    throw FormatException(
      'Provider "$name" is encrypted and cannot be exported as a plain node list',
    );
  }
}

Future<List<Object?>> _readProviderNodes({
  required ProviderCache cache,
  required String providerName,
  required Map<Object?, Object?> definition,
  ProviderContentNormalizer? normalizeProviderContent,
}) async {
  final payload = definition['payload'];
  if (payload is List && payload.isNotEmpty) {
    return List<Object?>.from(payload);
  }

  final candidates = <String>[];
  final url = definition['url'];
  if (url is String && url.isNotEmpty) {
    candidates.add(cache.file('proxies', url.toMd5()));
  }
  // HTTP paths are rewritten to the current profile's URL cache by the
  // runtime. Never fall back to a path supplied by an untrusted subscription.

  for (final path in candidates.toSet()) {
    final file = File(path);
    if (!await file.exists()) continue;
    final bytes = await file.readAsBytes();
    _requirePortableSource(bytes, providerName);
    final yamlNodes = _yamlProviderNodes(bytes);
    if (yamlNodes != null) {
      if (yamlNodes.isEmpty) {
        throw FormatException('Provider "$providerName" cache has no nodes');
      }
      return yamlNodes;
    }
    if (normalizeProviderContent != null) {
      final normalized = await normalizeProviderContent(bytes);
      if (normalized.isNotEmpty) return normalized;
    }
    throw FormatException(
      'Provider "$providerName" cache is not a supported proxy Provider',
    );
  }

  throw FormatException(
    'Provider "$providerName" has no local node data; load it before backup',
  );
}

List<Object?>? _yamlProviderNodes(List<int> bytes) {
  try {
    final decoded = loadYaml(utf8.decode(bytes, allowMalformed: false));
    if (decoded is YamlMap && decoded['proxies'] is YamlList) {
      return (decoded['proxies'] as YamlList)
          .map(_plain)
          .toList(growable: false);
    }
    return null;
  } catch (_) {
    return null;
  }
}

void _materializeProxyGroups(
  Map<Object?, Object?> config,
  Map<String, List<String>> providerNodeNames,
) {
  final groups = config['proxy-groups'];
  if (groups is! List) return;
  for (final value in groups) {
    if (value is! Map) continue;
    final group = value;
    final uses = group['use'];
    if (uses is! List || uses.isEmpty) continue;
    final names = <Object?>[
      if (group['proxies'] case final List existing) ...existing,
    ];
    for (final provider in uses) {
      final materialized = providerNodeNames[provider.toString()];
      if (materialized == null) {
        throw FormatException(
          'Proxy group references unknown Provider "$provider"',
        );
      }
      names.addAll(materialized);
    }
    group['proxies'] = names;
    group.remove('use');
  }
}

Object? _plain(Object? value) {
  if (value is YamlMap) {
    return {for (final entry in value.entries) entry.key: _plain(entry.value)};
  }
  if (value is YamlList) return value.map(_plain).toList();
  return value;
}
