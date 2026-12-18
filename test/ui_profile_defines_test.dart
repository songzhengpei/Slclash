import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/ui_renewal.dart';
import 'package:fl_clash/services/overview_traffic_history.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge_glass.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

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
    'SLCLASH_R54': true,
  };

  test('debug stays on the original UI even with release defines', () {
    expect(uiRenewalEnabled, isFalse);
    expect(useR49, isFalse);
    expect(useR53, isFalse);
    expect(useR54, isFalse);
    expect(overviewChartEnabled, isFalse);
    expect(SurgeGlass.enabled, isFalse);
  });

  test('the shared file contains exactly the approved visual defaults', () {
    expect(jsonDecode(File(path).readAsStringSync()), requiredDefines);
  });

  test('only Profile and named release channels accept the UI flags', () async {
    // Dart evaluates the original library with compile-time defines. Stub only
    // the two Flutter mode constants so the host test can exercise all modes.
    final dir = await Directory.systemTemp.createTemp('slclash-ui-');
    addTearDown(() => dir.delete(recursive: true));
    await File.fromUri(dir.uri.resolve('foundation.dart')).writeAsString('''
const kProfileMode = bool.fromEnvironment('test.profile');
const kReleaseMode = bool.fromEnvironment('test.release');
''');
    final packages = File.fromUri(dir.uri.resolve('package_config.json'));
    await packages.writeAsString(
      jsonEncode({
        'configVersion': 2,
        'packages': [
          {
            'name': 'flutter',
            'rootUri': dir.uri.toString(),
            'packageUri': './',
          },
        ],
      }),
    );
    final entry = File.fromUri(dir.uri.resolve('probe.dart'));
    await entry.writeAsString('''
import '${File('lib/common/ui_renewal.dart').absolute.uri}';
void main() => print([uiRenewalEnabled, useR53, useR54]);
''');
    final config = jsonDecode(
      File('.dart_tool/package_config.json').readAsStringSync(),
    );
    final flutter = Directory.fromUri(
      Uri.parse(config['flutterRoot'] as String),
    );
    final dart = flutter.uri.resolve(
      'bin/cache/dart-sdk/bin/${Platform.isWindows ? 'dart.exe' : 'dart'}',
    );
    for (final (mode, env, enabled) in [
      ('profile', '', true),
      ('release', 'beta', true),
      ('release', 'stable', true),
      ('release', '', false),
      ('release', 'other', false),
      ('debug', 'beta', false),
      ('debug', 'stable', false),
    ]) {
      final result = await Process.run(dart.toFilePath(), [
        '--packages=${packages.path}',
        '-Dtest.$mode=true',
        if (env.isNotEmpty) '-DAPP_ENV=$env',
        for (final e in requiredDefines.entries) '-D${e.key}=${e.value}',
        entry.path,
      ]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect(
        result.stdout.toString().trim(),
        [enabled, enabled, enabled].toString(),
        reason: '$mode / $env',
      );
    }
  });

  for (final (workflow, channel) in [('beta', 'beta'), ('release', 'stable')]) {
    test('$channel uses the approved SDK and UI file on its own channel', () {
      final file = File('.github/workflows/slclash-android-$workflow.yml');
      final yaml = loadYaml(file.readAsStringSync()) as YamlMap;
      final steps = (yaml['jobs'] as YamlMap).values
          .expand((job) => job['steps'] as YamlList)
          .whereType<YamlMap>();
      final flutter = steps.singleWhere(
        (s) => s['uses'].toString().startsWith('subosito/flutter-action@'),
      );
      expect(flutter['with']['flutter-version'], '3.44.1');
      final build = steps
          .map((s) => s['run'])
          .whereType<String>()
          .singleWhere((script) => script.contains('flutter build apk'));
      final args = build
          .replaceAll(RegExp(r'\\\r?\n'), ' ')
          .split(RegExp(r'\s+'));
      expect(args, containsAll(['--release', 'android-arm64']));
      // Reject extra define files, channel overrides and diagnostic switches.
      expect(
        args
            .where((arg) => arg.startsWith('--dart-define'))
            .map(
              (arg) =>
                  arg.startsWith('--dart-define-from-file=') ||
                      arg.startsWith('--dart-define=APP_ENV=')
                  ? arg
                  : arg.split('=').take(2).join('='),
            ),
        unorderedEquals([
          '--dart-define=APP_ENV=$channel',
          '--dart-define-from-file=$path',
          '--dart-define=CORE_SHA256',
          '--dart-define=MIHOMO_VERSION',
          '--dart-define=MIHOMO_COMMIT',
          '--dart-define=MIHOMO_RELEASE_DATE',
          '--dart-define=CORE_BUILD_TIME',
        ]),
      );
    });
  }
}
