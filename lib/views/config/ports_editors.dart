import 'package:fl_clash/services/mihomo_config/config_overrides.dart';

import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/typography/config_typography.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/input.dart'
    show SurgeField, surgeInputDecoration;
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';

import 'authentication_mask.dart';
import 'config_dialogs.dart';
import 'config_scope_page.dart';

class PortsEditors {
  const PortsEditors(this.context, this.data);

  final BuildContext context;
  final ConfigScope data;

  String _t(String zh, String en) => settingsText(context, zh, en);

  void mixed(String title, int initial) {
    final form = GlobalKey<FormState>();
    final occupied = <int>{
      for (final config in {data.config, data.effective})
        for (final key in ['port', 'socks-port'])
          config.field<int>([key]).value,
    };
    var input = '$initial';
    String? error(String? text) {
      final raw = text?.trim() ?? '';
      final port = RegExp(r'^[0-9]+$').hasMatch(raw) ? int.tryParse(raw) : null;
      if (port == null || !isProxyPort(port)) {
        return _t(
          '请输入 0 或 1024–65535 的端口',
          'Enter 0 or a port from 1024 to 65535',
        );
      }
      if (port != 0 && occupied.contains(port)) {
        return _t('该端口已用于 HTTP 或 SOCKS 代理', 'Already used by HTTP or SOCKS');
      }
      return null;
    }

    globalState.showCommonDialog<void>(
      context: context,
      child: Builder(
        builder: (dialog) => CommonDialog(
          title: title,
          titleAction: configDialogResetAction(
            dialog,
            resetLabel: data.resetLabel,
            onReset: data.reset('mixed-port'),
          ),
          actions: configDialogActions(
            dialog,
            onSave: () {
              if (!form.currentState!.validate()) return;
              Navigator.pop(dialog);
              final port = int.parse(input.trim());
              if (port != initial) data.save({'mixed-port': port});
            },
          ),
          child: Form(
            key: form,
            child: SurgeField(
              label: _t('端口号 (mixed-port)', 'Port number (mixed-port)'),
              child: TextFormField(
                initialValue: input,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                decoration: surgeInputDecoration(
                  dialog,
                  dialogGlass: true,
                ).copyWith(errorMaxLines: 3),
                onChanged: (value) => input = value,
                validator: error,
              ),
            ),
          ),
        ),
      ),
    );
  }

  void accounts(String title, List<String> values) {
    if (data.all || data.readOnly || !data.hasProfile) return;
    final draft = values.toList();
    final form = GlobalKey<FormState>();
    var username = '';
    var password = '';
    var hidden = true;
    globalState.showCommonDialog<void>(
      context: context,
      child: StatefulBuilder(
        builder: (dialog, update) {
          final surge = SurgeTheme.of(dialog);
          bool add() {
            if (!form.currentState!.validate()) return false;
            draft.add('$username:$password');
            form.currentState!.reset();
            username = password = '';
            FocusScope.of(dialog).unfocus();
            update(() => hidden = true);
            return true;
          }

          return ConfigAddDialog(
            title: title,
            onAdd: add,
            addLabel: _t('添加', 'Add'),
            resetAction: configDialogResetAction(
              dialog,
              resetLabel: data.resetLabel,
              onReset: data.reset('authentication'),
            ),
            actions: configDialogActions(
              dialog,
              onSave: () {
                if ((username.isNotEmpty || password.isNotEmpty) && !add()) {
                  return;
                }
                Navigator.pop(dialog);
                data.save({'authentication': draft});
              },
            ),
            child: Form(
              key: form,
              child: Column(
                spacing: 12,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (draft.isNotEmpty)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.symmetric(
                          horizontal: BorderSide(
                            color: surge.separator.withValues(alpha: .7),
                            width: surge.spacing.hairline,
                          ),
                        ),
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 192),
                        child: ListView.separated(
                          primary: false,
                          padding: EdgeInsets.zero,
                          shrinkWrap: true,
                          itemCount: draft.length,
                          separatorBuilder: (_, _) => Divider(
                            height: 1,
                            indent: 8,
                            color: surge.separator,
                          ),
                          itemBuilder: (_, i) => ListTile(
                            dense: true,
                            minTileHeight: 48,
                            contentPadding: const EdgeInsets.only(left: 8),
                            title: Text(
                              maskedAccount(draft[i]).replaceFirst(':', ' · '),
                              style: dialog.typography.configCode.copyWith(
                                color: surge.textPrimary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: IconButton(
                              tooltip: _t('删除', 'Delete'),
                              icon: SlIcon(
                                SurgeIcons.close,
                                size: 18,
                                color: surge.textSecondary,
                              ),
                              onPressed: () => update(() => draft.removeAt(i)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  SurgeField(
                    label: _t('用户名', 'Username'),
                    child: TextFormField(
                      textInputAction: TextInputAction.next,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: surgeInputDecoration(
                        dialog,
                        dialogGlass: true,
                      ).copyWith(errorMaxLines: 3),
                      onChanged: (value) => username = value,
                      validator: (_) {
                        if (username.isEmpty ||
                            RegExp(r'[:\s]').hasMatch(username)) {
                          return _t(
                            '请填写不含冒号或空格的用户名',
                            'Enter a username without colons or spaces',
                          );
                        }
                        if (draft.any(
                          (item) => item.startsWith('$username:'),
                        )) {
                          return _t('该用户名已存在', 'This username already exists');
                        }
                        return null;
                      },
                    ),
                  ),
                  SurgeField(
                    label: _t('密码', 'Password'),
                    child: TextFormField(
                      obscureText: hidden,
                      autocorrect: false,
                      enableSuggestions: false,
                      enableIMEPersonalizedLearning: false,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => add(),
                      decoration: surgeInputDecoration(
                        dialog,
                        dialogGlass: true,
                        suffixIcon: IconButton(
                          tooltip: hidden
                              ? _t('显示密码', 'Show password')
                              : _t('隐藏密码', 'Hide password'),
                          onPressed: () => update(() => hidden = !hidden),
                          icon: SlIcon(
                            hidden
                                ? SurgeIcons.visibility
                                : SurgeIcons.visibilityOff,
                            size: 20,
                          ),
                        ),
                      ).copyWith(errorMaxLines: 3),
                      onChanged: (value) => password = value,
                      validator: (_) =>
                          password.isEmpty || RegExp(r'\s').hasMatch(password)
                          ? _t('请填写不含空格的密码', 'Enter a password without spaces')
                          : null,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
