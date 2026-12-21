import 'dart:async';

import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/basic_preview.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/runtime_editor.dart';
import 'package:fl_clash/providers/smart_auto_stop.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'retire old readings on expiry, background, owner change and late replies',
    (tester) async {
      final cfg = Config(currentProfileId: 9, themeProps: const ThemeProps());
      RuntimeDocument doc(String scope, String version) => RuntimeDocument(
        RuntimeInput(null, const {}, scope, version: version),
        {},
        {'mixed-port': 8190},
        {},
        false,
        false,
      );
      final selected = doc('9/source', '2');
      SettingsRuntimeRecord record(RuntimeDocument d) => SettingsRuntimeRecord(
        cfg,
        'mixed-port: 8190',
        configRevision: 'revision',
        profileOwner: 'source',
        document: d,
      );
      final replies = <Completer<InspectionResult>>[];
      final c = ProviderContainer(
        overrides: [
          ...buildConfigOverrides(cfg),
          basicPreviewProvider.overrideWith((_) async => selected),
          isStartProvider.overrideWithValue(true),
          suspendProvider.overrideWithValue(false),
          basicReadbackProvider.overrideWithValue((_) {
            final request = Completer<InspectionResult>();
            replies.add(request);
            return request.future;
          }),
        ],
      );
      addTearDown(() {
        c.dispose();
        settingsRuntimeRecord.value = null;
      });
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final provider = c.listen(basicEvidenceProvider, (_, _) {});
      BasicEvidence? sample() => provider.read().asData?.value;
      Future<void> finish(int i, int port) async {
        // Force the invalidated (non-widget) subscription to rebuild before
        // the async preview and readback start.
        expect(sample(), isNull);
        await tester.pump();
        expect(replies.length, greaterThan(i));
        replies[i].complete((
          InspectionStatus.received,
          {
            'live': {'mixed-port': port},
          },
        ));
        await tester.pump();
      }

      await tester.pump();
      expect(replies, isEmpty);
      settingsRuntimeRecord.value = record(doc('9/source', '1'));
      await tester.pump();
      await finish(0, 8190);
      expect(sample()?.previous, isTrue);
      await tester.pump(const Duration(seconds: 31));
      await tester.pump();
      expect(sample(), isNull);
      await tester.pump();
      expect(replies, hasLength(2));
      settingsRuntimeRecord.value = record(selected);
      await tester.pump();
      await finish(2, 8190);
      replies[1].complete((
        InspectionStatus.received,
        {
          'live': {'mixed-port': 7777},
        },
      ));
      await tester.pump();
      expect(sample()?.previous, isFalse);
      expect(sample()?.data['live']['mixed-port'], 8190);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
        expect(sample(), isNull);
        await tester.pump(const Duration(seconds: 31));
        expect(sample(), isNull);
        expect(replies, hasLength(3));
      }
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await finish(3, 8190);
      expect(sample()?.previous, isFalse);
      // Native pause can precede clearing runTimeProvider. The receipt must
      // disappear on that first signal and stay retired until another read.
      c.read(isSmartStoppedProvider.notifier).set(true);
      expect(sample(), isNull);
      await tester.pump(const Duration(seconds: 31));
      expect(replies, hasLength(4));
      c.read(isSmartStoppedProvider.notifier).set(false);
      await finish(4, 8190);
      expect(sample()?.previous, isFalse);
      // Background while a refresh is in flight. Its reply cannot revive
      // the port, nor may it arm another refresh while the page is hidden.
      await tester.pump(const Duration(seconds: 31));
      expect(sample(), isNull);
      await tester.pump();
      expect(replies, hasLength(6));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      replies[5].complete((
        InspectionStatus.received,
        {
          'live': {'mixed-port': 7777},
        },
      ));
      await tester.pump(const Duration(seconds: 31));
      expect(sample(), isNull);
      expect(replies, hasLength(6));
      settingsRuntimeRecord.value = record(doc('9/other', '2'));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(Duration.zero);
      expect(sample(), isNull);
      expect(replies, hasLength(6));
      provider.close();
      await tester.pump(Duration.zero);
    },
  );
}
