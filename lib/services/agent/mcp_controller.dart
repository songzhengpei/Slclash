import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/network.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/smart_auto_stop.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show Intl;

import 'agent_service.dart';
import 'mcp_settings.dart';

export 'mcp_settings.dart';

enum McpStatus { stopped, starting, running, error }

enum McpErrorCode {
  lanResetSaveFailed,
  loadFailed,
  saveFailed,
  portInUse,
  startFailed,
}

String _mcpText(String zh, String en) =>
    Intl.getCurrentLocale().startsWith('zh') ? zh : en;

class McpState {
  const McpState({
    this.ready = false,
    this.settings = const McpSettings(),
    this.status = McpStatus.stopped,
    this.error,
    this.errorCode,
    this.lanIps = const [],
  });

  final bool ready;
  final McpSettings settings;
  final McpStatus status;
  final String? error;
  final McpErrorCode? errorCode;
  final List<String> lanIps;

  String? get listeningAddress =>
      status == McpStatus.running ? '${settings.host}:${settings.port}' : null;

  String get recommendedHost =>
      settings.allowLan && lanIps.isNotEmpty ? lanIps.first : '127.0.0.1';

  String get url => settings.urlFor(recommendedHost);

  McpState withAddresses(List<String> ips) => McpState(
    ready: ready,
    settings: settings,
    status: status,
    error: error,
    errorCode: errorCode,
    lanIps: List.unmodifiable(ips),
  );
}

final mcpSettingsStoreProvider = Provider((_) => McpSettingsStore());

final mcpAddressesProvider = Provider<Future<List<String>> Function()>(
  (_) => _localAddresses,
);

// Only the settings page needs a LAN URL preview while the server is off.
// Keep this request separate from the long-lived controller's address cache.
final mcpLanPreviewProvider = FutureProvider.autoDispose<List<String>>((ref) {
  if (!ref.watch(appForegroundProvider)) return const [];
  ref.watch(connectivityResultsProvider);
  return _usableAddresses(ref.watch(mcpAddressesProvider));
});

Future<List<String>> _usableAddresses(
  Future<List<String>> Function() read,
) async {
  final ips = <String>{};
  try {
    for (final value in await read()) {
      final address = InternetAddress.tryParse(value);
      if (address != null &&
          address.type == InternetAddressType.IPv4 &&
          !address.isLoopback &&
          !address.isMulticast &&
          !address.isLinkLocal &&
          value != '0.0.0.0') {
        ips.add(address.address);
      }
    }
  } catch (_) {
    // No usable address yet. Local access still works on a wildcard bind.
  }
  return ips.toList();
}

Future<List<String>> _localAddresses() async {
  List<String>? native;
  try {
    native = await service?.getLocalIpAddresses().timeout(
      const Duration(seconds: 2),
    );
    if (native != null && native.length == 1) return native;
  } catch (_) {
    // The service channel may not yet be attached.
  }
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    // A phone can have Wi-Fi and cellular interfaces up simultaneously.
    // Keep Android's active address list, recommending Wi-Fi first.
    final wifi = <String>{
      for (final network in interfaces)
        if (network.isWifi)
          for (final ip in network.addresses) ip.address,
    };
    final active = native != null && native.isNotEmpty
        ? native
        : [
            for (final network in interfaces)
              if (!isFilteredNetworkInterface(network.name))
                for (final ip in network.addresses) ip.address,
          ];
    return [
      ...active.where(wifi.contains),
      ...active.where((ip) => !wifi.contains(ip)),
    ];
  } catch (_) {
    return native ?? const [];
  }
}

final mcpControllerProvider =
    NotifierProvider.autoDispose<McpController, McpState>(McpController.new);

/// Listen only while the counter is visible. No timer or page-level log lease.
final mcpLogCountProvider = Provider.autoDispose<int>((ref) {
  if (ref.watch(mcpControllerProvider).status != McpStatus.running) return 0;
  final count = ref.read(mcpControllerProvider.notifier)._service?.logs.count;
  if (count == null) return 0;
  count.addListener(ref.invalidateSelf);
  ref.onDispose(() => count.removeListener(ref.invalidateSelf));
  return count.value;
});

class McpController extends Notifier<McpState> {
  AgentService? _service;
  // Resolve the same registry while disabled, without opening a listener.
  static final _counts = () {
    final registry = AgentService().protocol;
    return (registry.toolCount, registry.promptCount);
  }();
  int get toolCount => _service?.protocol.toolCount ?? _counts.$1;
  int get promptCount => _service?.protocol.promptCount ?? _counts.$2;
  late Future<void> _pending;
  int _addressRequest = 0;

  @override
  McpState build() {
    ref.onDispose(() {
      final active = _service;
      _service = null;
      if (active != null) {
        _pending = active.stop().catchError((Object _) {});
      }
    });
    ref.listen(connectivityResultsProvider, (_, _) {
      unawaited(refreshAddresses());
    });
    ref.listen(appForegroundProvider, (_, foreground) {
      if (foreground) unawaited(refreshAddresses());
    });
    _pending = Future.microtask(_restore);
    return const McpState();
  }

  Future<void> get settled => _pending;

  Future<void> _restore() async {
    if (!ref.mounted) return;
    try {
      final store = ref.read(mcpSettingsStoreProvider);
      var settings = await store.load();
      if (!ref.mounted) return;
      if (settings.enabled &&
          settings.allowLan &&
          settings.bearerToken.isEmpty) {
        settings = settings.copyWith(enabled: false);
        try {
          await store.save(settings);
        } catch (_) {
          if (ref.mounted) {
            state = McpState(
              ready: true,
              settings: settings,
              status: McpStatus.error,
              errorCode: McpErrorCode.lanResetSaveFailed,
              error: _mcpText(
                '免密局域网服务未开启，关闭状态未能保存，请重试',
                'Passwordless LAN service stayed off, but the disabled state could not be saved. Try again.',
              ),
            );
          }
          return;
        }
      }
      if (ref.mounted) await _apply(settings);
    } catch (_) {
      if (!ref.mounted) return;
      state = McpState(
        ready: true,
        status: McpStatus.error,
        errorCode: McpErrorCode.loadFailed,
        error: _mcpText(
          '无法读取 MCP 设置，服务未开启',
          'Could not load MCP settings. Service stayed off.',
        ),
      );
    }
  }

  Future<void> update({
    bool? enabled,
    bool? allowLan,
    int? port,
    String? bearerToken,
  }) {
    // Merge partial edits inside the queue so that rapid changes cannot
    // restore an older port, token, or listener scope.
    return _pending = _pending.then((_) async {
      if (!ref.mounted) return;
      final next = state.settings.copyWith(
        enabled: enabled,
        allowLan: allowLan,
        port: port,
        bearerToken: bearerToken,
      );
      final current = state.settings;
      if (next.enabled == current.enabled &&
          next.allowLan == current.allowLan &&
          next.port == current.port &&
          next.bearerToken == current.bearerToken &&
          state.status != McpStatus.error) {
        return;
      }
      try {
        await ref.read(mcpSettingsStoreProvider).save(next);
      } catch (_) {
        // Never leave the old (possibly passwordless) listener active after
        // a failed attempt to turn it off or change its credentials.
        await _service?.stop();
        if (!ref.mounted) return;
        _service = null;
        state = McpState(
          ready: true,
          settings: current,
          lanIps: state.lanIps,
          status: McpStatus.error,
          errorCode: McpErrorCode.saveFailed,
          error: _mcpText(
            'MCP 设置未保存，服务已停止，请重试',
            'MCP settings were not saved. Service stopped; try again.',
          ),
        );
        return;
      }
      if (ref.mounted) await _apply(next);
    });
  }

  Future<void> _apply(McpSettings next) async {
    final ips = next.enabled && next.allowLan ? state.lanIps : const <String>[];
    state = McpState(
      ready: true,
      settings: next,
      lanIps: ips,
      status: next.enabled ? McpStatus.starting : McpStatus.stopped,
    );
    unawaited(refreshAddresses());
    try {
      await _service?.stop();
      if (!ref.mounted) return;
      _service = null;
      if (!next.enabled) return;
      final service = AgentService(config: next.serverConfig);
      _service = service;
      await service.start();
      if (!ref.mounted) return;
      state = McpState(
        ready: true,
        settings: next,
        lanIps: state.lanIps,
        status: McpStatus.running,
      );
    } catch (error) {
      await _service?.stop();
      if (!ref.mounted) return;
      _service = null;
      state = McpState(
        ready: true,
        settings: next,
        lanIps: state.lanIps,
        status: McpStatus.error,
        errorCode: error is SocketException
            ? McpErrorCode.portInUse
            : McpErrorCode.startFailed,
        error: error is SocketException
            ? _mcpText(
                '无法监听端口 ${next.port}，请检查端口是否被占用',
                'Could not listen on port ${next.port}. Check if it is already in use.',
              )
            : _mcpText('MCP 服务启动失败，请重试', 'Failed to start MCP service. Try again.'),
      );
    }
  }

  Future<void> refreshAddresses() async {
    // Invalidate pending replies even when switching the service off.
    final request = ++_addressRequest;
    if (!ref.mounted || !state.settings.enabled || !state.settings.allowLan) {
      return;
    }
    final ips = await _usableAddresses(ref.read(mcpAddressesProvider));
    if (ref.mounted && request == _addressRequest) {
      state = state.withAddresses(ips);
    }
  }

  String copyableClientConfig({String? hostOverride}) =>
      state.settings.clientConfig(hostOverride ?? state.recommendedHost);
}
