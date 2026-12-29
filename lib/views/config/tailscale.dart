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
import 'tailscale_devices.dart';
import 'tailscale_proxy_picker.dart';

part 'tailscale_editors.dart';

String _status(BuildContext context, String status) {
  String t(String zh, String en) => settingsText(context, zh, en);
  return switch (status) {
    'off' => t('已关闭', 'Off'),
    'waiting' => t('等待代理', 'Waiting'),
    'connecting' => t('连接中', 'Connecting'),
    'reachable' => t('服务可达', 'Reachable'),
    'failed' => t('服务不可达', 'Unreachable'),
    'login' => t('登录', 'Sign in'),
    'connected' => t('已连接', 'Connected'),
    'approval' => t('等待审批', 'Approval pending'),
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
    'dialerProxy' => t('请选择有效的连接通道', 'Choose a valid connection channel'),
    'login' => t('暂时无法登录，请重试', 'Could not sign in. Try again'),
    'browser' => t('无法打开浏览器', 'Cannot open the browser'),
    'timeout' => t(
      '未取得登录链接，请点账号重试；若当前网络拦截 Tailscale，可在连接通道中选择代理后重试',
      'No sign-in link. Tap Account to retry, or choose a proxy in Connection via if this network blocks Tailscale',
    ),
    'paused' => t('智能暂停中，请先手动恢复代理', 'Resume the paused proxy first'),
    'running' => t('请先启动代理', 'Start the proxy first'),
    'mode' => t('请先切换到规则模式', 'Switch to Rule mode first'),
    'wifiPermission' => t(
      '请允许精确位置权限以读取 Wi-Fi 名称',
      'Allow precise location to read the Wi-Fi name',
    ),
    'wifi' => t(
      '请连接家庭 Wi-Fi 并开启定位',
      'Connect to home Wi-Fi and enable location',
    ),
    'wifiChanged' => t('网络已变化，请重新绑定', 'Network changed. Bind again'),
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
  bool _loggingIn = false;
  String? _autoAttempt;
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
    final selection = next?.automaticSelection;
    final revision = next?.revision;
    if (selection != null && revision != null && _autoAttempt != revision) {
      // Reapplying the profile can reconnect the adapter. Never loop on failure.
      _autoAttempt = revision;
      await _run(() => _service.save(selection, expectedRevision: revision));
    }
  }

  Future<void> _run(
    Future<void> Function() operation, {
    bool login = false,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _loggingIn = login;
    });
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
        setState(() {
          _busy = false;
          _loggingIn = false;
        });
        _schedule();
      }
    }
  }

  void _save(HomeNetworkConfig config) {
    final error = homeNetworkValidation(config);
    if (error != null) {
      showSettingsMessage(_failure(context, error));
      return;
    }
    _run(() => _service.save(config));
  }

  void _login(HomeNetworkSnapshot state) {
    final error =
        homeNetworkValidation(state.config.copyWith(enabled: true)) ??
        (state.paused || state.status == 'paused'
            ? 'paused'
            : !state.running
            ? 'running'
            : !state.ruleMode
            ? 'mode'
            : state.status == 'inactive'
            ? 'scopes'
            : null);
    if (error != null) {
      showSettingsMessage(_failure(context, error));
      return;
    }
    _run(
      () => _service.login(
        state.config,
        () =>
            mounted &&
            _visible &&
            WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
      ),
      login: true,
    );
  }

  Future<void> _forget() async {
    String t(String zh, String en) => settingsText(context, zh, en);
    final confirmed = await globalState.showCommonDialog<bool>(
      context: context,
      child: MessageDialog(
        title: t('注销账号？', 'Sign out?'),
        message: TextSpan(
          text: t(
            '仅退出本机 Tailscale 并关闭随代理连接，保留家庭网络设置。',
            'Sign out on this device and turn off automatic connection. Home network settings are kept.',
          ),
        ),
        confirm: t('注销', 'Sign out'),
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
      isLoading: _busy && _visible,
      backgroundColor: SurgeTheme.of(context).background,
      body: data == null
          ? Center(
              child: _failed
                  ? TextButton(
                      onPressed: _refresh,
                      child: Text(
                        settingsText(context, '读取失败，点此重试', 'Could not load. Retry'),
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
    final account = data.account ?? data.status;
    final signIn =
        !data.hasIdentity ||
        account == 'login' ||
        account == 'connecting' ||
        account == 'error' ||
        account == 'unavailable';
    final connected =
        account == 'connected' || account == 'reachable' || account == 'failed';
    final allowed = [
      for (final scope in config.scopes)
        if (data.profiles.containsKey(scope)) data.profiles[scope]!,
    ];
    final editors = _Editors(context, config, (next) {
      if (mounted) _save(next);
    });
    final host = config.probeHost;
    final canTest =
        config.probeEnabled &&
        connected &&
        config.enabled &&
        data.running &&
        data.ruleMode &&
        !const {
          'paused', 'inactive', 'login', 'connecting', 'unavailable',
        }.contains(data.status);
    final surge = SurgeTheme.of(context);
    return ListView(
      padding: EdgeInsets.fromLTRB(
        16, 8, 16, 32 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        ConfigSection(t('连接', 'Connection'), [
          ConfigSwitchTile(
            title: t('随代理连接', 'Connect with proxy'),
            value: config.enabled,
            onChanged: (value) {
              if (value && signIn) {
                _login(data);
              } else {
                _save(config.copyWith(enabled: value));
              }
            },
          ),
          ConfigSelectTile(
            title: t('Tailscale 账号', 'Tailscale account'),
            value: _loggingIn
                ? t('正在登录…', 'Signing in…')
                : account == 'connecting'
                ? t('连接中，点按重试', 'Connecting, tap to retry')
                : connected
                ? t('已连接', 'Connected')
                : signIn
                ? (data.hasIdentity
                      ? t('重新登录', 'Sign in again')
                      : t('登录', 'Sign in'))
                : _status(context, account),
            readOnly: connected || account == 'approval',
            onTap: () => _login(data),
          ),
          TailscaleDialerTile(
            scope: data.currentScope,
            selected: config.dialerProxyFor(data.currentScope),
            onSelected: (proxy) =>
                _save(config.withDialerProxy(data.currentScope, proxy)),
          ),
          ConfigSelectTile(
            title: t('状态与设备', 'Status & devices'),
            value: tailscaleDevicesSummary(context, data, connected, status),
            onTap: () => showExtend(
              context,
              builder: (_) => TailscaleDevicesPage(initialSnapshot: data),
            ),
          ),
        ]),
        ConfigSection(t('家庭网络', 'Home network'), [
          ConfigSwitchTile(
            title: t('访问 Tailscale 设备', 'Tailscale devices'),
            value: config.allowDevices,
            onChanged: (value) => _save(config.copyWith(allowDevices: value)),
          ),
          ConfigSwitchTile(
            title: t('访问家庭子网', 'Use home subnets'),
            value: config.allowSubnets,
            onChanged: (value) => _save(config.copyWith(allowSubnets: value)),
          ),
          ConfigSelectTile(
            title: t('目标地址', 'Targets'),
            value: config.targets.isEmpty
                ? (data.routes.isNotEmpty && config.allowSubnets
                      ? t('选择网段', 'Choose subnet')
                      : unset)
                : config.targets.length == 1
                ? config.targets.first
                : t(
                    '${config.targets.length} 项',
                    '${config.targets.length} targets',
                  ),
            onTap: () =>
                editors.targets(config.allowSubnets ? data.routes : const []),
          ),
          if (config.allowSubnets)
            ...editors.wifiTiles(
              () => _run(() => editors.bindWifi(_service, data.revision)),
            ),
        ]),
        ConfigSection(t('高级设置', 'Advanced'), [
          ConfigSelectTile(
            title: t('设备名', 'Device name'),
            value: config.hostname,
            onTap: editors.hostname,
          ),
          ConfigSelectTile(
            title: t('允许订阅', 'Allowed profiles'),
            value: config.allProfiles && allowed.isNotEmpty
                ? t('全部订阅', 'All profiles')
                : switch (allowed.length) {
                    0 => unset,
                    1 => allowed.first,
                    final n => t('$n 个订阅', '$n profiles'),
                  },
            onTap: () => editors.profiles(data.profiles),
          ),
          _ServiceTile(
            title: t('连接检测', 'Connection check'),
            endpoint: host.isEmpty
                ? unset
                : '${host.contains(':') ? '[$host]' : host}:${config.probePort}',
            onTap: editors.probe,
          ),
          if (config.probeEnabled)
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
          if (data.hasIdentity)
            ConfigSelectTile(title: t('注销账号', 'Sign out'), onTap: _forget),
        ]),
      ],
    );
  }
}

// Use the same metrics as ConfigSelectTile, but wrap a long endpoint
// below the title instead of truncating the host or port.
class _ServiceTile extends StatelessWidget {
  const _ServiceTile({required this.title, required this.endpoint, required this.onTap});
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
                      Text(title, style: context.typography.rowTitle.copyWith(color: surge.textPrimary)),
                      Text(endpoint, style: context.typography.supporting.copyWith(color: surge.textSecondary)),
                    ],
                  ),
                ),
                SlIcon(SurgeIcons.chevronRight, size: 18, color: surge.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
