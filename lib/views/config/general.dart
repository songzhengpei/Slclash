import 'listener_risk.dart';
import 'package:fl_clash/providers/basic_preview.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/runtime_origin.dart';
import 'basic_review.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';

import 'settings_groups.dart';

part 'port_dialog.dart';

const _renewDialogs = uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R52');

bool canEditProfileSetting(BuildContext context, WidgetRef ref, String? scope) {
  if (!context.mounted) return false;
  if (scope != null && scope == ref.read(activeScopeProvider)) return true;
  final missing = ref.read(currentProfileIdProvider) == null;
  context.showNotifier(
    missing
        ? settingsText(context, '请先选择订阅', 'Select a subscription first')
        : settingsText(
            context,
            '订阅已改变或尚未就绪，请稍后重试',
            'Subscription changed or is not ready. Try again.',
          ),
  );
  return false;
}

Widget _unavailable(
  BuildContext context,
  WidgetRef ref,
  String title,
  SettingsGlyph glyph,
) {
  final missing = ref.watch(currentProfileIdProvider) == null;
  final loading = ref.watch(basicPreviewProvider).isLoading;
  final text = missing
      ? settingsText(context, '未选择订阅', 'No subscription')
      : loading
      ? settingsText(context, '读取中', 'Reading')
      : settingsText(context, '未核实 · 重试', 'Unverified · Retry');
  return settingsRow(
    context,
    glyph,
    ListItem(
      title: Text(title),
      subtitle: Text(text),
      onTap: () {
        if (missing) {
          canEditProfileSetting(context, ref, null);
        } else if (!loading) {
          ref.invalidate(basicPreviewProvider);
        }
      },
    ),
  );
}

Future<void> _changeSetting(
  WidgetRef ref,
  RuntimeDocument doc,
  String key,
  dynamic value,
) async {
  if (!ref.context.mounted ||
      !identical(doc, ref.read(basicDocumentProvider))) {
    return;
  }
  final draft = RuntimeDraft(doc, ref.read(configProvider));
  if (key == 'hosts') {
    // Preserve untouched lists, unknown value types and the original order.
    final before = ref.read(basicPatchProvider)!.hosts;
    final after = Map<String, String>.from(value as Map);
    final original = draft.values['hosts'];
    draft.update(
      [key],
      {
        for (final host in after.entries)
          host.key: before[host.key] == host.value && original is Map
              ? original[host.key]
              : host.value.splitByMultipleSeparators,
      },
    );
  } else {
    draft.update([key], value);
    draft.pin([key]);
  }
  if (draft.dirty) await reviewBasic(ref, draft);
}

class LogLevelItem extends ConsumerWidget {
  const LogLevelItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final patch = ref.watch(basicPatchProvider);
    if (doc == null || patch == null) {
      return _unavailable(
        context,
        ref,
        context.appLocalizations.logLevel,
        SettingsGlyph.logs,
      );
    }
    final appLocalizations = context.appLocalizations;
    final logLevel = patch.logLevel;
    final tile = ListItem<LogLevel>.options(
      leading: const SlIcon(SurgeIcons.info),
      title: Text(appLocalizations.logLevel),
      subtitle: Text(logLevel.name),
      delegate: OptionsDelegate<LogLevel>(
        title: appLocalizations.logLevel,
        options: LogLevel.values,
        onChanged: (LogLevel? value) {
          if (value == null) {
            return;
          }
          _changeSetting(ref, doc, 'log-level', value.name);
        },
        textBuilder: (logLevel) => logLevel.name,
        value: logLevel,
      ),
    );
    return settingsRow(context, SettingsGlyph.logs, tile);
  }
}

class UaItem extends ConsumerWidget {
  const UaItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final patch = ref.watch(basicPatchProvider);
    if (doc == null || patch == null) {
      return _unavailable(context, ref, settingsText(context, '请求标识（UA）', 'User agent (UA)'), SettingsGlyph.ua);
    }
    final appLocalizations = context.appLocalizations;
    final globalUa = patch.globalUa;
    final tile = ListItem<String?>.options(
      leading: const SlIcon(SurgeIcons.computer),
      title: Text(settingsText(context, '请求标识（UA）', 'User agent (UA)')),
      subtitle: Text(globalUa ?? appLocalizations.defaultText),
      delegate: OptionsDelegate<String?>(
        title: settingsText(context, '请求标识（UA）', 'User agent (UA)'),
        options: [null, 'clash-verge/v2.4.2', 'ClashforWindows/0.19.23'],
        value: globalUa,
        onChanged: (value) {
          _changeSetting(ref, doc, 'global-ua', value);
        },
        textBuilder: (ua) => ua ?? appLocalizations.defaultText,
      ),
    );
    return settingsRow(context, SettingsGlyph.ua, tile);
  }
}

class KeepAliveIntervalItem extends ConsumerWidget {
  const KeepAliveIntervalItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final patch = ref.watch(basicPatchProvider);
    if (doc == null || patch == null) {
      return _unavailable(
        context,
        ref,
        context.appLocalizations.keepAliveIntervalDesc,
        SettingsGlyph.logs,
      );
    }
    final appLocalizations = context.appLocalizations;
    final keepAliveInterval = patch.keepAliveInterval;
    return ListItem.input(
      leading: const SlIcon(SurgeIcons.timer),
      title: Text(appLocalizations.keepAliveIntervalDesc),
      subtitle: Text('$keepAliveInterval ${appLocalizations.seconds}'),
      delegate: InputDelegate(
        title: appLocalizations.keepAliveIntervalDesc,
        suffixText: appLocalizations.seconds,
        resetValue: '$defaultKeepAliveInterval',
        value: '$keepAliveInterval',
        validator: (String? value) {
          if (value == null || value.isEmpty) {
            return appLocalizations.emptyTip(appLocalizations.interval);
          }
          final intValue = int.tryParse(value);
          if (intValue == null) {
            return appLocalizations.numberTip(appLocalizations.interval);
          }
          return null;
        },
        onChanged: (String? value) {
          if (value == null) {
            return;
          }
          final intValue = int.parse(value);
          _changeSetting(ref, doc, 'keep-alive-interval', intValue);
        },
      ),
    );
  }
}

class TestUrlItem extends ConsumerWidget {
  const TestUrlItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final testUrl = ref.watch(
      appSettingProvider.select((state) => state.testUrl),
    );
    final tile = ListItem.input(
      leading: const SlIcon(SurgeIcons.timeline),
      title: Text(appLocalizations.testUrl),
      subtitle: Text(testUrlOrigin(testUrl)),
      delegate: InputDelegate(
        resetValue: defaultTestUrl,
        title: appLocalizations.testUrl,
        value: testUrl,
        validator: (String? value) {
          if (value == null || value.isEmpty) {
            return appLocalizations.emptyTip(appLocalizations.testUrl);
          }
          if (!value.isUrl) {
            return appLocalizations.urlTip(appLocalizations.testUrl);
          }
          return null;
        },
        onChanged: (String? value) {
          if (value == null) {
            return;
          }
          ref
              .read(appSettingProvider.notifier)
              .update((state) => state.copyWith(testUrl: value));
        },
      ),
    );
    return settingsRow(context, SettingsGlyph.testUrl, tile);
  }
}

class PortItem extends ConsumerWidget {
  const PortItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final patch = ref.watch(basicPatchProvider);
    final title = context.appLocalizations.port;
    if (doc == null || patch == null) {
      return _unavailable(context, ref, title, SettingsGlyph.port);
    }
    final sample = ref.watch(basicEvidenceProvider);
    final verified = sample.isLoading ? null : sample.asData?.value;
    final observed = valueAt(verified?.data['live'], ['mixed-port']);
    final live = observed == patch.mixedPort && verified?.previous == false;
    final prefix = live
        ? settingsText(context, '已读取', 'Read')
        : settingsText(context, '预计使用', 'Expected');
    final tile = ListItem(
      leading: const SlIcon(SurgeIcons.selector),
      title: Text(title),
      subtitle: Text('$prefix ${patch.mixedPort}'),
      onTap: () {
        if (canEditProfileSetting(context, ref, doc.input.scope) &&
            identical(ref.read(basicDocumentProvider), doc)) {
          globalState.showCommonDialog(child: _PortDialog(doc, patch));
        }
      },
    );
    return settingsRow(context, SettingsGlyph.port, tile);
  }
}

class HostsItem extends ConsumerWidget {
  const HostsItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final patch = ref.watch(basicPatchProvider);
    if (doc == null || patch == null) {
      return _unavailable(context, ref, settingsText(context, '域名映射（Hosts）', 'Domain mappings (Hosts)'), SettingsGlyph.hosts);
    }
    final appLocalizations = context.appLocalizations;
    final hosts = patch.hosts;
    final tile = ListItem.open(
      leading: const SlIcon(SurgeIcons.list),
      title: Text(settingsText(context, '域名映射（Hosts）', 'Domain mappings (Hosts)')),
      subtitle: Text(appLocalizations.hostsDesc),
      delegate: OpenDelegate(
        blur: false,
        widget: MapInputPage(
          title: settingsText(context, '域名映射（Hosts）', 'Domain mappings (Hosts)'),
          map: hosts,
          keyHint: settingsText(context, '域名', 'Domain name'),
          valueHint: settingsText(context, 'IP 地址或域名', 'IP address or domain'),
          showFieldLabels: false,
          titleBuilder: (item) => Text(item.key),
          subtitleBuilder: (item) => Text(item.value),
        ),
        onChanged: (value) {
          _changeSetting(ref, doc, 'hosts', value);
        },
      ),
    );
    return settingsRow(context, SettingsGlyph.hosts, tile);
  }
}

class Ipv6Item extends ConsumerWidget {
  const Ipv6Item({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final patch = ref.watch(basicPatchProvider);
    if (doc == null || patch == null) {
      return _unavailable(context, ref, 'IPv6', SettingsGlyph.ipv6);
    }
    final ipv6 = patch.ipv6;
    final tile = ListItem.switchItem(
      leading: const SlIcon(SurgeIcons.water),
      title: const Text('IPv6'),
      subtitle: Text(
        settingsText(
          context,
          '允许内核使用 IPv6，使用 IPv6 节点时开启',
          'Allow core IPv6; enable for IPv6 nodes',
        ),
      ),
      delegate: SwitchDelegate(
        value: ipv6,
        onChanged: (bool value) async {
          _changeSetting(ref, doc, 'ipv6', value);
        },
      ),
    );
    return settingsRow(context, SettingsGlyph.ipv6, tile);
  }
}

class AppendSystemDNSItem extends ConsumerWidget {
  const AppendSystemDNSItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final appendSystemDNS = ref.watch(
      networkSettingProvider.select((state) => state.appendSystemDns),
    );
    final tile = ListItem.switchItem(
      leading: const SlIcon(SurgeIcons.dns),
      title: Text(appLocalizations.appendSystemDns),
      subtitle: Text(
        settingsText(
          context,
          '向最终 DNS 追加系统解析器',
          'Append the system resolver to the final DNS configuration',
        ),
      ),
      delegate: SwitchDelegate(
        value: appendSystemDNS,
        onChanged: (bool value) async {
          ref
              .read(networkSettingProvider.notifier)
              .update((state) => state.copyWith(appendSystemDns: value));
        },
      ),
    );
    return settingsRow(context, SettingsGlyph.dns, tile);
  }
}

class AllowLanItem extends ConsumerWidget {
  const AllowLanItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final patch = ref.watch(basicPatchProvider);
    if (doc == null || patch == null) {
      return _unavailable(
        context,
        ref,
        context.appLocalizations.allowLan,
        SettingsGlyph.lan,
      );
    }
    final appLocalizations = context.appLocalizations;
    final allowLan = patch.allowLan;
    final tile = ListItem.switchItem(
      leading: const SlIcon(SurgeIcons.localNetwork),
      title: Text(appLocalizations.allowLan),
      subtitle: Text(appLocalizations.allowLanDesc),
      delegate: SwitchDelegate(
        value: allowLan,
        onChanged: (bool value) async {
          _changeSetting(ref, doc, 'allow-lan', value);
        },
      ),
    );
    return settingsRow(context, SettingsGlyph.lan, tile);
  }
}

class UnifiedDelayItem extends ConsumerWidget {
  const UnifiedDelayItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final patch = ref.watch(basicPatchProvider);
    if (doc == null || patch == null) {
      return _unavailable(
        context,
        ref,
        context.appLocalizations.unifiedDelay,
        SettingsGlyph.delay,
      );
    }
    final appLocalizations = context.appLocalizations;
    final unifiedDelay = patch.unifiedDelay;

    final tile = ListItem.switchItem(
      leading: const SlIcon(SurgeIcons.compress),
      title: Text(appLocalizations.unifiedDelay),
      subtitle: Text(appLocalizations.unifiedDelayDesc),
      delegate: SwitchDelegate(
        value: unifiedDelay,
        onChanged: (bool value) async {
          _changeSetting(ref, doc, 'unified-delay', value);
        },
      ),
    );
    return settingsRow(context, SettingsGlyph.delay, tile);
  }
}

class FindProcessItem extends ConsumerWidget {
  const FindProcessItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final patch = ref.watch(basicPatchProvider);
    if (doc == null || patch == null) {
      return _unavailable(
        context,
        ref,
        context.appLocalizations.findProcessMode,
        SettingsGlyph.process,
      );
    }
    final appLocalizations = context.appLocalizations;
    final findProcess = patch.findProcessMode == FindProcessMode.always;

    final tile = ListItem.switchItem(
      leading: const SlIcon(SurgeIcons.polymer),
      title: Text(appLocalizations.findProcessMode),
      subtitle: Text(appLocalizations.findProcessModeDesc),
      delegate: SwitchDelegate(
        value: findProcess,
        onChanged: (bool value) async {
          _changeSetting(
            ref,
            doc,
            'find-process-mode',
            value ? FindProcessMode.always.name : FindProcessMode.off.name,
          );
        },
      ),
    );
    return settingsRow(context, SettingsGlyph.process, tile);
  }
}

class TcpConcurrentItem extends ConsumerWidget {
  const TcpConcurrentItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final patch = ref.watch(basicPatchProvider);
    if (doc == null || patch == null) {
      return _unavailable(
        context,
        ref,
        context.appLocalizations.tcpConcurrent,
        SettingsGlyph.tcp,
      );
    }
    final appLocalizations = context.appLocalizations;
    final tcpConcurrent = patch.tcpConcurrent;
    final tile = ListItem.switchItem(
      leading: const SlIcon(SurgeIcons.doubleArrow),
      title: Text(appLocalizations.tcpConcurrent),
      subtitle: Text(appLocalizations.tcpConcurrentDesc),
      delegate: SwitchDelegate(
        value: tcpConcurrent,
        onChanged: (value) async {
          _changeSetting(ref, doc, 'tcp-concurrent', value);
        },
      ),
    );
    return settingsRow(context, SettingsGlyph.tcp, tile);
  }
}

class GeodataLoaderItem extends ConsumerWidget {
  const GeodataLoaderItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final patch = ref.watch(basicPatchProvider);
    if (doc == null || patch == null) {
      return _unavailable(
        context,
        ref,
        context.appLocalizations.geodataLoader,
        SettingsGlyph.geo,
      );
    }
    final appLocalizations = context.appLocalizations;
    final isMemconservative =
        patch.geodataLoader == GeodataLoader.memconservative;
    final tile = ListItem.switchItem(
      leading: const SlIcon(SurgeIcons.memory),
      title: Text(appLocalizations.geodataLoader),
      subtitle: Text(appLocalizations.geodataLoaderDesc),
      delegate: SwitchDelegate(
        value: isMemconservative,
        onChanged: (bool value) async {
          _changeSetting(
            ref,
            doc,
            'geodata-loader',
            value
                ? GeodataLoader.memconservative.name
                : GeodataLoader.standard.name,
          );
        },
      ),
    );
    return settingsRow(context, SettingsGlyph.geo, tile);
  }
}

class ExternalControllerItem extends ConsumerWidget {
  const ExternalControllerItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(basicDocumentProvider);
    final patch = ref.watch(basicPatchProvider);
    if (doc == null || patch == null) {
      return _unavailable(
        context,
        ref,
        context.appLocalizations.externalController,
        SettingsGlyph.controller,
      );
    }
    final appLocalizations = context.appLocalizations;
    final hasExternalController =
        patch.externalController == ExternalControllerStatus.open;
    final tile = ListItem.switchItem(
      leading: const SlIcon(SurgeIcons.api),
      title: Text(appLocalizations.externalController),
      subtitle: Text(appLocalizations.externalControllerDesc),
      delegate: SwitchDelegate(
        value: hasExternalController,
        onChanged: (bool value) async {
          _changeSetting(
            ref,
            doc,
            'external-controller',
            value
                ? ExternalControllerStatus.open.value
                : ExternalControllerStatus.close.value,
          );
        },
      ),
    );
    return settingsRow(context, SettingsGlyph.controller, tile);
  }
}

final generalItems = <Widget>[
  const LogLevelItem(),
  const UaItem(),
  if (system.isDesktop) const KeepAliveIntervalItem(),
  const TestUrlItem(),
  const PortItem(),
  const HostsItem(),
  const Ipv6Item(),
  const AllowLanItem(),
  const UnifiedDelayItem(),
  const AppendSystemDNSItem(),
  const FindProcessItem(),
  const TcpConcurrentItem(),
  const GeodataLoaderItem(),
  const ExternalControllerItem(),
].separated(const Divider(height: 0)).toList();

bool validPortSet(List<String> values) {
  final used = <int>{};
  for (final (index, text) in values.indexed) {
    final port = int.tryParse(text, radix: 10);
    if (index > 0 && port == 0) continue;
    if (port == null || port < 1024 || port > 49151 || !used.add(port)) {
      return false;
    }
  }
  return true;
}
