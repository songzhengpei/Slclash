import 'dart:async';

import 'package:fl_clash/common/function.dart';
import 'package:fl_clash/common/preferences.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/views/proxies/proxy_columns.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _setMockPrefs(Map<String, Object> values) async {
  SharedPreferences.setMockInitialValues(values);
  final instance = await SharedPreferences.getInstance();
  preferences.sharedPreferencesCompleter = Completer<SharedPreferences?>()
    ..complete(instance);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'proxyColumnsProvider persists 2-column choice across fresh containers',
    () async {
      await _setMockPrefs({});

      final first = ProviderContainer();
      addTearDown(first.dispose);
      expect(first.read(proxyColumnsProvider), 1);

      final saved = await first
          .read(proxyColumnsProvider.notifier)
          .setColumns(2);
      expect(saved, isTrue);
      expect(first.read(proxyColumnsProvider), 2);

      // Simulate cold restart / APK cover-install with a brand new container.
      final second = ProviderContainer();
      addTearDown(second.dispose);
      second.listen(proxyColumnsProvider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(second.read(proxyColumnsProvider), 2);

      await second.read(proxyColumnsProvider.notifier).setColumns(1);
      expect(second.read(proxyColumnsProvider), 1);
    },
  );

  test('proxyColumnsProvider normalizes invalid stored values to 1', () async {
    await _setMockPrefs({'proxies.columns.v1': 99});

    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(proxyColumnsProvider, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(container.read(proxyColumnsProvider), 1);
  });

  test('Debouncer.hasPending tracks active timers accurately', () {
    final local = Debouncer();
    var calls = 0;
    expect(local.hasPending(FunctionTag.savePreferences), isFalse);
    local.call(
      FunctionTag.savePreferences,
      () => calls++,
      duration: const Duration(seconds: 5),
    );
    expect(local.hasPending(FunctionTag.savePreferences), isTrue);
    local.cancel(FunctionTag.savePreferences);
    expect(local.hasPending(FunctionTag.savePreferences), isFalse);
    expect(calls, 0);
  });
}
