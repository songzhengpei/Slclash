import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/runtime_editor.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/runtime_schema.dart';
import 'package:fl_clash/views/config/runtime_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'tools_settings_test.dart' as tools;

RuntimeInspection exampleRuntime() {
  final base = <String, dynamic>{
    'mode': 'rule',
    'mixed-port': 7892,
    'port': 7890,
    'socks-port': 7891,
    'ipv6': false,
    'allow-lan': false,
    'external-controller': '',
    'log-level': 'error',
    'tun': {'enable': false},
    'secret': 'private-value',
    'dns': {
      'enable': true,
      'nameserver': ['system://'],
      'prefer-h3': false,
    },
    'proxies': [
      {'name': 'Example', 'type': 'direct'},
    ],
    'rules': ['MATCH,DIRECT'],
  };
  final input = RuntimeInput(
    (source: {'mode': 'rule', 'dns': base['dns']}, normalized: base),
    {},
    '1/owner',
  );
  final doc = RuntimeDocument(input, base, base, {}, true, true);
  return RuntimeInspection(
    RuntimeDraft(
      doc,
      const Config(currentProfileId: 1, themeProps: ThemeProps()),
    ),
    readback: {
      'live': {'mode': 'rule', 'ipv6': false, 'mixed-port': 7892},
      'parsed': {
        'dns': {'enable': true},
      },
      'android': {'enable': true},
    },
  );
}

void main() {
  test('all roots plus nested and dynamic fields are discoverable', () {
    expect(runtimeSchema['']!.length, greaterThanOrEqualTo(65));
    expect(runtimeSchema['']!['rules'], 'list');
    expect(runtimeSchema['dns']!['ipv6'], 'bool');
    expect(runtimeSchema['proxies/*']!['server'], 'string');
    expect(runtimeSchema['proxy-providers/*/health-check']!['enable'], 'bool');
    expect(runtimeSchema['listeners/*']!['port'], isNotNull);
  });
  for (final width in [320.0, 384.0]) {
    testWidgets('scopes, nested edits and secret masking at $width', (
      tester,
    ) async {
      final example = exampleRuntime();
      await tools.mountTools(
        tester,
        width: width,
        dark: width == 320,
        scale: width == 320 ? 1.3 : 1,
        page: RuntimeView(preview: example),
      );
      expect(find.text('内核已回读'), findsOneWidget);
      await tester.tap(find.text('全局'));
      await tester.pumpAndSettle();
      expect(example.draft.global, isTrue);
      await tester.tap(find.text('当前订阅'));
      await tester.pumpAndSettle();
      expect(example.draft.global, isFalse);
      await tester.enterText(find.byType(TextField), 'secret');
      await tester.pumpAndSettle();
      expect(find.text('private-value'), findsNothing);
      expect(find.text('••••••'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'prefer-h3');
      await tester.pumpAndSettle();
      await tester.tap(find.text('prefer-h3').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(Switch));
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(example.draft.resolved['dns']['prefer-h3'], true);
      expect(example.draft.pending.keys.single, '["dns","prefer-h3"]');
      expect(find.text('查看修改'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
