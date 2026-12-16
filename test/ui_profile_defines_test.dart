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
