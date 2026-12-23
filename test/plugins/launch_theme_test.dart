import 'package:fl_clash/plugins/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'launch theme sync deduplicates builds and keeps resolved ARGB',
    () async {
      final plugin = App();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(plugin.methodChannel, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(plugin.methodChannel, null),
      );

      const light = Color(0xfff9f9f7);
      const dark = Color(0xff151515);
      await plugin.syncLaunchTheme(ThemeMode.dark, false, light, dark);
      await plugin.syncLaunchTheme(ThemeMode.dark, false, light, dark);
      expect(calls.single.method, 'syncLaunchTheme');
      expect(calls.single.arguments, {
        'mode': 'dark',
        'pureBlack': false,
        'light': 0xfff9f9f7,
        'dark': 0xff151515,
      });
      await plugin.syncLaunchTheme(ThemeMode.dark, true, light, Colors.black);
      expect(calls.last.arguments['dark'], 0xff000000);
      expect(calls.last.arguments['pureBlack'], true);
      await plugin.syncLaunchTheme(ThemeMode.system, true, light, Colors.black);
      expect(calls.last.arguments['mode'], 'system');
      expect(calls, hasLength(3));
    },
  );
}
