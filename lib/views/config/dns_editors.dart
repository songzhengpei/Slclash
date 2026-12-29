import 'dart:io';

import 'package:collection/collection.dart';

import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/input.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';

import 'config_dialogs.dart';
import 'config_override_actions.dart' show sharedPrivateDnsMessage;

const fallbackLazyKey = 'dns.fallback-lazy-query';
const _primary = 'dns.nameserver';
const _bootstrap = 'dns.default-nameserver';
const _filter = 'dns.fallback-filter';
const _geoIp = '$_filter.geoip';
const _country = '$_filter.geoip-code';
const _ranges = '$_filter.ipcidr';
const _equality = DeepCollectionEquality();

bool _validServer(String server) {
  final address = server.split('#').first;
  if (InternetAddress.tryParse(address) != null) return true;
  if (address == 'system' || address == 'system://' || address == 'dhcp://') {
    return true;
  }
  if (address.startsWith('sdns://')) {
    return RegExp(r'^sdns://[a-zA-Z0-9_-]+=*$').hasMatch(address);
  }
  if (address.contains(RegExp(r'\s'))) return false;
  final uri = Uri.tryParse(
    address.contains('://') ? address : 'udp://$address',
  );
  if (uri == null ||
      uri.host.isEmpty ||
      uri.port > 65535 ||
      (uri.hasPort && uri.port < 1)) {
    return false;
  }
  if (RegExp(r'^[\d.]+$').hasMatch(uri.host) &&
      InternetAddress.tryParse(uri.host) == null) {
    return false;
  }
  const protocols = {'udp', 'tcp', 'tls', 'https', 'http', 'h3', 'quic'};
  const special = {'dhcp', 'rcode', 'ts', 'tailscale', 'et', 'easytier'};
  return protocols.contains(uri.scheme) || special.contains(uri.scheme);
}

class DnsEditors {
  const DnsEditors({
    required this.context,
    required this.config,
    required this.shared,
    required this.global,
    required this.modified,
    required this.save,
    required this.reset,
  });

  final BuildContext context;
  final EffectiveConfig config, shared;
  final bool global;
  final Set<String> modified;
  final ValueChanged<Map<String, dynamic>> save;
  final ValueChanged<Set<String>> reset;

  T _value<T>(String key) => config.field<T>(key.split('.')).configuredValue;
  List<String> _list(String key) => _value<List<String>>(key);
  String _t(String zh, String en) => settingsText(context, zh, en);
  String get _resetLabel => global ? _t('清除覆写', 'Clear override') : _t('恢复订阅默认', 'Reset');

  VoidCallback? _restore(Set<String> keys) {
    final changed = modified.intersection(keys);
    return changed.isEmpty ? null : () => reset(changed);
  }

  void _show(Widget dialog) {
    globalState.showCommonDialog<void>(context: context, child: dialog);
  }

  void mode() {
    const key = 'dns.enhanced-mode';
    final current = _value<String>(key);
    _show(
      ConfigOptionDialog<String>(
        title: _t('解析模式', 'DNS mode'),
        selected: current,
        options: [
          ('Fake-IP', _t('先返回虚拟地址，连接时再解析', 'Return virtual IP first, resolve on connect'), 'fake-ip'),
          ('Redir-Host', _t('直接返回域名对应的真实地址', 'Return resolved real IP directly'), 'redir-host'),
        ],
        onSelect: (value) {
          if (value != current) save({key: value});
        },
        resetLabel: _resetLabel,
        onReset: _restore({key}),
      ),
    );
  }

  void presets() {
    const domestic = {
      _primary: ['https://dns.alidns.com/dns-query', 'https://doh.pub/dns-query'],
      _bootstrap: ['223.5.5.5', '119.29.29.29'],
    };
    const overseas = {
      _primary: ['https://cloudflare-dns.com/dns-query', 'https://dns.google/dns-query'],
      _bootstrap: ['1.1.1.1', '8.8.8.8'],
    };
    final current = {_primary: _list(_primary), _bootstrap: _list(_bootstrap)};
    _show(
      ConfigOptionDialog<Map<String, List<String>>>(
        title: _t('套用常用预设', 'Apply preset'),
        options: [
          (_t('国内推荐', 'China (AliDNS & DNSPod)'), _t('默认和基础 DNS · 阿里云与 DNSPod', 'Nameservers & bootstrap · AliDNS & DNSPod'), domestic),
          (_t('海外常用', 'Global (Cloudflare & Google)'), _t('默认和基础 DNS · Cloudflare 与 Google', 'Nameservers & bootstrap · Cloudflare & Google'), overseas),
        ],
        selected: [domestic, overseas].firstWhereOrNull((p) => _equality.equals(p, current)),
        onSelect: save,
        resetLabel: _resetLabel,
        onReset: _restore({_primary, _bootstrap}),
      ),
    );
  }

  String? _checkText(String value) {
    if (value.trim().isEmpty) return _t('请填写内容', 'Enter a value');
    if (global && !isSafeSharedDnsText(value)) {
      return _t('共用地址不能包含账号或密钥', 'Shared endpoints cannot include credentials or tokens');
    }
    return null;
  }

  String? _checkServer(String address) {
    if (global && !isSafeSharedDnsServer(address)) return sharedPrivateDnsMessage(context);
    return _validServer(address) ? null : _t('请检查服务器地址', 'Check the server address');
  }

  void servers(String key, String title) {
    final fallback = key == 'dns.fallback';
    final values = _list(key);
    final filters = <String, dynamic>{};
    final pinned = fallback && modified.contains(fallbackLazyKey);
    final initial = pinned ? _value<bool?>(fallbackLazyKey) : null;
    var lazy = initial;
    _show(
      ConfigListDialog(
        title: title,
        values: values,
        validate: (address) {
          if (key != _bootstrap) return _checkServer(address);
          if (global && !isSafeSharedDnsServer(address)) return sharedPrivateDnsMessage(context);
          // Keep previously supplied encrypted bootstrap endpoints untouched.
          if (values.contains(address) || InternetAddress.tryParse(address) != null) {
            return _checkText(address);
          }
          return _checkText(address) ?? _t('基础 DNS 请使用纯 IP 地址', 'Use a plain IP address for bootstrap DNS');
        },
        allowEmpty: key != _primary && key != _bootstrap,
        resetLabel: fallback ? _t('重置全部备用 DNS 设置', 'Reset all fallback DNS settings') : _resetLabel,
        onReset: _restore({
          key,
          if (fallback) fallbackLazyKey,
          if (fallback) ...modified.where((k) => k.startsWith('$_filter.')),
        }),
        footer: !fallback
            ? null
            : (draft) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (draft.isNotEmpty || pinned)
                    _choice(
                      key: fallbackLazyKey,
                      label: _t('备用查询方式', 'Fallback query mode'),
                      yes: _t('按需', 'On demand'),
                      no: _t('并行', 'Parallel'),
                      value: lazy,
                      onChanged: (v) => lazy = v,
                      active: draft.isNotEmpty,
                    ),
                  if (draft.isNotEmpty)
                    TextButton(
                      onPressed: () => _filters(filters),
                      child: Text(_t('备用过滤策略', 'Fallback filters')),
                    ),
                ],
              ),
        onSave: (next) {
          final changes = {
            if (!_equality.equals(values, next)) key: next,
            if (fallback && lazy != initial && (next.isNotEmpty || pinned))
              fallbackLazyKey: lazy,
            if (next.isNotEmpty) ...filters,
          };
          if (changes.isNotEmpty) save(changes);
        },
      ),
    );
  }

  // Nested dialogs only update the parent draft. Cancelling the server list
  // must discard even a previously confirmed filter edit.
  void _filters(Map<String, dynamic> pending) {
    final form = GlobalKey<FormState>();
    final changes = Map.of(pending);
    final initialGeo = _value<bool?>(_geoIp) ?? true;
    final initialCountry = _value<String?>(_country) ?? 'CN';
    var country = changes[_country] as String? ?? initialCountry;
    void update(String key, dynamic value, dynamic initial) {
      if (_equality.equals(value, initial)) {
        changes.remove(key);
      } else {
        changes[key] = value;
      }
    }

    _show(
      StatefulBuilder(
        builder: (dialog, refresh) {
          List<String> current(String key) => changes[key] ?? _list(key);
          Widget entry(String key, String title, String label) {
            final values = current(key);
            return SurgeListTile(
              title: title,
              subtitle: values.isEmpty
                  ? _t('未设置', 'Not set')
                  : _t('${values.length} 项', '${values.length}'),
              showChevron: true,
              showDivider: key != '$_filter.domain',
              onTap: () => _show(
                ConfigListDialog(
                  title: title,
                  values: values,
                  addLabel: label,
                  validate: (value) =>
                      key == _ranges && validateRouteCidr(value) != null
                      ? _t('请检查 IP 网段', 'Check the IP CIDR')
                      : _checkText(value),
                  onSave: (next) =>
                      refresh(() => update(key, next, _list(key))),
                ),
              ),
            );
          }

          return CommonDialog(
            title: _t('备用过滤策略', 'Fallback filters'),
            wide: true,
            actions: configDialogActions(
              dialog,
              onSave: () {
                if (!form.currentState!.validate()) return;
                update(_country, country, initialCountry);
                pending
                  ..clear()
                  ..addAll(changes);
                Navigator.pop(dialog);
              },
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                SurgeToggleFieldRow(
                  label: _t('按 IP 所在地区过滤', 'Filter by IP region'),
                  value: changes[_geoIp] ?? initialGeo,
                  onChanged: (v) =>
                      refresh(() => update(_geoIp, v, initialGeo)),
                ),
                Form(
                  key: form,
                  child: _input(
                    _t('地区代码', 'Country code'),
                    country,
                    (s) => country = s.toUpperCase(),
                    (s) => RegExp(r'^[A-Za-z]{2}$').hasMatch(s)
                        ? null
                        : _t('请填写两位地区代码', 'Enter a 2-letter country code'),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.symmetric(
                      horizontal: BorderSide(
                        color: SurgeTheme.of(dialog).separator.withValues(alpha: .7),
                        width: SurgeTheme.of(dialog).spacing.hairline,
                      ),
                    ),
                  ),
                  child: Column(
                    children: [
                      entry('$_filter.geosite', _t('域名分类', 'Geosite'), _t('添加分类', 'Add category')),
                      Divider(
                        height: 0,
                        thickness: SurgeTheme.of(dialog).spacing.hairline,
                        color: SurgeTheme.of(dialog).separator.withValues(alpha: .65),
                      ),
                      entry(_ranges, _t('IP 网段', 'IP CIDR'), _t('添加网段', 'Add CIDR')),
                      Divider(
                        height: 0,
                        thickness: SurgeTheme.of(dialog).spacing.hairline,
                        color: SurgeTheme.of(dialog).separator.withValues(alpha: .65),
                      ),
                      entry('$_filter.domain', _t('域名', 'Domain'), _t('添加域名', 'Add domain')),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _input(
    String label,
    String initial,
    ValueChanged<String> change,
    String? Function(String) check,
  ) => SurgeField(
    label: label,
    child: TextFormField(
      initialValue: initial,
      autocorrect: false,
      enableSuggestions: false,
      style: context.typography.body,
      decoration: surgeInputDecoration(
        context,
        dialogGlass: true,
      ).copyWith(errorMaxLines: 2),
      onChanged: (s) => change(s.trim()),
      validator: (s) => check(s?.trim() ?? ''),
    ),
  );

  Widget _choice({
    required String key,
    required String label,
    required String yes,
    required String no,
    required bool? value,
    required ValueChanged<bool?> onChanged,
    required bool active,
  }) {
    final field = shared.field<bool?>(key.split('.'));
    final followsShared = !global && field.source == FieldSource.globalOverride;
    final inherited = followsShared ? field.configuredValue : field.sourceValue;
    final origin = followsShared
        ? _t('共用设置', 'Shared')
        : inherited == null
        ? _t('内核默认', 'Core default')
        : _t('订阅', 'Profile');
    final order = key == fallbackLazyKey
        ? const [true, false]
        : const [false, true];
    final state = inherited == true ? yes : no;
    final followLabel = '$origin · $state';
    final inactive = _t('未生效', 'Inactive');
    return StatefulBuilder(
      builder: (context, refresh) => SurgeField(
        label: label,
        child: Tooltip(
          message: active ? followLabel : inactive,
          excludeFromSemantics: true,
          child: Semantics(
            container: true,
            label: label,
            value: !active
                ? inactive
                : switch (value) {
                    null => followLabel,
                    true => yes,
                    false => no,
                  },
            child: SurgeSegmentedControl<bool?>(
              value: value,
              height: SurgeTheme.of(context).controls.minimumTapExtent + 8,
              items: [
                SurgeSegmentedItem(value: null, label: _t('跟随', 'Follow')),
                for (final flag in order)
                  SurgeSegmentedItem(value: flag, label: flag ? yes : no),
              ],
              onChanged: (v) {
                refresh(() => value = v);
                onChanged(v);
              },
            ),
          ),
        ),
      ),
    );
  }

  void fakeIp() {
    const range = 'dns.fake-ip-range';
    const filter = 'dns.fake-ip-filter';
    final form = GlobalKey<FormState>();
    final original = _value<String>(range);
    final filters = _list(filter);
    const mapping = 'dns.fake-ip-disable-mapping';
    final active = _value<String>('dns.enhanced-mode') == 'fake-ip';
    final initial = modified.contains(mapping) ? _value<bool?>(mapping) : null;
    var disabled = initial;
    var cidr = original;
    _show(
      ConfigListDialog(
        title: _t('Fake-IP 设置', 'Fake-IP settings'),
        header: Form(
          key: form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              _input(
                _t('Fake-IP 网段', 'Fake-IP range'),
                original,
                (s) => cidr = s,
                (value) => isFakeIpRange(value)
                    ? null
                    : _t('请输入 IPv4 网段，如 198.18.0.1/16', 'Enter an IPv4 CIDR, e.g. 198.18.0.1/16'),
              ),
              _choice(
                key: mapping,
                label: _t('真实 IP 域名映射', 'Real-IP domain mapping'),
                yes: _t('关闭', 'Disabled'),
                no: _t('开启', 'Enabled'),
                value: disabled,
                onChanged: (v) => disabled = v,
                active: active,
              ),
            ],
          ),
        ),
        values: filters,
        sectionLabel: _t('Fake-IP 过滤', 'Fake-IP filter'),
        addLabel: _t('添加过滤规则', 'Add filter rule'),
        validate: _checkText,
        beforeSave: () => form.currentState!.validate(),
        resetLabel: _t('重置全部 Fake-IP 设置', 'Reset all Fake-IP settings'),
        onReset: _restore({range, mapping, filter}),
        onSave: (next) {
          final changes = {
            if (original != cidr) range: cidr,
            if (disabled != initial) mapping: disabled,
            if (!_equality.equals(filters, next)) filter: next,
          };
          if (changes.isNotEmpty) save(changes);
        },
      ),
    );
  }

  String? _host(String value) {
    final error = _checkText(value);
    if (error != null) return error;
    if (InternetAddress.tryParse(value) != null || value == 'lan') return null;
    if (RegExp(r'^[\d.]+$|[\s:/@?#]').hasMatch(value) || !value.contains('.') || value.contains('..')) {
      return _t('请填写有效的 IP 或域名', 'Enter a valid IP or domain');
    }
    return null;
  }

  void mapping(String key, String title) {
    final hosts = key == 'hosts';
    final values = _value<Map<String, dynamic>>(key);
    _show(
      ConfigMapDialog(
        title: title,
        values: values,
        keyLabel: hosts ? _t('域名', 'Domain') : _t('域名或规则', 'Domain or pattern'),
        valueLabel: hosts ? _t('IP 或域名', 'IP or domain') : _t('服务器地址', 'Server address'),
        validateKey: (value) =>
            _checkText(value) ?? (RegExp(r'\s').hasMatch(value) ? _t('请检查域名或规则', 'Check the domain or pattern') : null),
        validate: hosts ? _host : _checkServer,
        validateValues: (items) {
          if (hosts && items.length > 1 && items.any((v) => InternetAddress.tryParse(v) == null)) {
            return _t('填写多个地址时请只使用 IP', 'Use IP addresses only when specifying multiple entries');
          }
          return null;
        },
        resetLabel: _resetLabel,
        onReset: _restore({key}),
        onSave: (next) {
          if (!_equality.equals(values, next)) save({key: next});
        },
      ),
    );
  }
}
