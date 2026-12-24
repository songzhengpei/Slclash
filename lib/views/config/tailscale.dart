import 'dart:async';

import 'package:fl_clash/services/home_network.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config_dialogs.dart';
import 'config_field_tile.dart';
import 'config_scope_page.dart';

part 'tailscale_editors.dart';

String _status(BuildContext context, String status) {
  String t(String zh, String en) => settingsText(context, zh, en);
  return switch (status) {
    'off' => t('已关闭', 'Off'),
    'waiting' => t('等待代理', 'Waiting'),
    'connecting' => t('连接中', 'Connecting'),
    'reachable' => t('服务可达', 'Reachable'),
    'failed' => t('服务不可达', 'Unreachable'),
    'login' => t('待授权', 'Sign in'),
    'paused' => t('已暂停', 'Paused'),
    'inactive' => t('订阅未启用', 'Inactive'),
    'mode' => t('需规则模式', 'Rule mode only'),
    'error' => t('连接异常', 'Error'),
    _ => t('不可用', 'Unavailable'),
  };
}

String _failure(BuildContext context, String? code) {
  String t(String zh, String en) => settingsText(context, zh, en);
  return switch (code) {
    'hostname' => t('请检查设备名', 'Check the device name'),
    'targets' => t('请设置有效的目标地址', 'Set a valid target address'),
    'probe' => t('请设置访问范围内的检测服务', 'Set a service within the allowed targets'),
    'scopes' => t('请选择允许的订阅', 'Choose an allowed profile'),
    'key' || 'login' => t('请检查一次性授权密钥', 'Check the one-time auth key'),
    'running' => t('请先启动代理', 'Start the proxy first'),
    'mode' => t('请先切换到规则模式', 'Switch to Rule mode first'),
    'busy' => t('操作进行中，请稍后重试', 'Busy. Try again later'),
    _ => t('操作失败，请重试', 'Could not apply changes. Try again'),
  };
}

class TailscaleSettings extends ConsumerStatefulWidget {
  const TailscaleSettings({super.key}) : entry = false;
  const TailscaleSettings.entry({super.key}) : entry = true;
  final bool entry;

  @override
  ConsumerState<TailscaleSettings> createState() => _TailscaleSettingsState();
}

class _TailscaleSettingsState extends ConsumerState<TailscaleSettings>
    with WidgetsBindingObserver {
  HomeNetworkSnapshot? _snapshot;
  Timer? _timer;
  bool _visible = false, _busy = false, _failed = false;
  int _revision = 0;
  int? _reading;

  HomeNetworkService get _service => ref.read(homeNetworkProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible =
        ModalRoute.isCurrentOf(context) != false &&
        TickerMode.valuesOf(context).enabled;
    _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _schedule();

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // A dialog owns its draft. Never refresh through it or accept a read
  // that began before the latest save, route change or app suspension.
  void _schedule() {
    final state = WidgetsBinding.instance.lifecycleState;
    final active =
        _visible && (state == null || state == AppLifecycleState.resumed);
    if (!active || _busy) {
      _timer?.cancel();
      _timer = null;
      _revision++;
    } else if (_timer == null) {
      _timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
      _refresh();
    }
  }

  Future<void> _refresh() async {
    if (_reading == _revision) return;
    final ticket = _reading = ++_revision;
    HomeNetworkSnapshot? next;
    try {
      next = await _service.read();
    } catch (_) {
      // No backend or profile details are suitable for a UI error.
    }
    if (!mounted || ticket != _revision) return;
    _reading = null;
    setState(() {
      _snapshot = next;
      _failed = next == null;
    });
  }

  Future<void> _run(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() => _busy = true);
    _schedule();
    try {
      await operation();
    } catch (error) {
      if (mounted) {
        showSettingsMessage(
          _failure(context, error is HomeNetworkException ? error.code : null),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _schedule();
      }
    }
  }

  void _save(HomeNetworkConfig config, {String key = ''}) {
    final error = homeNetworkValidation(config);
    if (error != null) {
      showSettingsMessage(_failure(context, error));
      return;
    }
    _run(() => _service.save(config, authKey: key));
  }

  void _enable(HomeNetworkSnapshot state) {
    final next = state.config.copyWith(enabled: true);
    if (state.hasIdentity && state.status != 'login') {
      _save(next);
      return;
    }
    final error =
        homeNetworkValidation(next) ??
        (!state.running
            ? 'running'
            : !state.ruleMode
            ? 'mode'
            : null);
    if (error != null) {
      showSettingsMessage(_failure(context, error));
      return;
    }
    _editKey(context, (key) {
      if (mounted) _save(next, key: key);
    });
  }

  Future<void> _forget() async {
    String t(String zh, String en) => settingsText(context, zh, en);
    final confirmed = await globalState.showCommonDialog<bool>(
      context: context,
      child: MessageDialog(
        title: t('移除本机身份？', 'Remove this identity?'),
        message: TextSpan(
          text: t(
            '将关闭随代理连接，保留访问范围和检测设置。',
            'This turns off automatic connection and keeps your targets and service settings.',
          ),
        ),
        confirm: t('移除', 'Remove'),
        cancel: MaterialLocalizations.of(context).cancelButtonLabel,
        danger: true,
      ),
    );
    if (confirmed == true && mounted) _run(_service.forget);
  }

  @override
  Widget build(BuildContext context) {
    final data = _snapshot;
    final status = data == null && !_failed
        ? '…'
        : _status(context, data?.status ?? 'unavailable');
    if (widget.entry) {
      return ConfigSelectTile(
        title: 'Tailscale',
        value: status,
        onTap: () =>
            showExtend(context, builder: (_) => const TailscaleSettings()),
      );
    }
    return CommonScaffold(
      title: 'Tailscale',
      isLoading: _busy,
      backgroundColor: SurgeTheme.of(context).background,
      body: data == null
          ? Center(
              child: _failed
                  ? TextButton(
                      onPressed: _refresh,
                      child: Text(
                        settingsText(
                          context,
                          '读取失败，点此重试',
                          'Could not load. Retry',
                        ),
                      ),
                    )
                  : const CircularProgressIndicator(),
            )
          : AbsorbPointer(absorbing: _busy, child: _settings(data, status)),
    );
  }

  Widget _settings(HomeNetworkSnapshot data, String status) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final config = data.config;
    final unset = t('未设置', 'Not set');
    final needsKey = !data.hasIdentity || data.status == 'login';
    final allowed = [
      for (final scope in config.scopes)
        if (data.profiles.containsKey(scope)) data.profiles[scope]!,
    ];
    final editors = _Editors(context, config, (next) {
      if (mounted) _save(next);
    });
    final host = config.probeHost;
    final canTest =
        config.enabled &&
        data.running &&
        data.ruleMode &&
        !{
          'paused',
          'inactive',
          'login',
          'connecting',
          'unavailable',
        }.contains(data.status);
    final surge = SurgeTheme.of(context);
    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        32 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        ConfigSection(t('本机', 'This device'), [
          ConfigSwitchTile(
            title: t('随代理连接', 'Connect with proxy'),
            value: config.enabled,
            onChanged: (value) =>
                value ? _enable(data) : _save(config.copyWith(enabled: false)),
          ),
          ConfigSelectTile(
            title: t('设备名', 'Device name'),
            value: config.hostname,
            onTap: editors.hostname,
          ),
          if (needsKey)
            ConfigSelectTile(
              title: t('一次性授权密钥', 'One-time auth key'),
              value: data.hasIdentity
                  ? t('重新授权', 'Sign in again')
                  : t('未授权', 'Not linked'),
              onTap: () => _enable(data),
            ),
          if (data.hasIdentity)
            ConfigSelectTile(
              title: t('本机身份', 'Device identity'),
              value: t('移除', 'Remove'),
              onTap: _forget,
            ),
        ]),
        ConfigSection(t('访问范围', 'Access'), [
          ConfigSelectTile(
            title: t('允许订阅', 'Allowed profiles'),
            value: switch (allowed.length) {
              0 => unset,
              1 => allowed.first,
              final n => t('$n 个订阅', '$n profiles'),
            },
            onTap: () => editors.profiles(data.profiles),
          ),
          ConfigSelectTile(
            title: t('目标地址', 'Targets'),
            value: config.targets.isEmpty
                ? unset
                : t('${config.targets.length} 项', '${config.targets.length}'),
            onTap: editors.targets,
          ),
        ]),
        ConfigSection(t('TCP 检测', 'TCP check'), [
          _ServiceTile(
            title: t('检测服务', 'Service'),
            endpoint: host.isEmpty
                ? unset
                : '${host.contains(':') ? '[$host]' : host}:${config.probePort}',
            onTap: editors.probe,
          ),
          SurgeListTile(
            dense: true,
            showDivider: false,
            title: t('检测连接', 'Test now'),
            onTap: canTest ? () => _run(_service.retry) : null,
            enabled: canTest,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                Text(
                  status,
                  style: context.typography.supporting.copyWith(
                    color: surge.textSecondary,
                  ),
                ),
                if (canTest)
                  SlIcon(
                    SurgeIcons.refresh,
                    size: 18,
                    color: surge.textSecondary,
                  ),
              ],
            ),
          ),
        ]),
      ],
    );
  }
}

// Use the same metrics as ConfigSelectTile, but wrap a long endpoint
// below the title instead of truncating the host or port.
class _ServiceTile extends StatelessWidget {
  const _ServiceTile({
    required this.title,
    required this.endpoint,
    required this.onTap,
  });
  final String title, endpoint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 51),
            padding: const EdgeInsets.fromLTRB(16, 9, 12, 9),
            child: Row(
              spacing: 5,
              children: [
                Expanded(
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 3,
                    children: [
                      Text(
                        title,
                        style: context.typography.rowTitle.copyWith(
                          color: surge.textPrimary,
                        ),
                      ),
                      Text(
                        endpoint,
                        style: context.typography.supporting.copyWith(
                          color: surge.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                SlIcon(
                  SurgeIcons.chevronRight,
                  size: 18,
                  color: surge.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
