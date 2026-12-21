import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/manager/status_manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/profiles/profiles.dart';
import 'package:fl_clash/widgets/sheet_glass_scope.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Profile _profile(int id, {bool file = false}) => Profile(
  id: id,
  label: 'Subscription $id',
  url: file ? '' : 'https://example.com/$id',
  autoUpdateDuration: Duration.zero,
);

Widget _host(StaticThemeSpec spec, Widget body) {
  final text = buildSlclashTextTheme();
  return MaterialApp(
    navigatorKey: globalState.navigatorKey,
    localizationsDelegates: const [AppLocalizations.delegate],
    theme: ThemeData(
      colorScheme: spec.colorScheme,
      textTheme: text,
      extensions: [
        SurgeTypography.fromTextTheme(text),
        SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
      ],
    ),
    home: Scaffold(body: body),
  );
}

void main() {
  setUp(() {
    debugRenewProfiles = true;
    debugRenewProfileMenus = true;
    addTearDown(() {
      debugRenewProfiles = null;
      debugRenewProfileMenus = null;
    });
  });
  for (final spec in [
    StaticThemeSpec.grayBlackLight,
    StaticThemeSpec.grayBlackDark,
  ]) {
    group(spec.colorScheme.brightness.name, () {
      testWidgets('empty sheet keeps all three add options', (tester) async {
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.binding.setSurfaceSize(const Size(280, 510));
        await tester.pumpWidget(
          _host(
            spec,
            SheetGlassScope(
              child: ProfilesManageSheet(
                profiles: const [],
                currentProfileId: null,
                onReordered: (_) => fail('unexpected reorder'),
              ),
            ),
          ),
        );
        for (final icon in [
          SurgeIcons.scanProfile,
          SurgeIcons.profileFile,
          SurgeIcons.link,
        ]) {
          expect(tester.getSize(find.byIcon(icon)), const Size.square(18));
        }
        expect(find.text('0'), findsOneWidget);
        expect(find.byType(ReorderableDragStartListener), findsNothing);
        expect(find.byIcon(SurgeIcons.confirm), findsNothing);
      });

      testWidgets('edge of grip moves active row and preserves its check', (
        tester,
      ) async {
        List<int>? result;
        await tester.pumpWidget(
          _host(
            spec,
            SheetGlassScope(
              child: ProfilesManageSheet(
                renewEmpty: true,
                profiles: [_profile(1, file: true), _profile(2)],
                currentProfileId: 1,
                onReordered: (list) => result = list.map((p) => p.id).toList(),
              ),
            ),
          ),
        );
        expect(find.text('2'), findsOneWidget);
        final handles = find.byType(ReorderableDragStartListener);
        expect(handles, findsNWidgets(2));
        expect(tester.getSize(handles.first), const Size.square(44));
        final drag = await tester.startGesture(
          tester.getTopLeft(handles.first) + const Offset(2, 22),
        );
        await drag.moveBy(const Offset(0, 28));
        await tester.pump(const Duration(milliseconds: 250));
        await drag.moveBy(const Offset(0, 25));
        await tester.pumpAndSettle();
        await drag.up();
        await tester.pumpAndSettle();
        expect(result, [2, 1]);
        expect(
          tester.getCenter(find.byIcon(SurgeIcons.confirm)).dy,
          closeTo(tester.getCenter(handles.last).dy, 1),
        );
      });

      for (final denied in [false, true]) {
        testWidgets(
          'explicit copy sends only the chosen profile link denied=$denied',
          (tester) async {
            globalState.container = ProviderContainer();
            addTearDown(globalState.container.dispose);
            addTearDown(() => tester.binding.setSurfaceSize(null));
            await tester.binding.setSurfaceSize(const Size(384, 854));
            final messenger = tester.binding.defaultBinaryMessenger;
            final writes = <String>[];
            var reads = 0;
            messenger.setMockMethodCallHandler(SystemChannels.platform, (
              call,
            ) async {
              if (call.method == 'Clipboard.getData') reads++;
              if (call.method == 'Clipboard.setData') {
                writes.add((call.arguments as Map)['text'] as String);
                if (denied) {
                  throw PlatformException(
                    code: 'denied',
                    message: 'PRIVATE ${writes.last}',
                  );
                }
              }
              return null;
            });
            addTearDown(
              () => messenger.setMockMethodCallHandler(
                SystemChannels.platform,
                null,
              ),
            );
            const url = 'https://example.invalid/test?a=PRIVATE%2B1&x=2#test';
            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  viewSizeProvider.overrideWithBuild(
                    (_, _) => const Size(384, 854),
                  ),
                  profilesStateProvider.overrideWithValue(
                    ProfilesState(
                      profiles: [
                        _profile(0),
                        _profile(1).copyWith(url: url),
                      ],
                      currentProfileId: 0,
                      columns: 1,
                    ),
                  ),
                ],
                child: _host(
                  spec,
                  const StatusManager(renewal: true, child: ProfilesView()),
                ),
              ),
            );
            final action = find.byKey(const ValueKey('menu')).last;
            await tester.tap(action);
            await tester.pumpAndSettle();
            await tester.tapAt(const Offset(5, 5));
            await tester.pumpAndSettle();
            expect(writes, isEmpty);
            await tester.tap(action);
            await tester.pumpAndSettle();
            final label = AppLocalizations.current;
            await tester.tap(find.text(label.copyLink));
            await tester.pumpAndSettle();
            expect(writes, [url]);
            expect(reads, 0);
            expect(
              find.textContaining('PRIVATE', findRichText: true),
              findsNothing,
            );
            expect(
              find.text(label.copySuccess),
              denied ? findsNothing : findsOneWidget,
            );
            expect(
              find.text('Could not copy the profile link.'),
              denied ? findsOneWidget : findsNothing,
            );
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox());
          },
        );
      }
      for (final file in [true, false]) {
        testWidgets(
          'menu file=$file clears navigation and scrolls on short screens',
          (tester) async {
            globalState.container = ProviderContainer();
            addTearDown(globalState.container.dispose);
            addTearDown(() => tester.binding.setSurfaceSize(null));
            await tester.binding.setSurfaceSize(const Size(384, 854));
            final profiles = List.generate(5, (i) => _profile(i, file: file));
            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  viewSizeProvider.overrideWithBuild(
                    (_, _) => const Size(384, 854),
                  ),
                  profilesStateProvider.overrideWithValue(
                    ProfilesState(
                      profiles: profiles,
                      currentProfileId: 0,
                      columns: 1,
                    ),
                  ),
                ],
                child: _host(spec, const ProfilesView()),
              ),
            );
            final actions = find.byKey(const ValueKey('menu'));
            final delete = find.byIcon(SurgeIcons.delete);
            final menu = find.ancestor(
              of: delete,
              matching: find.byType(SingleChildScrollView),
            );
            Finder menuIcon(IconData icon) =>
                find.descendant(of: menu, matching: find.byIcon(icon));
            expect(
              find.descendant(
                of: find.byType(ProfilesToolbar),
                matching: find.byIcon(SurgeIcons.sync),
              ),
              file ? findsNothing : findsOneWidget,
            );
            for (final target in [actions.first, actions.last]) {
              await tester.tap(target);
              await tester.pumpAndSettle();
              expect(
                menuIcon(SurgeIcons.link),
                file ? findsNothing : findsOneWidget,
              );
              expect(
                menuIcon(SurgeIcons.sync),
                file ? findsNothing : findsOneWidget,
              );
              var previous = -48.0;
              for (final icon in [
                SurgeIcons.editFilled,
                SurgeIcons.visibilityFilled,
                if (!file) SurgeIcons.sync,
                SurgeIcons.tune,
                if (!file) SurgeIcons.link,
                SurgeIcons.share,
                SurgeIcons.delete,
              ]) {
                final action = find.ancestor(
                  of: menuIcon(icon),
                  matching: find.byType(InkWell),
                );
                final rect = tester.getRect(action);
                expect(rect.height, greaterThanOrEqualTo(48));
                expect(rect.top, greaterThanOrEqualTo(previous));
                previous = rect.bottom;
              }
              expect(tester.getCenter(delete).dy + 24, lessThan(780));
              final divider = find.byWidgetPredicate(
                (w) => w is Divider && w.indent == 14,
              );
              final split = tester.getCenter(divider).dy;
              expect(
                split,
                greaterThan(tester.getCenter(find.byIcon(SurgeIcons.share)).dy),
              );
              expect(split, lessThan(tester.getCenter(delete).dy));
              await tester.tapAt(const Offset(5, 5));
              await tester.pumpAndSettle();
              expect(delete, findsNothing);
            }
            await tester.tap(actions.first);
            await tester.pumpAndSettle();
            await tester.tap(delete);
            await tester.pumpAndSettle();
            expect(find.text('Cancel'), findsOneWidget);
            await tester.tap(find.text('Cancel'));
            await tester.pumpAndSettle();
            expect(actions, findsNWidgets(5));
            expect(find.text('Subscription 0'), findsWidgets);
            expect(tester.takeException(), isNull);

            await tester.binding.setSurfaceSize(const Size(300, 285));
            await tester.pumpAndSettle();
            await tester.ensureVisible(actions.last);
            await tester.pumpAndSettle();
            await tester.tap(actions.last);
            await tester.pumpAndSettle();
            await tester.drag(
              find.byIcon(SurgeIcons.editFilled),
              const Offset(0, -260),
            );
            await tester.pumpAndSettle();
            expect(delete.hitTestable(), findsOneWidget);
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
            expect(delete, findsNothing);
          },
        );
      }
    });
  }
}
