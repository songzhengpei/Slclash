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
  VoidCallback? onTap,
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
          child: StatusManager(
            renewal: renewal,
            child: Scaffold(
              body: onTap == null
                  ? null
                  : GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onTap,
                    ),
            ),
          ),
        ),
      ),
    ),
  );
  return tester.element(find.byType(Scaffold));
}

void main() {
  for (final renewal in [true, false]) {
    testWidgets(
      'compact notice stays within toolbar and passes taps, renewal=$renewal',
      (tester) async {
        var taps = 0;
        final context = await _host(
          tester,
          renewal: renewal,
          width: 320,
          scale: 1.8,
          onTap: () => taps++,
        );
        const message = '已保存为全局覆写（所有订阅），启动后生效';
        context.showNotifier(message, compact: true, tag: 'settings-apply');
        await tester.pumpAndSettle();
        final feedback = find.byType(SurgeFeedback);
        final bounds = tester.getRect(feedback);
        expect(bounds.height, inInclusiveRange(36, 40));
        expect(bounds.center.dx, closeTo(160, .01));
        expect(bounds.top, greaterThanOrEqualTo(24));
        expect(bounds.bottom, lessThanOrEqualTo(24 + kToolbarHeight - 8));
        expect(tester.widget<Text>(find.text(message)).maxLines, 1);
        expect(
          tester.widget<Text>(find.text(message)).overflow,
          TextOverflow.ellipsis,
        );
        expect(
          find.ancestor(of: feedback, matching: find.byType(IgnorePointer)),
          findsWidgets,
        );
        await tester.tapAt(bounds.center);
        await tester.tapAt(const Offset(24, 52));
        await tester.tapAt(const Offset(296, 52));
        await tester.tapAt(const Offset(160, 96));
        expect(taps, 4);
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 3));
      },
    );
  }

  testWidgets(
    'replacement is immediate, renews expiry and preserves unrelated messages',
    (tester) async {
      final context = await _host(tester);
      void show(String text) => context.showNotifier(
        text,
        tag: 'settings-apply',
        compact: true,
        duration: const Duration(milliseconds: 1800),
      );
      show('第一条');
      context.showNotifier('最后一条');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1200));
      show('替换');
      await tester.pump();
      expect(find.text('第一条'), findsNothing);
      expect(find.text('替换'), findsOneWidget);
      expect(tester.getCenter(find.text('替换')).dx, closeTo(192, .01));
      await tester.pump(const Duration(milliseconds: 1799));
      expect(find.text('替换'), findsOneWidget);
      expect(find.text('最后一条'), findsNothing);
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.text('替换'), findsNothing);
      expect(find.text('最后一条'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.byType(SurgeFeedback), findsNothing);
    },
  );

  testWidgets(
    'only the latest queued tag survives and compact actions remain tappable',
    (tester) async {
      var taps = 0;
      var behind = 0;
      final context = await _host(tester, width: 320, onTap: () => behind++);
      context.showNotifier('前一条', duration: const Duration(seconds: 1));
      context.showNotifier('旧消息', compact: true, tag: 'draft');
      context.showNotifier(
        '新消息',
        compact: true,
        tag: 'draft',
        actionState: MessageActionState(actionText: '查看', action: () => taps++),
      );
      await tester.pump();
      expect(find.text('前一条'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('旧消息'), findsNothing);
      expect(find.text('新消息'), findsOneWidget);
      final bounds = tester.getRect(find.byType(SurgeFeedback));
      expect(bounds.height, lessThanOrEqualTo(40));
      expect(bounds.center.dx, closeTo(160, .01));
      await tester.tapAt(Offset(bounds.left - 1, bounds.center.dy));
      await tester.tapAt(Offset(bounds.right + 1, bounds.center.dy));
      expect(behind, 2);
      await tester.tap(find.text('查看'));
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(behind, 2);
      expect(find.byType(SurgeFeedback), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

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
        width: renewal ? 280 : 768,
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
      expect(
        tester.getCenter(find.byType(Dismissible)).dx,
        closeTo(tester.getCenter(find.byType(Scaffold)).dx, .01),
      );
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
