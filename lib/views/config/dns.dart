import 'package:fl_clash/providers/basic_preview.dart';
import 'dns_review.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';

import 'dns_source.dart';

part 'dns_presets.dart';
part 'dns_preset_icons.dart';

class OverrideItem extends ConsumerWidget {
  const OverrideItem({super.key, this.description});

  final String? description;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final override = ref.watch(scopedOverrideDnsProvider);
    return ListItem.switchItem(
      title: Text(settingsText(context, '使用应用的 DNS 设置', 'Use app DNS settings')),
      subtitle: Text(
        description ??
            settingsText(
              context,
              '开启后使用应用预设。关闭时保留已保存的预设。',
              'Turning this off keeps the saved presets.',
            ),
      ),
      delegate: SwitchDelegate(
        value: override,
        onChanged: (bool value) async {
          await reviewDnsToggle(ref, doc, value);
        },
      ),
    );
  }
}

class StatusItem extends ConsumerWidget {
  const StatusItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final appLocalizations = context.appLocalizations;
    final enable = ref.watch(
      effectivePatchProvider.select((state) => state.dns.enable),
    );
    final item = ListItem.switchItem(
      title: Text(appLocalizations.status),
      subtitle: Text(appLocalizations.statusDesc),
      delegate: SwitchDelegate(
        value: enable,
        onChanged: (bool value) async {
          if (!context.mounted) return;
          reviewDnsPreset(ref, doc, (state) => state.copyWith(enable: value));
        },
      ),
    );
    return _presetRow(context, _DnsField.status, item);
  }
}

class ListenItem extends ConsumerWidget {
  const ListenItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final appLocalizations = context.appLocalizations;
    final listen = ref.watch(
      effectivePatchProvider.select((state) => state.dns.listen),
    );
    final item = ListItem.input(
      title: Text(appLocalizations.listen),
      subtitle: Text(listen),
      delegate: InputDelegate(
        title: appLocalizations.listen,
        value: listen,
        validator: (value) {
          if (value == null || value.isEmpty) {
            return appLocalizations.emptyTip(appLocalizations.listen);
          }
          return null;
        },
        onChanged: (String? value) {
          if (value == null) {
            return;
          }
          if (!context.mounted) return;
          reviewDnsPreset(ref, doc, (state) => state.copyWith(listen: value));
        },
      ),
    );
    return _presetRow(context, _DnsField.listen, item);
  }
}

class PreferH3Item extends ConsumerWidget {
  const PreferH3Item({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final appLocalizations = context.appLocalizations;
    final preferH3 = ref.watch(
      effectivePatchProvider.select((state) => state.dns.preferH3),
    );
    final item = ListItem.switchItem(
      title: const Text('PreferH3'),
      subtitle: Text(appLocalizations.preferH3Desc),
      delegate: SwitchDelegate(
        value: preferH3,
        onChanged: (bool value) async {
          if (!context.mounted) return;
          reviewDnsPreset(ref, doc, (state) => state.copyWith(preferH3: value));
        },
      ),
    );
    return _presetRow(context, _DnsField.preferH3, item);
  }
}

class IPv6Item extends ConsumerWidget {
  const IPv6Item({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final ipv6 = ref.watch(
      effectivePatchProvider.select((state) => state.dns.ipv6),
    );
    final item = ListItem.switchItem(
      title: const Text('IPv6'),
      subtitle: Text(
        settingsText(
          context,
          '允许 DNS 返回 IPv6 地址（AAAA）',
          'Allow DNS IPv6 answers (AAAA)',
        ),
      ),
      delegate: SwitchDelegate(
        value: ipv6,
        onChanged: (bool value) async {
          if (!context.mounted) return;
          reviewDnsPreset(ref, doc, (state) => state.copyWith(ipv6: value));
        },
      ),
    );
    return _presetRow(context, _DnsField.ipv6, item);
  }
}

class RespectRulesItem extends ConsumerWidget {
  const RespectRulesItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final respectRules = ref.watch(
      effectivePatchProvider.select((state) => state.dns.respectRules),
    );
    final item = ListItem.switchItem(
      title: Text(settingsText(context, '按分流规则查询', 'Follow routing rules')),
      subtitle: Text(settingsText(context, '请先设置解析节点地址的 DNS 服务器', 'Configure proxy address resolvers first.')),
      delegate: SwitchDelegate(
        value: respectRules,
        onChanged: (bool value) async {
          if (!context.mounted) return;
          reviewDnsPreset(
            ref,
            doc,
            (state) => state.copyWith(respectRules: value),
          );
        },
      ),
    );
    return _presetRow(context, _DnsField.respectRules, item);
  }
}

class DnsModeItem extends ConsumerWidget {
  const DnsModeItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final appLocalizations = context.appLocalizations;
    final enhancedMode = ref.watch(
      effectivePatchProvider.select((state) => state.dns.enhancedMode),
    );
    final item = ListItem<DnsMode>.options(
      title: Text(appLocalizations.dnsMode),
      subtitle: Text(enhancedMode.name),
      delegate: OptionsDelegate(
        title: appLocalizations.dnsMode,
        options: DnsMode.values,
        onChanged: (value) {
          if (value == null) {
            return;
          }
          if (!context.mounted) return;
          reviewDnsPreset(
            ref,
            doc,
            (state) => state.copyWith(enhancedMode: value),
          );
        },
        textBuilder: (dnsMode) => dnsMode.name,
        value: enhancedMode,
      ),
    );
    return _presetRow(context, _DnsField.dnsMode, item);
  }
}

class FakeIpRangeItem extends ConsumerWidget {
  const FakeIpRangeItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final appLocalizations = context.appLocalizations;
    final fakeIpRange = ref.watch(
      effectivePatchProvider.select((state) => state.dns.fakeIpRange),
    );
    final item = ListItem.input(
      title: Text(appLocalizations.fakeipRange),
      subtitle: Text(fakeIpRange),
      delegate: InputDelegate(
        title: appLocalizations.fakeipRange,
        value: fakeIpRange,
        validator: (value) {
          if (value == null || value.isEmpty) {
            return appLocalizations.emptyTip(appLocalizations.fakeipRange);
          }
          return null;
        },
        onChanged: (String? value) {
          if (value == null) {
            return;
          }
          if (!context.mounted) return;
          reviewDnsPreset(
            ref,
            doc,
            (state) => state.copyWith(fakeIpRange: value),
          );
        },
      ),
    );
    return _presetRow(context, _DnsField.fakeIpRange, item);
  }
}

class FakeIpFilterItem extends ConsumerWidget {
  const FakeIpFilterItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final appLocalizations = context.appLocalizations;
    final fakeIpFilter = ref.watch(
      effectivePatchProvider.select((state) => state.dns.fakeIpFilter),
    );
    final item = ListItem.open(
      title: Text(appLocalizations.fakeipFilter),
      delegate: OpenDelegate(
        blur: false,
        widget: ListInputPage(
          title: appLocalizations.fakeipFilter,
          items: fakeIpFilter,
          titleBuilder: (item) => Text(item),
        ),
        onChanged: (items) {
          if (!context.mounted) return;
          reviewDnsPreset(
            ref,
            doc,
            (state) => state.copyWith(fakeIpFilter: List.from(items)),
          );
        },
      ),
    );
    return _presetRow(context, _DnsField.fakeIpFilter, item);
  }
}

class DefaultNameserverItem extends ConsumerWidget {
  const DefaultNameserverItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final appLocalizations = context.appLocalizations;
    final defaultNameserver = ref.watch(
      effectivePatchProvider.select((state) => state.dns.defaultNameserver),
    );
    final item = ListItem.open(
      title: Text(settingsText(context, '解析 DNS 服务器地址', 'Resolve DNS server addresses')),
      subtitle: Text(appLocalizations.defaultNameserverDesc),
      delegate: OpenDelegate(
        blur: false,
        widget: ListInputPage(
          title: settingsText(context, '解析 DNS 服务器地址', 'Resolve DNS server addresses'),
          items: defaultNameserver,
          titleBuilder: (item) => Text(item),
        ),
        onChanged: (items) {
          if (!context.mounted) return;
          reviewDnsPreset(
            ref,
            doc,
            (state) => state.copyWith(defaultNameserver: List.from(items)),
          );
        },
      ),
    );
    return _presetRow(context, _DnsField.defaultNameserver, item);
  }
}

class NameserverItem extends ConsumerWidget {
  const NameserverItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final appLocalizations = context.appLocalizations;
    final nameserver = ref.watch(
      effectivePatchProvider.select((state) => state.dns.nameserver),
    );
    final item = ListItem.open(
      title: Text(settingsText(context, '日常解析服务器', 'Primary servers')),
      subtitle: Text(appLocalizations.nameserverDesc),
      delegate: OpenDelegate(
        blur: false,
        widget: ListInputPage(
          title: settingsText(context, '日常解析服务器', 'Primary servers'),
          items: nameserver,
          titleBuilder: (item) => Text(item),
        ),
        onChanged: (items) {
          if (!context.mounted) return;
          reviewDnsPreset(
            ref,
            doc,
            (state) => state.copyWith(nameserver: List.from(items)),
          );
        },
      ),
    );
    return _presetRow(context, _DnsField.nameserver, item);
  }
}

class UseHostsItem extends ConsumerWidget {
  const UseHostsItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final appLocalizations = context.appLocalizations;
    final useHosts = ref.watch(
      effectivePatchProvider.select((state) => state.dns.useHosts),
    );
    final item = ListItem.switchItem(
      title: Text(appLocalizations.useHosts),
      delegate: SwitchDelegate(
        value: useHosts,
        onChanged: (bool value) async {
          if (!context.mounted) return;
          reviewDnsPreset(ref, doc, (state) => state.copyWith(useHosts: value));
        },
      ),
    );
    return _presetRow(context, _DnsField.useHosts, item);
  }
}

class UseSystemHostsItem extends ConsumerWidget {
  const UseSystemHostsItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final appLocalizations = context.appLocalizations;
    final useSystemHosts = ref.watch(
      effectivePatchProvider.select((state) => state.dns.useSystemHosts),
    );
    final item = ListItem.switchItem(
      title: Text(appLocalizations.useSystemHosts),
      delegate: SwitchDelegate(
        value: useSystemHosts,
        onChanged: (bool value) async {
          if (!context.mounted) return;
          reviewDnsPreset(
            ref,
            doc,
            (state) => state.copyWith(useSystemHosts: value),
          );
        },
      ),
    );
    return _presetRow(context, _DnsField.useSystemHosts, item);
  }
}

class NameserverPolicyItem extends ConsumerWidget {
  const NameserverPolicyItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final appLocalizations = context.appLocalizations;
    final nameserverPolicy = ref.watch(
      effectivePatchProvider.select((state) => state.dns.nameserverPolicy),
    );
    final item = ListItem.open(
      title: Text(appLocalizations.nameserverPolicy),
      subtitle: Text(appLocalizations.nameserverPolicyDesc),
      delegate: OpenDelegate(
        blur: false,
        widget: MapInputPage(
          title: appLocalizations.nameserverPolicy,
          map: nameserverPolicy,
          keyHint: appLocalizations.key,
          valueHint: appLocalizations.value,
          showFieldLabels: false,
          titleBuilder: (item) => Text(item.key),
          subtitleBuilder: (item) => Text(item.value),
        ),
        onChanged: (value) {
          if (!context.mounted) return;
          reviewDnsPreset(
            ref,
            doc,
            (state) => state.copyWith(nameserverPolicy: value),
          );
        },
      ),
    );
    return _presetRow(context, _DnsField.nameserverPolicy, item);
  }
}

class ProxyServerNameserverItem extends ConsumerWidget {
  const ProxyServerNameserverItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final appLocalizations = context.appLocalizations;
    final proxyServerNameserver = ref.watch(
      effectivePatchProvider.select((state) => state.dns.proxyServerNameserver),
    );
    final item = ListItem.open(
      title: Text(settingsText(context, '解析节点地址', 'Resolve proxy addresses')),
      subtitle: Text(appLocalizations.proxyNameserverDesc),
      delegate: OpenDelegate(
        blur: false,
        widget: ListInputPage(
          title: settingsText(context, '解析节点地址', 'Resolve proxy addresses'),
          items: proxyServerNameserver,
          titleBuilder: (item) => Text(item),
        ),
        onChanged: (items) {
          if (!context.mounted) return;
          reviewDnsPreset(
            ref,
            doc,
            (state) => state.copyWith(proxyServerNameserver: List.from(items)),
          );
        },
      ),
    );
    return _presetRow(context, _DnsField.proxyServerNameserver, item);
  }
}

class FallbackItem extends ConsumerWidget {
  const FallbackItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final appLocalizations = context.appLocalizations;
    final fallback = ref.watch(
      effectivePatchProvider.select((state) => state.dns.fallback),
    );
    final item = ListItem.open(
      title: Text(appLocalizations.fallback),
      subtitle: Text(appLocalizations.fallbackDesc),
      delegate: OpenDelegate(
        blur: false,
        widget: ListInputPage(
          title: appLocalizations.fallback,
          items: fallback,
          titleBuilder: (item) => Text(item),
        ),
        onChanged: (items) {
          if (!context.mounted) return;
          reviewDnsPreset(
            ref,
            doc,
            (state) => state.copyWith(fallback: List.from(items)),
          );
        },
      ),
    );
    return _presetRow(context, _DnsField.fallback, item);
  }
}

class GeoipItem extends ConsumerWidget {
  const GeoipItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final geoip = ref.watch(
      effectivePatchProvider.select((state) => state.dns.fallbackFilter.geoip),
    );
    final item = ListItem.switchItem(
      title: const Text('Geoip'),
      delegate: SwitchDelegate(
        value: geoip,
        onChanged: (bool value) async {
          if (!context.mounted) return;
          reviewDnsPreset(
            ref,
            doc,
            (state) => state.copyWith.fallbackFilter(geoip: value),
          );
        },
      ),
    );
    return _presetRow(context, _DnsField.geoip, item);
  }
}

class GeoipCodeItem extends ConsumerWidget {
  const GeoipCodeItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final appLocalizations = context.appLocalizations;
    final geoipCode = ref.watch(
      effectivePatchProvider.select(
        (state) => state.dns.fallbackFilter.geoipCode,
      ),
    );
    final item = ListItem.input(
      title: Text(appLocalizations.geoipCode),
      subtitle: Text(geoipCode),
      delegate: InputDelegate(
        title: appLocalizations.geoipCode,
        value: geoipCode,
        validator: (value) {
          if (value == null || value.isEmpty) {
            return appLocalizations.emptyTip(appLocalizations.geoipCode);
          }
          return null;
        },
        onChanged: (String? value) {
          if (value == null) {
            return;
          }
          if (!context.mounted) return;
          reviewDnsPreset(
            ref,
            doc,
            (state) => state.copyWith.fallbackFilter(geoipCode: value),
          );
        },
      ),
    );
    return _presetRow(context, _DnsField.geoipCode, item);
  }
}

class GeositeItem extends ConsumerWidget {
  const GeositeItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final geosite = ref.watch(
      effectivePatchProvider.select(
        (state) => state.dns.fallbackFilter.geosite,
      ),
    );
    final item = ListItem.open(
      title: const Text('Geosite'),
      delegate: OpenDelegate(
        blur: false,
        widget: ListInputPage(
          title: 'Geosite',
          items: geosite,
          titleBuilder: (item) => Text(item),
        ),
        onChanged: (items) {
          if (!context.mounted) return;
          reviewDnsPreset(
            ref,
            doc,
            (state) => state.copyWith.fallbackFilter(geosite: List.from(items)),
          );
        },
      ),
    );
    return _presetRow(context, _DnsField.geosite, item);
  }
}

class IpcidrItem extends ConsumerWidget {
  const IpcidrItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final appLocalizations = context.appLocalizations;
    final ipcidr = ref.watch(
      effectivePatchProvider.select((state) => state.dns.fallbackFilter.ipcidr),
    );
    final item = ListItem.open(
      title: Text(appLocalizations.ipcidr),
      delegate: OpenDelegate(
        blur: false,
        widget: ListInputPage(
          title: appLocalizations.ipcidr,
          items: ipcidr,
          titleBuilder: (item) => Text(item),
        ),
        onChanged: (items) {
          if (!context.mounted) return;
          reviewDnsPreset(
            ref,
            doc,
            (state) => state.copyWith.fallbackFilter(ipcidr: List.from(items)),
          );
        },
      ),
    );
    return _presetRow(context, _DnsField.ipcidr, item);
  }
}

class DomainItem extends ConsumerWidget {
  const DomainItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final appLocalizations = context.appLocalizations;
    final domain = ref.watch(
      effectivePatchProvider.select((state) => state.dns.fallbackFilter.domain),
    );
    final item = ListItem.open(
      title: Text(appLocalizations.domain),
      delegate: OpenDelegate(
        blur: false,
        widget: ListInputPage(
          title: appLocalizations.domain,
          items: domain,
          titleBuilder: (item) => Text(item),
        ),
        onChanged: (items) {
          if (!context.mounted) return;
          reviewDnsPreset(
            ref,
            doc,
            (state) => state.copyWith.fallbackFilter(domain: List.from(items)),
          );
        },
      ),
    );
    return _presetRow(context, _DnsField.domain, item);
  }
}

class DnsOptions extends StatelessWidget {
  const DnsOptions({super.key});

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return Column(
      children: generateSection(
        title: appLocalizations.options,
        items: [
          const StatusItem(),
          const ListenItem(),
          const UseHostsItem(),
          const UseSystemHostsItem(),
          const IPv6Item(),
          const RespectRulesItem(),
          const PreferH3Item(),
          const DnsModeItem(),
          const FakeIpRangeItem(),
          const FakeIpFilterItem(),
          const DefaultNameserverItem(),
          const NameserverPolicyItem(),
          const NameserverItem(),
          const FallbackItem(),
          const ProxyServerNameserverItem(),
        ],
      ),
    );
  }
}

class FallbackFilterOptions extends StatelessWidget {
  const FallbackFilterOptions({super.key});

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return Column(
      children: generateSection(
        title: appLocalizations.fallbackFilter,
        items: [
          const GeoipItem(),
          const GeoipCodeItem(),
          const GeositeItem(),
          const IpcidrItem(),
          const DomainItem(),
        ],
      ),
    );
  }
}

const dnsItems = <Widget>[
  OverrideItem(),
  DnsOptions(),
  FallbackFilterOptions(),
];

class DnsListView extends ConsumerWidget {
  const DnsListView({super.key, this.renewal = useR42});
  final bool renewal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (renewal) {
      return DnsSourcePanel(
        presetsBuilder: (editable) => _DnsPresets(editable: editable),
      );
    }
    final source = ref.watch(dnsSettingsSourceProvider);
    final value = source.isLoading ? null : source.asData?.value;
    final editable =
        ref.watch(activeScopeProvider) != null &&
        (value == DnsSettingsSource.override ||
            value == DnsSettingsSource.automatic);
    final label = switch (value) {
      DnsSettingsSource.subscription => settingsText(
        context,
        '来自订阅。下方的应用预设仅供查看。',
        'Using subscription DNS. App presets are read-only.',
      ),
      DnsSettingsSource.override => settingsText(
        context,
        '使用应用设置，可编辑下方预设。',
        'Using app DNS settings. You can edit the presets below.',
      ),
      DnsSettingsSource.automatic => settingsText(
        context,
        '订阅未启用 DNS，应用已自动补全。',
        'Source DNS is disabled: APP fallback includes system DNS.',
      ),
      null when ref.watch(currentProfileIdProvider) == null => settingsText(
        context,
        '请先添加或选择订阅，再设置 DNS。',
        'Add a subscription before configuring DNS override',
      ),
      null => settingsText(
        context,
        source.isLoading ? '正在确认 DNS 来源…' : 'DNS 来源暂不可用，请选择订阅并等待内核就绪。',
        source.isLoading
            ? 'Resolving DNS source…'
            : 'DNS source unavailable; select a profile and wait for the core.',
      ),
    };
    return generateListView([
      if (value != null)
        OverrideItem(description: label)
      else
        ListItem(title: Text(label)),
      if (source.hasError || (value == null && !source.isLoading))
        TextButton(
          onPressed: () => ref.invalidate(dnsSettingsSourceProvider),
          child: Text(settingsText(context, '重试', 'Retry')),
        ),
      if (value != null)
        IgnorePointer(
          ignoring: !editable,
          child: ExcludeSemantics(
            excluding: !editable,
            child: Opacity(
              opacity: editable ? 1 : 0.45,
              child: const DnsOptions(),
            ),
          ),
        ),
      if (value != null)
        IgnorePointer(
          ignoring: !editable,
          child: ExcludeSemantics(
            excluding: !editable,
            child: Opacity(
              opacity: editable ? 1 : 0.45,
              child: const FallbackFilterOptions(),
            ),
          ),
        ),
    ]);
  }
}
