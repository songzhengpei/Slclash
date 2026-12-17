import 'package:fl_clash/common/context.dart';
import 'package:fl_clash/manager/status_manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_feedback.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<BuildContext> _host(
  WidgetTester tester, {
  bool renewal = true,
  double width = 384,
  double scale = 1,
  StaticThemeSpec spec = StaticThemeSpec.grayBlackLight,
}) async {
  await tester.binding.setSurfaceSize(Size(width, 400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final text = buildSlclashTextTheme();
  final surge = SurgeTheme.fromColors(
    spec.colors,
    stateColors: spec.stateColors,
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [overlayTopOffsetProvider.overrideWithValue(56)],
      child: MaterialApp(
        theme: ThemeData(
          colorScheme: spec.colorScheme,
          scaffoldBackgroundColor: surge.background,
          textTheme: text,
          extensions: [SurgeTypography.fromTextTheme(text), surge],
        ),
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, 400),
            viewPadding: const EdgeInsets.only(top: 24),
            textScaler: TextScaler.linear(scale),
          ),
          child: StatusManager(renewal: renewal, child: const Scaffold()),
        ),
      ),
    ),
  );
  return tester.element(find.byType(Scaffold));
}

void main() {
  testWidgets(
    'neutral status stays centered below safe area and queue advances after three seconds',
    (tester) async {
      final context = await _host(tester);
      context.showNotifier('复制成功');
      context.showNotifier('下一条');
      await tester.pumpAndSettle();
      final feedback = find.byType(SurgeFeedback);
      expect(
        tester.widget<SurgeFeedback>(feedback).tone,
        SurgeFeedbackTone.info,
      );
      expect(tester.getCenter(find.text('复制成功')).dx, closeTo(192, .01));
      expect(tester.getTopLeft(feedback).dy, closeTo(88, .01));
      expect(tester.getSize(feedback).width, lessThan(360));
      expect(find.byType(Card), findsNothing);
      expect(find.byType(TextButton), findsNothing);
      expect(find.text('下一条'), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('复制成功'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('下一条'), findsOneWidget);
      await tester.drag(find.byType(Dismissible), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(feedback, findsNothing);
    },
  );

  for (final renewal in [true, false]) {
    testWidgets('action consumes only current message, renewal=$renewal', (
      tester,
    ) async {
      final context = await _host(
        tester,
        renewal: renewal,
        width: renewal ? 280 : 384,
        scale: renewal ? 1.6 : 1,
        spec: StaticThemeSpec.grayBlackDark,
      );
      var calls = 0;
      const message = '当前未采用 APP DNS，请先确认来源或开启覆写。';
      context.showNotifier(
        message,
        actionState: MessageActionState(
          actionText: '查看设置',
          action: () => calls++,
        ),
      );
      context.showNotifier('下一条');
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.text(message)).maxLines, 3);
      expect(find.byType(Card), renewal ? findsNothing : findsOneWidget);
      expect(
        find.byType(SurgeFeedback),
        renewal ? findsOneWidget : findsNothing,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('查看设置'));
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(find.text('下一条'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.byType(Dismissible), findsNothing);
    });
  }
}
