import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/dashboard.dart';
import 'package:fl_clash/views/dashboard/dashboard_surface.dart';
import 'package:fl_clash/views/dashboard/widgets/network_overview_card.dart';
import 'package:fl_clash/views/dashboard/widgets/surge_dashboard_hero.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _ThemeCase = ({String name, SurgeTheme surge, ColorScheme scheme});

Iterable<_ThemeCase> _dashboardThemes() sync* {
  for (final spec in StaticThemeSpec.values) {
    yield (
      name: '${spec.preset.name} ${spec.brightness.name}',
      surge: SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
      scheme: spec.colorScheme,
    );
  }
  for (final variant in dynamicColorSchemeVariants) {
    for (final brightness in Brightness.values) {
      final scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF4CAF50),
        brightness: brightness,
        dynamicSchemeVariant: variant,
      );
      yield (
        name: '${variant.name} ${brightness.name}',
        surge: SurgeTheme.fromColorScheme(scheme),
        scheme: scheme,
      );
    }
  }
}

Widget _buildDashboardApp({
  required _ThemeCase theme,
  required DashboardSurfaceVariant variant,
}) {
  final textTheme = buildSlclashTextTheme();
  final typography = SurgeTypography.fromTextTheme(textTheme);
  return ProviderScope(
    key: ValueKey(variant),
    overrides: [
      uiAutoRefreshEnabledProvider.overrideWithValue(false),
      appForegroundProvider.overrideWithValue(true),
      currentPageLabelProvider.overrideWithValue(PageLabel.dashboard),
      profilesStreamProvider.overrideWith(
        (ref) => const Stream<List<Profile>>.empty(),
      ),
    ],
    child: MaterialApp(
      locale: const Locale('zh', 'CN'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.delegate.supportedLocales,
      theme: ThemeData(
        colorScheme: theme.scheme,
        textTheme: textTheme,
        extensions: [theme.surge, typography],
      ),
      home: const DashboardView(),
    ),
  );
}

Widget _directChildOf(WidgetTester tester, Finder finder) {
  Widget? child;
  tester.element(finder).visitChildren((element) {
    child ??= element.widget;
  });
  return child!;
}

BoxDecoration _outerCardDecoration(WidgetTester tester, Type cardType) {
  final container = tester.widget<Container>(
    find
        .descendant(of: find.byType(cardType), matching: find.byType(Container))
        .first,
  );
  return container.decoration! as BoxDecoration;
}

void main() {
  final themeCases = _dashboardThemes().toList();

  tearDown(() {
    debugDashboardSurfaceVariantOverride = null;
  });

  testWidgets('outbound card has no background pattern or long-press menu', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 450 / 160;
    await tester.pumpWidget(
      _buildDashboardApp(
        theme: themeCases.first,
        variant: DashboardSurfaceVariant.control,
      ),
    );
    await tester.pump();
    final fill = tester.widget<HeroActiveFill>(find.byType(HeroActiveFill));
    // Only inspect the layers between the content and its fill.
    tester.element(find.byWidget(fill.child)).visitAncestorElements((element) {
      expect(element.widget, isNot(isA<CustomPaint>()));
      return element.widget != fill;
    });
    await tester.longPress(find.byType(HeroActiveFill));
    await tester.pump();
    expect(find.byType(Dialog), findsNothing);
  });

  group('resolveDashboardSurfaceVariant', () {
    test('defaults to control when unset or non-profile', () {
      expect(
        resolveDashboardSurfaceVariant(rawValue: '', isProfileMode: false),
        DashboardSurfaceVariant.control,
      );
      expect(
        resolveDashboardSurfaceVariant(rawValue: '', isProfileMode: true),
        DashboardSurfaceVariant.control,
      );
      expect(
        resolveDashboardSurfaceVariant(rawValue: 'matte', isProfileMode: false),
        DashboardSurfaceVariant.control,
      );
      expect(
        resolveDashboardSurfaceVariant(
          rawValue: 'ambient',
          isProfileMode: false,
        ),
        DashboardSurfaceVariant.control,
      );
    });

    test('falls back to control for explicit control and invalid values', () {
      for (final raw in const [
        'control',
        'MATTE',
        'AMBIENT',
        'glass',
        'unknown',
        '123',
      ]) {
        expect(
          resolveDashboardSurfaceVariant(rawValue: raw, isProfileMode: true),
          DashboardSurfaceVariant.control,
          reason: 'rawValue="$raw" should resolve to control',
        );
      }
    });

    test('activates only matte for renewed builds', () {
      expect(
        resolveDashboardSurfaceVariant(rawValue: 'matte', isProfileMode: true),
        DashboardSurfaceVariant.matte,
      );
      expect(
        resolveDashboardSurfaceVariant(
          rawValue: ' ambient ',
          isProfileMode: true,
        ),
        DashboardSurfaceVariant.control,
      );
    });
  });

  group('DashboardSurface decorations', () {
    final radius = BorderRadius.circular(26);

    for (final themeCase in themeCases) {
      test('${themeCase.name}: control keeps original flat card surface', () {
        final decoration = DashboardSurface.cardDecoration(
          surge: themeCase.surge,
          brightness: themeCase.scheme.brightness,
          borderRadius: radius,
          variant: DashboardSurfaceVariant.control,
        );

        expect(decoration.color, themeCase.surge.card);
        expect(decoration.borderRadius, radius);
        expect(decoration.gradient, isNull);
        expect(decoration.boxShadow, isNull);
        final border = decoration.border! as Border;
        expect(border.isUniform, isTrue);
        expect(border.top.width, themeCase.surge.spacing.hairline);
        expect(border.top.color, themeCase.surge.separator);
      });

      test(
        '${themeCase.name}: matte uses subtle top-lit gradient and short contact shadow',
        () {
          final matte = DashboardSurface.cardDecoration(
            surge: themeCase.surge,
            brightness: themeCase.scheme.brightness,
            borderRadius: radius,
            variant: DashboardSurfaceVariant.matte,
          );
          expect(matte.color, themeCase.surge.card);
          expect(matte.borderRadius, radius);

          final border = matte.border! as Border;
          expect(border.isUniform, isTrue);
          expect(border.top.width, themeCase.surge.spacing.hairline);

          final gradient = matte.gradient! as LinearGradient;
          expect(gradient.begin, Alignment.topCenter);
          expect(gradient.end, Alignment.bottomCenter);
          expect(gradient.colors.length, 3);
          expect(
            gradient.colors.first.computeLuminance(),
            greaterThanOrEqualTo(gradient.colors.last.computeLuminance()),
          );

          final shadows = matte.boxShadow!;
          expect(shadows.length, 1);
          final shadow = shadows.single;
          expect(shadow.offset.dx, 0);
          expect(shadow.offset.dy, lessThanOrEqualTo(2.0));
          expect(
            shadow.offset.dy + shadow.blurRadius + shadow.spreadRadius,
            lessThanOrEqualTo(5.7),
          );
        },
      );
    }
  });

  group('DashboardView surface integration', () {
    for (final theme in themeCases) {
      testWidgets(
        '${theme.name}: preserves geometry and a flat page behind matte cards',
        (tester) async {
          addTearDown(tester.view.reset);
          tester.view
            ..physicalSize = const Size(1080, 2400)
            ..devicePixelRatio = 450 / 160
            ..viewPadding = const FakeViewPadding(top: 127)
            ..padding = const FakeViewPadding(top: 127);

          Future<({List<Rect> bounds, BoxDecoration card})> render(
            DashboardSurfaceVariant variant,
          ) async {
            debugDashboardSurfaceVariantOverride = variant;
            await tester.pumpWidget(
              _buildDashboardApp(theme: theme, variant: variant),
            );
            await tester.pump();
            expect(tester.takeException(), isNull, reason: variant.name);

            final card = _outerCardDecoration(tester, SurgeDashboardHero);
            expect(
              _outerCardDecoration(tester, SurgeNetworkOverviewCard),
              card,
              reason: variant.name,
            );
            final body = _directChildOf(
              tester,
              find.byType(DashboardBodySurface),
            );
            expect(body, isA<ColoredBox>());
            expect((body as ColoredBox).color, theme.surge.background);

            return (
              bounds: [
                tester.getRect(find.byType(SurgeDashboardHero)),
                tester.getRect(find.byType(SurgeNetworkOverviewCard)),
                tester.getRect(find.byType(SurgeSlidingSegmentedControl<Mode>)),
              ],
              card: card,
            );
          }

          final control = await render(DashboardSurfaceVariant.control);
          expect(control.card.gradient, isNull);
          expect(control.card.boxShadow, isNull);

          final matte = await render(DashboardSurfaceVariant.matte);
          expect(matte.bounds, control.bounds);
          expect(matte.card.gradient, isA<LinearGradient>());
          expect(matte.card.boxShadow, isNotEmpty);
        },
      );
    }
  });
}
