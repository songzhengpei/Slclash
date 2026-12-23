import 'dart:async';

import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/manager/status_manager.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/profile_source_mutation.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/models/profile.dart';
import 'package:fl_clash/views/profiles/profiles.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_management_toolbar.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
    home: ProviderScope(
      overrides: [overlayTopOffsetProvider.overrideWithValue(56)],
      child: StatusManager(
        renewal: true,
        child: Scaffold(
          appBar: AppBar(title: const Text('配置'), actions: [toolbar]),
        ),
      ),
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
            onSync: (_) async => fail('No URLs'),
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
  const second = Profile(
    id: 3,
    autoUpdateDuration: Duration.zero,
    url: 'https://second.invalid',
  );
  Finder glyph({bool complete = false}) => find.byWidgetPredicate(
    (w) =>
        w is CustomPaint &&
        w.painter is ManagementSync &&
        (w.painter! as ManagementSync).complete == complete,
  );
  for (final zh in [true, false]) {
    testWidgets(
      'one tap rotates the sync glyph, then confirms in place (zh=$zh)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 680));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final syncs = <int>[];
        final done = Completer<ProfileSourceMutationOutcome>();
        var opens = 0;
        Future<void> show(List<Profile> profiles) async {
          await tester.pumpWidget(
            _host(
              ProfilesToolbar(
                profiles: profiles,
                onSync: (profile) {
                  syncs.add(profile.id);
                  return done.future;
                },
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
        await show([file, url, second]);
        expect(find.bySemanticsLabel(label), findsOneWidget);
        expect(tester.getSize(sync), const Size.square(48));
        if (zh) {
          final management = find.byTooltip('订阅管理');
          expect(tester.getSize(management), const Size.square(48));
          expect(tester.getTopRight(sync), tester.getTopLeft(management));
        }
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpAndSettle();
        final center = tester.getCenter(glyph());
        expect(tester.getSize(glyph()), const Size.square(20));
        expect(
          tester.renderObject(glyph()),
          paintsExactlyCountTimes(#drawPath, 2),
        );
        await tester.tap(sync);
        await tester.pump();
        expect(syncs, [2, 3]);
        expect(find.byType(CommonPopupMenu), findsNothing);
        await tester.pump(const Duration(milliseconds: 250));
        final rotation = find.ancestor(
          of: glyph(),
          matching: find.byType(RotationTransition),
        );
        expect(
          tester.widget<RotationTransition>(rotation).turns.value,
          closeTo(.25, .01),
        );
        await tester.tapAt(center);
        expect(syncs, [2, 3]);
        done.complete(ProfileSourceMutationOutcome.committed);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        final check = glyph(complete: true);
        expect(tester.getCenter(check), center);
        expect(tester.getSize(check), const Size.square(20));
        expect(glyph(), findsNothing);
        await tester.tapAt(center);
        await tester.pump(const Duration(milliseconds: 750));
        expect(check, findsOneWidget);
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pumpAndSettle();
        expect(check, findsNothing);
        expect(tester.getCenter(glyph()), center);
        expect(find.textContaining('已同步'), findsNothing);
        expect(syncs, [2, 3]);
        expect(opens, 2);
        expect(tester.takeException(), isNull);
      },
    );
  }
  for (final allFailed in [true, false]) {
    testWidgets('one redacted summary, no check on failure (all=$allFailed)', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          ProfilesToolbar(
            profiles: const [file, url, second],
            onManage: () {},
            onSync: (profile) async {
              if (profile.id == 2) throw StateError('https://private.invalid');
              return allFailed
                  ? ProfileSourceMutationOutcome.superseded
                  : ProfileSourceMutationOutcome.committed;
            },
          ),
          true,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(glyph());
      await tester.pumpAndSettle();
      expect(find.text('订阅同步失败 ${allFailed ? 2 : 1}/2'), findsOneWidget);
      expect(find.textContaining('private'), findsNothing);
      expect(glyph(complete: true), findsNothing);
      expect(glyph(), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets('no ticker on reduced motion, safe disposal during sync', (
    tester,
  ) async {
    final done = Completer<ProfileSourceMutationOutcome>();
    await tester.pumpWidget(
      _host(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: ProfilesToolbar(
            profiles: const [url],
            onManage: () {},
            onSync: (_) => done.future,
          ),
        ),
        true,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(glyph());
    await tester.pumpAndSettle();
    expect(find.byTooltip('同步中'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    done.complete(ProfileSourceMutationOutcome.superseded);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
