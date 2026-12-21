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

class LogLevelItem extends ConsumerWidget {
  const LogLevelItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(activeScopeProvider);
    final appLocalizations = context.appLocalizations;
    final logLevel = ref.watch(
      effectivePatchProvider.select((state) => state.logLevel),
    );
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
          if (!canEditProfileSetting(context, ref, scope)) return;
          ref
              .read(patchClashConfigProvider.notifier)
              .update((state) => state.copyWith(logLevel: value));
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
    final scope = ref.watch(activeScopeProvider);
    final appLocalizations = context.appLocalizations;
    final globalUa = ref.watch(
      effectivePatchProvider.select((state) => state.globalUa),
    );
    final tile = ListItem<String?>.options(
      leading: const SlIcon(SurgeIcons.computer),
      title: const Text('UA'),
      subtitle: Text(globalUa ?? appLocalizations.defaultText),
      delegate: OptionsDelegate<String?>(
        title: 'UA',
        options: [null, 'clash-verge/v2.4.2', 'ClashforWindows/0.19.23'],
        value: globalUa,
        onChanged: (value) {
          if (!canEditProfileSetting(context, ref, scope)) return;
          ref
              .read(patchClashConfigProvider.notifier)
              .update((state) => state.copyWith(globalUa: value));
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
    final scope = ref.watch(activeScopeProvider);
    final appLocalizations = context.appLocalizations;
    final keepAliveInterval = ref.watch(
      effectivePatchProvider.select((state) => state.keepAliveInterval),
    );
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
          if (!canEditProfileSetting(context, ref, scope)) return;
          ref
              .read(patchClashConfigProvider.notifier)
              .update((state) => state.copyWith(keepAliveInterval: intValue));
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
      subtitle: Text(testUrl),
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

  Future<void> handleShowPortDialog() async {
    await globalState.showCommonDialog(child: const _PortDialog());
  }

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final mixedPort = ref.watch(
      effectivePatchProvider.select((state) => state.mixedPort),
    );
    final tile = ListItem(
      leading: const SlIcon(SurgeIcons.selector),
      title: Text(appLocalizations.port),
      subtitle: Text('$mixedPort'),
      onTap: () {
        if (canEditProfileSetting(
          context,
          ref,
          ref.read(activeScopeProvider),
        )) {
          handleShowPortDialog();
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
    final scope = ref.watch(activeScopeProvider);
    final appLocalizations = context.appLocalizations;
    final hosts = ref.watch(
      effectivePatchProvider.select((state) => state.hosts),
    );
    final tile = ListItem.open(
      leading: const SlIcon(SurgeIcons.list),
      title: const Text('Hosts'),
      subtitle: Text(appLocalizations.hostsDesc),
      delegate: OpenDelegate(
        blur: false,
        widget: MapInputPage(
          title: 'Hosts',
          map: hosts,
          keyHint: appLocalizations.key,
          valueHint: appLocalizations.value,
          showFieldLabels: false,
          titleBuilder: (item) => Text(item.key),
          subtitleBuilder: (item) => Text(item.value),
        ),
        onChanged: (value) {
          if (!canEditProfileSetting(context, ref, scope)) return;
          ref
              .read(patchClashConfigProvider.notifier)
              .update((state) => state.copyWith(hosts: value));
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
    final scope = ref.watch(activeScopeProvider);
    final ipv6 = ref.watch(
      effectivePatchProvider.select((state) => state.ipv6),
    );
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
          if (!canEditProfileSetting(context, ref, scope)) return;
          ref
              .read(patchClashConfigProvider.notifier)
              .update((state) => state.copyWith(ipv6: value));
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
    final scope = ref.watch(activeScopeProvider);
    final appLocalizations = context.appLocalizations;
    final allowLan = ref.watch(
      effectivePatchProvider.select((state) => state.allowLan),
    );
    final tile = ListItem.switchItem(
      leading: const SlIcon(SurgeIcons.localNetwork),
      title: Text(appLocalizations.allowLan),
      subtitle: Text(appLocalizations.allowLanDesc),
      delegate: SwitchDelegate(
        value: allowLan,
        onChanged: (bool value) async {
          if (!canEditProfileSetting(context, ref, scope)) return;
          ref
              .read(patchClashConfigProvider.notifier)
              .update((state) => state.copyWith(allowLan: value));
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
    final scope = ref.watch(activeScopeProvider);
    final appLocalizations = context.appLocalizations;
    final unifiedDelay = ref.watch(
      effectivePatchProvider.select((state) => state.unifiedDelay),
    );

    final tile = ListItem.switchItem(
      leading: const SlIcon(SurgeIcons.compress),
      title: Text(appLocalizations.unifiedDelay),
      subtitle: Text(appLocalizations.unifiedDelayDesc),
      delegate: SwitchDelegate(
        value: unifiedDelay,
        onChanged: (bool value) async {
          if (!canEditProfileSetting(context, ref, scope)) return;
          ref
              .read(patchClashConfigProvider.notifier)
              .update((state) => state.copyWith(unifiedDelay: value));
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
    final scope = ref.watch(activeScopeProvider);
    final appLocalizations = context.appLocalizations;
    final findProcess = ref.watch(
      effectivePatchProvider.select(
        (state) => state.findProcessMode == FindProcessMode.always,
      ),
    );

    final tile = ListItem.switchItem(
      leading: const SlIcon(SurgeIcons.polymer),
      title: Text(appLocalizations.findProcessMode),
      subtitle: Text(appLocalizations.findProcessModeDesc),
      delegate: SwitchDelegate(
        value: findProcess,
        onChanged: (bool value) async {
          if (!canEditProfileSetting(context, ref, scope)) return;
          ref
              .read(patchClashConfigProvider.notifier)
              .update(
                (state) => state.copyWith(
                  findProcessMode: value
                      ? FindProcessMode.always
                      : FindProcessMode.off,
                ),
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
    final scope = ref.watch(activeScopeProvider);
    final appLocalizations = context.appLocalizations;
    final tcpConcurrent = ref.watch(
      effectivePatchProvider.select((state) => state.tcpConcurrent),
    );
    final tile = ListItem.switchItem(
      leading: const SlIcon(SurgeIcons.doubleArrow),
      title: Text(appLocalizations.tcpConcurrent),
      subtitle: Text(appLocalizations.tcpConcurrentDesc),
      delegate: SwitchDelegate(
        value: tcpConcurrent,
        onChanged: (value) async {
          if (!canEditProfileSetting(context, ref, scope)) return;
          ref
              .read(patchClashConfigProvider.notifier)
              .update((state) => state.copyWith(tcpConcurrent: value));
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
    final scope = ref.watch(activeScopeProvider);
    final appLocalizations = context.appLocalizations;
    final isMemconservative = ref.watch(
      effectivePatchProvider.select(
        (state) => state.geodataLoader == GeodataLoader.memconservative,
      ),
    );
    final tile = ListItem.switchItem(
      leading: const SlIcon(SurgeIcons.memory),
      title: Text(appLocalizations.geodataLoader),
      subtitle: Text(appLocalizations.geodataLoaderDesc),
      delegate: SwitchDelegate(
        value: isMemconservative,
        onChanged: (bool value) async {
          if (!canEditProfileSetting(context, ref, scope)) return;
          ref
              .read(patchClashConfigProvider.notifier)
              .update(
                (state) => state.copyWith(
                  geodataLoader: value
                      ? GeodataLoader.memconservative
                      : GeodataLoader.standard,
                ),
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
    final scope = ref.watch(activeScopeProvider);
    final appLocalizations = context.appLocalizations;
    final hasExternalController = ref.watch(
      effectivePatchProvider.select(
        (state) => state.externalController == ExternalControllerStatus.open,
      ),
    );
    final tile = ListItem.switchItem(
      leading: const SlIcon(SurgeIcons.api),
      title: Text(appLocalizations.externalController),
      subtitle: Text(appLocalizations.externalControllerDesc),
      delegate: SwitchDelegate(
        value: hasExternalController,
        onChanged: (bool value) async {
          if (!canEditProfileSetting(context, ref, scope)) return;
          ref
              .read(patchClashConfigProvider.notifier)
              .update(
                (state) => state.copyWith(
                  externalController: value
                      ? ExternalControllerStatus.open
                      : ExternalControllerStatus.close,
                ),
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

class _PortDialog extends ConsumerStatefulWidget {
  const _PortDialog();

  @override
  ConsumerState<_PortDialog> createState() => _PortDialogState();
}

class _PortDialogState extends ConsumerState<_PortDialog> {
  final _formKey = GlobalKey<FormState>();
  bool _isMore = false;
  late final String? _scope;
  bool _sameProfile() {
    if (!mounted) return false;
    if (canEditProfileSetting(context, ref, _scope)) return true;
    Navigator.of(context).pop();
    return false;
  }

  late final TextEditingController _mixedPortController;
  late final TextEditingController _portController;
  late final TextEditingController _socksPortController;
  late final TextEditingController _redirPortController;
  late final TextEditingController _tProxyPortController;

  @override
  void initState() {
    super.initState();
    _scope = ref.read(activeScopeProvider);
    final vm5 = ref.read(
      effectivePatchProvider.select((state) {
        return VM5(
          state.mixedPort,
          state.port,
          state.socksPort,
          state.redirPort,
          state.tproxyPort,
        );
      }),
    );
    _mixedPortController = TextEditingController(text: vm5.a.toString());
    _portController = TextEditingController(text: vm5.b.toString());
    _socksPortController = TextEditingController(text: vm5.c.toString());
    _redirPortController = TextEditingController(text: vm5.d.toString());
    _tProxyPortController = TextEditingController(text: vm5.e.toString());
  }

  Future<void> _handleReset() async {
    final res = await globalState.showMessage(
      danger: _renewDialogs,
      title: _renewDialogs ? context.appLocalizations.port : null,
      confirmText: _renewDialogs ? context.appLocalizations.reset : null,
      message: TextSpan(
        text: _renewDialogs
            ? (Localizations.localeOf(context).languageCode == 'zh'
                  ? '混合端口将恢复为 7890，其他端口将重置为 0。'
                  : 'Reset the mixed port to 7890 and all other ports to 0?')
            : context.appLocalizations.resetTip,
      ),
    );
    if (res != true || !_sameProfile()) {
      return;
    }
    ref
        .read(patchClashConfigProvider.notifier)
        .update(
          (state) => state.copyWith(
            mixedPort: 7890,
            port: 0,
            socksPort: 0,
            redirPort: 0,
            tproxyPort: 0,
          ),
        );
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  void _handleUpdate() {
    if (!_sameProfile()) return;
    final port = int.tryParse(_mixedPortController.text, radix: 10);
    if (port == null || port < 1024 || port > 49151) {
      _formKey.currentState?.validate();
      return;
    }
    if (!_isMore &&
        !validPortSet([
          _mixedPortController.text,
          _portController.text,
          _socksPortController.text,
          _redirPortController.text,
          _tProxyPortController.text,
        ])) {
      // Collapsing the advanced section removes its validators from the form.
      setState(() => _isMore = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _formKey.currentState?.validate();
      });
      return;
    }
    if (_formKey.currentState?.validate() != true) return;
    ref
        .read(patchClashConfigProvider.notifier)
        .update(
          (state) => state.copyWith(
            mixedPort: int.parse(_mixedPortController.text),
            port: int.parse(_portController.text),
            socksPort: int.parse(_socksPortController.text),
            redirPort: int.parse(_redirPortController.text),
            tproxyPort: int.parse(_tProxyPortController.text),
          ),
        );
    Navigator.of(context).pop();
  }

  void _handleMore() {
    setState(() {
      _isMore = !_isMore;
    });
  }

  @override
  void dispose() {
    _mixedPortController.dispose();
    _portController.dispose();
    _socksPortController.dispose();
    _redirPortController.dispose();
    _tProxyPortController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final surge = SurgeTheme.of(context);
    return CommonDialog(
      wide: true,
      title: appLocalizations.port,
      actions: _renewDialogs
          ? [
              DialogActions(
                cancel: appLocalizations.cancel,
                onCancel: () => Navigator.pop(context),
                confirm: appLocalizations.save,
                onConfirm: _handleUpdate,
              ),
            ]
          : null,
      child: Form(
        autovalidateMode: AutovalidateMode.onUserInteraction,
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 18,
          children: [
            if (!_renewDialogs)
              Row(
                children: [
                  SizedBox.square(
                    dimension: 28,
                    child: IconButton.filledTonal(
                      onPressed: _handleMore,
                      style: IconButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size.square(28),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: IconTheme.merge(
                        data: const IconThemeData(size: 17),
                        child: CommonExpandIcon(expand: _isMore),
                      ),
                    ),
                  ),
                  const Spacer(),
                  SizedBox(
                    height: 28,
                    child: OutlinedButton.icon(
                      onPressed: _handleReset,
                      icon: const SlIcon(SurgeIcons.replay, size: 15),
                      label: Text(appLocalizations.reset),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        minimumSize: const Size(0, 28),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                        foregroundColor: surge.textPrimary,
                        side: BorderSide(
                          color: surge.separator.withValues(alpha: 0.9),
                          width: surge.spacing.hairline,
                        ),
                        textStyle: context.typography.controlLabel,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            surge.radii.button,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            AnimatedSize(
              duration: SurgeMotion.container,
              curve: SurgeMotion.stateCurve,
              alignment: Alignment.topCenter,
              child: Column(
                spacing: _renewDialogs ? 6 : 16,
                children: [
                  SurgeField(
                    label: appLocalizations.mixedPort,
                    child: TextFormField(
                      keyboardType: TextInputType.number,
                      maxLines: 1,
                      minLines: 1,
                      controller: _mixedPortController,
                      onFieldSubmitted: (_) {
                        _handleUpdate();
                      },
                      decoration: surgeInputDecoration(
                        context,
                        dialogGlass: _renewDialogs,
                        hintText: appLocalizations.mixedPort,
                      ),
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return appLocalizations.emptyTip(
                            appLocalizations.mixedPort,
                          );
                        }
                        final port = int.tryParse(value, radix: 10);
                        if (port == null) {
                          return appLocalizations.numberTip(
                            appLocalizations.mixedPort,
                          );
                        }
                        if (port < 1024 || port > 49151) {
                          return appLocalizations.portTip(
                            appLocalizations.mixedPort,
                          );
                        }
                        final ports = [
                          _portController.text,
                          _socksPortController.text,
                          _tProxyPortController.text,
                          _redirPortController.text,
                        ].map((text) => int.tryParse(text, radix: 10));
                        if (ports.contains(port)) {
                          return appLocalizations.portConflictTip;
                        }
                        return null;
                      },
                    ),
                  ),
                  if (_renewDialogs)
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          TextButton.icon(
                            onPressed: _handleMore,
                            icon: SlIcon(
                              _isMore
                                  ? SurgeIcons.expandLess
                                  : SurgeIcons.expandMore,
                            ),
                            label: Text(
                              _isMore
                                  ? appLocalizations.collapse
                                  : appLocalizations.more,
                            ),
                          ),
                          TextButton.icon(
                            onPressed: _handleReset,
                            icon: const SlIcon(SurgeIcons.replay),
                            label: Text(appLocalizations.reset),
                          ),
                        ],
                      ),
                    ),
                  if (_isMore) ...[
                    SurgeField(
                      label: appLocalizations.port,
                      child: TextFormField(
                        keyboardType: TextInputType.number,
                        maxLines: 1,
                        minLines: 1,
                        controller: _portController,
                        onFieldSubmitted: (_) {
                          _handleUpdate();
                        },
                        decoration: surgeInputDecoration(
                          context,
                          dialogGlass: _renewDialogs,
                          hintText: appLocalizations.port,
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return appLocalizations.emptyTip(
                              appLocalizations.port,
                            );
                          }
                          final port = int.tryParse(value, radix: 10);
                          if (port == null) {
                            return appLocalizations.numberTip(
                              appLocalizations.port,
                            );
                          }
                          if (port == 0) {
                            return null;
                          }
                          if (port < 1024 || port > 49151) {
                            return appLocalizations.portTip(
                              appLocalizations.port,
                            );
                          }
                          final ports = [
                            _mixedPortController.text,
                            _socksPortController.text,
                            _tProxyPortController.text,
                            _redirPortController.text,
                          ].map((text) => int.tryParse(text, radix: 10));
                          if (ports.contains(port)) {
                            return appLocalizations.portConflictTip;
                          }
                          return null;
                        },
                      ),
                    ),
                    SurgeField(
                      label: appLocalizations.socksPort,
                      child: TextFormField(
                        keyboardType: TextInputType.number,
                        maxLines: 1,
                        minLines: 1,
                        controller: _socksPortController,
                        onFieldSubmitted: (_) {
                          _handleUpdate();
                        },
                        decoration: surgeInputDecoration(
                          context,
                          dialogGlass: _renewDialogs,
                          hintText: appLocalizations.socksPort,
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return appLocalizations.emptyTip(
                              appLocalizations.socksPort,
                            );
                          }
                          final port = int.tryParse(value, radix: 10);
                          if (port == null) {
                            return appLocalizations.numberTip(
                              appLocalizations.socksPort,
                            );
                          }
                          if (port == 0) {
                            return null;
                          }
                          if (port < 1024 || port > 49151) {
                            return appLocalizations.portTip(
                              appLocalizations.socksPort,
                            );
                          }
                          final ports = [
                            _portController.text,
                            _mixedPortController.text,
                            _tProxyPortController.text,
                            _redirPortController.text,
                          ].map((text) => int.tryParse(text, radix: 10));
                          if (ports.contains(port)) {
                            return appLocalizations.portConflictTip;
                          }
                          return null;
                        },
                      ),
                    ),
                    SurgeField(
                      label: appLocalizations.redirPort,
                      child: TextFormField(
                        keyboardType: TextInputType.number,
                        maxLines: 1,
                        minLines: 1,
                        controller: _redirPortController,
                        onFieldSubmitted: (_) {
                          _handleUpdate();
                        },
                        decoration: surgeInputDecoration(
                          context,
                          dialogGlass: _renewDialogs,
                          hintText: appLocalizations.redirPort,
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return appLocalizations.emptyTip(
                              appLocalizations.redirPort,
                            );
                          }
                          final port = int.tryParse(value, radix: 10);
                          if (port == null) {
                            return appLocalizations.numberTip(
                              appLocalizations.redirPort,
                            );
                          }
                          if (port == 0) {
                            return null;
                          }
                          if (port < 1024 || port > 49151) {
                            return appLocalizations.portTip(
                              appLocalizations.redirPort,
                            );
                          }
                          final ports = [
                            _portController.text,
                            _socksPortController.text,
                            _tProxyPortController.text,
                            _mixedPortController.text,
                          ].map((text) => int.tryParse(text, radix: 10));
                          if (ports.contains(port)) {
                            return appLocalizations.portConflictTip;
                          }
                          return null;
                        },
                      ),
                    ),
                    SurgeField(
                      label: appLocalizations.tproxyPort,
                      child: TextFormField(
                        keyboardType: TextInputType.number,
                        maxLines: 1,
                        minLines: 1,
                        controller: _tProxyPortController,
                        onFieldSubmitted: (_) {
                          _handleUpdate();
                        },
                        decoration: surgeInputDecoration(
                          context,
                          dialogGlass: _renewDialogs,
                          hintText: appLocalizations.tproxyPort,
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return appLocalizations.emptyTip(
                              appLocalizations.tproxyPort,
                            );
                          }
                          final port = int.tryParse(value, radix: 10);
                          if (port == null) {
                            return appLocalizations.numberTip(
                              appLocalizations.tproxyPort,
                            );
                          }
                          if (port == 0) {
                            return null;
                          }
                          if (port < 1024 || port > 49151) {
                            return appLocalizations.portTip(
                              appLocalizations.tproxyPort,
                            );
                          }
                          final ports = [
                            _portController.text,
                            _socksPortController.text,
                            _mixedPortController.text,
                            _redirPortController.text,
                          ].map((text) => int.tryParse(text, radix: 10));
                          if (ports.contains(port)) {
                            return appLocalizations.portConflictTip;
                          }

                          return null;
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (!_renewDialogs)
              SurgeDialogActionRow(
                cancelLabel: appLocalizations.cancel,
                submitLabel: appLocalizations.submit,
                onCancel: () {
                  Navigator.of(context).pop();
                },
                onSubmit: _handleUpdate,
              ),
          ],
        ),
      ),
    );
  }
}
