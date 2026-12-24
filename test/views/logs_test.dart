import 'package:fl_clash/common/fixed.dart';
import 'package:fl_clash/core/event.dart';
import 'package:fl_clash/core/event_lease.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/manager/core_manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/agent/mcp_log_buffer.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/activity.dart';
import 'package:fl_clash/views/logs.dart';
import 'package:fl_clash/widgets/scaffold.dart';
import 'package:fl_clash/widgets/sheet.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

void main() {
  testWidgets(
    'mixed-height logs enter at the tail and preserve pause and resume',
    (tester) async {
      final container = ProviderContainer();
      globalState.container = container;
      addTearDown(container.dispose);
      final logs = List<Log>.generate(
        500,
        (i) => Log(
          dateTime: 'time $i',
          payload: i < 480 || i.isEven
              ? 'row $i'
              : 'wrapped $i\nline 2\nline 3\nline 4',
        ),
      );
      container.read(logsProvider.notifier).value = FixedList(500, list: logs);
      final text = buildSlclashTextTheme();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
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
            home: const LogsView(),
          ),
        ),
      );
      final list = find.byType(SuperListView);
      final scroll = tester.widget<SuperListView>(list).controller!;
      expect(find.byKey(const Key('time 499')), findsOneWidget);
      expect(find.byKey(const Key('time 0')), findsNothing);
      expect(find.byType(LogItem).evaluate().length, lessThan(40));
      expect(scroll.position.extentAfter, closeTo(0, .01));
      expect(scroll.position.isScrollingNotifier.value, isFalse);
      expect(
        tester.getTopLeft(find.byKey(const Key('time 498'))).dy,
        lessThan(tester.getTopLeft(find.byKey(const Key('time 499'))).dy),
      );
      await tester.pumpAndSettle();
      await tester.drag(list, const Offset(0, 340));
      await tester.pumpAndSettle();
      final follow = find.byType(FollowActivityButton);
      expect(tester.widget<FollowActivityButton>(follow).following, isFalse);
      expect(scroll.position.extentAfter, greaterThan(100));
      await tester.tap(follow);
      await tester.pumpAndSettle();
      expect(scroll.position.extentAfter, closeTo(0, .01));
      expect(tester.widget<FollowActivityButton>(follow).following, isTrue);
      final search = tester
          .widget<CommonScaffold>(find.byType(CommonScaffold))
          .searchState!
          .onSearch;
      search('row 478');
      await tester.pumpAndSettle();
      expect(find.byType(LogItem), findsOneWidget);
      expect(find.byKey(const Key('time 478')), findsOneWidget);
      search('no result');
      await tester.pumpAndSettle();
      expect(find.byType(ActivityEmpty), findsOneWidget);
      search('');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('time 499')), findsOneWidget);
      expect(tester.widget<FollowActivityButton>(follow).following, isTrue);
    },
  );

  testWidgets('showExtend logs and MCP keep streaming when either closes', (
    tester,
  ) async {
    final changes = <bool>[];
    CoreEventTypeLease.readyForTest = () => true;
    CoreEventTypeLease.setLoggingForTest = changes.add;
    addTearDown(CoreEventTypeLease.resetForTest);
    final mcp = McpLogBuffer();
    addTearDown(mcp.stop);
    final container = ProviderContainer(
      overrides: [
        isMobileViewProvider.overrideWithValue(true),
        currentPageLabelProvider.overrideWithValue(PageLabel.tools),
        appForegroundProvider.overrideWithValue(true),
        currentProfileIdProvider.overrideWithValue(null),
        coreStatusProvider.overrideWithValue(CoreStatus.connected),
      ],
    );
    globalState.container = container;
    addTearDown(container.dispose);
    container.read(logsProvider.notifier).value = FixedList<Log>(500);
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

    Future<void> openLogs() async {
      showExtend<void>(
        tester.element(find.text('Tools')),
        builder: (_) => const LogsView(),
      );
      await tester.pumpAndSettle();
      expect(container.read(currentPageLabelProvider), PageLabel.tools);
      expect(find.byType(LogsView), findsOneWidget);
    }

    Future<void> closeLogs() async {
      Navigator.of(tester.element(find.byType(LogsView))).pop();
      await tester.pumpAndSettle();
      expect(find.byType(LogsView), findsNothing);
    }

    Future<void> emit(String payload) async {
      coreEventManager.sendEvent(
        CoreEvent(
          type: CoreEventType.log,
          data: {'LogLevel': 'info', 'Payload': payload},
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
    }

    expect(changes, isEmpty);
    mcp.start();
    await openLogs();
    await emit('shared');
    expect(find.text('shared'), findsOneWidget);
    expect(mcp.query().single.payload, 'shared');

    await closeLogs();
    await emit('MCP only');
    expect(mcp.query().first.payload, 'MCP only');
    expect(container.read(logsProvider).list.single.payload, 'shared');

    await openLogs();
    mcp.stop();
    await emit('page only');
    expect(find.text('page only'), findsOneWidget);
    expect(mcp.bufferedCount, 2);
    expect(changes, [true]);
    await closeLogs();
    expect(changes, [true, false]);
    expect(CoreEventTypeLease.hasOwner(CoreEventType.log), isFalse);
  });
}
