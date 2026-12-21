import 'package:fl_clash/views/config/runtime_field_spec.dart';

// The path inventory has no selected protocol. In the branch report, use
// the actual draft being exercised, including the parent protocol and plugin.
String runtimeControlKind(RuntimeFieldSpec spec, String type) {
  return runtimeManaged(spec.root, spec.path)
      ? '只读'
      : spec.rule
      ? '规则条件与引用'
      : spec.protocolSelector || spec.snellSelector
      ? '分支切换'
      : spec.pattern == 'proxies/*/network' && spec.root.isEmpty
      ? '协议选项或网络 ID'
      : spec.pattern == 'proxies/*/server'
      ? '主机名或 IP'
      : spec.pattern == 'listeners/*/listen'
      ? '监听 IP'
      : spec.pattern == 'rule-providers/*/payload/*'
      ? '按行为选择域名、CIDR 或规则'
      : spec.resolver
      ? '解析地址'
      : spec.port
      ? '端口'
      : spec.range
      ? '端口范围'
      : spec.endpoint
      ? '监听地址'
      : spec.pattern == 'proxies/*/hop-interval' && spec.schema == 'string'
      ? '秒数或范围'
      : spec.unit != null
      ? '数值（${spec.unit}）'
      : spec.choices != null
      ? '选项'
      : spec.references != null
      ? '引用'
      : spec.named || spec.provider
      ? '协议编辑器'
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
}
