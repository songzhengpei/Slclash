import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/profiles/profiles.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final spec in [
    StaticThemeSpec.grayBlackLight,
    StaticThemeSpec.grayBlackDark,
  ]) {
    testWidgets('current status and round menus ${spec.brightness}', (
      tester,
    ) async {
      debugRenewProfiles = true;
      addTearDown(() => debugRenewProfiles = null);
      await tester.binding.setSurfaceSize(const Size(384, 854));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final container = ProviderContainer(
        overrides: [
          profilesStateProvider.overrideWithValue(
            const ProfilesState(
              profiles: [
                Profile(
                  id: 1,
                  label: 'Current',
                  autoUpdateDuration: Duration.zero,
                ),
                Profile(
                  id: 2,
                  label: 'Other',
                  url: 'https://example.org/sub',
                  autoUpdateDuration: Duration.zero,
                ),
              ],
              currentProfileId: 1,
              columns: 1,
            ),
          ),
        ],
      );
      globalState.container = container;
      addTearDown(container.dispose);
      final text = buildSlclashTextTheme();
      final surge = SurgeTheme.fromColors(
        spec.colors,
        stateColors: spec.stateColors,
      );
      Widget host({bool reduced = false, bool zh = false}) =>
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: zh ? const Locale('zh', 'CN') : const Locale('en'),
              supportedLocales: AppLocalizations.delegate.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              theme: ThemeData(
                colorScheme: spec.colorScheme,
                textTheme: text,
                extensions: [SurgeTypography.fromTextTheme(text), surge],
              ),
              home: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(disableAnimations: reduced),
                  child: const ProfilesView(),
                ),
              ),
            ),
          );
      await tester.pumpWidget(host());
      Finder status(String label) => find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == label,
      );
      void check(String label, Finder child) {
        expect(
          tester.getCenter(find.text(label)).dy,
          closeTo(tester.getCenter(find.text('Current').first).dy, .01),
          reason: label,
        );
        expect(
          find.descendant(of: status(label), matching: child),
          findsOneWidget,
        );
        expect(
          tester.widget<Semantics>(status(label)).properties.button,
          isNot(true),
        );
      }

      check('Not ready', find.byIcon(SurgeIcons.schedule));
      final state = container.read(proxyGroupsSnapshotProvider.notifier);
      state.refreshing();
      await tester.pump();
      check('Switching', find.byType(CircularProgressIndicator));
      await tester.pumpWidget(host(reduced: true));
      check('Switching', find.byIcon(SurgeIcons.sync));
      state.failed('error');
      await tester.pump();
      check('Unavailable', find.byIcon(SurgeIcons.error));
      final title = find.text('Current').first;
      final titleStart = tester.getTopLeft(title).dx;
      final statusEnd = tester.getTopRight(find.text('Unavailable')).dx;
      container.read(groupsOwnerProfileIdProvider.notifier).set(1);
      state.fresh();
      await tester.pumpAndSettle();
      final mark = find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.constraints ==
                const BoxConstraints.tightFor(width: 5.5, height: 5.5),
      );
      expect(find.byIcon(SurgeIcons.successOutline), findsNothing);
      void checkActiveTitle(String label, double end) {
        expect(find.text(label), findsNothing);
        expect(mark, findsNothing);
        expect(tester.widget<Text>(title).semanticsLabel, 'Current, $label');
        expect(tester.getTopLeft(title).dx, titleStart);
        expect(tester.getTopRight(title).dx, end);
        expect(find.byIcon(SurgeIcons.confirm), findsOneWidget);
      }

      checkActiveTitle('In use', statusEnd);
      final menus = find.byKey(const ValueKey('menu'));
      expect(menus, findsNWidgets(2));
      for (final menu in [menus.first, menus.last]) {
        expect(tester.getSize(menu), const Size.square(44));
        final icon = find.descendant(
          of: menu,
          matching: find.byIcon(SurgeIcons.more),
        );
        final face = find.ancestor(
          of: icon,
          matching: find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.constraints ==
                    const BoxConstraints.tightFor(width: 28, height: 28),
          ),
        );
        expect(tester.getSize(face), const Size.square(28));
        expect(tester.getCenter(face), tester.getCenter(menu));
        await tester.tapAt(tester.getTopLeft(menu) + const Offset(2, 2));
        await tester.pumpAndSettle();
        expect(find.byIcon(SurgeIcons.editFilled), findsOneWidget);
        final labels = AppLocalizations.of(tester.element(menu));
        expect(find.text(labels.override), findsNothing);
        for (final name in [labels.edit, labels.preview, labels.exportFile, labels.delete]) {
          expect(find.text(name), findsOneWidget);
        }
        final remote = tester.getCenter(menu).dy == tester.getCenter(menus.last).dy;
        for (final name in [labels.copyLink, labels.sync]) {
          expect(find.text(name), remote ? findsOneWidget : findsNothing);
        }
        await tester.tapAt(const Offset(4, 4));
        await tester.pumpAndSettle();
      }
      await tester.binding.setSurfaceSize(const Size(320, 854));
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      state.failed('error');
      await tester.pumpAndSettle();
      check('Unavailable', find.byIcon(SurgeIcons.error));
      expect(tester.getSize(find.text('Unavailable')).height, greaterThan(40));
      final narrowEnd = tester.getTopRight(find.text('Unavailable')).dx;
      state.fresh();
      await tester.pumpWidget(host(zh: true));
      await tester.pumpAndSettle();
      checkActiveTitle('当前使用', narrowEnd);
      expect(MediaQuery.textScalerOf(tester.element(title)).scale(13), 26);
    });
  }
}
