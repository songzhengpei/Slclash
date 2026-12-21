import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/services/mihomo_config/runtime_config_patch.dart';
import 'package:fl_clash/services/mihomo_config/runtime_defaults.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/runtime_evidence.dart';
import 'package:fl_clash/services/mihomo_config/runtime_schema.dart';
import 'package:fl_clash/views/config/runtime_field_spec.dart';
import 'package:flutter_test/flutter_test.dart';

String _policy(List<String> p) {
  if (platformField(p)) return '平台托管';
  if (p.length == 3 && p.first.endsWith('-providers') && p.last == 'path')
    return 'HTTP 缓存托管';
  if (p.first == 'dns' &&
      p.length > 1 &&
      slclashOwnedDnsFields.contains(p[1])) {
    if (p.last == 'ipv6') return 'DNS 来源 + 顶层 IPv6 约束';
    return 'DNS 来源';
  }
  if (p.length == 1) {
    if (p.first == 'mixed-port') return '缺失或零时自动避让';
    if ({'allow-lan', 'external-controller'}.contains(p.first)) return '安全默认';
    if (inheritedScalars.contains(p.first)) return '明写优先，缺失补全';
  }
  if (p.first == 'geox-url') return '缺失补应用资源';
  if ({'rules', 'proxy-groups'}.contains(p.first)) return '继承或订阅专页合成';
  return '继承';
}

void main() {
  test(
    'field-by-field inventory matches decoders, controls and Go evidence',
    () {
      final data = jsonDecode(
        File('core/testdata/runtime_contract.json').readAsStringSync(),
      )['evidence'];
      final out = StringBuffer(
        '路径\t类型\t图形编辑\t缺省（RawConfig）\t合成策略\t证据上限\t协议分支\n',
      );
      final rows = <String>{};
      void add(String path, String type) {
        if (!rows.add(path)) return;
        final p = path.split('/');
        final policy = _policy(p);
        final spec = RuntimeFieldSpec({}, p);
        final control = policy == '平台托管'
            ? '只读'
            : spec.rule
            ? '规则'
            : spec.resolver
            ? '解析地址'
            : spec.port
            ? '端口'
            : spec.range
            ? '端口范围'
            : spec.endpoint
            ? '监听地址'
            : spec.unit != null
            ? '数值（${spec.unit}）'
            : spec.choices != null
            ? '选项'
            : spec.references != null
            ? '引用'
            : spec.named || spec.provider
            ? '具名对象'
            : const {
                    'bool': '开关',
                    'string': '文本',
                    'int': '整数',
                    'number': '数字',
                    'map': '对象',
                    'list': '列表',
                    'any': '按值类型',
                  }[type] ??
                  type;
        String evidence = '预计';
        for (final entry in const {
          'live': '运行',
          'parsed': '解析',
          'matchesParsed': '仅比对',
          'parsedCounts': '仅计数',
        }.entries) {
          if (containsPath(data[entry.key], p) &&
              valueAt(data[entry.key], p) is! Map) {
            evidence = entry.value;
            break;
          }
        }
        final fallback = valueAt(runtimeDefaults, p);
        final initial = !containsPath(runtimeDefaults, p)
            ? '未声明'
            : fallback is Map
            ? '对象'
            : fallback is List
            ? '列表（${fallback.length}）'
            : jsonEncode(fallback);
        final variants = runtimeProtocolFields[p.take(p.length - 1).join('/')];
        final protocols =
            variants?.entries
                .where((e) => e.value.containsKey(p.last))
                .map((e) => e.key)
                .join(',') ??
            '';
        out.writeln(
          [
            path,
            type,
            control,
            initial,
            policy,
            evidence,
            protocols.isEmpty ? '—' : protocols,
          ].join('\t'),
        );
      }

      for (final group in runtimeSchema.entries) {
        for (final field in group.value.entries) {
          add(
            [if (group.key.isNotEmpty) group.key, field.key].join('/'),
            field.value,
          );
        }
      }
      for (final item in runtimeItemTypes.entries) {
        add('${item.key}/*', item.value);
      }
      final file = File('docs/runtime-audit/field-inventory.tsv');
      if (Platform.environment['SLCLASH_RECORD_FIELDS'] == '1')
        file.writeAsStringSync(out.toString());
      expect(file.readAsStringSync(), out.toString());
    },
  );
}
