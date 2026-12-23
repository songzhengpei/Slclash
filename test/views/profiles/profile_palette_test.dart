import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/profiles/profiles.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final themes = [
    for (final spec in StaticThemeSpec.values)
      (
        spec.colorScheme,
        SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
      ),
    for (final brightness in Brightness.values)
      ...[
        ColorScheme.fromSeed(seedColor: Colors.purple, brightness: brightness),
      ].map((scheme) => (scheme, SurgeTheme.fromColorScheme(scheme))),
  ];
  for (final (scheme, surge) in themes) {
    testWidgets('profile colors follow ${surge.family} ${surge.brightness}', (
      tester,
    ) async {
      debugRenewProfiles = true;
      addTearDown(() => debugRenewProfiles = null);
      await tester.binding.setSurfaceSize(const Size(384, 920));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final profiles = [
        for (final used in [40, 80, 95])
          Profile(
            id: used,
            label: 'Profile $used',
            url: 'https://example.invalid/$used',
            autoUpdateDuration: Duration.zero,
            subscriptionInfo: SubscriptionInfo(download: used, total: 100),
          ),
        const Profile(id: 1, label: 'Local', autoUpdateDuration: Duration.zero),
      ];
      final container = ProviderContainer(
        overrides: [
          profilesStateProvider.overrideWithValue(
            ProfilesState(profiles: profiles, currentProfileId: 40, columns: 1),
          ),
        ],
      );
      globalState.container = container;
      addTearDown(container.dispose);
      final text = buildSlclashTextTheme();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: const [AppLocalizations.delegate],
            theme: ThemeData(
              colorScheme: scheme,
              textTheme: text,
              extensions: [SurgeTypography.fromTextTheme(text), surge],
            ),
            home: const ProfilesView(),
          ),
        ),
      );
      final palette = surge.semantic.palette;
      for (final url in tester.widgetList<Text>(find.text('URL'))) {
        expect(url.style!.color, surge.textSecondary);
      }
      expect(find.text('URL'), findsNWidgets(3));
      expect(
        tester.widget<Text>(find.text('File')).style!.color,
        surge.textSecondary,
      );
      double centerY(Finder finder) => tester.getCenter(finder).dy;
      double paintedBaseline(Finder finder) {
        final box = tester.renderObject<RenderBox>(finder);
        return tester.getTopLeft(finder).dy +
            box.getDryBaseline(box.constraints, TextBaseline.alphabetic)!;
      }

      final selectedY = centerY(find.text('Profile 40').last);
      expect(
        paintedBaseline(find.text('URL').first),
        closeTo(paintedBaseline(find.text('Profile 40').last) + 1, .01),
      );
      expect(centerY(find.byIcon(SurgeIcons.confirm)), closeTo(selectedY, .01));
      expect(
        paintedBaseline(find.text('File')),
        closeTo(paintedBaseline(find.text('Local').last) + 1, .01),
      );
      Color? icon(IconData data) =>
          tester.widget<Icon>(find.byIcon(data)).color;
      expect(icon(SurgeIcons.confirm), palette.check);
      for (final data in [SurgeIcons.mediaCheck, SurgeIcons.hub]) {
        final entry = tester.widget<SlIcon>(find.byIcon(data));
        expect(entry.duotone, isFalse);
        expect(entry.color, palette.url);
      }
      expect(icon(SurgeIcons.chevronRight), palette.url);
      expect(icon(SurgeIcons.expand), palette.file);
      final bars = tester.widgetList<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bars.map((bar) => bar.color), [
        surge.primary,
        palette.paused,
        palette.latencyFailed,
      ]);
      expect(tester.takeException(), isNull);
    });
  }
}
