import 'package:fl_clash/common/yaml.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/services/mihomo_config/structural_config_diff.dart';
import 'package:fl_clash/services/mihomo_config/yaml_diff.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:yaml/yaml.dart' show loadYaml;

import 'agent_override_source.dart';
import 'agent_redaction.dart';
import 'mcp_protocol.dart';

const _credentials = McpToolFailure(
  '请在客户端本地管理 authentication、secret 和 auth-key',
);
const _invalid = McpToolFailure('Invalid override field or value');

bool _protected(String key) => key
    .toLowerCase()
    .split('.')
    .any((part) => const {'authentication', 'secret', 'auth-key'}.contains(part.trim()));

void _inspect(Object? root) {
  var count = 0;
  void check(Object? value, int depth) {
    if (++count > 20000 || depth > 32) throw _invalid;
    if (value is Map) {
      for (final entry in value.entries) {
        if (entry.key is! String || (entry.key as String).trim().isEmpty) {
          throw _invalid;
        }
        if (_protected(entry.key)) throw _credentials;
        check(entry.value, depth + 1);
      }
    } else if (value is List) {
      for (final item in value) {
        check(item, depth + 1);
      }
    } else if (value is num && !value.isFinite) {
      throw _invalid;
    }
  }

  check(root, 0);
}

// Profile values may contain credentials in their provider URLs. Do not
// apply the global credential filter to those local fields.
void _checkType(String key, dynamic value, JsonMap base) {
  if (value == null || key.split('.').any((part) => part.trim().isEmpty)) {
    throw _invalid;
  }
  dynamic original = base;
  for (final part in key.split('.')) {
    original = original is Map ? original[part] : null;
  }
  if (globalAllowedKeys.contains(key)) {
    if (const ConfigOverrides.empty()
        .setField(key, value)
        .global
        .containsKey(key)) {
      return;
    }
    if (key == 'hosts' || key == 'dns.nameserver-policy') {
      if (value is Map &&
          value.values.every(
            (v) => v is String || v is List && v.every((s) => s is String),
          )) {
        return;
      }
    }
    if (key.startsWith('dns.') &&
        value is List &&
        value.every((s) => s is String) &&
        (original is List ||
            key.endsWith('nameserver') ||
            key == 'dns.fallback' ||
            key == 'dns.fake-ip-filter')) {
      return;
    }
    throw _invalid;
  }
  if (key == 'rules') {
    if (value is! List || value.any((s) => s is! String || s.trim().isEmpty)) {
      throw _invalid;
    }
    return;
  }
  if ((key == 'dns' || key == 'sniffer') && value is Map) {
    for (final child in value.entries) {
      _checkType('$key.${child.key}', child.value, base);
    }
  }
  if (original == null) {
    if (const {
          'proxy-providers',
          'rule-providers',
          'sub-rules',
          'sniffer',
          'dns',
        }.contains(key) &&
        value is Map) {
      return;
    }
    if (const {'proxies', 'proxy-groups', 'listeners'}.contains(key) &&
        value is List) {
      return;
    }
    throw _invalid;
  }
  if (original is bool && value is! bool ||
      original is num && value is! num ||
      original is String && value is! String ||
      original is List && value is! List ||
      original is Map && value is! Map) {
    throw _invalid;
  }
}

ConfigOverrides draftOverrides(
  OverrideSnapshot before,
  EffectiveConfig effective,
  JsonMap args,
) {
  final scope = args['scope'] == 'global' ? null : before.local;
  final set = args['setFields'] as JsonMap? ?? const {};
  final clear = (args['clearFields'] as List?)?.cast<String>() ?? const [];
  final reset = args['resetScope'] as bool;
  final text = args['yamlPatch'] as String?;
  final old = before.overrides.profiles[scope];
  if (scope == null && text != null) {
    throw const McpToolFailure('yamlPatch requires profile scope');
  }
  _inspect(set);
  if (clear.any(_protected)) throw _credentials;
  if (reset && old != null) _inspect(old.fields);
  if ((reset || text != null) && old?.yamlPatch != null) {
    // A reset or wholesale replacement cannot silently drop stored credentials.
    _inspect(loadYaml(old!.yamlPatch!));
  }
  var next = reset ? before.overrides.clearScope(scope) : before.overrides;
  if (scope != null && text != null) {
    if (text.trim().isNotEmpty) {
      final patch = loadYaml(text);
      if (patch is! Map) throw const McpToolFailure('YAML root must be a map');
      _inspect(patch);
      for (final e in patch.entries) {
        if ((e.key as String).contains('.')) throw _invalid;
        _checkType(e.key, e.value, effective.resolved);
      }
    }
    next = next.setYamlPatch(scope, text);
  }
  for (final key in {...clear, ...set.keys}) {
    if (scope == null && !globalOverrideWhitelist.contains(key)) {
      throw const McpToolFailure('Field not permitted in global scope');
    }
    if (scope != null && (key == 'mode' || key == 'rules')) {
      next = next.withoutYamlPatchPath(scope, [key]);
    }
    if (!set.containsKey(key)) {
      if (!globalAllowedKeys.contains(key) &&
          key != 'rules' &&
          old?.fields.containsKey(key) != true &&
          !effective.resolved.containsKey(key.split('.').first)) {
        throw _invalid;
      }
      next = next.clearField(key, scope: scope);
    } else {
      final value = set[key];
      _checkType(key, value, effective.resolved);
      final updated = next.setField(key, value, scope: scope);
      if (identical(updated, next)) throw _invalid;
      next = updated;
    }
  }
  return next;
}

void checkProtectedValues(EffectiveConfig before, EffectiveConfig after) {
  for (final key in ['authentication', 'secret']) {
    if (!deepConfigEquals(before.resolved[key], after.resolved[key])) {
      throw _credentials;
    }
  }
}

// Mirror the VPN options derived from the final document. Only the real
// overrides are ever persisted, not these comparison projections.
Config _project(OverrideSnapshot state, EffectiveConfig effective) {
  final config = state.config;
  final options = settingsVpnOptions(config, document: effective.yaml);
  return config.copyWith(
    vpnProps: config.vpnProps.copyWith(ipv6: options.ipv6),
    patchClashConfig: config.patchClashConfig.copyWith(mixedPort: options.port),
  );
}

SettingsApplyKind estimateOverride(
  OverrideSnapshot start,
  EffectiveConfig before,
  OverrideSnapshot end,
  EffectiveConfig after,
) {
  final projected = settingsApplyKind(
    _project(start, before),
    _project(end, after),
  );
  if (projected == SettingsApplyKind.vpn) return projected;
  return settingsApplyKind(start.config, end.config);
}

JsonMap overrideDiff((EffectiveConfig, EffectiveConfig, bool) documents) {
  String render(EffectiveConfig config) => documents.$3
      ? config.yaml
      : yaml.encode(redactConfigValue('', config.resolved));
  final diff = diffYaml(render(documents.$1), render(documents.$2));
  final changes = diff.onlyChanges;
  return {
    'added': diff.added,
    'removed': diff.removed,
    'truncated': changes.length > 200,
    'lines': [
      for (final line in changes.take(200))
        if (line.change == YamlChange.folded)
          '… ${line.hidden} lines …'
        else
          '${line.sign}${line.text}',
    ],
  };
}
