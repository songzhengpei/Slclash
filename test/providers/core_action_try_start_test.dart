import 'dart:async';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('$methodChannelPrefix/service');

  test(
    'tryStartCore does not interrupt an in-flight connectCore handshake',
    () async {
      await AppLocalizations.load(const Locale('en'));
      final initGate = Completer<String>();
      final calls = <String>[];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            return switch (call.method) {
              'init' => await initGate.future,
              'syncState' => '',
              'shutdown' => true,
              'stopEpoch' => 0,
              _ => null,
            };
          });
      addTearDown(() async {
        if (!initGate.isCompleted) {
          initGate.complete('');
        }
        await coreController.shutdown(false);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final container = ProviderContainer();
      addTearDown(container.dispose);
      globalState.container = container;
      container.listen(coreStatusProvider, (_, _) {});

      await coreController.shutdown(false);
      calls.clear();

      final action = container.read(coreActionProvider.notifier);
      final connecting = action.connectCore(minDelay: Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(coreStatusProvider), CoreStatus.connecting);
      expect(calls, ['init']);

      final interrupted = await action.tryStartCore();
      expect(interrupted, isFalse);
      expect(calls.contains('shutdown'), isFalse);

      initGate.complete('');
      expect(await connecting, isTrue);
      expect(container.read(coreStatusProvider), CoreStatus.connected);
      expect(calls, ['init', 'syncState']);
    },
  );
}
