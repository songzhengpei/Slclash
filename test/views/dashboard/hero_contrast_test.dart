import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/dashboard.dart';
import 'package:fl_clash/views/dashboard/hero_contrast.dart';
import 'package:fl_clash/views/dashboard/widgets/surge_dashboard_hero.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _ink = HeroContrast(profile: true, variant: 'ink');
const _control = HeroContrast(profile: true, variant: '');

double _whiteContrast(Color background) {
  final pixel = Color(background.toARGB32());
  return 1.05 / (pixel.computeLuminance() + 0.05);
}

void _checkTheme(String name, SurgeTheme theme) {
  test('$name keeps white labels readable', () {
    final semantic = theme.semantic;
    final state = semantic.state;
    expect(state.onHeroAction, Colors.white);
    for (final base in [state.heroStart, state.heroPause, state.heroStop]) {
      final original = _control.action(base);
      expect(original.begin, Alignment.topLeft);
      expect(original.end, Alignment.bottomRight);
      expect(original.colors, [base, Color.lerp(base, Colors.black, 0.16)]);
      final gradient = _ink.action(base);
      expect(gradient.begin, original.begin);
      expect(gradient.end, original.end);
      if (_whiteContrast(base) >= 4.85) {
        expect(gradient, original);
      }
      for (final color in gradient.colors) {
        expect(_whiteContrast(color), greaterThanOrEqualTo(4.7));
        for (final sheen in _ink.sheen.colors) {
          final loading = Color.alphaBlend(sheen, color);
          expect(_whiteContrast(loading), greaterThanOrEqualTo(4.7));
        }
      }
    }

    final active = semantic.dashboardDynamicActive;
    for (final surface in [
      semantic.dashboardInactive,
      active,
      Color.lerp(active, Colors.black, 0.16)!,
      semantic.paused,
    ]) {
      for (final onBlue in [true, false]) {
        for (final dynamicColor in [true, false]) {
          final pill = _ink.pill(onBlue: onBlue, dynamicColor: dynamicColor);
          final background = Color.alphaBlend(pill.background, surface);
          expect(_whiteContrast(background), greaterThanOrEqualTo(4.5));
        }
      }
    }
  });
}

void main() {
  test('only the exact profile flag selects ink', () {
    expect(heroContrast.ink, isFalse);
    expect(_ink.ink, isTrue);
    for (final value in ['', 'control', 'ink', 'INK', ' ink ', 'unknown']) {
      expect(HeroContrast(profile: false, variant: value).ink, isFalse);
      expect(HeroContrast(profile: true, variant: value).ink, value == 'ink');
    }
  });

  test('control keeps the original pill and loading overlays', () {
    for (final (onBlue, dynamicColor, fill, edge) in [
      (false, false, 0.18, 0.18),
      (false, true, 0.18, 0.18),
      (true, false, 0.18, 0.16),
      (true, true, 0.24, 0.28),
    ]) {
      final pill = _control.pill(onBlue: onBlue, dynamicColor: dynamicColor);
      expect(pill.background, Colors.white.withValues(alpha: fill));
      expect(pill.border, Colors.white.withValues(alpha: edge));
    }
    expect(_control.sheen.colors, [
      Colors.white.withValues(alpha: 0),
      Colors.white.withValues(alpha: 0.18),
      Colors.white.withValues(alpha: 0),
    ]);
  });

  for (final spec in StaticThemeSpec.values) {
    _checkTheme(
      '${spec.preset.name} ${spec.brightness.name}',
      SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
    );
  }
  for (final variant in dynamicColorSchemeVariants) {
    for (final brightness in Brightness.values) {
      _checkTheme(
        '${variant.name} ${brightness.name}',
        SurgeTheme.fromColorScheme(
          ColorScheme.fromSeed(
            seedColor: const Color(0xFF4CAF50),
            brightness: brightness,
            dynamicSchemeVariant: variant,
          ),
        ),
      );
    }
  }

  testWidgets('mounted dashboard retains start and disconnected decorations', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 450 / 160;
    final surge = SurgeTheme.light();
    final textTheme = buildSlclashTextTheme();
    await tester.pumpWidget(
      ProviderScope(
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
            colorScheme: StaticThemeSpec.blueWhiteLight.colorScheme,
            textTheme: textTheme,
            extensions: [surge, SurgeTypography.fromTextTheme(textTheme)],
          ),
          home: const DashboardView(),
        ),
      ),
    );
    await tester.pump();
    final hero = find.byType(SurgeDashboardHero);
    final boxes = tester
        .widgetList<DecoratedBox>(
          find.descendant(of: hero, matching: find.byType(DecoratedBox)),
        )
        .map((box) => box.decoration)
        .whereType<BoxDecoration>();
    final start = surge.semantic.state.heroStart;
    final button = boxes.singleWhere(
      (box) => box.gradient == _control.action(start),
    );
    expect(button.boxShadow!.single.color, start.withValues(alpha: 0.2));
    final pill = _control.pill(onBlue: false, dynamicColor: false);
    expect(
      boxes.where(
        (box) =>
            box.color == pill.background &&
            box.border == Border.all(color: pill.border),
      ),
      hasLength(1),
    );
  });
}
