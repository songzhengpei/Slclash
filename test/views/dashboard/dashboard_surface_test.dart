import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/dashboard.dart';
import 'package:fl_clash/views/dashboard/dashboard_surface.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules_editor.dart';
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

Widget _buildDashboardApp({required _ThemeCase theme}) {
  final textTheme = buildSlclashTextTheme();
  final typography = SurgeTypography.fromTextTheme(textTheme);
  return ProviderScope(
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

void main() {
  final themeCases = _dashboardThemes().toList();

  group('DashboardSurface decorations', () {
    final radius = BorderRadius.circular(26);

    for (final themeCase in themeCases) {
      test(
        '${themeCase.name}: matte uses subtle top-lit gradient and short contact shadow',
        () {
          final matte = DashboardSurface.cardDecoration(
            surge: themeCase.surge,
            brightness: themeCase.scheme.brightness,
            borderRadius: radius,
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

  for (final theme in themeCases) {
    testWidgets(
      '${theme.name}: dashboard always renders the session panel and module editor',
      (tester) async {
        addTearDown(tester.view.reset);
        tester.view
          ..physicalSize = const Size(1080, 2400)
          ..devicePixelRatio = 450 / 160;
        await tester.pumpWidget(_buildDashboardApp(theme: theme));
        await tester.pump();
        expect(find.byType(DashboardBodySurface), findsOneWidget);
        expect(find.byType(HeroSessionPanel), findsOneWidget);
        expect(find.byType(DashboardModuleEditor), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
