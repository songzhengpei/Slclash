import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/profiles/profiles.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(StaticThemeSpec spec, double scale) {
  final text = buildSlclashTextTheme();
  final profiles = List.generate(
    5,
    (id) => Profile(
      id: id,
      label: id == 0 ? 'Long profile name ' * 5 : 'Subscription $id',
      url: id == 3 ? '' : 'https://example.com',
      autoUpdateDuration: Duration.zero,
      subscriptionInfo: id == 0 || id == 3
          ? null
          : const SubscriptionInfo(download: 6, total: 10),
    ),
  );
  return ProviderScope(
    overrides: [
      profilesStateProvider.overrideWithValue(
        ProfilesState(profiles: profiles, currentProfileId: 0, columns: 1),
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: const [AppLocalizations.delegate],
      theme: ThemeData(
        colorScheme: spec.colorScheme,
        textTheme: text,
        extensions: [
          SurgeTypography.fromTextTheme(text),
          SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
        ],
      ),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: const ProfilesView(),
        ),
      ),
    ),
  );
}

void main() {
  for (final spec in [
    StaticThemeSpec.grayBlackLight,
    StaticThemeSpec.grayBlackDark,
  ]) {
    testWidgets(
      'profile list preserves selection, quota and action size ${spec.colorScheme.brightness}',
      (tester) async {
        debugRenewProfiles = true;
        globalState.container = ProviderContainer();
        addTearDown(globalState.container.dispose);
        addTearDown(() => debugRenewProfiles = null);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.binding.setSurfaceSize(const Size(384, 854));
        await tester.pumpWidget(_host(spec, 1));
        expect(find.byIcon(SurgeIcons.confirm), findsOneWidget);
        expect(find.text('URL'), findsNWidgets(4));
        expect(find.text('File'), findsOneWidget);
        final rows = find.byType(SurgeSelectableRow);
        expect(rows, findsNWidgets(5));
        final actions = find.descendant(
          of: rows,
          matching: find.byKey(const ValueKey('menu')),
        );
        expect(actions, findsNWidgets(5));
        expect(tester.getSize(actions.first), const Size.square(44));
        expect(tester.getSize(rows.first).height, 74);
        expect(tester.getSize(rows.last).height, 92);
        expect(tester.getBottomLeft(rows.last).dy, lessThan(790));
        final bars = tester.widgetList<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator),
        );
        expect(bars.map((bar) => bar.value), [.6, .6, .6]);
        expect(tester.widget<SurgeSelectableRow>(rows.first).selected, isTrue);
        await tester.tap(actions.at(1));
        await tester.pumpAndSettle();
        expect(find.byIcon(SurgeIcons.editFilled), findsOneWidget);
        expect(find.byIcon(SurgeIcons.link), findsOneWidget);
        expect(tester.widget<SurgeSelectableRow>(rows.first).selected, isTrue);
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
        expect(find.text('Show profile nodes'), findsOneWidget);
        final disclosure = find.ancestor(
          of: find.text('Show profile nodes'),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.expanded == false,
          ),
        );
        expect(disclosure, findsOneWidget);
        await tester.binding.setSurfaceSize(const Size(320, 854));
        await tester.pumpWidget(_host(spec, 2));
        expect(tester.takeException(), isNull);
        expect(tester.getSize(rows.last).height, greaterThan(92));
      },
    );
  }
}
