import 'dart:convert';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final enabled in [false, true]) {
    test('legacy desktop fields do not override VPN systemProxy=$enabled', () {
      final migrated = Config.realFromJson({
        'currentProfileId': 42,
        'appSettingProps': {
          'autoLaunch': true,
          'silentLaunch': true,
          'autoRun': true,
          'dashboardWidgets': ['tunButton', 'systemProxyButton'],
        },
        'hotKeyActions': [
          {
            'action': 'start',
            'key': 65,
            'modifiers': ['control'],
          },
        ],
        'networkProps': {'systemProxy': !enabled},
        'vpnProps': {
          'systemProxy': enabled,
          'smartAutoStop': true,
          'smartAutoStopNetworks': ['192.0.2.0/24'],
        },
        'slclash_mcp_settings_v1': {'token': 'fixture-device-only'},
      });

      final saved = jsonEncode(migrated);
      expect(saved, isNot(contains('fixture-device-only')));
      final reopened = Config.realFromJson(
        jsonDecode(saved) as Map<String, Object?>,
      );
      for (final value in [migrated, reopened]) {
        expect(value.currentProfileId, 42);
        expect(value.appSettingProps.autoRun, isTrue);
        expect(value.appSettingProps.autoLaunch, isTrue);
        expect(value.appSettingProps.silentLaunch, isTrue);
        expect(value.appSettingProps.dashboardWidgets, [
          DashboardWidget.tunButton,
          DashboardWidget.systemProxyButton,
        ]);
        final hotKey = value.hotKeyActions.single;
        expect(hotKey.action, HotAction.start);
        expect(hotKey.key, 65);
        expect(hotKey.modifiers, {KeyboardModifier.control});
        expect(value.networkProps.systemProxy, !enabled);
        expect(value.vpnProps.smartAutoStop, isTrue);
        expect(value.vpnProps.systemProxy, enabled);
        expect(value.vpnProps.smartAutoStopNetworks, ['192.0.2.0/24']);
      }
    });
  }
}
