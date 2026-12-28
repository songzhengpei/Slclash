import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/proxies/common.dart';

/// Profile/debug smoke helpers invoked via [Phase4PerfCommands].
/// Strictly gated by [NavigationTrace.enabled] in [Phase4PerfCommands].
class Phase4SmokeHelper {
  Phase4SmokeHelper._();

  static const _smokeProfileLabel = 'CI Smoke';
  static const _smokeProfileALabel = 'CI Smoke A';
  static const _smokeProfileBLabel = 'CI Smoke B';

  static const _smokeYaml = '''
mode: direct
mixed-port: 7890
allow-lan: false
log-level: info
proxies: []
rules:
  - MATCH,DIRECT
''';

  static const _smokeYamlA = '''
mode: rule
mixed-port: 7890
allow-lan: false
log-level: info
proxies: []
proxy-groups:
  - name: SmokeGroupA
    type: select
    proxies:
      - DIRECT
      - REJECT
rules:
  - MATCH,SmokeGroupA
''';

  static const _smokeYamlB = '''
mode: rule
mixed-port: 7890
allow-lan: false
log-level: info
proxies: []
proxy-groups:
  - name: SmokeGroupB
    type: select
    proxies:
      - REJECT
      - DIRECT
rules:
  - MATCH,SmokeGroupB
''';

  static ({String variant, String label, String yaml}) _resolveVariant(
    String? raw,
  ) {
    return switch (raw?.toLowerCase()) {
      'a' => (variant: 'a', label: _smokeProfileALabel, yaml: _smokeYamlA),
      'b' => (variant: 'b', label: _smokeProfileBLabel, yaml: _smokeYamlB),
      _ => (variant: 'default', label: _smokeProfileLabel, yaml: _smokeYaml),
    };
  }

  static Future<Map<String, Object?>> seedSmokeProfile([
    String? variantRaw,
  ]) async {
    final spec = _resolveVariant(variantRaw);
    final container = globalState.container;
    if (!container.read(appSettingProvider).disclaimerAccepted) {
      container
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(disclaimerAccepted: true));
      final nav = globalState.navigatorKey.currentState;
      if (nav != null && nav.canPop()) {
        nav.pop(true);
      }
    }
    await globalState.attach();
    final profiles = container.read(profilesProvider);
    Profile? existing;
    for (final item in profiles) {
      if (item.label == spec.label) {
        existing = item;
        break;
      }
    }
    final profile = existing ?? Profile.normal(label: spec.label);
    final path = await appPath.getProfilePath(profile.id.toString());
    final file = File(path);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(utf8.encode(spec.yaml), flush: true);
    if (existing == null) {
      await database.profiles.put(profile.toCompanion());
      container.read(profilesProvider.notifier).applyCommittedSource(profile);
    }
    final previousId = container.read(currentProfileIdProvider);
    final proxiesAction = container.read(proxiesActionProvider.notifier);
    if (previousId != profile.id) {
      container.read(currentProfileIdProvider.notifier).value = profile.id;
      await proxiesAction.ensureCurrentProfileReady(
        timeout: const Duration(seconds: 20),
      );
    } else {
      proxiesAction.beginRuntimeProfileTransition(profile.id);
      await container.read(setupActionProvider.notifier).applyProfile();
      await proxiesAction.ensureCurrentProfileReady(
        timeout: const Duration(seconds: 20),
      );
    }
    final groupNames = getCurrentGroups().map((g) => g.name).join(',');
    final result = <String, Object?>{
      'profile_id': profile.id,
      'variant': spec.variant,
      'groups': groupNames,
    };
    StartupTrace.mark('smoke_profile_ready', extras: result);
    return result;
  }

  static Future<Map<String, Object?>> readGroupSelection(
    String? groupName,
  ) async {
    final container = globalState.container;
    final uiGroups = getCurrentGroups();
    final target = (groupName != null && groupName.isNotEmpty)
        ? groupName
        : (uiGroups.isNotEmpty ? uiGroups.first.name : '');
    final uiGroup = target.isNotEmpty ? uiGroups.getGroup(target) : null;
    final selectedMap = container.read(currentProfileProvider)?.selectedMap;
    final selectedMapNow = target.isNotEmpty
        ? (selectedMap?[target] ?? '')
        : '';

    String runtimeNow = '';
    String runtimeGroups = '';
    String runtimeError = '';
    try {
      final data = await coreController.getProxiesData();
      final groupNames = <String>[];
      data.proxies.forEach((name, raw) {
        if (raw is Map && raw['all'] is List) {
          groupNames.add(name);
        }
      });
      runtimeGroups = groupNames.join(',');
      if (target.isNotEmpty) {
        final rawGroup = data.proxies[target];
        if (rawGroup is Map) {
          runtimeNow = '${rawGroup['now'] ?? ''}';
        }
      }
    } catch (e) {
      runtimeError = '$e';
    }
    final result = <String, Object?>{
      'group': target,
      'runtime_now': runtimeNow,
      'ui_now': uiGroup?.now ?? '',
      'selected_map': selectedMapNow,
      'runtime_groups': runtimeGroups,
      if (runtimeError.isNotEmpty) 'error': runtimeError,
    };
    StartupTrace.mark('smoke_group_state', extras: result);
    return result;
  }

  static Future<Map<String, Object?>> netProbe([String? customUrl]) async {
    final container = globalState.container;
    final mixedPort = container.read(effectiveMixedPortProvider);
    final candidates = (customUrl != null && customUrl.isNotEmpty)
        ? [customUrl]
        : const [
            'http://connectivitycheck.gstatic.com/generate_204',
            'http://cp.cloudflare.com/generate_204',
          ];
    final sw = Stopwatch()..start();
    var ok = false;
    var status = 0;
    var probedUrl = candidates.first;
    var lastError = '';
    for (final rawUrl in candidates) {
      probedUrl = rawUrl;
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 6)
        ..findProxy = (_) => 'PROXY 127.0.0.1:$mixedPort';
      try {
        final req = await client
            .getUrl(Uri.parse(rawUrl))
            .timeout(const Duration(seconds: 8));
        final resp = await req.close().timeout(const Duration(seconds: 8));
        await resp.drain<void>();
        status = resp.statusCode;
        if (status >= 200 && status < 400) {
          ok = true;
          lastError = '';
          break;
        }
        lastError = 'http_$status';
      } catch (e) {
        lastError = '${e.runtimeType}';
      } finally {
        client.close(force: true);
      }
    }
    sw.stop();
    final result = <String, Object?>{
      'ok': ok,
      'status': status,
      'port': mixedPort,
      'probe_ms': sw.elapsedMilliseconds,
      'url': probedUrl,
      if (lastError.isNotEmpty) 'error': lastError,
    };
    StartupTrace.mark('smoke_net_probe', extras: result);
    return result;
  }

  static Map<String, Object?> updateVpnMode(Map<String, String> args) {
    final container = globalState.container;
    final enable = _parseBool(args['enable'] ?? args['value']);
    final current = container.read(vpnSettingProvider);
    final next = enable == null ? current : current.copyWith(enable: enable);
    if (next != current) {
      container.read(vpnSettingProvider.notifier).value = next;
    }
    final effective = settingsVpnOptions(container.read(configProvider));
    final result = <String, Object?>{
      'vpn_enable': next.enable,
      'effective_vpn_enable': effective.enable,
    };
    StartupTrace.mark('smoke_vpn_mode', extras: result);
    return result;
  }

  static Map<String, Object?> dismissDialog() {
    final nav = globalState.navigatorKey.currentState;
    final popped = nav != null && nav.canPop();
    if (popped) {
      nav.pop(false);
    }
    final result = <String, Object?>{'popped': popped};
    StartupTrace.mark('smoke_dismiss_dialog', extras: result);
    return result;
  }

  static Future<Map<String, Object?>> updateTaskPolicy(
    Map<String, String> args,
  ) async {
    final container = globalState.container;
    final current = container.read(appSettingProvider);
    final hidden = _parseBool(args['hidden']);
    final keep = _parseBool(args['keep']);
    final next = current.copyWith(
      hidden: hidden ?? current.hidden,
      keepVpnOnTaskRemoved: keep ?? current.keepVpnOnTaskRemoved,
    );
    if (next != current) {
      container.read(appSettingProvider.notifier).value = next;
    }
    await app?.updateExcludeFromRecents(next.hidden);
    await app?.updateKeepVpnOnTaskRemoved(next.keepVpnOnTaskRemoved);
    final result = <String, Object?>{
      'hidden': next.hidden,
      'keep_vpn_on_task_removed': next.keepVpnOnTaskRemoved,
    };
    StartupTrace.mark('smoke_task_policy', extras: result);
    return result;
  }

  static bool? _parseBool(String? raw) {
    if (raw == 'true' || raw == '1') return true;
    if (raw == 'false' || raw == '0') return false;
    return null;
  }
}
