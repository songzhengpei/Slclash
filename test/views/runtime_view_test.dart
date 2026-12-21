import '../mihomo/runtime_document_test.dart' show materialize;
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
  testWidgets(
    'unset and explicit null are distinct, no implicit false on first edit',
    (tester) async {
      final doc = await tester.runAsync(
        () => materialize({
          'dns': {'enable': true, 'use-hosts': null},
        }, {}),
      );
      final draft = RuntimeDraft(
        doc!,
        const Config(currentProfileId: 42, themeProps: ThemeProps()),
      );
      await tools.mountTools(
        tester,
        page: RuntimeView(preview: RuntimeInspection(draft)),
      );
      await tester.enterText(find.byType(TextField), 'dns.use-hosts');
      await tester.pumpAndSettle();
      expect(find.text('null'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'dns.prefer-h3');
      await tester.pumpAndSettle();
      expect(find.text('未设置'), findsOneWidget);
      await tester.tap(find.text('未设置'));
      await tester.pumpAndSettle();
      expect(find.text('请选择开或关'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(draft.dirty, isFalse);
    },
  );

  for (final (response, status, header)
      in <(Map<String, dynamic>, InspectionStatus, String)>[
        (
          {
            'parsed': {
              'dns': {'ipv6': false},
            },
          },
          InspectionStatus.received,
          '内核解析快照',
        ),
        (
          {
            'android': {'ipv6': true},
          },
          InspectionStatus.received,
          'Android 服务参数',
        ),
        (
          {
            'live': {'mode': 'rule'},
          },
          InspectionStatus.received,
          '部分字段已回读',
        ),
        (
          {
            'live': {'ipv6': false},
          },
          InspectionStatus.stale,
          '快照已过期',
        ),
        ({}, InspectionStatus.failed, '回读失败 · 仅预览'),
        ({}, InspectionStatus.stopped, '未运行 · 配置预览'),
      ]) {
    testWidgets('partial evidence $header never fabricates missing IPv6', (
      tester,
    ) async {
      final draft = exampleRuntime().draft;
      await tools.mountTools(
        tester,
        page: RuntimeView(
          preview: RuntimeInspection(draft, status: status, readback: response),
        ),
      );
      expect(find.text(header), findsNothing);
      expect(find.byKey(const ValueKey('settings-scope')), findsOneWidget);
      if (status == InspectionStatus.stopped) {
        expect(find.text('下次启动时使用'), findsOneWidget);
      }
      if (status == InspectionStatus.failed) {
        expect(find.text('暂时无法确认正在使用的设置'), findsOneWidget);
      }
      if (status == InspectionStatus.stale) {
        expect(find.textContaining('连接已变化'), findsOneWidget);
      }
      if (status == InspectionStatus.received) {
        await tester.tap(find.byTooltip('更多设置'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('连接信息'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            response.containsKey('parsed')
                ? '仅能读取配置'
                : response.containsKey('android')
                ? '仅有手机 VPN'
                : '可查看部分正在使用',
          ),
          findsOneWidget,
        );
      }
      expect(find.textContaining('IPv6 关'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'DNS subpage and search agree when parsed and saved values differ',
    (tester) async {
      final doc = await tester.runAsync(
        () => materialize({
          'ipv6': true,
          'dns': {'enable': true, 'ipv6': true},
        }, {}),
      );
      final draft = RuntimeDraft(
        doc!,
        const Config(currentProfileId: 42, themeProps: ThemeProps()),
      );
      await tools.mountTools(
        tester,
        page: RuntimeView(
          preview: RuntimeInspection(
            draft,
            readback: {
              'parsed': {
                'dns': {'ipv6': false},
              },
            },
          ),
        ),
      );
      await tester.tap(find.text('DNS'));
      await tester.pumpAndSettle();
      final field = find.byKey(const ValueKey('runtime-field-["dns","ipv6"]'));
      await tester.scrollUntilVisible(
        field,
        220,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: field, matching: find.text('开启')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: field, matching: find.textContaining('读取为 关闭')),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'dns.ipv6');
      await tester.pumpAndSettle();
      expect(find.text('开启'), findsOneWidget);
      expect(find.textContaining('读取为 关闭'), findsOneWidget);
    },
  );

  for (final width in [320.0, 384.0]) {
    testWidgets('DNS intent survives core constraint at $width', (
      tester,
    ) async {
      final doc = await tester.runAsync(
        () => materialize({
          'ipv6': false,
          'dns': {
            'enable': true,
            'ipv6': true,
            'nameserver': ['system://'],
          },
        }, {}),
      );
      final draft = RuntimeDraft(
        doc!,
        const Config(currentProfileId: 42, themeProps: ThemeProps()),
      );
      expect(doc.submitted['dns']['ipv6'], false);
      expect(draft.values['dns']['ipv6'], true);
      await tools.mountTools(
        tester,
        width: width,
        dark: width == 320,
        scale: width == 320 ? 1.3 : 1,
        page: RuntimeView(preview: RuntimeInspection(draft)),
      );
      await tester.enterText(find.byType(TextField), 'dns.ipv6');
      await tester.pumpAndSettle();
      expect(find.text('开启'), findsOneWidget);
      expect(find.textContaining('需先开启 IPv6'), findsOneWidget);
      await tester.tap(find.text('DNS IPv6'));
      await tester.pumpAndSettle();
      expect(find.byType(Switch), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      await tester.tap(find.byKey(const ValueKey('runtime-field-details')));
      await tester.pumpAndSettle();
      expect(find.textContaining('受内核 IPv6 限制'), findsWidgets);
      await tester.tap(find.text('取消').last);
      await tester.pumpAndSettle();
      expect(draft.dirty, false);
      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      await tester.tap(find.text('IPv6').first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(Switch));
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(draft.resolved['dns']['ipv6'], true);
      expect(doc.submitted['dns']['ipv6'], false);
      await tester.enterText(find.byType(TextField), 'dns.ipv6');
      await tester.pumpAndSettle();
      expect(find.textContaining('需先开启 IPv6'), findsNothing);
      expect(find.text('开启'), findsOneWidget);
      await tester.tap(find.text('查看修改'));
      await tester.pumpAndSettle();
      expect(find.textContaining('DNS IPv6'), findsWidgets);
      expect(find.textContaining('关闭 → 开启'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(draft.dirty, true);
      expect(draft.pending.keys.single, '["ipv6"]');
      expect(tester.takeException(), isNull);
    });
  }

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
      expect(find.text('部分字段已回读'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('settings-scope')));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CheckedPopupMenuItem<bool>).last);
      await tester.pumpAndSettle();
      expect(example.draft.global, isTrue);
      await tester.tap(find.byKey(const ValueKey('settings-scope')));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CheckedPopupMenuItem<bool>).first);
      await tester.pumpAndSettle();
      expect(example.draft.global, isFalse);
      await tester.enterText(find.byType(TextField), 'secret');
      await tester.pumpAndSettle();
      expect(find.text('private-value'), findsNothing);
      expect(find.text('••••••'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'prefer-h3');
      await tester.pumpAndSettle();
      await tester.tap(find.text('优先使用 HTTP/3'));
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
