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
import 'config/config_hierarchy.dart';

class McpSettingsPage extends ConsumerWidget {
  const McpSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(mcpControllerProvider);
    final state = !service.settings.enabled && service.settings.allowLan
        ? service.withAddresses(
            ref.watch(mcpLanPreviewProvider).asData?.value ?? const [],
          )
        : service;
    final controller = ref.read(mcpControllerProvider.notifier);
    final settings = state.settings;
    final surge = SurgeTheme.of(context);
    final typography = context.typography;
    final rowTitle = typography.rowTitle.copyWith(color: surge.textPrimary);
    final detail = typography.supporting.copyWith(color: surge.textSecondary);
    final lan = settings.allowLan;
    final protected = settings.bearerToken.isNotEmpty;
    final port = settings.port;
    final active = settings.enabled;
    String t(String zh, String en) => settingsText(context, zh, en);

    final status = switch (state.status) {
      McpStatus.running =>
        lan
            ? t('运行中 · 局域网 :$port', 'Running · LAN :$port')
            : t('运行中 · 127.0.0.1:$port', 'Running · 127.0.0.1:$port'),
      McpStatus.starting => t('正在启动…', 'Starting…'),
      McpStatus.stopped =>
        state.ready ? t('未开启', 'Off') : t('正在读取设置…', 'Loading settings…'),
      McpStatus.error => switch (state.errorCode) {
        McpErrorCode.lanResetSaveFailed => t(
          '免密局域网服务未开启，关闭状态未能保存，请重试',
          'Passwordless LAN service stayed off, but the disabled state could not be saved. Try again.',
        ),
        McpErrorCode.loadFailed => t(
          '无法读取 MCP 设置，服务未开启',
          'Could not load MCP settings. Service stayed off.',
        ),
        McpErrorCode.saveFailed => t(
          'MCP 设置未保存，服务已停止，请重试',
          'MCP settings were not saved. Service stopped; try again.',
        ),
        McpErrorCode.portInUse => t(
          '无法监听端口 $port，请检查端口是否被占用',
          'Could not listen on port $port. Check if it is already in use.',
        ),
        McpErrorCode.startFailed => t(
          'MCP 服务启动失败，请重试',
          'Failed to start MCP service. Try again.',
        ),
        null => state.error ?? t('启动失败', 'Failed to start'),
      },
    };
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

    Widget toggleRow(
      String title,
      String? subtitle,
      bool value,
      ValueChanged<bool> change,
    ) {
      return MergeSemantics(
        child: Semantics(
          toggled: value,
          enabled: state.ready,
          child: InkWell(
            onTap: state.ready ? () => change(!value) : null,
            child: Container(
              constraints: BoxConstraints(minHeight: subtitle == null ? 51 : 62),
              padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
              child: Row(
                spacing: 12,
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 3,
                      children: [
                        Text(title, style: rowTitle),
                        if (subtitle != null) Text(subtitle, style: detail),
                      ],
                    ),
                  ),
                  ExcludeSemantics(
                    child: IgnorePointer(
                      child: SurgeSwitch(
                        glass: true,
                        value: value,
                        onChanged: state.ready ? change : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget editRow(String title, String value, {bool secret = false}) {
      return InkWell(
        onTap: state.ready
            ? () async {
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
              }
            : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 51),
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
          child: Row(
            spacing: 8,
            children: [
              Expanded(child: Text(title, style: rowTitle)),
              Text(value, style: detail),
              SlIcon(
                SurgeIcons.chevronRight,
                size: 18,
                color: surge.textSecondary,
              ),
            ],
          ),
        ),
      );
    }

    Widget copyRow({
      required String title,
      String? subtitle,
      String? semanticsLabel,
      required VoidCallback onTap,
    }) {
      return InkWell(
        onTap: state.ready ? onTap : null,
        child: Container(
          constraints: BoxConstraints(minHeight: subtitle == null ? 51 : 62),
          padding: const EdgeInsets.fromLTRB(16, 10, 14, 10),
          child: Row(
            spacing: 12,
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Text(title, style: rowTitle),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        semanticsLabel: semanticsLabel,
                        style: detail,
                        textDirection: TextDirection.ltr,
                      ),
                  ],
                ),
              ),
              SlIcon(SurgeIcons.copy, size: 19, color: surge.primary),
            ],
          ),
        ),
      );
    }

    return CommonScaffold(
      title: t('MCP 服务', 'MCP service'),
      backgroundColor: surge.background,
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          32 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          ConfigSection(t('连接设置', 'Connection'), [
            toggleRow(
              t('启用 MCP 服务', 'Enable MCP'),
              status,
              settings.enabled,
              (value) => controller.update(enabled: value),
            ),
            ConfigEmphasisGroup(
              dimmed: !active,
              children: [
                toggleRow(
                  t('允许局域网访问', 'Allow LAN access'),
                  !lan
                      ? null
                      : state.lanIps.isEmpty
                      ? t('未获取到局域网地址', 'No LAN address available')
                      : state.lanIps.join(' · '),
                  lan,
                  (value) => controller.update(allowLan: value),
                ),
                editRow(portTitle, '$port'),
                editRow(
                  tokenTitle,
                  protected ? '••••••' : t('未设置', 'Not set'),
                  secret: true,
                ),
              ],
            ),
          ]),
          AnimatedOpacity(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            opacity: active ? 1 : .58,
            child: ConfigSection(t('接入桌面端', 'Desktop connection'), [
              copyRow(
                title: t('复制连接地址', 'Copy URL'),
                subtitle: state.url
                    .replaceFirst('//', '//\u200b')
                    .replaceFirst(':$port', '\u200b:$port'),
                semanticsLabel: state.url,
                onTap: () => copy(state.url),
              ),
              copyRow(
                title: t('复制 MCP 配置 JSON', 'Copy MCP JSON'),
                onTap: () => copy(
                  controller.copyableClientConfig(
                    hostOverride: state.recommendedHost,
                  ),
                ),
              ),
            ]),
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
                    dialogGlass: true,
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
