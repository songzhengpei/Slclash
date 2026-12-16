import 'dart:convert';

import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/config/network_trigger_preview.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late ProviderContainer container;
  late List<String> requests;
  setUp(() {
    container = ProviderContainer();
    requests = [];
    addTearDown(container.dispose);
  });

  void select(List<String> names) {
    container.read(vpnSettingProvider.notifier).value = VpnProps(
      smartAutoStop: true,
      smartAutoStopApplications: names,
    );
  }

  Future<void> mount(
    WidgetTester tester, {
    bool zh = false,
    double width = 120,
  }) async {
    final text = buildSlclashTextTheme();
    final icon = MemoryImage(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      ),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          supportedLocales: const [Locale('en'), Locale('zh')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          locale: zh ? const Locale('zh') : const Locale('en'),
          theme: ThemeData(
            textTheme: text,
            extensions: [
              SurgeTheme.light(),
              SurgeTypography.fromTextTheme(text),
            ],
          ),
          home: Scaffold(
            body: SizedBox(
              width: width,
              child: NetworkTriggerPreview(
                iconLoader: (name) async {
                  requests.add(name);
                  if (name == 'missing') return null;
                  if (name == 'error') throw StateError('Unavailable');
                  return icon;
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('empty selection is localised and does not load icons', (
    tester,
  ) async {
    select([]);
    await mount(tester);
    expect(find.text('Not set'), findsOneWidget);
    await mount(tester, zh: true);
    expect(find.text('未设置'), findsOneWidget);
    expect(requests, isEmpty);
  });

  testWidgets('only three icons load and keys preserve lookups on reorder', (
    tester,
  ) async {
    select(['a', 'b', 'c', 'd']);
    await mount(tester);
    expect(requests, ['a', 'b', 'c']);
    expect(find.byType(Image), findsNWidgets(3));
    expect(find.byIcon(SurgeIcons.more), findsOneWidget);
    expect(find.byType(Text), findsNothing);
    final a = find.byKey(const ValueKey('a'));
    final b = find.byKey(const ValueKey('b'));
    expect(tester.getSize(a), const Size.square(22));
    expect(tester.getTopLeft(b).dx - tester.getTopRight(a).dx, 5);
    select(['b', 'a', 'c']);
    await tester.pumpAndSettle();
    expect(requests, ['a', 'b', 'c']);
    expect(tester.getTopLeft(b).dx, lessThan(tester.getTopLeft(a).dx));
    expect(find.byIcon(SurgeIcons.more), findsNothing);
    select(['b', 'd']);
    await tester.pumpAndSettle();
    expect(requests, ['a', 'b', 'c', 'd']);
  });

  testWidgets('narrow preview uses cached labels and safe fallbacks', (
    tester,
  ) async {
    select(['missing', 'error', 'c', 'd']);
    await mount(tester, width: 54);
    container.read(packagesProvider.notifier).value = const [
      Package(
        packageName: 'missing',
        label: 'Calendar',
        system: false,
        internet: false,
        lastUpdateTime: 0,
      ),
    ];
    await tester.pumpAndSettle();
    expect(requests, ['missing', 'error', 'c']);
    expect(find.byIcon(SurgeIcons.apps), findsNWidgets(2));
    expect(
      find.bySemanticsLabel('Calendar, error, c, and more apps'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
