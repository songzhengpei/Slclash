import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';

/// Profile/debug smoke helpers invoked via [Phase4PerfCommands].
/// Strictly gated by [NavigationTrace.enabled] in [Phase4PerfCommands].
class Phase4SmokeHelper {
  Phase4SmokeHelper._();

  static const _smokeProfileLabel = 'CI Smoke';
  static const _smokeYaml = '''
mode: direct
mixed-port: 7890
allow-lan: false
log-level: info
proxies: []
rules:
  - MATCH,DIRECT
''';

  static Future<Map<String, Object?>> seedSmokeProfile() async {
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
      if (item.label == _smokeProfileLabel) {
        existing = item;
        break;
      }
    }
    final profile = existing ?? Profile.normal(label: _smokeProfileLabel);
    final path = await appPath.getProfilePath(profile.id.toString());
    final file = File(path);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(utf8.encode(_smokeYaml), flush: true);
    if (existing == null) {
      await database.profiles.put(profile.toCompanion());
      container.read(profilesProvider.notifier).applyCommittedSource(profile);
    }
    container
        .read(proxiesActionProvider.notifier)
        .beginRuntimeProfileTransition(profile.id);
    container.read(currentProfileIdProvider.notifier).value = profile.id;
    await container.read(setupActionProvider.notifier).applyProfile();
    final result = <String, Object?>{'profile_id': profile.id};
    StartupTrace.mark('smoke_profile_ready', extras: result);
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
