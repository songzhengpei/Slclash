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
import 'package:fl_clash/views/logs.dart';
import 'package:fl_clash/widgets/sheet.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
