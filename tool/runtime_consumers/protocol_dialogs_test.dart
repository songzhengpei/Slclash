// Run explicitly with tool/runtime_consumers/test_host.sh. This slow audit
// opens the actual Android app's Flutter editors without a live subscription.
import 'dart:convert';

import 'package:fl_clash/services/mihomo_config/runtime_schema.dart';
import 'package:fl_clash/views/config/runtime_field_spec.dart';
import 'package:fl_clash/views/config/runtime_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test/views/audit_screenshots.dart';
import '../../test/views/tools_settings_test.dart' show mountTools;

typedef _Row = Map<String, dynamic>;

// Build independent scenarios. Do not limit the expected set to the controls
// that the current implementation claims it can display.
Iterable<_Row> _scenarios(String section, String type) sync* {
  if (section.endsWith('-providers')) {
    yield {
      'type': type,
      if (section == 'rule-providers') 'behavior': 'classical',
    };
    return;
  }
  final seed = <String, dynamic>{'name': 'sample', 'type': type};
  yield seed;
  if (type == 'hysteria2') {
    yield {
      ...seed,
      'obfs': 'gecko',
      if (section == 'proxies') 'ports': '443-445',
    };
  }
  if (section != 'proxies') return;
  if (const ['http', 'socks5', 'gost-relay'].contains(type)) {
    yield {...seed, 'tls': true};
  }
  if (type == 'ssh') yield {...seed, 'private-key': 'fixture'};
  if (type == 'trusttunnel') yield {...seed, 'quic': true};
  if (type == 'snell') yield {...seed, 'version': 6};
  if (type == 'ss') yield {...seed, 'udp-over-tcp': true, 'plugin': 'obfs'};
  if (type == 'tuic') {
    yield {
      ...seed,
      'token': 'fixture',
      'congestion-controller': 'bbr',
      'udp-over-stream': true,
    };
  }
  for (final network
      in const {
            'vmess': ['http', 'h2', 'grpc', 'ws', 'mekya', 'mkcp'],
            'vless': ['http', 'h2', 'grpc', 'ws', 'xhttp'],
            'trojan': ['grpc', 'ws'],
          }[type] ??
          const <String>[]) {
    yield {...seed, 'network': network};
  }
}

Future<Set<String>> _visit(
  WidgetTester tester,
  RuntimeProtocolDraft model,
  Set<String> wanted, {
  required bool dark,
  required bool english,
}) async {
  final before = jsonEncode(model.root);
  await mountTools(
    tester,
    width: 320,
    scale: 1.3,
    dark: dark,
    blue: english,
    locale: english ? const Locale('en') : const Locale('zh', 'CN'),
    page: RuntimeProtocolEditor(model: model),
  );
  final editor = find.byType(RuntimeProtocolEditor);
  final route = ModalRoute.of(tester.element(editor))!;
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
  final visited = <String>{};
  for (var page = 0; page < 100; page++) {
    final visible = tester
        .widgetList<InkWell>(find.byType(InkWell))
        .map((w) => w.key)
        .whereType<ValueKey<String>>()
        .toList();
    for (final key in visible) {
      const prefix = 'protocol-field-';
      if (!key.value.startsWith(prefix)) continue;
      final field = key.value.substring(prefix.length);
      if (!wanted.contains(field) || visited.contains(field)) continue;
      final target = find.byKey(key);
      if (target.hitTestable().evaluate().isEmpty) continue;
      final reason = '${model.path.first}/${model.row['type']}/$field';
      expect(tester.widget<InkWell>(target).onTap, isNotNull, reason: reason);
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(route.isCurrent, isFalse, reason: reason);
      await route.navigator!.maybePop();
      await tester.pumpAndSettle();
      expect(route.isCurrent, isTrue, reason: reason);
      expect(jsonEncode(model.root), before, reason: reason);
      expect(tester.takeException(), isNull, reason: reason);
      visited.add(field);
    }
    if (scroll.extentAfter <= 0 || visited.length == wanted.length) break;
    scroll.jumpTo(
      (scroll.pixels + scroll.viewportDimension * .65).clamp(
        0,
        scroll.maxScrollExtent,
      ),
    );
    await tester.pumpAndSettle();
  }
  await tester.pumpWidget(const SizedBox());
  return visited;
}

void main() {
  configureAuditFonts();
  var index = 0;
  for (final section in [
    'proxies',
    'listeners',
    'proxy-groups',
    'proxy-providers',
    'rule-providers',
  ]) {
    final provider = section.endsWith('-providers');
    final key = '$section/*';
    final branches = provider
        ? {
            for (final type in ['file', 'http', 'inline'])
              type: runtimeSchema[key]!,
          }
        : runtimeProtocolFields[key]!;
    for (final branch in branches.entries) {
      final type = branch.key;
      final theme = index++;
      testWidgets(
        'open and cancel $section / $type',
        (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = 1.3;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final remaining = branch.value.keys.toSet();
          if (provider) {
            if (type != 'file') remaining.remove('path');
            if (type != 'http') {
              remaining.removeAll(['header', 'url', 'proxy', 'size-limit']);
            }
            if (type == 'inline') {
              remaining.removeAll(['interval', 'path-in-bundle']);
            }
          }
          final total = remaining.length;
          for (final row in _scenarios(section, type)) {
            final model = RuntimeProtocolDraft(
              {
                section: provider ? {'sample': row} : [row],
              },
              [section, provider ? 'sample' : '0'],
            );
            final wanted = remaining.where(model.available).toSet();
            if (wanted.isEmpty) continue;
            final reached = await _visit(
              tester,
              model,
              wanted,
              dark: theme.isOdd,
              english: theme % 4 > 1,
            );
            expect(wanted.difference(reached), isEmpty, reason: row.toString());
            remaining.removeAll(reached);
          }
          expect(remaining, isEmpty);
          debugPrint('dialogs checked $section $type $total');
        },
        timeout: const Timeout(Duration(minutes: 3)),
      );
    }
  }
}
