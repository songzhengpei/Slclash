import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/models/profile.dart';
import 'package:fl_clash/views/profiles/profiles.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_management_toolbar.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget toolbar, bool zh) {
  const spec = StaticThemeSpec.grayBlackLight;
  final text = buildSlclashTextTheme();
  return MaterialApp(
    locale: zh ? const Locale('zh', 'CN') : const Locale('en'),
    supportedLocales: AppLocalizations.delegate.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
    ],
    theme: ThemeData(
      colorScheme: spec.colorScheme,
      textTheme: text,
      extensions: [
        SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
        SurgeTypography.fromTextTheme(text),
      ],
    ),
    home: Scaffold(
      appBar: AppBar(title: const Text('代理'), actions: [toolbar]),
    ),
  );
}

void main() {
  testWidgets(
    'management long press shows the tooltip and tap opens the sheet',
    (tester) async {
      var opens = 0;
      await tester.pumpWidget(
        _host(
          ProfilesToolbar(
            profiles: const [],
            onSync: () {},
            onManage: () => opens++,
          ),
          true,
        ),
      );
      await tester.pumpAndSettle();
      final management = find.byTooltip('订阅管理');
      await tester.longPress(management);
      await tester.pumpAndSettle();
      expect(opens, 0);
      expect(find.text('订阅管理'), findsOneWidget);
      final icon = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is ManagementSliders,
      );
      expect(tester.renderObject(icon), paintsExactlyCountTimes(#drawLine, 3));
      expect(
        tester.renderObject(icon),
        paintsExactlyCountTimes(#drawCircle, 3),
      );
      await tester.tap(management);
      await tester.pumpAndSettle();
      expect(opens, 1);
    },
  );
  const file = Profile(id: 1, autoUpdateDuration: Duration.zero);
  const url = Profile(
    id: 2,
    autoUpdateDuration: Duration.zero,
    url: 'https://example.invalid',
  );
  for (final zh in [true, false]) {
    testWidgets(
      'sync all needs a subscription and explicit confirmation (zh=$zh)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 680));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        var syncs = 0;
        var opens = 0;
        Future<void> show(List<Profile> profiles) async {
          await tester.pumpWidget(
            _host(
              ProfilesToolbar(
                profiles: profiles,
                onSync: () => syncs++,
                onManage: () => opens++,
              ),
              zh,
            ),
          );
          await tester.pumpAndSettle();
        }

        final label = zh ? '同步全部订阅' : 'Sync all subscriptions';
        final sync = find.byTooltip(label);
        for (final profiles in const [
          <Profile>[],
          [file],
        ]) {
          await show(profiles);
          expect(sync, findsNothing);
          expect(find.byType(SurgePressable), findsOneWidget);
          await tester.tap(find.byType(SurgePressable));
          await tester.pumpAndSettle();
        }
        expect(opens, 2);
        await show([file, url]);
        expect(find.bySemanticsLabel(label), findsOneWidget);
        expect(tester.getSize(sync), const Size.square(48));
        if (zh) {
          final management = find.byTooltip('订阅管理');
          expect(tester.getSize(management), const Size.square(48));
          expect(tester.getTopRight(sync), tester.getTopLeft(management));
        }
        await tester.tap(sync);
        await tester.pumpAndSettle();
        expect(syncs, 0);
        void checkMenu() {
          final menu = tester.getRect(find.byType(CommonPopupMenu));
          expect(menu.top, tester.getCenter(sync).dy + 19 + 4);
          expect(menu.left, greaterThanOrEqualTo(0));
          expect(menu.right, lessThanOrEqualTo(304));
          final text = find.text(label);
          expect(
            tester.renderObject<RenderParagraph>(text).didExceedMaxLines,
            isFalse,
          );
          expect(menu.contains(tester.getTopLeft(text)), isTrue);
          expect(menu.contains(tester.getBottomRight(text)), isTrue);
        }

        checkMenu();
        await tester.tapAt(const Offset(10, 500));
        await tester.pumpAndSettle();
        expect(syncs, 0);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpAndSettle();
        await tester.tap(sync);
        await tester.pumpAndSettle();
        checkMenu();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(syncs, 1);
        expect(opens, 2);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
