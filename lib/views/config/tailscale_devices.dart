import 'package:fl_clash/services/home_network.dart';
import 'package:fl_clash/theme/typography/type_scale.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config_field_tile.dart';
import 'config_scope_page.dart';

String tailscaleDevicesSummary(
  BuildContext context,
  HomeNetworkSnapshot data,
  bool connected,
  String status,
) {
  String t(String zh, String en) => settingsText(context, zh, en);
  if (!connected) return status;
  if (data.peers.isEmpty && data.self != null) {
    return data.self!.primaryIp ?? t('已连接', 'Connected');
  }
  final online = data.peers.where((p) => p.online).length;
  return t('$online 台在线', '$online online');
}

String _pingError(BuildContext context, String error) {
  String t(String zh, String en) => settingsText(context, zh, en);
  return switch (error) {
    'timeout' => t('超时', 'Timed out'),
    'unreachable' => t('不可达', 'Unreachable'),
    'busy' => t('繁忙', 'Busy'),
    _ => t('失败', 'Failed'),
  };
}

bool _isConnected(HomeNetworkSnapshot data) {
  final account = data.account ?? data.status;
  final ok = account == 'connected' || account == 'reachable' || account == 'failed';
  return ok && (data.self != null || data.peers.isNotEmpty);
}

class TailscaleDevicesPage extends ConsumerStatefulWidget {
  const TailscaleDevicesPage({super.key, this.initialSnapshot});
  final HomeNetworkSnapshot? initialSnapshot;

  @override
  ConsumerState<TailscaleDevicesPage> createState() => _TailscaleDevicesPageState();
}

class _TailscaleDevicesPageState extends ConsumerState<TailscaleDevicesPage> {
  HomeNetworkSnapshot? _snapshot;
  bool _loading = false, _failed = false;
  final Set<String> _pinging = <String>{};
  final Map<String, HomePingResult> _pings = <String, HomePingResult>{};

  @override
  void initState() {
    super.initState();
    _snapshot = widget.initialSnapshot;
    _refresh();
  }

  Future<void> _refresh() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final next = await ref.read(homeNetworkProvider).read();
      if (!mounted) return;
      setState(() {
        _snapshot = next;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = _snapshot == null;
      });
    }
  }

  Future<void> _copyIp(String ip) async {
    try {
      await Clipboard.setData(ClipboardData(text: ip));
      if (mounted) showSettingsMessage(settingsText(context, '已复制 $ip', 'Copied $ip'));
    } catch (_) {
      if (mounted) showSettingsMessage(settingsText(context, '复制失败', 'Could not copy'));
    }
  }

  Future<void> _ping(HomePeerInfo peer) async {
    final ip = peer.primaryIp;
    if (ip == null || _pinging.contains(peer.id)) return;
    setState(() => _pinging.add(peer.id));
    HomePingResult result;
    try {
      result = await ref.read(homeNetworkProvider).ping(ip);
    } catch (_) {
      result = const HomePingResult.failure('failed');
    }
    if (!mounted) return;
    setState(() {
      _pinging.remove(peer.id);
      _pings[peer.id] = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final surge = SurgeTheme.of(context);
    final data = _snapshot;
    return CommonScaffold(
      title: t('状态与设备', 'Status & devices'),
      backgroundColor: surge.background,
      isLoading: _loading && data != null,
      appBarActions: [
        SlAppBarIconAction(
          icon: SurgeIcons.refresh,
          tooltip: t('刷新', 'Refresh'),
          enabled: !_loading,
          onPressed: _refresh,
        ),
      ],
      body: _buildBody(context, data),
    );
  }

  Widget _buildBody(BuildContext context, HomeNetworkSnapshot? data) {
    String t(String zh, String en) => settingsText(context, zh, en);
    if (data == null && _loading) return const Center(child: CircularProgressIndicator());
    if (data == null || !_isConnected(data)) {
      return NullStatus(
        emptyIcon: SurgeIcons.connection,
        label: _failed ? t('读取失败', 'Could not load') : t('尚未连接 Tailscale', 'Tailscale not connected'),
        description: t('请先开启并连接 Tailscale 后查看设备与测速。', 'Enable and connect Tailscale to view devices and run ping checks.'),
        action: EmptyStatusAction(label: t('重试', 'Retry'), icon: SurgeIcons.refresh, onPressed: _refresh),
      );
    }
    final self = data.self;
    final selfName = self != null && self.name.isNotEmpty ? self.name : data.config.hostname;
    final selfIp = self?.primaryIp;
    final dialer = data.config.dialerProxyFor(data.currentScope);
    final online = data.peers.where((p) => p.online).toList();
    final offline = data.peers.where((p) => !p.online).toList();
    Widget peerSection(String title, List<HomePeerInfo> peers) => ConfigSection(title, [
      for (final peer in peers)
        _PeerTile(
          peer: peer,
          pinging: _pinging.contains(peer.id),
          pingResult: _pings[peer.id],
          onCopy: _copyIp,
          onPing: () => _ping(peer),
        ),
    ]);
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, 8, 16, 32 + MediaQuery.paddingOf(context).bottom),
        children: [
          ConfigSection(t('本机', 'This device'), [
            _selfTile(context, selfName, selfIp),
            if (data.derp.isNotEmpty)
              ConfigSelectTile(title: t('中继区域', 'Home relay'), value: 'DERP (${data.derp})', readOnly: true, onTap: () {}),
            if (data.derp.isNotEmpty || dialer.isNotEmpty)
              ConfigSelectTile(
                title: t('连接通道', 'Connection via'),
                value: dialer.isNotEmpty ? dialer : t('直连', 'Direct'),
                readOnly: true,
                onTap: () {},
              ),
          ]),
          if (online.isNotEmpty) peerSection(t('在线设备 (${online.length})', 'Online (${online.length})'), online),
          if (offline.isNotEmpty) peerSection(t('离线设备 (${offline.length})', 'Offline (${offline.length})'), offline),
        ],
      ),
    );
  }

  Widget _selfTile(BuildContext context, String name, String? ip) {
    final surge = SurgeTheme.of(context);
    return MergeSemantics(
      child: Semantics(
        button: ip != null,
        child: InkWell(
          onTap: ip == null ? null : () => _copyIp(ip),
          child: Container(
            constraints: const BoxConstraints(minHeight: 54),
            padding: const EdgeInsets.fromLTRB(16, 10, 14, 10),
            child: Row(
              spacing: 10,
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 3,
                    children: [
                      Text(name, style: context.typography.rowTitle.copyWith(color: surge.textPrimary)),
                      if (ip != null)
                        Text(
                          ip,
                          style: context.typography.supporting.copyWith(color: surge.textSecondary, fontFeatures: SlclashTypeScale.tabularFigures),
                        ),
                    ],
                  ),
                ),
                if (ip != null) SlIcon(SurgeIcons.copy, size: 18, color: surge.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PeerTile extends StatelessWidget {
  const _PeerTile({
    required this.peer,
    required this.pinging,
    required this.pingResult,
    required this.onCopy,
    required this.onPing,
  });

  final HomePeerInfo peer;
  final bool pinging;
  final HomePingResult? pingResult;
  final ValueChanged<String> onCopy;
  final VoidCallback onPing;

  (String, Color)? _badge(BuildContext context, SurgeTheme surge) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final palette = surge.semantic.palette;
    final ping = pingResult;
    if (ping != null) {
      if (!ping.ok) {
        return (_pingError(context, ping.error), surge.readableInk(palette.latencyFailed, surge.card));
      }
      if (ping.path == 'direct') {
        return (t('直连 ${ping.latencyMs} ms', 'Direct ${ping.latencyMs} ms'), surge.readableInk(palette.latencyGood, surge.card));
      }
      if (ping.path == 'derp') {
        final label = ping.via.isNotEmpty ? 'DERP (${ping.via}) ${ping.latencyMs} ms' : 'DERP ${ping.latencyMs} ms';
        return (label, surge.readableInk(palette.latencySlow, surge.card));
      }
      return ('${ping.latencyMs} ms', surge.readableInk(palette.latencyGood, surge.card));
    }
    if (!peer.active) return null;
    final hint = peer.direct ? t('直连', 'Direct') : (peer.relay.isNotEmpty ? 'DERP (${peer.relay})' : '');
    return hint.isEmpty ? null : (hint, surge.textSecondary);
  }

  Widget _tag(BuildContext context, String text, Color bg, Color fg) {
    final surge = SurgeTheme.of(context);
    final ink = surge.readableInk(fg, Color.alphaBlend(bg, surge.card));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: ShapeDecoration(shape: const StadiumBorder(), color: bg),
      child: Text(text, style: context.typography.badgeLabel.copyWith(color: ink)),
    );
  }

  Widget _pingButton(BuildContext context, SurgeTheme surge, bool enabled) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final fill = surge.fill.withValues(alpha: peer.online ? 1 : .65);
    final ink = surge.readableInk(peer.online ? surge.textPrimary : surge.textSecondary, Color.alphaBlend(fill, surge.card));
    return Semantics(
      button: true,
      enabled: enabled,
      excludeSemantics: true,
      label: t('测速 ${peer.name}', 'Ping ${peer.name}'),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: enabled ? onPing : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 54, minHeight: 44),
          child: Center(
            widthFactor: 1,
            child: Opacity(
              opacity: enabled || pinging ? 1 : .45,
              child: Container(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 28),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: ShapeDecoration(shape: const StadiumBorder(), color: fill),
                alignment: Alignment.center,
                child: pinging
                    ? SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 1.8, color: ink))
                    : Text(t('测速', 'Ping'), style: context.typography.pillLabel.copyWith(color: ink)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final surge = SurgeTheme.of(context);
    final ip = peer.primaryIp;
    final badge = _badge(context, surge);
    final routes = peer.routes.length;
    final subStyle = context.typography.supporting.copyWith(
      color: surge.textSecondary,
      fontFeatures: SlclashTypeScale.tabularFigures,
    );
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: ip == null ? null : () => onCopy(ip),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Text(
                          peer.name,
                          style: context.typography.rowTitle.copyWith(
                            color: peer.online ? surge.textPrimary : surge.textSecondary,
                          ),
                        ),
                        if (peer.os.isNotEmpty) _tag(context, peer.os, surge.fill, surge.textSecondary),
                        if (routes > 0)
                          _tag(
                            context,
                            t('$routes 个子网', '$routes ${routes == 1 ? 'subnet' : 'subnets'}'),
                            surge.primary.withValues(alpha: .10),
                            surge.primary,
                          ),
                      ],
                    ),
                    if (ip != null || badge != null)
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 2,
                        children: [
                          if (ip != null) Text(ip, style: subStyle),
                          if (badge case (final text, final color))
                            Text(
                              text,
                              style: (pingResult != null
                                      ? context.typography.selectorLabel
                                      : context.typography.supporting)
                                  .copyWith(
                                    color: color,
                                    fontFeatures: SlclashTypeScale.tabularFigures,
                                  ),
                            ),
                        ],
                      ),
                    if (peer.routes.isNotEmpty)
                      Text(
                        peer.routes.join(', '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.typography.compactDescription.copyWith(
                          color: surge.textSecondary,
                          fontFeatures: SlclashTypeScale.tabularFigures,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(right: 10),
          child: _pingButton(context, surge, ip != null && !pinging),
        ),
      ],
    );
  }
}
