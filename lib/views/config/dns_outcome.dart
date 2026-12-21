part of 'dns_source.dart';

/// Separate the retained DNS request, the core's constraint and the Android
/// VPN plan. A parsed configuration says nothing about a particular lookup.
class _DnsOutcomeLine extends ConsumerWidget {
  const _DnsOutcomeLine(this.details, this.document);
  final DnsInspection details;
  final RuntimeDocument? document;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    String t(String cn, String en) => zh ? cn : en;
    String label(bool? value) => switch (value) {
      true => t('开启', 'On'),
      false => t('关闭', 'Off'),
      null => t('未核实', 'Unknown'),
    };
    final state = details.ipv6;
    final doc = document;
    final vpn = ref.watch(vpnSettingProvider);
    final sample = doc == null ? null : ref.watch(basicEvidenceProvider);
    final result = sample != null && !sample.isLoading
        ? sample.asData?.value
        : null;
    final receipt = valueAt(result?.data, ['android', 'receipt']);
    final observedVpn = establishedVpn(receipt) ? receipt['ipv6'] : null;
    final dns = doc?.submitted['dns'];
    final source = doc == null
        ? null
        : fieldOrigin(doc, doc.submitted, dnsIpv6Path);
    final local = source == FieldOrigin.local;
    final origin = switch (source) {
      FieldOrigin.local => t('本订阅覆写', 'Local override'),
      FieldOrigin.global => t('全局覆写', 'Global override'),
      FieldOrigin.dnsFallback || FieldOrigin.dnsPreset => t('应用预设', 'Preset'),
      FieldOrigin.script => t('脚本', 'Script'),
      FieldOrigin.core => t('内核默认值', 'Core default'),
      _ => t('订阅', 'Subscription'),
    };
    final parsed = details.parsed;
    final servers = dns is Map ? dns['nameserver'] : null;
    final enabled = dns is Map && dns['enable'] == true;
    final append = ref.watch(
      networkSettingProvider.select((v) => v.appendSystemDns),
    );
    final automatic = details.source == DnsSettingsSource.automatic;
    final lines = [
      if (parsed != null)
        t(
          'DNS IPv6 · 内核解析 ${label(parsed)}',
          'DNS IPv6 · Parsed ${label(parsed)}',
        ),
      if (parsed == null || parsed != state.expected)
        t(
          'DNS IPv6 · 预计${label(state.expected)}',
          'DNS IPv6 · Expected ${label(state.expected)}',
        ),
      if (state.constrained)
        t(
          '$origin请求开启，受内核 IPv6 限制。',
          '$origin requests IPv6. Core IPv6 limits it to off. The request is retained.',
        )
      else
        t(
          '内核 IPv6 预计${label(state.core)} · $origin${label(state.requested)}',
          'Core IPv6 expected ${label(state.core)} · $origin ${label(state.requested)}',
        ),
      if (vpn.enable)
        t(
          'VPN IPv6 计划${label(vpn.ipv6)}',
          'VPN IPv6 planned ${label(vpn.ipv6)}',
        )
      else
        t('计划仅使用代理，不接管 VPN', 'Proxy-only plan, VPN off'),
      if (observedVpn is bool)
        t(
          '已建立 VPN · IPv6 ${label(observedVpn)}',
          'Established VPN · IPv6 ${label(observedVpn)}',
        ),
      if (result?.previous == true)
        t('上一版仍在运行，本次预览未核实。', 'Previous version running. Preview unverified.'),
      if (result != null)
        t(
          '回读于 ${TimeOfDay.fromDateTime(result.sampled).format(context)}，未验证实际查询。',
          'Read at ${TimeOfDay.fromDateTime(result.sampled).format(context)}. Queries unverified.',
        ),
      if (servers is List &&
          (append || automatic) &&
          !servers.contains('system://'))
        t(
          '最终服务器列表未包含系统 DNS，请检查字段覆写。',
          'System DNS is missing from the final server list. Check field overrides.',
        )
      else if (servers is List && append && !automatic)
        t('最终服务器列表包含系统 DNS。', 'The final server list includes system DNS.'),
      if (details.script) t('沿用上次脚本结果', 'Using last script result'),
      if (doc != null && !enabled)
        t('预计 DNS 服务关闭。', 'DNS service expected off.'),
      if (enabled && (servers is! List || servers.isEmpty))
        t('主服务器为空，请检查解析配置。', 'No primary servers. Check DNS settings.'),
      if (enabled &&
          dns['respect-rules'] == true &&
          (dns['proxy-server-nameserver'] is! List ||
              (dns['proxy-server-nameserver'] as List).isEmpty))
        t('遵守规则需要代理节点解析服务器。', 'Respect rules requires proxy node resolvers.'),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            lines.join('\n'),
            style: context.typography.supporting.copyWith(
              color: SurgeTheme.of(context).textPrimary,
            ),
          ),
          if (doc != null && (state.constrained || local))
            Wrap(
              children: [
                if (state.constrained)
                  TextButton(
                    onPressed: () {
                      final draft = RuntimeDraft(doc, ref.read(configProvider));
                      draft.update(['ipv6'], true);
                      draft.pin(['ipv6']);
                      reviewBasic(ref, draft);
                    },
                    child: Text(t('开启内核 IPv6', 'Enable core IPv6')),
                  ),
                if (local)
                  TextButton(
                    onPressed: () {
                      final draft = RuntimeDraft(doc, ref.read(configProvider));
                      draft.reset(dnsIpv6Path);
                      reviewBasic(ref, draft);
                    },
                    child: Text(t('DNS IPv6 恢复跟随', 'Follow upstream DNS IPv6')),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
