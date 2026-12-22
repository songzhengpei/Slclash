import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/input.dart' show SurgeField, surgeInputDecoration;
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:flutter/material.dart';

import 'config_dialogs.dart';

const commonAgents = ['SlClash', 'clash.meta', 'clash-verge/v2.4.2'];

Uri? testEndpoint(String text) {
  final uri = Uri.tryParse(text);
  if (uri == null ||
      !{'http', 'https'}.contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.host.contains('%') ||
      uri.port > 65535 ||
      uri.port == 0 ||
      RegExp(r'[\s\\]').hasMatch(text)) {
    return null;
  }
  return uri;
}

enum AdvancedInput { interval, agent, url }

class AdvancedInputDialog extends StatefulWidget {
  const AdvancedInputDialog({
    super.key,
    required this.kind,
    required this.title,
    required this.initial,
    required this.resetLabel,
    required this.onReset,
    required this.onSave,
  });

  final AdvancedInput kind;
  final String title, initial, resetLabel;
  final VoidCallback? onReset;
  final ValueChanged<String> onSave;

  @override
  State<AdvancedInputDialog> createState() => _AdvancedInputDialogState();
}

class _AdvancedInputDialogState extends State<AdvancedInputDialog> {
  late final input = TextEditingController(text: widget.initial);
  String? error;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  String t(String zh, String en) => settingsText(context, zh, en);

  void save() {
    final value = input.text.trim();
    final message = switch (widget.kind) {
      AdvancedInput.interval when !RegExp(r'^\d+$').hasMatch(value) || (int.tryParse(value) ?? 3601) > 3600 =>
        t('请输入 0–3600 之间的整数', 'Enter a whole number from 0 to 3600'),
      AdvancedInput.agent when !isSafeGlobalUa(value) => t(
        '请填写单行文本，不含账号或密钥',
        'Enter one line without credentials',
      ),
      AdvancedInput.url when testEndpoint(value) == null => t(
        '请输入有效的 HTTP 或 HTTPS 链接',
        'Enter a valid HTTP or HTTPS URL',
      ),
      _ => null,
    };
    if (message != null) {
      setState(() => error = message);
      return;
    }
    Navigator.pop(context);
    widget.onSave(value);
  }

  @override
  Widget build(BuildContext context) {
    final interval = widget.kind == AdvancedInput.interval;
    final agent = widget.kind == AdvancedInput.agent;
    return CommonDialog(
      title: widget.title,
      actions: configDialogActions(
        context,
        onSave: save,
        resetLabel: widget.resetLabel,
        onReset: widget.onReset,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          if (agent)
            SurgeField(
              label: t('常用值', 'Presets'),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final preset in commonAgents)
                    ActionChip(
                      label: Text(preset),
                      onPressed: () => setState(() {
                        input.text = preset;
                        error = null;
                      }),
                    ),
                ],
              ),
            ),
          SurgeField(
            label: switch (widget.kind) {
              AdvancedInput.interval => t('间隔（秒）', 'Interval (seconds)'),
              AdvancedInput.agent => t('自定义 UA', 'Custom UA'),
              AdvancedInput.url => t('链接地址', 'URL'),
            },
            helperText: interval ? t('填 0 关闭保活', 'Enter 0 to disable keep-alive') : null,
            child: TextField(
              controller: input,
              enableSuggestions: false,
              autocorrect: false,
              minLines: 1,
              maxLines: interval ? 1 : 3,
              keyboardType: interval
                  ? TextInputType.number
                  : agent
                  ? TextInputType.text
                  : TextInputType.url,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => save(),
              onChanged: error == null ? null : (_) => setState(() => error = null),
              decoration: surgeInputDecoration(
                context,
                dialogGlass: useR50,
              ).copyWith(errorText: error, errorMaxLines: 4),
            ),
          ),
        ],
      ),
    );
  }
}
