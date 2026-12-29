import 'package:fl_clash/common/network_matcher.dart';
import 'package:fl_clash/common/yaml.dart' as codec;
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';

import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/input.dart'
    show SurgeField, surgeInputDecoration;
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config_dialogs.dart';

class NetworkEditors {
  const NetworkEditors(this.ref);
  final WidgetRef ref;

  String _t(String zh, String en) => settingsText(ref.context, zh, en);

  void _show(Widget child) {
    globalState.showCommonDialog<void>(context: ref.context, child: child);
  }

  void view(String key, Object value) =>
      _show(ConfigYamlDialog(yaml: codec.yaml.encode({key: value})));

  void sniffList({
    required String title,
    required bool domains,
    required List<String> items,
    required bool global,
    required VoidCallback? reset,
    required ValueChanged<List<String>> save,
  }) => _show(
    ConfigListDialog(
      title: title,
      values: items,
      addLabel: domains ? _t('添加域名', 'Add domain') : _t('添加网段', 'Add network'),
      validate: domains
          ? (s) => isSniffDomain(s)
                ? null
                : _t(
                    '请输入不含空格或凭据的域名',
                    'Enter a domain without spaces or credentials',
                  )
          : validateRouteCidr,
      resetLabel: global ? _t('清除覆写', 'Clear override') : _t('恢复订阅默认', 'Reset'),
      onReset: reset,
      onSave: save,
    ),
  );

  void protocols({
    required String title,
    required Map<String, dynamic> items,
    required bool global,
    required VoidCallback? reset,
    required ValueChanged<Map<String, dynamic>> save,
  }) {
    const names = ['HTTP', 'TLS', 'QUIC'];
    final form = GlobalKey<FormState>();
    final original = {
      for (final e in items.entries) e.key.toUpperCase(): e.value,
    };
    final inputs = <String, String>{
      for (final name in names)
        name: (original[name]?['ports'] as List?)?.join(', ') ?? '',
    };
    List<String> ports(String text) =>
        text.split(RegExp(r'[,，\s]+')).where((s) => s.isNotEmpty).toList();
    _show(
      Builder(
        builder: (dialog) => CommonDialog(
          title: title,
          titleAction: configDialogResetAction(
            dialog,
            resetLabel: global
                ? _t('清除覆写', 'Clear override')
                : _t('恢复订阅默认', 'Reset'),
            onReset: reset,
          ),
          actions: configDialogActions(
            dialog,
            onSave: () {
              if (!form.currentState!.validate()) return;
              final next = Map<String, dynamic>.of(original);
              for (final name in names) {
                final values = ports(inputs[name]!);
                if (values.isEmpty) {
                  next.remove(name);
                } else {
                  next[name] = <String, dynamic>{
                    ...?original[name] as Map?,
                    'ports': values,
                  };
                }
              }
              Navigator.pop(dialog);
              save(next);
            },
          ),
          child: Form(
            key: form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                for (final name in names)
                  SurgeField(
                    label: _t('$name 端口', '$name ports'),
                    child: TextFormField(
                      initialValue: inputs[name],
                      autocorrect: false,
                      enableSuggestions: false,
                      textInputAction: name == names.last
                          ? TextInputAction.done
                          : TextInputAction.next,
                      decoration: surgeInputDecoration(
                        dialog,
                        dialogGlass: true,
                      ).copyWith(errorMaxLines: 3),
                      onChanged: (s) => inputs[name] = s,
                      validator: (value) {
                        final text = value?.trim() ?? '';
                        final entries = ports(text);
                        if (text.isEmpty ||
                            (entries.isNotEmpty &&
                                entries.every(isSniffPort))) {
                          return null;
                        }
                        return _t(
                          '请输入 1–65535 的端口或从小到大的端口段',
                          'Enter ports from 1 to 65535 or an ascending range',
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void bypass() {
    void save(List<String> values) => ref
        .read(networkSettingProvider.notifier)
        .update((old) => old.copyWith(bypassDomain: values));
    _show(
      ConfigListDialog(
        title: _t('系统代理绕过域名', 'System proxy bypass domains'),
        values: ref.read(networkSettingProvider).bypassDomain,
        addLabel: _t('添加域名或网段', 'Add domain or network'),
        validate: (s) => s.isEmpty || RegExp(r'\s').hasMatch(s)
            ? _t('请填写不含空格的域名或网段', 'Enter a domain or network without spaces')
            : null,
        resetLabel: _t('恢复默认', 'Reset defaults'),
        onReset: () => save(defaultBypassDomain),
        onSave: save,
      ),
    );
  }

  void trusted() => _show(
    ConfigListDialog(
      title: _t('可信网络', 'Trusted Networks'),
      values: ref.read(vpnSettingProvider).smartAutoStopNetworks,
      addLabel: _t('添加 IP 或网段', 'Add IP or network'),
      normalize: NetworkMatcher.normalizeInput,
      validate: (s) => NetworkMatcher.isValidInput(s)
          ? null
          : _t('请输入有效的 IPv4 地址或 CIDR 网段', 'Enter a valid IPv4 address or CIDR'),
      onSave: (next) => ref
          .read(vpnSettingProvider.notifier)
          .update((old) => old.copyWith(smartAutoStopNetworks: next)),
    ),
  );

  void routes() => _show(
    ConfigListDialog(
      title: _t('自定义路由地址', 'Custom routes'),
      values: ref.read(patchClashConfigProvider).tun.routeAddress,
      addLabel: _t('添加网段', 'Add network'),
      validate: validateRouteCidr,
      onSave: (next) => ref
          .read(patchClashConfigProvider.notifier)
          .update((old) => old.copyWith.tun(routeAddress: next)),
    ),
  );

  void stack() => _show(
    ConfigOptionDialog<TunStack>(
      title: _t('TUN 协议栈', 'TUN stack'),
      selected: ref.read(patchClashConfigProvider).tun.stack,
      options: [
        for (final stack in tunStacksForMihomoVersion(
          globalState.mihomoVersion,
        ))
          (
            stack.name,
            switch (stack) {
              TunStack.mixed => _t(
                '兼顾性能与兼容性',
                'Balance speed and compatibility',
              ),
              TunStack.system => _t(
                '使用系统协议栈，性能较高',
                'High performance with the system stack',
              ),
              TunStack.gvisor => _t(
                '使用用户态协议栈，兼容性好',
                'User-space stack for compatibility',
              ),
              TunStack.mips => _t(
                '默认协议栈，与 Mihomo 保持一致',
                'Default stack, matching Mihomo',
              ),
            },
            stack,
          ),
      ],
      onSelect: (value) => ref
          .read(patchClashConfigProvider.notifier)
          .update((old) => old.copyWith.tun(stack: value)),
    ),
  );

  void mode() => _show(
    ConfigOptionDialog<RouteMode>(
      title: _t('路由模式', 'Route mode'),
      selected: ref.read(networkSettingProvider).routeMode,
      options: [
        (
          _t('绕过私有地址', 'Bypass private addresses'),
          _t('局域网流量不进入 VPN', 'Keep local traffic outside the VPN'),
          RouteMode.bypassPrivate,
        ),
        (
          _t('自定义路由', 'Custom routes'),
          _t('自行指定进入 VPN 的网段', 'Choose which networks use the VPN'),
          RouteMode.config,
        ),
      ],
      onSelect: (value) => ref
          .read(networkSettingProvider.notifier)
          .update((old) => old.copyWith(routeMode: value)),
    ),
  );
}
