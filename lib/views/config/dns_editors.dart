import 'dart:io';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/yaml.dart' as codec;
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/widgets/sheet_surface.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_sheet_finish.dart';
import 'package:flutter/material.dart';

const _primary = 'dns.nameserver';
const _bootstrap = 'dns.default-nameserver';
const _filter = 'dns.fallback-filter';

List<String> _lines(String text) => text.split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

String _text(dynamic value) => value is List ? value.join('\n') : value?.toString() ?? '';

bool _validServer(String server, bool bootstrap) {
  final address = server.split('#').first;
  if (InternetAddress.tryParse(address) != null) return true;
  if (address == 'system' || address == 'system://') return !bootstrap;
  if (address.contains(RegExp(r'\s'))) return false;
  final uri = Uri.tryParse(address.contains('://') ? address : 'udp://$address');
  if (uri == null || uri.host.isEmpty || uri.port > 65535 || (uri.hasPort && uri.port < 1)) return false;
  if (RegExp(r'^[\d.]+$').hasMatch(uri.host) && InternetAddress.tryParse(uri.host) == null) return false;
  if (bootstrap && InternetAddress.tryParse(uri.host) == null) return false;
  const protocols = {'udp', 'tcp', 'tls', 'https', 'http', 'quic'};
  const special = {'dhcp', 'rcode', 'ts', 'tailscale', 'et', 'easytier'};
  return protocols.contains(uri.scheme) || (!bootstrap && special.contains(uri.scheme));
}

class DnsEditors {
  const DnsEditors({
    required this.context,
    required this.config,
    required this.global,
    required this.modified,
    required this.save,
    required this.reset,
  });

  final BuildContext context;
  final EffectiveConfig config;
  final bool global;
  final Set<String> modified;
  final ValueChanged<Map<String, dynamic>> save;
  final ValueChanged<Set<String>> reset;

  dynamic _value(String key) => config.field<dynamic>(key.split('.')).configuredValue;

  void _sheet(String title, Set<String> keys, WidgetBuilder body, {Map<String, dynamic> Function()? submit}) {
    final form = GlobalKey<FormState>();
    final changed = modified.intersection(keys);
    final surge = SurgeTheme.of(context);
    const finish = currentSheetFinish;
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .88),
      barrierColor: sheetBarrierColor(finish, Theme.of(context).brightness, false),
      builder: (sheet) {
        void finishSheet() => Navigator.pop(sheet);
        void restore() {
          finishSheet();
          reset(changed);
        }

        return SheetSurface(
          finish: finish,
          color: surge.background,
          header: Container(
            color: finish == SheetFinish.original ? surge.background : null,
            padding: const EdgeInsets.fromLTRB(20, 10, 6, 8),
            child: Row(
              children: [
                Expanded(child: Text(title, style: sheet.typography.sheetTitle)),
                if (changed.isNotEmpty) TextButton(onPressed: restore, child: const Text('恢复跟随')),
                IconButton(tooltip: '关闭', onPressed: finishSheet, icon: const SlIcon(SurgeIcons.close)),
              ],
            ),
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            child: Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: [
                  Material(type: MaterialType.transparency, child: body(sheet)),
                  if (submit != null)
                    FilledButton(
                      onPressed: () {
                        if (!form.currentState!.validate()) return;
                        final updates = submit()..removeWhere((k, v) => const DeepCollectionEquality().equals(v, _value(k)));
                        finishSheet();
                        if (updates.isNotEmpty) save(updates);
                      },
                      child: const Text('保存'),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _options(String title, Set<String> keys, List<(String, String?, VoidCallback)> items, {String? active}) {
    _sheet(
      title,
      keys,
      (sheet) => SurgeListSurface(
        child: Column(
          children: [
            for (final (name, detail, action) in items)
              SurgeListTile(
                title: name,
                subtitle: detail,
                showChevron: keys.contains('hosts'),
                showDivider: name != items.last.$1,
                trailing: name.toLowerCase() == active ? SlIcon(SurgeIcons.confirm, color: SurgeTheme.of(sheet).primary) : null,
                onTap: () {
                  Navigator.pop(sheet);
                  action();
                },
              ),
          ],
        ),
      ),
    );
  }

  void mode() {
    const key = 'dns.enhanced-mode';
    final current = _value(key);
    void select(String mode) {
      if (current != mode) save({key: mode});
    }

    _options(
      '解析模式',
      {key},
      [('Fake-IP', '先返回虚拟地址，连接时再解析', () => select('fake-ip')), ('Redir-Host', '直接返回域名对应的真实地址', () => select('redir-host'))],
      active: current,
    );
  }

  void presets() {
    void apply(String a, String b, List<String> ips) => save({
      _primary: ['https://$a/dns-query', 'https://$b/dns-query'],
      _bootstrap: ips,
    });
    _options(
      '套用常用预设',
      {_primary, _bootstrap},
      [
        ('国内推荐', '默认与引导 · 阿里云与 DNSPod', () => apply('dns.alidns.com', 'doh.pub', ['223.5.5.5', '119.29.29.29'])),
        ('海外常用', '默认与引导 · Cloudflare 与 Google', () => apply('cloudflare-dns.com', 'dns.google', ['1.1.1.1', '8.8.8.8'])),
      ],
    );
  }

  Widget _input(
    String label,
    dynamic initial,
    ValueChanged<String> change, {
    bool multiline = false,
    String? Function(String)? check,
    Widget? suffix,
    String? helper,
  }) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: TextFormField(
      initialValue: _text(initial),
      autocorrect: false,
      enableSuggestions: false,
      style: context.typography.body,
      minLines: multiline ? 2 : 1,
      maxLines: multiline ? 7 : 1,
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        alignLabelWithHint: true,
        suffixIcon: suffix,
        filled: true,
        fillColor: SurgeTheme.of(context).card,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
      onChanged: change,
      validator: (s) => check?.call(s!.trim()),
    ),
  );

  String? _checkServers(String key, String text) {
    final values = _lines(text);
    if (values.isEmpty && key != 'dns.fallback' && key != 'dns.proxy-server-nameserver') {
      return '请至少填写一个地址';
    }
    if (values.any((s) => !_validServer(s, key == _bootstrap))) {
      return key == _bootstrap ? '请使用 IP 地址作为引导 DNS' : '请检查服务器地址';
    }
    if (global && !ConfigOverrides(global: {key: values}).global.containsKey(key)) {
      return '共用地址不能包含账号或密钥';
    }
    return null;
  }

  void servers(String key, String title) {
    if (global && !globalAllowedKeys.contains(key)) return;
    final fallback = key == 'dns.fallback' && !global;
    final changes = <String, dynamic>{};
    dynamic current(String path) => changes[path] ?? _value(path);
    _sheet(
      title,
      {key, if (fallback) ...modified.where((k) => k.startsWith('$_filter.'))},
      (sheet) => StatefulBuilder(
        builder: (_, refresh) => Column(
          children: [
            _input(
              '每行一个地址',
              current(key),
              (s) => refresh(() => changes[key] = _lines(s)),
              multiline: true,
              check: (s) => _checkServers(key, s),
            ),
            if (fallback && _text(current(key)).isNotEmpty)
              ExpansionTile(
                title: const Text('备用过滤策略'),
                tilePadding: EdgeInsets.zero,
                maintainState: true,
                children: [
                  SwitchListTile(
                    title: const Text('按 IP 所在地区过滤'),
                    value: current('$_filter.geoip') ?? true,
                    onChanged: (v) => refresh(() => changes['$_filter.geoip'] = v),
                  ),
                  _input(
                    '地区代码',
                    current('$_filter.geoip-code') ?? 'CN',
                    (s) => changes['$_filter.geoip-code'] = s.trim().toUpperCase(),
                    check: (s) => RegExp(r'^[A-Za-z]{2}$').hasMatch(s) ? null : '请填写两位地区代码',
                  ),
                  for (final (path, name) in const [
                    ('$_filter.geosite', '域名分类'),
                    ('$_filter.ipcidr', 'IP 网段'),
                    ('$_filter.domain', '域名'),
                  ])
                    _input(
                      '$name · 每行一项',
                      current(path),
                      (s) => changes[path] = _lines(s),
                      multiline: true,
                      check: (s) =>
                          path.endsWith('.ipcidr') && _lines(s).any((v) => validateRouteCidr(v) != null) ? '请检查 IP 网段' : null,
                    ),
                ],
              ),
          ],
        ),
      ),
      submit: () {
        if (_text(current(key)).isEmpty) changes.removeWhere((k, _) => k != key);
        return changes;
      },
    );
  }

  void fakeIp() {
    if (global) return;
    const range = 'dns.fake-ip-range';
    const filter = 'dns.fake-ip-filter';
    final changes = <String, dynamic>{};
    _sheet(
      'Fake-IP 设置',
      {range, filter},
      (_) => Column(
        children: [
          _input(
            '虚拟地址范围',
            _value(range),
            (s) => changes[range] = s.trim(),
            helper: 'fake-ip-range',
            check: (s) => validateRouteCidr(s) == null && !s.contains(':') ? null : '请输入 IPv4 网段，如 198.18.0.1/16',
          ),
          _input('过滤列表', _value(filter), (s) => changes[filter] = _lines(s), multiline: true, helper: 'fake-ip-filter · 每行一项'),
        ],
      ),
      submit: () => changes,
    );
  }

  void more() {
    if (global) return;
    _options(
      '更多服务器与映射',
      {'dns.nameserver-policy', 'dns.proxy-server-nameserver', 'hosts'},
      [
        ('指定域名解析', 'nameserver-policy', () => _mapping('dns.nameserver-policy', '指定域名解析')),
        ('代理节点域名解析', 'proxy-server-nameserver', () => servers('dns.proxy-server-nameserver', '代理节点域名解析')),
        ('Hosts 映射', 'hosts', () => _mapping('hosts', 'Hosts 映射')),
      ],
    );
  }

  void _mapping(String key, String title) {
    final entries = (_value(key) as Map? ?? {}).entries;
    final rows = [for (final e in entries) _Mapping(e.key, e.value)];
    final hosts = key == 'hosts';
    _sheet(
      title,
      {key},
      (_) => StatefulBuilder(
        builder: (_, refresh) => Column(
          children: [
            for (final row in rows)
              Column(
                key: ObjectKey(row),
                children: [
                  _input(
                    hosts ? '域名' : '域名或规则',
                    row.name,
                    (s) => row.name = s.trim(),
                    check: (s) => s.isEmpty
                        ? '请填写域名'
                        : rows.where((r) => r.name == s).length > 1
                        ? '请勿重复填写'
                        : null,
                    suffix: IconButton(
                      tooltip: '删除',
                      onPressed: () => refresh(() => rows.remove(row)),
                      icon: const SlIcon(SurgeIcons.remove),
                    ),
                  ),
                  _input(
                    hosts ? 'IP 或域名 · 每行一项' : '服务器 · 每行一个地址',
                    row.text,
                    (s) => row.text = s,
                    multiline: true,
                    check: (s) => hosts ? (s.isEmpty ? '请填写映射地址' : null) : _checkServers(key, s),
                  ),
                  const SizedBox(height: 10),
                ],
              ),
            TextButton.icon(
              onPressed: () => refresh(() => rows.add(_Mapping('', ''))),
              icon: const SlIcon(SurgeIcons.add),
              label: const Text('添加'),
            ),
          ],
        ),
      ),
      submit: () => {
        key: {for (final row in rows) row.name: row.value},
      },
    );
  }

  void yaml() {
    final document = codec.yaml.encode({
      for (final key in ['dns', 'hosts']) key: config.field<dynamic>([key]).value,
    });
    final style = context.typography.technical.copyWith(
      fontFamily: 'monospace',
      height: 1.55,
      color: SurgeTheme.of(context).textPrimary,
    );
    final code = Padding(
      padding: const EdgeInsets.all(16),
      child: SelectableText(document, style: style),
    );
    _sheet('生效 YAML', {}, (_) => SurgeListSurface(child: code));
  }
}

class _Mapping {
  _Mapping(this.name, dynamic value) : text = _text(value), wasList = value is List;
  String name;
  String text;
  final bool wasList;

  dynamic get value {
    final items = _lines(text);
    return wasList || items.length != 1 ? items : items.single;
  }
}
