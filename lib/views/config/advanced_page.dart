import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/yaml.dart' as codec;
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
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

const advancedKeys = {
  'unified-delay',
  'tcp-concurrent',
  'find-process-mode',
  'log-level',
  'global-ua',
  'external-controller',
};

String _yaml(EffectiveConfig effective, bool all) => codec.yaml.encode({
  for (final key in advancedKeys) key: effective.field<dynamic>([key]).value,
});

class AdvancedPage extends StatelessWidget {
  const AdvancedPage({super.key});

  @override
  Widget build(BuildContext context) {
    String t(String zh, String en) => settingsText(context, zh, en);
    return ConfigScopePage(
      title: t('高级设置', 'Advanced'),
      keys: advancedKeys,
      yaml: _yaml,
      builder: _sections,
    );
  }

  List<Widget> _sections(BuildContext context, ConfigScope data) {
    String t(String zh, String en) => settingsText(context, zh, en);
    void show(Widget child) =>
        globalState.showCommonDialog<void>(context: context, child: child);

    Widget toggle(String key, String en) {
      final field = data.config.field<bool>([key]);
      return ConfigSwitchTile(
        title: t(overrideLabels[key]!, en),
        readOnly: data.readOnly,
        onReadOnlyTap: data.onReadOnlyTap,
        value: data.display(field),
        source: field.source,
        onReset: data.reset(key),
        resetLabel: data.resetLabel,
        onChanged: (next) => data.save({key: next}),
      );
    }

    Widget choice(
      String key,
      String en,
      List<(String, String, String)> options,
    ) {
      final field = data.config.field<String>([key]);
      final selected = data.display(field);
      final title = t(overrideLabels[key]!, en);
      return ConfigSelectTile(
        title: title,
        readOnly: data.readOnly,
        onReadOnlyTap: data.onReadOnlyTap,
        value:
            options.where((item) => item.$3 == selected).firstOrNull?.$1 ??
            selected,
        source: field.source,
        onReset: data.reset(key),
        resetLabel: data.resetLabel,
        onTap: () => show(
          ConfigOptionDialog<String>(
            title: title,
            selected: selected,
            options: options,
            resetLabel: data.resetLabel,
            onReset: data.reset(key),
            onSelect: (next) => data.save({key: next}),
          ),
        ),
      );
    }

    final controlScope = data.globalFieldScope('external-controller');
    final controller = controlScope.config.field<String>([
      'external-controller',
    ]);
    final originalController = controller.sourceValue;
    final ua = data.config.field<String>(['global-ua']);
    final uaTitle = t(overrideLabels['global-ua']!, 'Global user agent');

    return [
      ConfigSection.general(t('通用设置', 'General settings'), [
        const _TestUrl(),
        ConfigSwitchTile(
          title: t(
            overrideLabels['external-controller']!,
            'Local control port',
          ),
          subtitle: t(
            '仅限本机 127.0.0.1 调试访问',
            'Loopback 127.0.0.1 debugging access only',
          ),
          source: controller.source,
          readOnly: controlScope.readOnly,
          value: isControllerAddress(controller.value),
          onReset: controlScope.reset('external-controller'),
          resetLabel: controlScope.resetLabel,
          onChanged: (value) {
            final address =
                originalController != null &&
                    isControllerAddress(originalController)
                ? originalController
                : '127.0.0.1:9090';
            controlScope.save({'external-controller': value ? address : ''});
          },
        ),
      ]),
      if (data.hasProfile) ...[
        data.profileSection(
          context,
          title: t('订阅内核配置', 'Profile core settings'),
          rows: [
            toggle('unified-delay', 'Unified delay'),
            toggle('tcp-concurrent', 'Concurrent TCP connections'),
            choice('find-process-mode', 'Process matching', [
              (
                t('严格匹配', 'Strict'),
                t('strict · 仅在规则需要时匹配，推荐', 'strict · Match on demand (recommended)'),
                'strict',
              ),
              (
                t('始终匹配', 'Always'),
                t('always · 每次连接都查找进程', 'always · Look up every connection'),
                'always',
              ),
              (
                t('关闭', 'Off'),
                t('off · 不查找进程', 'off · Skip process lookup'),
                'off',
              ),
            ]),
            choice('log-level', 'Log level', [
              (t('静默', 'Silent'), t('silent · 不记录日志', 'silent · No logs'), 'silent'),
              (t('错误', 'Error'), t('error · 只记录错误', 'error · Errors only'), 'error'),
              (
                t('警告', 'Warning'),
                t('warning · 记录警告和错误', 'warning · Warnings and errors'),
                'warning',
              ),
              (
                t('信息', 'Info'),
                t('info · 包含日常连接信息', 'info · Include connections'),
                'info',
              ),
              (
                t('调试', 'Debug'),
                t('debug · 包含详细排查信息', 'debug · Include diagnostics'),
                'debug',
              ),
            ]),
            ConfigSelectTile(
              title: uaTitle,
              readOnly: data.readOnly,
              onReadOnlyTap: data.onReadOnlyTap,
              source: ua.source,
              value: commonAgents.contains(data.display(ua))
                  ? data.display(ua)
                  : t('自定义', 'Custom'),
              onReset: data.reset('global-ua'),
              resetLabel: data.resetLabel,
              onTap: () => show(
                AdvancedInputDialog(
                  title: uaTitle,
                  kind: AdvancedInput.agent,
                  initial: ua.value,
                  resetLabel: data.resetLabel,
                  onReset: data.reset('global-ua'),
                  onSave: (value) => data.save({'global-ua': value}),
                ),
              ),
            ),
          ],
        ),
      ],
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
      ref
          .read(appSettingProvider.notifier)
          .update((s) => s.copyWith(testUrl: value));
      showSettingsMessage(t('本机测速链接已保存', 'Device test URL saved'));
    }

    return ConfigSelectTile(
      title: title,
      subtitle: endpoint == null
          ? t('请检查链接', 'Check URL')
          : '${endpoint.scheme}://${endpoint.host}',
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
    );
  }
}
