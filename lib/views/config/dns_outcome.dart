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
          'DNS 返回 IPv6 地址 · 已读取配置 · ${label(parsed)}',
          'DNS IPv6 answers · Configured ${label(parsed)}',
        ),
      if (parsed == null || parsed != state.expected)
        t(
          'DNS 返回 IPv6 地址 · 预计${label(state.expected)}',
          'DNS IPv6 answers · Expected ${label(state.expected)}',
        ),
      if (state.constrained)
        t(
          '代理未开启 IPv6，DNS 的 IPv6 设置暂不生效。来源为$origin。',
          '$origin requests IPv6. Core IPv6 limits it to off. The request is retained.',
        )
      else
        t(
          '代理 IPv6 预计${label(state.core)} · $origin${label(state.requested)}',
          'Core IPv6 expected ${label(state.core)} · $origin ${label(state.requested)}',
        ),
      if (vpn.enable)
        t(
          'VPN IPv6 预计${label(vpn.ipv6)}',
          'VPN IPv6 planned ${label(vpn.ipv6)}',
        )
      else
        t('预计仅使用代理，不启用 VPN', 'Proxy-only plan, VPN off'),
      if (observedVpn is bool)
        t(
          '已建立 VPN · IPv6 ${label(observedVpn)}',
          'Established VPN · IPv6 ${label(observedVpn)}',
        ),
      if (result?.previous == true)
        t(
          '仍在使用之前的配置，本次修改尚未确认。',
          'Previous configuration still active. Preview not verified.',
        ),
      if (result != null)
        t(
          '读取于 ${TimeOfDay.fromDateTime(result.sampled).format(context)}，未测试实际查询。',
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
        t('尚未设置日常解析服务器。', 'No primary servers. Check DNS settings.'),
      if (enabled &&
          dns['respect-rules'] == true &&
          (dns['proxy-server-nameserver'] is! List ||
              (dns['proxy-server-nameserver'] as List).isEmpty))
        t(
          '按分流规则查询时，请先设置解析节点地址的 DNS 服务器。',
          'Respect rules requires proxy node resolvers.',
        ),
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
                    child: Text(t('开启代理 IPv6', 'Enable core IPv6')),
                  ),
                if (local)
                  TextButton(
                    onPressed: () {
                      final draft = RuntimeDraft(doc, ref.read(configProvider));
                      draft.reset(dnsIpv6Path);
                      reviewBasic(ref, draft);
                    },
                    child: Text(
                      t('取消本订阅的 DNS IPv6 修改', 'Follow upstream DNS IPv6'),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
