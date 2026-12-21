import 'package:fl_clash/services/mihomo_config/runtime_decoder_seeds.dart';
import 'package:fl_clash/services/mihomo_config/runtime_schema.dart';
import 'package:fl_clash/views/config/runtime_field_spec.dart';
import 'package:fl_clash/views/config/runtime_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'audit_screenshots.dart';
import 'tools_settings_test.dart' show mountTools;

void main() {
  configureAuditFonts();
  for (final section in ['listeners', 'proxies', 'proxy-groups']) {
    final branches = runtimeProtocolFields['$section/*']!;
    for (final entry in branches.entries) {
      testWidgets('scroll through $section / ${entry.key} controls', (
        tester,
      ) async {
        final data = <String, dynamic>{
          'name': 'example',
          'type': entry.key,
          if (section == 'listeners' && entry.key == 'tuic') ...{
            'certificate': 'fixture-cert',
            'private-key': 'fixture-key',
          },
        };
        final row = {...data};
        final model = RuntimeProtocolDraft(
          {
            section: [row],
          },
          [section, '0'],
        );
        final controls = entry.value.keys.where(model.available).toSet();
        final seeds = runtimeDecoderSeeds.keys
            .where((k) => k.startsWith('$section/${entry.key}/'))
            .map((k) => k.split('/').last)
            .toSet();
        await mountTools(
          tester,
          width: 320,
          scale: 1.3,
          dark: section == 'listeners',
          page: RuntimeProtocolEditor(model: model),
        );
        final scroll = tester
            .state<ScrollableState>(
              find
                  .descendant(
                    of: find.byType(ListView),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            )
            .position;
        final reachable = <String>{};
        final notes = <String>{};
        for (var page = 0; page < 100; page++) {
          for (final w in tester.widgetList<InkWell>(find.byType(InkWell))) {
            final key = w.key;
            if (key is! ValueKey<String> ||
                !key.value.startsWith('protocol-field-')) {
              continue;
            }
            final field = key.value.substring('protocol-field-'.length);
            if (reachable.contains(field)) continue;
            final finder = find.byKey(key);
            if (finder.hitTestable().evaluate().isEmpty) continue;
            if (!model.managed([section, '0', field])) {
              expect(w.onTap, isNotNull, reason: field);
            }
            reachable.add(field);
            if (seeds.contains(field)) {
              final note = find.descendant(
                of: finder,
                matching: find.textContaining('内核解码初值'),
              );
              expect(note, findsOneWidget, reason: field);
              notes.add(field);
              if (entry.key == 'tuic' && field == 'max-udp-relay-packet-size') {
                await captureAudit(tester, 'decoder-tuic');
              }
            }
          }
          if (scroll.extentAfter <= 0) break;
          scroll.jumpTo(
            (scroll.pixels + scroll.viewportDimension * 0.7).clamp(
              0.0,
              scroll.maxScrollExtent,
            ),
          );
          await tester.pumpAndSettle();
        }
        expect(controls.difference(reachable), isEmpty);
        expect(notes, unorderedEquals(seeds));
        expect(row, data);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
