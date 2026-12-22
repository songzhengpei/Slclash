import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/input.dart' show SurgeField, surgeInputDecoration;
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

  void mixed(String title, int value) => _ports(title, {'mixed-port': value}, data.reset('mixed-port'));

  void separate(String title, int http, int socks, VoidCallback? reset) =>
      _ports(title, {'port': http, 'socks-port': socks}, reset);

  void _ports(String title, Map<String, int> values, VoidCallback? reset) {
    final form = GlobalKey<FormState>();
    final mixed = values.containsKey('mixed-port');
    final inputs = values.map((key, value) => MapEntry(key, '$value'));
    final occupied = <int>{
      if (mixed)
        for (final config in {data.config, data.effective})
          for (final key in ['port', 'socks-port']) config.field<int>([key]).value
      else
        data.effective.field<int>(['mixed-port']).value,
    };
    final help = mixed
        ? _t(
            '输入 0 自动分配，或指定 1024–65535 的端口。',
            'Use 0 for automatic selection or choose a port from 1024 to 65535.',
          )
        : _t(
            '输入 1024–65535 的端口，填 0 或留空关闭。',
            'Use a port from 1024 to 65535. Enter 0 or leave blank to disable.',
          );

    int? parse(String key) {
      final text = inputs[key]!.trim();
      if (!mixed && text.isEmpty) return 0;
      return RegExp(r'^[0-9]+$').hasMatch(text) ? int.tryParse(text) : null;
    }

    String? error(String key) {
      final value = parse(key);
      if (value == null || !isProxyPort(value)) {
        return _t('请输入 0 或 1024–65535 的端口', 'Enter 0 or a port from 1024 to 65535');
      }
      if (value == 0) return null;
      if (occupied.contains(value)) {
        return mixed
            ? _t('该端口已用于 HTTP 或 SOCKS 代理', 'Already used by HTTP or SOCKS')
            : _t('该端口已用于混合代理', 'Already used by the mixed proxy');
      }
      if (key == 'socks-port' && value == parse('port')) {
        return _t('HTTP 与 SOCKS 端口不能相同', 'HTTP and SOCKS ports must differ');
      }
      return null;
    }

    globalState.showCommonDialog<void>(
      context: context,
      child: Builder(
        builder: (dialog) => CommonDialog(
          title: title,
          actions: configDialogActions(
            dialog,
            resetLabel: data.resetLabel,
            onReset: reset,
            onSave: () {
              if (!form.currentState!.validate()) return;
              Navigator.pop(dialog);
              data.save({for (final key in values.keys) key: parse(key)!});
            },
          ),
          child: Form(
            key: form,
            child: Column(
              spacing: 12,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final key in values.keys)
                  SurgeField(
                    label: switch (key) {
                      'port' => _t('HTTP 端口 (port)', 'HTTP port (port)'),
                      'socks-port' => _t('SOCKS 端口 (socks-port)', 'SOCKS port (socks-port)'),
                      _ => _t('端口号 (mixed-port)', 'Port number (mixed-port)'),
                    },
                    helperText: key == values.keys.last ? help : null,
                    child: TextFormField(
                      initialValue: inputs[key],
                      keyboardType: TextInputType.number,
                      textInputAction: key == 'port' ? TextInputAction.next : TextInputAction.done,
                      decoration: surgeInputDecoration(
                        dialog,
                        dialogGlass: useR50,
                      ).copyWith(errorMaxLines: 3),
                      onChanged: (value) => inputs[key] = value,
                      validator: (_) => error(key),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void accounts(String title, List<String> values) {
    if (data.all) return;
    final draft = values.toList();
    globalState.showCommonDialog<void>(
      context: context,
      child: StatefulBuilder(
        builder: (dialog, update) {
          final surge = SurgeTheme.of(dialog);
          return CommonDialog(
            title: title,
            actions: configDialogActions(
              dialog,
              onReset: data.reset('authentication'),
              onSave: () {
                Navigator.pop(dialog);
                data.save({'authentication': draft});
              },
            ),
            child: Column(
              spacing: 8,
              children: [
                if (draft.isNotEmpty)
                  SurgeListSurface(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 250),
                      child: ListView.separated(
                        primary: false,
                        padding: EdgeInsets.zero,
                        shrinkWrap: true,
                        itemCount: draft.length,
                        separatorBuilder: (_, _) => Divider(height: 1, indent: 12, color: surge.separator),
                        itemBuilder: (_, i) => ListTile(
                          contentPadding: const EdgeInsets.only(left: 12),
                          title: Text(
                            maskedAccount(draft[i]).replaceFirst(':', ' · '),
                            style: dialog.typography.rowTitle.copyWith(color: surge.textPrimary),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: IconButton(
                            tooltip: _t('删除', 'Delete'),
                            icon: SlIcon(SurgeIcons.delete, size: 18, color: surge.textSecondary),
                            onPressed: () => update(() => draft.removeAt(i)),
                          ),
                        ),
                      ),
                    ),
                  ),
                TextButton.icon(
                  onPressed: () async {
                    final account = await _addAccount(dialog, draft);
                    if (dialog.mounted && account != null) update(() => draft.add(account));
                  },
                  icon: const SlIcon(SurgeIcons.add),
                  label: Text(_t('添加账号', 'Add account')),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<String?> _addAccount(BuildContext parent, List<String> draft) {
    final form = GlobalKey<FormState>();
    var username = '';
    var password = '';
    var hidden = true;
    return globalState.showCommonDialog<String>(
      context: parent,
      child: StatefulBuilder(
        builder: (dialog, update) => CommonDialog(
          title: _t('添加账号', 'Add account'),
          actions: configDialogActions(
            dialog,
            confirm: _t('添加', 'Add'),
            onSave: () {
              if (!form.currentState!.validate()) return;
              Navigator.pop(dialog, '$username:$password');
            },
          ),
          child: Form(
            key: form,
            child: Column(
              spacing: 12,
              children: [
                SurgeField(
                  label: _t('用户名', 'Username'),
                  child: TextFormField(
                    textInputAction: TextInputAction.next,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: surgeInputDecoration(dialog, dialogGlass: useR50).copyWith(errorMaxLines: 3),
                    onChanged: (value) => username = value,
                    validator: (_) {
                      if (username.isEmpty || RegExp(r'[:\s]').hasMatch(username)) {
                        return _t('请填写不含冒号或空格的用户名', 'Enter a username without colons or spaces');
                      }
                      if (draft.any((item) => item.startsWith('$username:'))) {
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
                    decoration: surgeInputDecoration(
                      dialog,
                      dialogGlass: useR50,
                      suffixIcon: IconButton(
                        tooltip: hidden ? _t('显示密码', 'Show password') : _t('隐藏密码', 'Hide password'),
                        onPressed: () => update(() => hidden = !hidden),
                        icon: SlIcon(hidden ? SurgeIcons.visibility : SurgeIcons.visibilityOff, size: 20),
                      ),
                    ).copyWith(errorMaxLines: 3),
                    onChanged: (value) => password = value,
                    validator: (_) => password.isEmpty || RegExp(r'\s').hasMatch(password)
                        ? _t('请填写不含空格的密码', 'Enter a password without spaces')
                        : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
