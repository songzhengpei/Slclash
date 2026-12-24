import 'dart:async';

import 'package:fl_clash/common/fixed.dart';
import 'package:fl_clash/core/event.dart';
import 'package:fl_clash/core/event_lease.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/manager/core_manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/connection/requests.dart';
import 'package:fl_clash/widgets/sheet.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<ProviderContainer> mount(
    WidgetTester tester, {
    Future<List<TrackerInfo>> Function()? snapshot,
  }) async {
    addTearDown(CoreEventTypeLease.resetForTest);
    final container = ProviderContainer(
      overrides: [
        isMobileViewProvider.overrideWithValue(true),
        currentPageLabelProvider.overrideWithValue(PageLabel.tools),
        if (snapshot != null)
          requestSnapshotProvider.overrideWithValue(snapshot),
        currentProfileIdProvider.overrideWithValue(null),
        coreStatusProvider.overrideWithValue(CoreStatus.connected),
        isStartProvider.overrideWithValue(snapshot != null),
        suspendProvider.overrideWithValue(false),
      ],
    );
    globalState.container = container;
    addTearDown(container.dispose);
    container.read(requestsProvider.notifier).value = FixedList<TrackerInfo>(
      500,
    );
    final text = buildSlclashTextTheme();
    final app = MaterialApp(
      navigatorKey: globalState.navigatorKey,
      supportedLocales: AppLocalizations.delegate.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      theme: ThemeData(
        textTheme: text,
        extensions: [SurgeTheme.light(), SurgeTypography.fromTextTheme(text)],
      ),
      home: const Scaffold(body: Text('Tools')),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        // Keep the singleton event stream in the test zone that emits events.
        child: snapshot == null ? CoreManager(child: app) : app,
      ),
    );
    await tester.pumpAndSettle();

    return container;
  }

  TrackerInfo item(String id, String host, int second) => TrackerInfo(
    id: id,
    start: DateTime.utc(2026, 12, 24, 2, 0, second),
    metadata: Metadata(network: 'tcp', host: host, destinationPort: '443'),
    chains: const ['Edge 01'],
    rule: 'RuleSet',
    rulePayload: 'test',
  );

  testWidgets(
    'idle requests receive snapshots, retain history and deduplicate events',
    (tester) async {
      final first = item('one', 'first.example', 1);
      final second = item('two', 'github.com', 2);
      final third = item('three', 'other.example', 3);
      var live = [first];
      var calls = 0;
      final container = await mount(
        tester,
        snapshot: () async {
          calls++;
          return live;
        },
      );
      showExtend<void>(
        tester.element(find.text('Tools')),
        builder: (_) => const RequestsView(),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('first.example'), findsWidgets);
      live = [third, first, second];
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();
      expect(find.textContaining('github.com'), findsWidgets);
      live = [];
      container.read(requestsProvider.notifier).addRequest(second);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(container.read(requestsProvider).list.map((e) => e.id), [
        'one',
        'two',
        'three',
      ]);
      expect(find.textContaining('github.com'), findsWidgets);
      Navigator.of(tester.element(find.byType(RequestsView))).pop();
      await tester.pumpAndSettle();
      final afterPop = calls;
      await tester.pump(const Duration(seconds: 2));
      expect(calls, afterPop);
    },
  );

  testWidgets(
    'sampling never overlaps and drops stale replies on background and pop',
    (tester) async {
      final pending = <Completer<List<TrackerInfo>>>[];
      final container = await mount(
        tester,
        snapshot: () {
          final call = Completer<List<TrackerInfo>>();
          pending.add(call);
          return call.future;
        },
      );
      showExtend<void>(
        tester.element(find.text('Tools')),
        builder: (_) => const RequestsView(),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect(pending, hasLength(1));
      container.read(appForegroundProvider.notifier).set(false);
      pending.first.complete([item('stale', 'old.example', 1)]);
      await tester.pump(const Duration(seconds: 2));
      expect(pending, hasLength(1));
      expect(container.read(requestsProvider).list, isEmpty);
      container.read(appForegroundProvider.notifier).set(true);
      await tester.pump(const Duration(milliseconds: 500));
      expect(pending, hasLength(2));
      Navigator.of(tester.element(find.byType(RequestsView))).pop();
      await tester.pumpAndSettle();
      pending.last.complete([item('gone', 'late.example', 2)]);
      await tester.pump();
      expect(container.read(requestsProvider).list, isEmpty);
    },
  );

  testWidgets('showExtend requests streams live events and releases on pop', (
    tester,
  ) async {
    final container = await mount(tester);
    Future<void> emitRequest(String id, String host) async {
      coreEventManager.sendEvent(
        CoreEvent(
          type: CoreEventType.request,
          data: {
            'id': id,
            'upload': 128,
            'download': 2048,
            'start': '2026-12-24T02:00:00Z',
            'metadata': {
              'uid': 0,
              'network': 'tcp',
              'sourceIP': '198.18.0.1',
              'sourcePort': '51234',
              'destinationIP': '20.205.243.166',
              'destinationPort': '443',
              'host': host,
              'process': 'com.android.chrome',
              'remoteDestination': host,
            },
            'chains': ['Edge 01', 'DIRECT'],
            'rule': 'RuleSet',
            'rulePayload': 'github',
          },
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
    }

    expect(CoreEventTypeLease.hasOwner(CoreEventType.request), isFalse);
    await emitRequest('req-before', 'before.example.com');
    expect(container.read(requestsProvider).list, isEmpty);

    showExtend<void>(
      tester.element(find.text('Tools')),
      builder: (_) => const RequestsView(),
    );
    await tester.pumpAndSettle();
    expect(container.read(currentPageLabelProvider), PageLabel.tools);
    expect(find.byType(RequestsView), findsOneWidget);
    expect(CoreEventTypeLease.hasOwner(CoreEventType.request), isTrue);

    await emitRequest('req-live', 'github.com');
    expect(find.textContaining('github.com'), findsWidgets);
    expect(container.read(requestsProvider).list.map((e) => e.id), [
      'req-live',
    ]);

    Navigator.of(tester.element(find.byType(RequestsView))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(RequestsView), findsNothing);
    expect(CoreEventTypeLease.hasOwner(CoreEventType.request), isFalse);

    await emitRequest('req-after', 'after.example.com');
    expect(container.read(requestsProvider).list.map((e) => e.id), [
      'req-live',
    ]);
  });
}
