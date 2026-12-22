import 'dart:convert';
import 'dart:math';

import 'package:fl_clash/services/agent/mcp_controller.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config/config_dialogs.dart';

class McpSettingsPage extends ConsumerWidget {
  const McpSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(mcpControllerProvider);
    final controller = ref.read(mcpControllerProvider.notifier);
    final settings = state.settings;
    final surge = SurgeTheme.of(context);
    final typography = context.typography;
    final rowTitle = typography.rowTitle.copyWith(color: surge.textPrimary);
    final detail = typography.supporting.copyWith(color: surge.textSecondary);
    final logs = ref.watch(mcpLogCountProvider);
    final lan = settings.allowLan;
    final protected = settings.bearerToken.isNotEmpty;
    final port = settings.port;
    String t(String zh, String en) => settingsText(context, zh, en);

    final status = switch (state.status) {
      McpStatus.running =>
        lan
            ? t('运行中 · 局域网 :$port', 'Running · LAN :$port')
            : t('运行中 · 127.0.0.1:$port', 'Running · 127.0.0.1:$port'),
      McpStatus.starting => t('正在启动…', 'Starting…'),
      McpStatus.stopped =>
        state.ready ? t('未开启', 'Off') : t('正在读取设置…', 'Loading settings…'),
      McpStatus.error => state.error ?? t('启动失败', 'Failed to start'),
    };
    final warning = lan && !protected
        ? t(
            '当前局域网免密访问，可远程操控代理与修改配置，且应用重启后不会自动开启；仅建议在可信 Wi-Fi 下使用',
            'Anyone on the LAN can control the proxy and change settings without a token. '
                'The service stays off after an app restart. Use only on trusted Wi-Fi.',
          )
        : null;
    final portTitle = t('监听端口', 'Listening port');
    final tokenTitle = t('访问密钥', 'Access token');

    Future<void> copy(String text) async {
      try {
        await Clipboard.setData(ClipboardData(text: text));
        if (context.mounted) showSettingsMessage(t('已复制', 'Copied'));
      } catch (_) {
        if (context.mounted) {
          showSettingsMessage(t('复制失败，请重试', 'Could not copy. Try again.'));
        }
      }
    }

    Widget toggle(
      String title,
      String? subtitle,
      bool value,
      ValueChanged<bool> change,
    ) {
      return MergeSemantics(
        // Service errors and LAN address lists can span more than two lines.
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          minTileHeight: subtitle == null ? 52 : 64,
          title: Text(title, style: rowTitle),
          subtitle: subtitle == null ? null : Text(subtitle, style: detail),
          enabled: state.ready,
          trailing: Switch(
            value: value,
            onChanged: state.ready ? change : null,
          ),
          onTap: () => change(!value),
        ),
      );
    }

    Widget edit(String title, String value, {bool secret = false}) {
      return SurgeListTile(
        title: title,
        dense: true,
        showChevron: true,
        showDivider: false,
        enabled: state.ready,
        trailing: Text(value, style: detail),
        onTap: () async {
          final draft = await _edit(
            context,
            title,
            secret ? settings.bearerToken : '$port',
            secret: secret,
          );
          if (draft == null || !context.mounted) return;
          if (secret) {
            await controller.update(bearerToken: draft);
          } else {
            await controller.update(port: int.parse(draft));
          }
        },
      );
    }

    final icon = SlIcon(SurgeIcons.copy, size: 19, color: surge.primary);
    final divider = Divider(
      height: 0,
      thickness: surge.spacing.hairline,
      color: surge.separator,
      indent: 16,
    );
    return CommonScaffold(
      title: t('AI / MCP 服务', 'AI / MCP service'),
      backgroundColor: surge.background,
      body: ListView(
        padding: EdgeInsets.only(
          top: 12,
          bottom: MediaQuery.paddingOf(context).bottom + 12,
        ),
        children: [
          SurgeSection(
            title: t('连接设置', 'Connection'),
            footer: warning,
            children: [
              toggle(
                t('启用 MCP 服务', 'Enable MCP'),
                status,
                settings.enabled,
                (value) => controller.update(enabled: value),
              ),
              divider,
              toggle(
                t('允许局域网访问', 'Allow LAN access'),
                !lan
                    ? null
                    : state.lanIps.isEmpty
                    ? t('未获取到局域网地址', 'No LAN address available')
                    : state.lanIps.join(' · '),
                lan,
                (value) => controller.update(allowLan: value),
              ),
              divider,
              edit(portTitle, '$port'),
              divider,
              edit(
                tokenTitle,
                protected ? '••••••' : t('未设置', 'Not set'),
                secret: true,
              ),
            ],
          ),
          SurgeSection(
            title: t('接入桌面端', 'Desktop connection'),
            footer: t(
              '${controller.toolCount} 个工具 · ${controller.promptCount} 个诊断模板 · 已缓存 $logs 条日志',
              '${controller.toolCount} tools · ${controller.promptCount} prompts · $logs buffered logs',
            ),
            children: [
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                minTileHeight: 64,
                title: Text(t('复制连接地址', 'Copy URL'), style: rowTitle),
                subtitle: Text(
                  // Give line breaks at the host boundaries priority over splitting the IP.
                  state.url
                      .replaceFirst('//', '//\u200b')
                      .replaceFirst(':$port', '\u200b:$port'),
                  semanticsLabel: state.url,
                  style: detail,
                  textDirection: TextDirection.ltr,
                ),
                trailing: icon,
                enabled: state.ready,
                onTap: () => copy(state.url),
              ),
              divider,
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                minTileHeight: protected ? 64 : 52,
                title: Text(
                  t('复制 MCP 配置 JSON', 'Copy MCP JSON'),
                  style: rowTitle,
                ),
                subtitle: protected
                    ? Text(
                        t(
                          '包含访问密钥，请勿分享',
                          'Includes your token. Keep it private.',
                        ),
                        style: detail,
                      )
                    : null,
                trailing: icon,
                enabled: state.ready,
                onTap: () => copy(controller.copyableClientConfig()),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<String?> _edit(
    BuildContext context,
    String title,
    String initial, {
    required bool secret,
  }) {
    final field = GlobalKey<FormFieldState<String>>();
    var hidden = secret;
    String t(String zh, String en) => settingsText(context, zh, en);

    return globalState.showCommonDialog<String>(
      context: context,
      child: StatefulBuilder(
        builder: (dialog, update) {
          void save() {
            final input = field.currentState!;
            if (input.validate()) Navigator.pop(dialog, input.value!.trim());
          }

          void generate() {
            final random = Random.secure();
            final bytes = List.generate(24, (_) => random.nextInt(256));
            field.currentState!.didChange(base64UrlEncode(bytes));
          }

          return CommonDialog(
            title: title,
            wide: true,
            actions: configDialogActions(
              dialog,
              confirm: t('保存', 'Save'),
              onSave: save,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  key: field,
                  initialValue: initial,
                  keyboardType: secret
                      ? TextInputType.visiblePassword
                      : TextInputType.number,
                  obscureText: hidden,
                  autocorrect: false,
                  enableSuggestions: false,
                  enableIMEPersonalizedLearning: false,
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => save(),
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  decoration: surgeInputDecoration(
                    dialog,
                    dialogGlass: useR50,
                    hintText: secret ? 'Bearer Token' : '17899',
                    helperText: secret
                        ? t(
                            '留空即可免密访问',
                            'Leave blank for access without a token',
                          )
                        : t('可用范围 1024–65535', 'Range 1024–65535'),
                    suffixIcon: !secret
                        ? null
                        : IconButton(
                            tooltip: hidden
                                ? t('显示密钥', 'Show token')
                                : t('隐藏密钥', 'Hide token'),
                            onPressed: () => update(() => hidden = !hidden),
                            icon: SlIcon(
                              hidden
                                  ? SurgeIcons.visibility
                                  : SurgeIcons.visibilityOff,
                              size: 20,
                            ),
                          ),
                  ).copyWith(errorMaxLines: 3, helperMaxLines: 3),
                  validator: (raw) {
                    final text = raw?.trim() ?? '';
                    if (secret) {
                      return McpSettings.validToken(text)
                          ? null
                          : t(
                              '请使用英文、数字或半角符号',
                              'Use printable ASCII characters',
                            );
                    }
                    final port = int.tryParse(text, radix: 10);
                    return port != null && McpSettings.validPort(port)
                        ? null
                        : t(
                            '请输入 1024–65535 的端口',
                            'Enter a port from 1024 to 65535',
                          );
                  },
                ),
                if (secret)
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: generate,
                        child: Text(t('生成随机密钥', 'Generate token')),
                      ),
                      TextButton(
                        onPressed: () => field.currentState!.didChange(''),
                        child: Text(t('清空', 'Clear')),
                      ),
                    ],
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
