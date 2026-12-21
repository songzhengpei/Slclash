import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/runtime_editor.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/runtime_schema.dart';
import 'package:fl_clash/views/config/runtime_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'audit_screenshots.dart';
import 'tools_settings_test.dart' show mountTools;

RuntimeInspection _sample({bool empty = false, bool live = false}) {
  final data = <String, dynamic>{
    'mode': 'rule',
    'ipv6': false,
    'mixed-port': 7892,
    'allow-lan': false,
    'log-level': 'info',
    'tcp-concurrent': true,
    'dns': {
      'enable': true,
      'ipv6': false,
      'enhanced-mode': 'fake-ip',
      'nameserver': ['system://'],
      'default-nameserver': ['1.1.1.1'],
      'fallback': <String>[],
      'vendor-dns': 'preserve-me',
    },
    'proxies': [
      {'type': 'direct', 'name': 'Office'},
    ],
    'proxy-groups': [
      {
        'name': 'Main',
        'type': 'select',
        'proxies': ['Office', 'DIRECT'],
      },
      {
        'name': 'Media',
        'type': 'select',
        'proxies': ['Main', 'DIRECT'],
      },
    ],
    'rules': ['MATCH,Main'],
    'future-option': true,
  };
  if (empty) data.clear();
  final doc = RuntimeDocument(
    RuntimeInput((source: data, normalized: data), {}, '1/sample'),
    data,
    data,
    {},
    false,
    false,
  );
  return RuntimeInspection(
    RuntimeDraft(
      doc,
      const Config(currentProfileId: 1, themeProps: ThemeProps()),
    ),
    profileName: 'Connect',
    status: live ? InspectionStatus.received : InspectionStatus.stopped,
    readback: live
        ? {
            'live': {'mixed-port': 8888},
          }
        : const {},
  );
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  if (finder.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(finder);
  }
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

final _scope = find.byKey(const ValueKey('settings-scope'));
Future<void> _switch(WidgetTester tester, bool all) async {
  if (_scope.evaluate().isEmpty) {
    tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position
        .jumpTo(0);
    await tester.pumpAndSettle();
  }
  await _tap(tester, _scope);
  final options = find.byType(CheckedPopupMenuItem<bool>);
  await _tap(tester, all ? options.last : options.first);
}

void main() {
  configureAuditFonts();
  test('every top-level key has exactly one settings category', () {
    expect(
      runtimeSectionKeys.values.expand((keys) => keys),
      unorderedEquals(runtimeSchema['']!.keys),
    );
  });
  for (final section in RuntimeSection.values) {
    for (final (width, dark, english) in [
      (320.0, true, false),
      (384.0, false, false),
      (320.0, false, true),
    ]) {
      testWidgets('settings ${section.name} at $width english=$english', (
        tester,
      ) async {
        final sample = _sample();
        await mountTools(
          tester,
          width: width,
          scale: width == 320 ? 1.3 : 1,
          dark: dark,
          blue: english,
          locale: english ? const Locale('en') : const Locale('zh', 'CN'),
          page: RuntimeView(section: section, preview: sample),
        );
        expect(_scope, findsOneWidget);
        expect(
          find.descendant(of: _scope, matching: find.textContaining('Connect')),
          findsOneWidget,
        );
        expect(find.text('未核对'), findsNothing);
        expect(find.text('内核规范化'), findsNothing);
        expect(find.text('运行差异'), findsNothing);
        await captureAudit(
          tester,
          '${section.name}-${english ? "en" : "zh"}-${width.toInt()}',
        );
        await _switch(tester, true);
        expect(sample.draft.global, isTrue);
        expect(
          find.descendant(of: _scope, matching: find.textContaining('Connect')),
          findsNothing,
        );
        await _switch(tester, false);
        expect(sample.draft.global, isFalse);
        expect(sample.draft.dirty, isFalse);
        expect(tester.takeException(), isNull);
      });
    }
  }
  testWidgets('global scope never presents this session as all profiles', (
    tester,
  ) async {
    final sample = _sample(live: true);
    await mountTools(
      tester,
      page: RuntimeView(section: RuntimeSection.ports, preview: sample),
    );
    expect(find.textContaining('8888'), findsWidgets);
    await _switch(tester, true);
    expect(find.textContaining('8888'), findsNothing);
    await _tap(tester, find.byTooltip('更多设置'));
    expect(find.text('连接信息'), findsNothing);
    expect(find.text('与当前运行对比'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _switch(tester, false);
    expect(find.textContaining('8888'), findsWidgets);
  });
  testWidgets('direct DNS and group children return to their own category', (
    tester,
  ) async {
    for (final (section, key) in [
      (RuntimeSection.dns, '["dns","nameserver"]'),
      (RuntimeSection.groups, '["proxy-groups","0"]'),
    ]) {
      final sample = _sample();
      await mountTools(
        tester,
        page: RuntimeView(section: section, preview: sample),
      );
      await _tap(tester, find.byKey(ValueKey('runtime-field-$key')));
      expect(_scope, findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_scope, findsOneWidget);
      expect(sample.draft.dirty, isFalse);
      await tester.pumpWidget(const SizedBox());
    }
  });
  testWidgets(
    'cancel scope change keeps the original DNS draft and extensions',
    (tester) async {
      final sample = _sample();
      await mountTools(
        tester,
        page: RuntimeView(section: RuntimeSection.dns, preview: sample),
      );
      await _tap(
        tester,
        find.byKey(const ValueKey('runtime-field-["dns","enable"]')),
      );
      await _tap(tester, find.byType(Switch));
      await _tap(tester, find.byKey(const ValueKey('runtime-field-confirm')));
      expect(sample.draft.dirty, isTrue);
      await _switch(tester, true);
      await _tap(tester, find.text('取消'));
      expect(sample.draft.global, isFalse);
      expect(sample.draft.values['dns']['enable'], false);
      expect(sample.draft.values['dns']['vendor-dns'], 'preserve-me');
      expect(sample.draft.document.input.parts!.source['dns']['enable'], true);
    },
  );
}
