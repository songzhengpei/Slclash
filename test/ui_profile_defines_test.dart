import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const path = 'tool/ui_profile.json';
  const requiredDefines = <String, Object>{
    'SL_DASHBOARD_SURFACE': 'matte',
    'SL_HERO_CONTRAST': 'ink',
    'SL_NAV_LAB': true,
    'SL_SHEET_LAB': true,
    'SL_HERO_IDENTITY': true,
    'SL_NAV_SHAPE': true,
    'SL_HERO_CONTROLS': true,
    'SL_OVERVIEW_CHART': true,
    'SLCLASH_M02': true,
    'SLCLASH_GLASS_04': true,
    'SLCLASH_R28': true,
    'SLCLASH_R29': true,
    'SLCLASH_R30': true,
    'SLCLASH_R31': true,
    'SLCLASH_R32': true,
    'SLCLASH_R33': true,
    'SLCLASH_R34': true,
    'SLCLASH_R35': true,
    'SLCLASH_R36': true,
    'SLCLASH_R37': true,
    'SLCLASH_R38': true,
    'SLCLASH_R39': true,
    'SLCLASH_R40': true,
    'SLCLASH_R41': true,
    'SLCLASH_R42': true,
    'SLCLASH_R43': true,
    'SLCLASH_R44': true,
    'SLCLASH_R45': true,
    'SLCLASH_R46': true,
    'SLCLASH_R47': true,
    'SLCLASH_R48': true,
    'SLCLASH_R49': true,
    'SLCLASH_R50': true,
    'SLCLASH_R51': true,
    'SLCLASH_R52': true,
    'SLCLASH_R53': true,
  };

  test(
    'Profile builds retain the approved dashboard, navigation and proxy UI',
    () {
      final defines =
          jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
      for (final entry in requiredDefines.entries) {
        expect(
          defines,
          containsPair(entry.key, entry.value),
          reason: '$path must set ${entry.key} to ${entry.value}',
        );
      }
    },
  );
}
