import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

const _flutterVersion = '3.44.1';

List<YamlMap> _checkedSteps(File file) {
  final yaml = loadYaml(file.readAsStringSync()) as YamlMap;
  final steps = (yaml['jobs'] as YamlMap).values
      .expand((job) => job['steps'] as YamlList)
      .whereType<YamlMap>()
      .toList();
  final flutter = steps.singleWhere(
    (s) => s['uses'].toString().startsWith('subosito/flutter-action@'),
  );
  expect(flutter['with']['flutter-version'], _flutterVersion);
  return steps;
}

void main() {
  for (final workflow in ['mihomo-core-update', 'mihomo-compatibility']) {
    test('$workflow uses the same Flutter SDK as Android builds', () {
      final file = File('.github/workflows/$workflow.yml');
      _checkedSteps(file);
    });
  }

  for (final (workflow, channel) in [('beta', 'beta'), ('release', 'stable')]) {
    test('$channel uses the approved SDK and build parameters on its own channel', () {
      final file = File('.github/workflows/slclash-android-$workflow.yml');
      final steps = _checkedSteps(file);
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
