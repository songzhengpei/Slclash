import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/settings/vpn_receipt.dart';
import 'package:fl_clash/views/access.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'network.dart';

Map? _actual(Object? vpn) =>
    vpn is Map &&
        vpn['failure'] == null &&
        vpn['enable'] != false &&
        establishedVpn(vpn['receipt'])
    ? vpn['receipt'] as Map
    : null;

bool? androidVpnIpv6(Object? vpn) => switch (_actual(vpn)?['ipv6']) {
  final bool ipv6 => ipv6,
  _ => null,
};

String androidVpnSummary(Object? vpn, {required bool zh}) {
  String t(String cn, String en) => zh ? cn : en;
  final receipt = _actual(vpn);
  if (receipt != null) {
    final skipped = receipt['appsSkipped'];
    if (skipped is int && skipped > 0) {
      return t(
        'VPN 已建立 · 已跳过 $skipped 条应用规则',
        'VPN established · $skipped app rules skipped',
      );
    }
    return switch (receipt['proxy']) {
      'unsupported' || 'associated' || 'unverified' => t(
        'VPN 已建立 · 未附加系统代理',
        'VPN established · System proxy skipped',
      ),
      'attached' => t(
        'VPN 已建立 · 已附加系统代理',
        'VPN established · System proxy attached',
      ),
      _ => t('VPN 已建立', 'VPN established'),
    };
  }
  return switch (vpn) {
    {'failure': 'permission'} => t(
      '上次启动未获 VPN 授权',
      'VPN permission not granted on last start',
    ),
    {'failure': 'establish'} => t(
      '建立 VPN 失败 · 系统拒绝',
      'Android rejected VPN setup',
    ),
    {'failure': 'revoked'} => t('系统已撤销 VPN', 'VPN revoked by Android'),
    {'failure': 'tun'} => t('内核接管 TUN 失败', 'Core TUN startup failed'),
    {'failure': 'listener'} => t('代理监听启动失败', 'Proxy listener failed'),
    {'enable': false} => t('仅使用代理', 'Proxy only · VPN not requested'),
    _ => t('尚未确认 VPN 状态', 'VPN status unconfirmed'),
  };
}

/// Shared between the verified runtime sample and the device-only read.
class AndroidVpnEvidenceView extends StatelessWidget {
  const AndroidVpnEvidenceView({
    super.key,
    required this.vpn,
    required this.configuredMtu,
    this.deviceSettings = false,
  });

  final Object? vpn;
  final Object? configuredMtu;
  final bool deviceSettings;

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    String t(String cn, String en) => zh ? cn : en;
    final unknown = t('未知', 'Unknown');
    final request = vpn is Map ? vpn as Map : const {};
    final receipt = _actual(vpn);
    final colors = SurgeTheme.of(context);
    final style = context.typography.supporting.copyWith(
      color: colors.textSecondary,
    );
    String number(Object? v) => v is int && v >= 0 ? '$v' : unknown;
    String family(Map map) => switch (map['ipv6']) {
      true => 'IPv4/IPv6',
      false => 'IPv4',
      _ => unknown,
    };
    String stack(Map map) => switch (map['stack']) {
      'mixed' || 'system' || 'gvisor' || 'mips' => map['stack'] as String,
      _ => unknown,
    };
    String mode(Map map) => switch (map['accessMode']) {
      'all' => t('全部应用', 'All apps'),
      'allow' => t('仅所选应用', 'Allow selected apps only'),
      'exclude' => t('排除所选应用', 'Exclude selected apps'),
      _ => unknown,
    };
    String proxy(Map map) => switch (map['proxy']) {
      'off' => t('建立时未请求', 'Not requested at setup'),
      'attached' => t(
        '已附加 · 端口 ${number(map['port'])}',
        'Attached · Port ${number(map['port'])}',
      ),
      'unsupported' => t(
        '未附加 · 需要 Android 10 或更新版本',
        'Skipped · Requires Android 10 or later',
      ),
      'associated' => t(
        '未附加 · 检测到关联用户',
        'Skipped · Associated profile detected',
      ),
      'unverified' => t(
        '未附加 · 无法确认关联用户状态',
        'Skipped · Could not check associated profiles',
      ),
      _ => unknown,
    };
    Widget line(String label, String detail) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: context.typography.rowTitle.copyWith(
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 3),
            Text(detail, style: style),
          ],
        ),
      ),
    );
    final mtu = number(configuredMtu);
    final plan = number(request['mtu']);
    final requestedProxy = switch (request['systemProxyRequested']) {
      true => t('已请求系统代理', 'System proxy requested'),
      false => t('未请求系统代理', 'System proxy off'),
      _ => t('系统代理请求未知', 'Proxy request unknown'),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        line(
          androidVpnSummary(vpn, zh: zh),
          receipt == null
              ? t(
                  '无法确认本次系统代理和应用范围。',
                  'System proxy and app scope are unconfirmed.',
                )
              : t(
                  '只检查 VPN 是否建立，未测试各应用的网络连接。',
                  'Only VPN setup was checked. App connectivity was not tested.',
                ),
        ),
        if (receipt != null || !deviceSettings || request['enable'] == true)
          Text(t('技术详情', 'Technical details'), style: style),
        if (!deviceSettings)
          line(
            t('TUN 设置 · MTU $mtu', 'TUN configuration · MTU $mtu'),
            t(
              '修改此处的 MTU 不会改变 Android VPN 接口。',
              'This MTU does not change the Android VPN interface.',
            ),
          ),
        if (request['enable'] == true)
          line(
            t(
              deviceSettings ? '预计接口 · MTU $plan' : 'Android 预计接口 · MTU $plan',
              'Android interface plan · MTU $plan',
            ),
            '${stack(request)} · ${family(request)}\n$requestedProxy · ${mode(request)}',
          ),
        if (receipt != null) ...[
          line(
            t('VPN 接口 · TUN 已接管', 'VPN interface · Core TUN started'),
            [
              'MTU ${number(receipt['mtu'])} · ${stack(receipt)} · ${family(receipt)}',
              [
                t(
                  '路由 ${number(receipt['routeCount'])}',
                  '${number(receipt['routeCount'])} routes',
                ),
                t(
                  'DNS ${number(receipt['dnsServerCount'])}',
                  '${number(receipt['dnsServerCount'])} DNS servers',
                ),
                t('接管 UDP/53', 'Capture UDP/53'),
              ].join(' · '),
              t('系统接口实测值未知', 'System interface measurements unavailable'),
            ].join('\n'),
          ),
          line(t('系统代理', 'System proxy'), proxy(receipt)),
          line(
            t('应用范围', 'App scope'),
            [
              mode(receipt),
              if (receipt['accessControl'] == true)
                t(
                  '已添加 ${number(receipt['appsAccepted'])} 条规则，跳过 ${number(receipt['appsSkipped'])} 条',
                  'Builder accepted ${number(receipt['appsAccepted'])} rules, skipped ${number(receipt['appsSkipped'])}',
                ),
            ].join('\n'),
          ),
        ],
        if (!deviceSettings)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (context) => CommonScaffold(
                    title: context.appLocalizations.network,
                    body: const NetworkListView(),
                  ),
                ),
              ),
              child: Text(t('设备网络设置', 'Device network settings')),
            ),
          ),
      ],
    );
  }
}

/// A user-initiated read only. Never launch VPN, rerun scripts or poll when
/// the settings page is closed. Drop the sample when the device state changes.
class NetworkVpnCheck extends ConsumerStatefulWidget {
  const NetworkVpnCheck({super.key, this.read});
  final Future<SettingsFence?> Function()? read;
  @override
  ConsumerState<NetworkVpnCheck> createState() => _NetworkVpnCheckState();
}

class _NetworkVpnCheckState extends ConsumerState<NetworkVpnCheck>
    with WidgetsBindingObserver {
  int generation = 0;
  Timer? expiry;
  bool expanded = false;
  bool loading = false;
  bool stale = false;
  SettingsFence? sample;
  DateTime? checkedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    generation++;
    expiry?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _invalidate() {
    if (!expanded || !mounted) return;
    generation++;
    expiry?.cancel();
    setState(() {
      sample = null;
      stale = true;
      loading = false;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _invalidate();
  }

  Future<void> _check() async {
    final ticket = ++generation;
    expiry?.cancel();
    setState(() {
      expanded = loading = true;
      sample = null;
      stale = false;
    });
    final read = widget.read ?? service?.freshSettingsFence;
    SettingsFence? before, after;
    try {
      before = await read?.call();
      if (!mounted || ticket != generation) return;
      if (before != null) after = await read?.call();
    } catch (_) {
      // Native failure details may contain device or subscription data.
      before = after = null;
    }
    if (!mounted || ticket != generation) return;
    setState(() {
      loading = false;
      stale = before != null && !before.sameReadback(after);
      sample = stale ? null : after;
      checkedAt = sample != null ? DateTime.now() : null;
    });
    if (sample != null) {
      expiry = Timer(const Duration(seconds: 30), _invalidate);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(isStartProvider, (_, _) => _invalidate());
    ref.listen(isSmartStoppedProvider, (_, _) => _invalidate());
    ref.listen(runtimeOverridesProvider, (_, _) => _invalidate());
    ref.listen(runtimeRecordProvider, (_, _) => _invalidate());
    ref.listen(currentProfileIdProvider, (_, _) => _invalidate());
    ref.listen(vpnSettingProvider, (_, _) => _invalidate());
    ref.listen(networkSettingProvider, (_, _) => _invalidate());
    ref.listen(patchClashConfigProvider, (_, _) => _invalidate());
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    String t(String cn, String en) => zh ? cn : en;
    final status = loading
        ? t('读取中…', 'Reading…')
        : stale
        ? t('检查结果已过期', 'Check expired')
        : switch (sample?.state) {
            'RUNNING' => null,
            'PAUSED' => t('VPN 已暂停', 'VPN paused'),
            'STOPPED' when sample?.vpn?['failure'] is String =>
              androidVpnSummary(sample?.vpn, zh: zh),
            'STOPPED' => t('服务未运行', 'Service stopped'),
            null => t('尚未确认 VPN 状态', 'VPN status unconfirmed'),
            _ => t('服务正在切换', 'Service changing'),
          };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                t('设备设置 · 所有订阅共用', 'Device settings · All profiles'),
                style: context.typography.supporting.copyWith(
                  color: SurgeTheme.of(context).textSecondary,
                ),
              ),
            ),
            TextButton(
              onPressed: loading ? null : _check,
              child: Text(
                expanded
                    ? t('重新检查 VPN', 'Recheck VPN')
                    : t('检查 VPN', 'Check VPN'),
              ),
            ),
          ],
        ),
        if (expanded)
          SurgeListSurface(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (status != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(status),
                    )
                  else ...[
                    if (sample?.listenerFailureRevision != null &&
                        sample?.listenerFailureRevision ==
                            sample?.configRevision)
                      Text(t('本次代理监听启动失败', 'Proxy listener failed')),
                    AndroidVpnEvidenceView(
                      vpn: sample?.vpn,
                      configuredMtu: null,
                      deviceSettings: true,
                    ),
                  ],
                  if (!loading && !stale && checkedAt != null)
                    Text(
                      '${t('检查时间', 'Checked')} · ${TimeOfDay.fromDateTime(checkedAt!).format(context)}',
                      style: context.typography.supporting.copyWith(
                        color: SurgeTheme.of(context).textSecondary,
                      ),
                    ),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const AccessView(),
                            ),
                          );
                          _invalidate();
                        },
                        child: Text(t('查看应用范围', 'Review app scope')),
                      ),
                      TextButton(
                        onPressed: () {
                          _invalidate();
                          setState(() => expanded = false);
                        },
                        child: Text(t('收起', 'Collapse')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        if (expanded) const SizedBox(height: 14),
      ],
    );
  }
}
