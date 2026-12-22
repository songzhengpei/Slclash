import 'package:fl_clash/common/network_matcher.dart';
import 'package:fl_clash/common/yaml.dart' as codec;
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/services/settings/vpn_receipt.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config_dialogs.dart';

final networkFenceReaderProvider = Provider<Future<SettingsFence?> Function()>(
  (_) =>
      () async => service?.freshSettingsFence(),
);

// The page and dialog share one event-driven read. Invalidation also drops
// late replies from a previous session.
final networkFenceProvider = FutureProvider.autoDispose<SettingsFence?>((ref) {
  ref.watch(isStartProvider);
  ref.watch(settingsApplyProvider);
  ref.watch(vpnSettingProvider);
  return ref.watch(networkFenceReaderProvider)();
});

class NetworkEditors {
  const NetworkEditors(this.ref);
  final WidgetRef ref;

  String _t(String zh, String en) => settingsText(ref.context, zh, en);

  void _show(Widget child) {
    globalState.showCommonDialog<void>(context: ref.context, child: child);
  }

  void yaml(EffectiveConfig config) {
    final tun = Map.of(config.field<Map<String, dynamic>>(['tun']).value)..remove('mtu');
    _show(
      ConfigYamlDialog(
        yaml: codec.yaml.encode({
          'ipv6': config.field<bool>(['ipv6']).value,
          'sniffer': config.field<dynamic>(['sniffer']).value,
          'tun': tun,
        }),
      ),
    );
  }

  Future<void> clear(bool all, VoidCallback reset) async {
    final label = _t('清空覆写', 'Clear overrides');
    final scope = all ? _t('所有订阅共用', 'shared') : _t('当前订阅', 'current profile');
    final accepted = await globalState.showCommonDialog<bool>(
      context: ref.context,
      child: Builder(
        builder: (dialog) => CommonDialog(
          title: label,
          renewal: useR50,
          actions: configDialogActions(dialog, confirm: label, onSave: () => Navigator.pop(dialog, true)),
          child: Text(
            _t(
              '清空$scope的代理 IPv6 和流量嗅探覆写？DNS 和本机 VPN 设置将保留。',
              'Clear $scope IPv6 and sniffing overrides? DNS and device VPN settings will stay unchanged.',
            ),
          ),
        ),
      ),
    );
    if (accepted == true && ref.context.mounted) reset();
  }

  void bypass() {
    void save(List<String> values) =>
        ref.read(networkSettingProvider.notifier).update((old) => old.copyWith(bypassDomain: values));
    _show(
      ConfigListDialog(
        title: _t('绕过域名', 'Bypass domains'),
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
      hint: _t('例如 192.168.100.0/24', 'Example: 192.168.100.0/24'),
      normalize: NetworkMatcher.normalizeInput,
      validate: (s) => NetworkMatcher.isValidInput(s)
          ? null
          : _t('请输入有效的 IPv4 地址或 CIDR 网段', 'Enter a valid IPv4 address or CIDR'),
      onSave: (next) =>
          ref.read(vpnSettingProvider.notifier).update((old) => old.copyWith(smartAutoStopNetworks: next)),
    ),
  );

  void routes() => _show(
    ConfigListDialog(
      title: _t('自定义路由地址', 'Custom routes'),
      values: ref.read(patchClashConfigProvider).tun.routeAddress,
      addLabel: _t('添加网段', 'Add network'),
      hint: _t('例如 192.168.1.0/24 或 2001:db8::/32', 'Example: 192.168.1.0/24 or 2001:db8::/32'),
      validate: validateRouteCidr,
      onSave: (next) =>
          ref.read(patchClashConfigProvider.notifier).update((old) => old.copyWith.tun(routeAddress: next)),
    ),
  );

  void stack() => _show(
    ConfigOptionDialog<TunStack>(
      title: _t('TUN 协议栈', 'TUN stack'),
      selected: ref.read(patchClashConfigProvider).tun.stack,
      options: [
        for (final stack in tunStacksForMihomoVersion(globalState.mihomoVersion))
          (
            stack.name,
            switch (stack) {
              TunStack.mixed => _t('兼顾性能与兼容性，推荐使用', 'Recommended balance of speed and compatibility'),
              TunStack.system => _t('使用系统协议栈，性能较高', 'High performance with the system stack'),
              TunStack.gvisor => _t('使用用户态协议栈，兼容性好', 'User-space stack for compatibility'),
              TunStack.mips => _t('使用 Mihomo 的 MIPS 协议栈', 'Use the Mihomo MIPS stack'),
            },
            stack,
          ),
      ],
      onSelect: (value) =>
          ref.read(patchClashConfigProvider.notifier).update((old) => old.copyWith.tun(stack: value)),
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
      onSelect: (value) =>
          ref.read(networkSettingProvider.notifier).update((old) => old.copyWith(routeMode: value)),
    ),
  );

  void status() => _show(const VpnStatusDialog());
}

class VpnStatus {
  VpnStatus(this.fence, this.started);
  final SettingsFence? fence;
  final bool started;

  bool get running => fence == null ? started : fence!.state == 'RUNNING';

  Map? get receipt {
    final value = fence?.vpn?['receipt'];
    if (!running || fence?.vpn?['enable'] != true || value is! Map || !establishedVpn(value)) return null;
    if (value['sessionId'] != fence?.sessionId) return null;
    return value;
  }

  String? failure(BuildContext context) {
    String t(String zh, String en) => settingsText(context, zh, en);
    return switch (fence?.vpn?['failure']) {
      'permission' => t('缺少 VPN 权限', 'VPN permission required'),
      'establish' => t('VPN 接口建立失败', 'VPN interface failed'),
      'revoked' => t('VPN 权限已撤销', 'VPN permission revoked'),
      'listener' => t('代理端口监听失败', 'Proxy listener failed'),
      'tun' => t('TUN 启动失败', 'TUN failed to start'),
      _ => null,
    };
  }

  String summary(BuildContext context) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final error = failure(context);
    if (error != null) return error;
    if (!running) return t('未运行', 'Stopped');
    if (fence?.vpn?['enable'] == false) return t('仅代理运行中', 'Proxy only');
    final facts = receipt;
    if (facts == null) return t('等待确认', 'Awaiting confirmation');
    return facts['ipv6'] == true ? t('已接管 · IPv6', 'Connected · IPv6') : t('已接管', 'Connected');
  }
}

final vpnStatusProvider = Provider.autoDispose(
  (ref) => VpnStatus(ref.watch(networkFenceProvider).asData?.value, ref.watch(isStartProvider)),
);

class VpnStatusDialog extends ConsumerWidget {
  const VpnStatusDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(vpnStatusProvider);
    final facts = status.receipt;
    final surge = SurgeTheme.of(context);
    String t(String zh, String en) => settingsText(context, zh, en);
    final unknown = t('暂无法确认', 'Unknown');
    String enabled(String key) => switch (facts?[key]) {
      true => t('已开启', 'On'),
      false => t('未开启', 'Off'),
      _ => unknown,
    };
    String? count(String key) => switch (facts?[key]) {
      final int number when number >= 0 => '$number',
      _ => null,
    };
    final stack = facts?['stack'];
    final routes = count('routeCount');
    final accepted = count('appsAccepted');
    final skipped = count('appsSkipped');
    final appMode = switch (facts?['accessMode']) {
      'all' => t('全部应用', 'All apps'),
      'allow' => t('仅选中', 'Selected only'),
      'exclude' => t('排除所选', 'Exclude selected'),
      _ => unknown,
    };
    final appCounts =
        accepted != null && skipped != null && const {'allow', 'exclude'}.contains(facts?['accessMode']);
    Widget row(String title, String value) => Row(
      children: [
        Expanded(
          child: Text(title, style: context.typography.supporting.copyWith(color: surge.textSecondary)),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: context.typography.rowTitle.copyWith(color: surge.textPrimary),
          ),
        ),
      ],
    );

    return CommonDialog(
      title: t('VPN 连接状态', 'VPN status'),
      actions: configDialogActions(
        context,
        cancelLabel: t('刷新', 'Refresh'),
        onCancel: () => ref.invalidate(networkFenceProvider),
        confirm: t('关闭', 'Close'),
        onSave: () => Navigator.pop(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          row(
            t('接口状态', 'Interface'),
            status.failure(context) ??
                (facts != null
                    ? t('已建立', 'Established')
                    : status.running && status.fence?.vpn?['enable'] != false
                    ? t('等待确认', 'Awaiting confirmation')
                    : t('未建立', 'Not established')),
          ),
          row(
            t('协议栈', 'Stack'),
            const {'mixed', 'system', 'gvisor', 'mips'}.contains(stack) ? stack : unknown,
          ),
          row(t('IPv6 接管', 'IPv6'), enabled('ipv6')),
          row(t('路由条数', 'Routes'), routes == null ? unknown : t('$routes 条', routes)),
          row(t('系统代理', 'System proxy'), switch (facts?['proxy']) {
            'off' => t('未启用', 'Off'),
            'attached' => t('已附加到 VPN', 'Attached to VPN'),
            'associated' => t('已关联', 'Associated'),
            'unsupported' => t('当前系统不支持', 'Unsupported'),
            _ => unknown,
          }),
          row(
            t('应用范围', 'Apps'),
            appCounts
                ? '$appMode\n${t('生效 $accepted · 跳过 $skipped', '$accepted accepted · $skipped skipped')}'
                : appMode,
          ),
          row(t('允许绕过', 'Allow bypass'), enabled('allowBypass')),
          Text(
            t('VPN 运行时自动接管设备常规 DNS 请求。', 'Automatic DNS capture is active while the VPN is running.'),
            style: context.typography.supporting.copyWith(color: surge.textSecondary),
          ),
        ],
      ),
    );
  }
}
