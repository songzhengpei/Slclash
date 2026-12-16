import 'package:fl_clash/common/navigation.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/tools_shortcuts.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final _items = navigation
    .getItems()
    .where((item) => item.modes.contains(NavigationItemMode.more))
    .toList();

Future<void> _mount(
  WidgetTester tester,
  List<NavigationItem> items, {
  bool english = false,
  double scale = 1,
  double width = 384,
}) async {
  final text = buildSlclashTextTheme();
  final spec = english
      ? StaticThemeSpec.grayBlackDark
      : StaticThemeSpec.grayBlackLight;
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        colorScheme: spec.colorScheme,
        textTheme: text,
        extensions: [
          SurgeTypography.fromTextTheme(text),
          SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
        ],
      ),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.delegate.supportedLocales,
      locale: english ? const Locale('en') : const Locale('zh', 'CN'),
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: width,
            child: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: ToolsShortcuts(items: items),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('four equal shortcuts share one compact card', (tester) async {
    await _mount(tester, _items);
    expect(find.byType(SurgeCard), findsOneWidget);
    expect(
      tester.getSize(find.byType(ToolsShortcuts)).height,
      inInclusiveRange(88, 92),
    );
    final centers = [
      for (final label in ['请求', '连接', '资源', '日志'])
        tester.getCenter(find.text(label)),
    ];
    for (final (i, center) in centers.indexed) {
      expect(center.dx, closeTo(60 + i * 88, 1));
      expect(center.dy, centers.first.dy);
    }
    expect(
      tester.getSemantics(find.text('请求')).getSemanticsData().hint,
      '查看最近请求记录',
    );
    await tester.longPress(find.text('请求'));
    await tester.pumpAndSettle();
    expect(find.text('查看最近请求记录'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('entire cell opens the supplied destination in dynamic order', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [isMobileViewProvider.overrideWithValue(true)],
    );
    globalState.container = container;
    addTearDown(container.dispose);
    await _mount(tester, [
      _items.last.copyWith(
        builder: (_) => const Scaffold(body: Text('destination')),
      ),
      _items.first,
    ]);
    expect(
      tester.getCenter(find.text('日志')).dx,
      lessThan(tester.getCenter(find.text('请求')).dx),
    );
    await tester.tapAt(
      tester.getTopLeft(find.byType(ToolsShortcuts)) + const Offset(38, 8),
    );
    await tester.pumpAndSettle();
    expect(find.text('destination'), findsOneWidget);
  });

  testWidgets('large English text wraps without hiding destinations', (
    tester,
  ) async {
    await _mount(tester, _items, width: 300, scale: 2, english: true);
    for (final name in ['Requests', 'Connections', 'Resources', 'Logs']) {
      final label = find.text(name);
      expect(label, findsOneWidget);
      expect(tester.getRect(label).right, lessThanOrEqualTo(284));
      expect(tester.widget<Text>(label).maxLines, isNull);
    }
    expect(
      tester.getCenter(find.text('Logs')).dy,
      greaterThan(tester.getCenter(find.text('Requests')).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty list consumes no vertical space', (tester) async {
    await _mount(tester, []);
    expect(find.byType(SurgeCard), findsNothing);
    expect(tester.getSize(find.byType(ToolsShortcuts)).height, 0);
  });
}
