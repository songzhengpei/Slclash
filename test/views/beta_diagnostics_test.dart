import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/beta_diagnostics.dart';
import 'package:fl_clash/views/logs.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('level selection ignores words in payload and supports text search', () {
    const warning = Log(
      logLevel: LogLevel.warning,
      payload: 'checkIp error',
      dateTime: '1',
    );
    const error = Log(
      logLevel: LogLevel.error,
      payload: 'timeout',
      dateTime: '2',
    );
    const state = LogsState(logs: [warning, error]);
    expect(filterLogsByLevel(state, null), [warning, error]);
    expect(filterLogsByLevel(state, LogLevel.error), [error]);
    expect(
      filterLogsByLevel(
        state.copyWith(keywords: const ['warning']),
        LogLevel.error,
      ),
      isEmpty,
    );
    expect(filterLogsByLevel(state.copyWith(query: 'TIME'), LogLevel.error), [
      error,
    ]);
    expect(
      filterLogsByLevel(state.copyWith(query: 'checkIp'), LogLevel.error),
      isEmpty,
    );
  });

  testWidgets('diagnostic records require opt-in and erasure confirmation', (
    tester,
  ) async {
    const channel = MethodChannel('slclash/beta_diagnostics');
    final messenger = tester.binding.defaultBinaryMessenger;
    BetaDiagnostics.overrideAvailableForTesting = true;
    addTearDown(() {
      BetaDiagnostics.overrideAvailableForTesting = null;
      messenger.setMockMethodCallHandler(channel, null);
    });
    var enabled = false;
    var corrupt = false;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (corrupt && call.method == 'read') return {'invalid': 'untrusted'};
      if (call.method == 'setEnabled') enabled = call.arguments as bool;
      return {
        'version': '9.9.9',
        'build': 100,
        'enabled': enabled,
        'nowMs': 1800000000000,
        'sinceMs': enabled ? 1799999999999 : 0,
        'rows': <Object>[],
        'lost': 0,
        'exitHistoryAvailable': false,
      };
    });
    final text = buildSlclashTextTheme();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: ThemeData(
            textTheme: text,
            extensions: [
              SurgeTypography.fromTextTheme(text),
              SurgeTheme.light(),
            ],
          ),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.delegate.supportedLocales,
          locale: const Locale('zh', 'CN'),
          home: const BetaDiagnosticsView(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(calls, ['read']);
    expect(find.textContaining('未开启记录'), findsOneWidget);
    expect(find.textContaining('仅记录当前 Beta 包的活动'), findsOneWidget);
    expect(find.textContaining('SlClash Beta '), findsOneWidget);
    expect(find.text('导出体检摘要'), findsNothing);
    await tester.tap(find.byType(SurgeSwitch));
    await tester.pumpAndSettle();
    expect(enabled, isTrue);
    expect(find.textContaining('没有样本'), findsOneWidget);
    await tester.tap(find.text('近 7 天'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('清空记录'));
    await tester.tap(find.text('清空记录'));
    await tester.pumpAndSettle();
    expect(find.byType(CommonDialog), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(calls, isNot(contains('clear')));
    await tester.tap(find.text('清空记录'));
    await tester.pumpAndSettle();
    expect(find.byType(CommonDialog), findsOneWidget);
    await tester.tap(find.text('确认清空'));
    await tester.pumpAndSettle();
    expect(calls.last, 'clear');
    expect(enabled, isTrue);
    await tester.ensureVisible(find.byType(SurgeSwitch));
    await tester.tap(find.byType(SurgeSwitch));
    await tester.pumpAndSettle();
    expect(find.byType(CommonDialog), findsOneWidget);
    await tester.tap(find.text('确认清空'));
    await tester.pumpAndSettle();
    expect(enabled, isFalse);
    corrupt = true;
    await tester.tap(find.byTooltip('重新读取'));
    await tester.pumpAndSettle();
    expect(find.text('未开启记录'), findsNothing);
    await tester.tap(find.text('关闭并清空记录'));
    await tester.pumpAndSettle();
    expect(find.byType(CommonDialog), findsOneWidget);
    await tester.tap(find.text('确认清空'));
    await tester.pumpAndSettle();
    expect(calls.last, 'setEnabled');
    expect(find.textContaining('未开启记录'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
