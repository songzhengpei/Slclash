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
  testWidgets('showExtend requests streams live events and releases on pop', (
    tester,
  ) async {
    addTearDown(CoreEventTypeLease.resetForTest);
    final container = ProviderContainer(
      overrides: [
        isMobileViewProvider.overrideWithValue(true),
        currentPageLabelProvider.overrideWithValue(PageLabel.tools),
        appForegroundProvider.overrideWithValue(true),
        currentProfileIdProvider.overrideWithValue(null),
        coreStatusProvider.overrideWithValue(CoreStatus.connected),
        isStartProvider.overrideWithValue(false),
        suspendProvider.overrideWithValue(false),
      ],
    );
    globalState.container = container;
    addTearDown(container.dispose);
    container.read(requestsProvider.notifier).value = FixedList<TrackerInfo>(
      500,
    );
    final text = buildSlclashTextTheme();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: CoreManager(
          child: MaterialApp(
            navigatorKey: globalState.navigatorKey,
            supportedLocales: AppLocalizations.delegate.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            theme: ThemeData(
              textTheme: text,
              extensions: [
                SurgeTheme.light(),
                SurgeTypography.fromTextTheme(text),
              ],
            ),
            home: const Scaffold(body: Text('Tools')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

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
