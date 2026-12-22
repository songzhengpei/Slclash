import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/providers/override_scope.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'advanced_editors.dart';
import 'config_dialogs.dart';
import 'config_field_tile.dart';
import 'config_scope_page.dart';
import 'override_labels.dart';
import 'yaml_override_actions.dart';

const advancedKeys = {
  'unified-delay',
  'tcp-concurrent',
  'find-process-mode',
  'keep-alive-interval',
  'log-level',
  'geodata-loader',
  'global-ua',
};

class AdvancedPage extends StatelessWidget {
  const AdvancedPage({super.key});

  @override
  Widget build(BuildContext context) {
    String t(String zh, String en) => settingsText(context, zh, en);
    return ConfigScopePage(
      title: t('高级设置', 'Advanced'),
      keys: advancedKeys,
      clearMessage: (all) {
        final scope = all ? t('所有订阅共用', 'shared') : t('当前订阅', 'current profile');
        return t(
          '仅清空$scope的高级设置覆写，保留覆写 YAML、DNS、网络和端口设置。',
          'Clear only $scope advanced overrides? Keep override YAML, DNS, network and port settings.',
        );
      },
      builder: _sections,
    );
  }

  List<Widget> _sections(BuildContext context, ConfigScope data) {
    String t(String zh, String en) => settingsText(context, zh, en);
    void show(Widget child) => globalState.showCommonDialog<void>(context: context, child: child);
    Widget toggle(String key, String en) {
      final field = data.config.field<bool>([key]);
      return ConfigSwitchTile(
        title: t(overrideLabels[key]!, en),
        subtitle: key,
        value: field.value,
        source: field.source,
        onReset: data.reset(key),
        onChanged: (next) => data.save({key: next}),
      );
    }

    Widget choice(String key, String en, List<(String, String, String)> options) {
      final field = data.config.field<String>([key]);
      final title = t(overrideLabels[key]!, en);
      return ConfigSelectTile(
        title: title,
        subtitle: key,
        value: options.where((item) => item.$3 == field.value).firstOrNull?.$1 ?? field.value,
        source: field.source,
        onReset: data.reset(key),
        onTap: () => show(
          ConfigOptionDialog<String>(
            title: title,
            selected: field.value,
            options: options,
            resetLabel: data.resetLabel,
            onReset: data.reset(key),
            onSelect: (next) => data.save({key: next}),
          ),
        ),
      );
    }

    Widget input(String key, String title, AdvancedInput kind, String summary, EffectiveField field) {
      return ConfigSelectTile(
        title: title,
        subtitle: key,
        source: field.source,
        value: summary,
        onReset: data.reset(key),
        onTap: () => show(
          AdvancedInputDialog(
            title: title,
            kind: kind,
            initial: '${field.value}',
            resetLabel: data.resetLabel,
            onReset: data.reset(key),
            onSave: (value) => data.save({key: kind == AdvancedInput.interval ? int.parse(value) : value}),
          ),
        ),
      );
    }

    final interval = data.config.field<int>(['keep-alive-interval']);
    final ua = data.config.field<String>(['global-ua']);
    return [
      ConfigSection(t('连接与性能', 'Connections & performance'), [
        toggle('unified-delay', 'Unified delay'),
        toggle('tcp-concurrent', 'Concurrent TCP connections'),
        choice('find-process-mode', 'Process matching', [
          (
            t('严格匹配', 'Strict'),
            t('strict · 仅在规则需要时匹配，推荐', 'strict · Match on demand (recommended)'),
            'strict',
          ),
          (t('始终匹配', 'Always'), t('always · 每次连接都查找进程', 'always · Look up every connection'), 'always'),
          (t('关闭', 'Off'), t('off · 不查找进程', 'off · Skip process lookup'), 'off'),
        ]),
        input(
          'keep-alive-interval',
          t('保活间隔', 'Keep-alive interval'),
          AdvancedInput.interval,
          interval.value == 0 ? t('关闭', 'Off') : t('${interval.value} 秒', '${interval.value} s'),
          interval,
        ),
      ]),
      ConfigSection(t('日志与内核参数', 'Logging & core options'), [
        choice('log-level', 'Log level', [
          (t('静默', 'Silent'), t('silent · 不记录日志', 'silent · No logs'), 'silent'),
          (t('错误', 'Error'), t('error · 只记录错误', 'error · Errors only'), 'error'),
          (t('警告', 'Warning'), t('warning · 记录警告和错误', 'warning · Warnings and errors'), 'warning'),
          (t('信息', 'Info'), t('info · 包含日常连接信息', 'info · Include connections'), 'info'),
          (t('调试', 'Debug'), t('debug · 包含详细排查信息', 'debug · Include diagnostics'), 'debug'),
        ]),
        choice('geodata-loader', 'Geodata loader', [
          (
            t('省内存模式', 'Low memory'),
            t('memconservative · 推荐', 'memconservative · Recommended'),
            'memconservative',
          ),
          (t('标准模式', 'Standard'), t('standard · 使用标准加载方式', 'standard · Standard loading'), 'standard'),
        ]),
        input(
          'global-ua',
          t('全局用户代理（UA）', 'Global user agent'),
          AdvancedInput.agent,
          commonAgents.contains(ua.value) ? ua.value : t('自定义', 'Custom'),
          ua,
        ),
      ]),
      if (data.all) const _TestUrl() else _YamlSection(data.effective.scopeKey),
    ];
  }
}

class _TestUrl extends ConsumerWidget {
  const _TestUrl();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final url = ref.watch(appSettingProvider.select((s) => s.testUrl));
    final endpoint = testEndpoint(url);
    final title = t('测速链接', 'Test URL');
    void save(String value) {
      if (!context.mounted) return;
      ref.read(appSettingProvider.notifier).update((s) => s.copyWith(testUrl: value));
      globalState.showNotifier(t('本机测速链接已保存', 'Device test URL saved'));
    }

    return ConfigSection(t('测速（本机）', 'Speed test (device)'), [
      ConfigSelectTile(
        title: title,
        subtitle: endpoint == null ? t('请检查链接', 'Check URL') : '${endpoint.scheme}://${endpoint.host}',
        subtitleLines: 1,
        onTap: () => globalState.showCommonDialog<void>(
          context: context,
          child: AdvancedInputDialog(
            kind: AdvancedInput.url,
            title: title,
            initial: url,
            resetLabel: t('恢复默认', 'Restore default'),
            onReset: () => save(defaultTestUrl),
            onSave: save,
          ),
        ),
      ),
    ]);
  }
}

class _YamlSection extends ConsumerWidget {
  const _YamlSection(this.owner);
  final String? owner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider);
    final scope = ref.watch(overrideScopeProvider);
    String t(String zh, String en) => settingsText(context, zh, en);
    if (profile == null || scope.isLoading) return const LinearProgressIndicator();
    if (scope.hasError || scope.value != owner) {
      return TextButton(
        onPressed: () => ref.invalidate(overrideScopeProvider),
        child: Text(t('无法读取订阅，点此重试', 'Unable to read profile. Retry')),
      );
    }
    final actions = YamlOverrideActions(ref, profile, owner);
    final patch = ref.watch(configOverridesProvider).profiles[owner]?.yamlPatch;
    Future<void> clear() async {
      if (owner == null ||
          !await confirmOverrideAction(
            context,
            t('清除覆写 YAML', 'Clear override YAML'),
            t('仅清除当前订阅手写的覆写 YAML，保留其他设置。', 'Clear only the manual YAML patch for this profile?'),
          )) {
        return;
      }
      if (!context.mounted ||
          ref.read(currentProfileProvider) != profile ||
          ref.read(overrideScopeProvider).asData?.value != owner) {
        return;
      }
      final overrides = ref.read(configOverridesProvider);
      if (overrides.profiles[owner]?.yamlPatch == patch) {
        ref.read(configOverridesProvider.notifier).value = overrides.setYamlPatch(owner!, null);
      }
    }

    return ConfigSection(t('配置源码与高级覆写', 'Source & advanced overrides'), [
      ConfigSelectTile(
        title: t('查看最终生效 YAML', 'View effective YAML'),
        subtitle: t('查看合成后的完整运行配置', 'View the merged runtime configuration'),
        onTap: () => actions.view(original: false),
      ),
      ConfigSelectTile(
        title: t('查看订阅原文', 'View profile source'),
        subtitle: t('只读查看未修改的订阅源文件', 'Read the original profile file'),
        onTap: () => actions.view(original: true),
      ),
      ConfigSelectTile(
        title: t('覆写 YAML（高级）', 'Override YAML (advanced)'),
        subtitle: t('补充编辑其余 Mihomo 高级字段（仅当前订阅）', 'Edit other Mihomo fields for this profile only'),
        value: patch == null ? t('未设置', 'Not set') : t('已配置', 'Configured'),
        source: patch == null ? null : FieldSource.profileOverride,
        onReset: patch == null ? null : clear,
        onTap: actions.edit,
      ),
    ]);
  }
}
