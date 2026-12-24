import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/hero_identity.dart';
import 'package:fl_clash/views/dashboard/widgets/hero_control_dock.dart';
import 'package:fl_clash/views/dashboard/widgets/hero_signal.dart';
import 'package:fl_clash/views/dashboard/widgets/hero_link_path.dart';
import 'package:fl_clash/views/dashboard/widgets/hero_living_surface.dart';
import 'package:fl_clash/views/dashboard/widgets/surge_dashboard_hero.dart';
import 'package:fl_clash/widgets/surge/surge_selection_lens.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrastRatio(Color foreground, Color background) {
  final fg = Color.alphaBlend(foreground, background);
  final l1 = fg.computeLuminance();
  final l2 = background.computeLuminance();
  return l1 > l2 ? (l1 + 0.05) / (l2 + 0.05) : (l2 + 0.05) / (l1 + 0.05);
}

void main() {
  test('dashboard glow gains 25% without changing its pulse', () {
    expect(HeroLivingPalette.bloomGain(0), 1.25);
    expect(HeroLivingPalette.bloomGain(.5), closeTo(1.32 * 1.25, 1e-6));
    expect(HeroLivingPalette.bloomGain(1), 1.25);
  });

  HeroSession resolve({
    bool active = false,
    bool paused = false,
    bool resuming = false,
    bool failed = false,
    HeroAction? action,
  }) => HeroSession.resolve(
    active: active,
    paused: paused,
    resuming: resuming,
    failed: failed,
    action: action,
  );

  test(
    'native confirmation cannot unlock a pending action or revive a failure',
    () {
      for (final active in [true, false]) {
        expect(
          resolve(active: active, action: HeroAction.start, failed: true),
          HeroSession.starting,
        );
        expect(
          resolve(active: active, action: HeroAction.stop, failed: true),
          HeroSession.stopping,
        );
        expect(
          resolve(active: active, action: HeroAction.pause, paused: true),
          HeroSession.pausing,
        );
        expect(
          resolve(active: active, paused: true, resuming: true, failed: true),
          HeroSession.resuming,
        );
      }
      expect(resolve(paused: true, failed: true), HeroSession.paused);
      expect(resolve(active: true, paused: true), HeroSession.active);
      expect(resolve(active: true, failed: true), HeroSession.active);
      expect(resolve(failed: true), HeroSession.failed);
      expect(resolve(), HeroSession.idle);
    },
  );

  for (final starting in [false, true]) {
    testWidgets(
      'late native snapshot does not flash old state, start=$starting',
      (tester) async {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        final runtime = container.read(runTimeProvider.notifier);
        runtime.value = starting ? null : 300;
        HeroAction? pending = starting ? HeroAction.start : HeroAction.stop;
        HeroSession visible() =>
            resolve(active: container.read(isStartProvider), action: pending);
        final done = waitForHeroSnapshot(
          container,
          starting: starting,
        ).then((_) => pending = null);
        await tester.pump(const Duration(milliseconds: 9));
        expect(
          visible(),
          starting ? HeroSession.starting : HeroSession.stopping,
        );
        runtime.value = starting ? 0 : null;
        // Standalone Riverpod containers schedule refresh and auto-disposal
        // on zero-duration timers, not on the widget tree's frame callback.
        await tester.pump(Duration.zero);
        expect(pending, isNull);
        await done;
        expect(visible(), starting ? HeroSession.active : HeroSession.idle);
        await tester.pump(Duration.zero);
      },
    );

    testWidgets('unconfirmed action returns to native truth, start=$starting', (
      tester,
    ) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(runTimeProvider.notifier).value = starting ? null : 300;
      var locked = true;
      final done = waitForHeroSnapshot(
        container,
        starting: starting,
      ).then((_) => locked = false);
      await tester.pump(const Duration(milliseconds: 251));
      await done;
      expect(locked, isFalse);
      expect(container.read(isStartProvider), !starting);
      await tester.pump(Duration.zero);
    });
  }

  testWidgets(
    'a confirmed smart pause settles start without waiting for RUNNING',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      var locked = true;
      final done = waitForHeroSnapshot(
        container,
        starting: true,
      ).then((_) => locked = false);
      container.read(isSmartStoppedProvider.notifier).set(true);
      await tester.pump(Duration.zero);
      expect(locked, isFalse);
      await done;
    },
  );

  test('only current start errors before a core connection qualify', () {
    final attempt = HeroStartAttempt();
    bool failed({
      bool current = true,
      bool active = false,
      bool paused = false,
    }) => attempt.failed(current: current, active: active, paused: paused);
    attempt.observe(CoreStatus.disconnected);
    expect(failed(), isFalse);
    attempt.observe(CoreStatus.connecting);
    expect(failed(), isFalse);
    attempt.observe(CoreStatus.disconnected);
    expect(failed(), isTrue);
    expect(failed(current: false), isFalse);
    expect(failed(active: true), isFalse);
    expect(failed(paused: true), isFalse);
    attempt.observe(CoreStatus.connecting);
    expect(failed(), isFalse);
    attempt.observe(CoreStatus.connected);
    // A later disconnect, e.g. cancelling VPN permission, is not a preload error.
    attempt.observe(CoreStatus.disconnected);
    expect(failed(), isFalse);
  });

  test('English differentiates manual stop, smart pause and retry', () async {
    final labels = await AppLocalizations.load(const Locale('en'));
    expect(HeroSession.active.button(labels, false), 'Stop');
    expect(HeroSession.stopping.status(labels, false), 'Stopping');
    expect(HeroSession.paused.status(labels, false), 'Paused');
    expect(HeroSession.resuming.status(labels, false), 'Resuming');
    expect(HeroSession.failed.button(labels, false), 'Retry');
  });

  test(
    'calm ceramic outer surface keeps consistent theme ink across states',
    () {
      for (final spec in StaticThemeSpec.values) {
        final surge = SurgeTheme.fromColors(
          spec.colors,
          stateColors: spec.stateColors,
        );
        for (final state in HeroLinkState.values) {
          expect(
            HeroLivingSurface.usesLightInk(state, spec.brightness),
            spec.brightness == Brightness.dark,
          );
          expect(
            HeroLivingSurface.primaryInk(state, spec.brightness, surge),
            surge.textPrimary,
          );
          expect(
            HeroLivingSurface.secondaryInk(state, spec.brightness, surge),
            surge.textSecondary,
          );
        }
      }
    },
  );

  test(
    'outer ceramic card and mineral status capsule meet WCAG contrast across themes',
    () {
      for (final spec in StaticThemeSpec.values) {
        final surge = SurgeTheme.fromColors(
          spec.colors,
          stateColors: spec.stateColors,
        );
        for (final state in [
          HeroLinkState.idle,
          HeroLinkState.active,
          HeroLinkState.paused,
          HeroLinkState.failed,
        ]) {
          final palette = HeroLivingPalette.resolve(
            state: state,
            brightness: spec.brightness,
            surge: surge,
            scheme: spec.colorScheme,
          );
          final primary = HeroLivingSurface.primaryInk(
            state,
            spec.brightness,
            surge,
          );
          final secondary = HeroLivingSurface.secondaryInk(
            state,
            spec.brightness,
            surge,
          );
          for (final surface in [palette.baseTop, palette.baseBottom]) {
            expect(
              _contrastRatio(primary, surface),
              greaterThanOrEqualTo(7.0),
              reason:
                  '${spec.preset.name} ${spec.brightness.name} $state primary',
            );
            expect(
              _contrastRatio(secondary, surface),
              greaterThanOrEqualTo(4.5),
              reason:
                  '${spec.preset.name} ${spec.brightness.name} $state secondary',
            );
          }

          final capsule = HeroStatusCapsulePalette.resolve(
            state: state,
            brightness: spec.brightness,
            surge: surge,
          );
          for (final bg in [capsule.bgTop, capsule.bgBottom]) {
            expect(
              _contrastRatio(capsule.titleInk, bg),
              greaterThanOrEqualTo(7.0),
              reason: '${spec.brightness.name} $state capsule title',
            );
            expect(
              _contrastRatio(capsule.secondaryInk, bg),
              // The classic amber sky is a non-text glyph.
              greaterThanOrEqualTo(state == HeroLinkState.paused ? 3 : 4.5),
              reason: '${spec.brightness.name} $state capsule secondary',
            );
          }
        }
      }
    },
  );

  final layout = DashboardResponsiveLayout.fromViewport(
    viewportWidth: 384,
    viewportHeight: 870,
    textScaler: TextScaler.noScaling,
  );
  Widget host(
    Widget child, {
    bool reduced = true,
    Locale locale = const Locale('zh', 'CN'),
    double width = 384,
    double scale = 1,
    int? elapsed,
    List<Group> groups = const [],
    String selected = '',
    List<ConnectivityResult> network = const [ConnectivityResult.wifi],
    StaticThemeSpec spec = StaticThemeSpec.grayBlackLight,
  }) {
    final text = buildSlclashTextTheme();
    return ProviderScope(
      key: ValueKey((network, elapsed, spec)),
      overrides: [
        isMobileViewProvider.overrideWithValue(true),
        groupsProvider.overrideWithBuild((_, _) => groups),
        selectedProxyNameProvider.overrideWith((_, _) => selected),
        runTimeProvider.overrideWithBuild((_, _) => elapsed),
        connectivityResultsProvider.overrideWithBuild((_, _) => network),
        profilesStreamProvider.overrideWith(
          (_) => Stream.value(const <Profile>[]),
        ),
        currentProfileProvider.overrideWithValue(null),
        currentGroupsStateProvider.overrideWithValue(
          GroupsState(value: groups),
        ),
      ],
      child: MaterialApp(
        locale: locale,
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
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
          body: MediaQuery(
            data: MediaQueryData(
              disableAnimations: reduced,
              size: Size(width, 870),
              textScaler: TextScaler.linear(scale),
            ),
            child: SingleChildScrollView(
              child: SizedBox(width: width - 36, child: child),
            ),
          ),
        ),
      ),
    );
  }

  test('ambient light separates idle gray, active pine and pause amber', () {
    for (final spec in [
      StaticThemeSpec.grayBlackLight,
      StaticThemeSpec.grayBlackDark,
    ]) {
      final surge = SurgeTheme.fromColors(
        spec.colors,
        stateColors: spec.stateColors,
      );
      Color glow(HeroLinkState state) => HeroLivingPalette.resolve(
        state: state,
        brightness: spec.brightness,
        surge: surge,
        scheme: spec.colorScheme,
      ).bloom;
      final idle = HSLColor.fromColor(glow(HeroLinkState.idle));
      final active = HSLColor.fromColor(glow(HeroLinkState.active));
      expect(idle.saturation, lessThan(.06));
      expect(active.hue, inInclusiveRange(155, 190));
      expect(glow(HeroLinkState.paused), const Color(0xFFE99C32));
    }
  });

  test('ambient and status inks follow the active semantic palette', () {
    for (final b in Brightness.values) {
      final dynamicScheme = ColorScheme.fromSeed(
        seedColor: Colors.deepOrange,
        brightness: b,
      );
      for (final (theme, scheme) in [
        (SurgeTheme.fromColorScheme(dynamicScheme), dynamicScheme),
        for (final spec in StaticThemeSpec.values.where(
          (s) => s.brightness == b,
        ))
          (
            SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
            spec.colorScheme,
          ),
      ]) {
        final palette = theme.semantic.palette;
        for (final (state, accent, light) in [
          (HeroLinkState.idle, palette.idle, palette.idleGlow),
          (HeroLinkState.active, palette.connected, palette.connectedGlow),
          (HeroLinkState.paused, palette.pausedMark, palette.pausedGlow),
          (HeroLinkState.failed, palette.latencyFailed, palette.latencyFailed),
        ]) {
          final surface = HeroLivingPalette.resolve(
            state: state,
            brightness: b,
            surge: theme,
            scheme: scheme,
          );
          expect(surface.bloom, light);
          final strip = HeroStatusCapsulePalette.resolve(
            state: state,
            brightness: b,
            surge: theme,
          );
          if (state == HeroLinkState.paused) {
            final dark = b == Brightness.dark;
            final mark = dark
                ? const Color(0xFFF6B856)
                : const Color(0xFFB06E12);
            expect(strip.medallionInk, mark);
            expect(strip.secondaryInk, mark);
            expect(
              strip.titleInk,
              dark ? const Color(0xFFFFF5E6) : const Color(0xFF6B3A07),
            );
            expect(
              strip.bgTop,
              dark ? const Color(0xFF40321F) : const Color(0xFFFFEBC6),
            );
            expect(strip.bgBottom, strip.bgTop);
            expect(_contrastRatio(mark, strip.bgTop), greaterThanOrEqualTo(3));
            expect(
              _contrastRatio(strip.titleInk, strip.bgTop),
              greaterThanOrEqualTo(7),
            );
            continue;
          }
          final backgrounds = [strip.bgTop, strip.bgBottom];
          final weakest = backgrounds.reduce(
            (a, c) =>
                _contrastRatio(accent, a) < _contrastRatio(accent, c) ? a : c,
          );
          expect(strip.medallionInk, theme.readableInk(accent, weakest));
          for (final background in backgrounds) {
            expect(
              _contrastRatio(strip.titleInk, background),
              greaterThanOrEqualTo(7),
            );
            expect(
              _contrastRatio(strip.medallionInk, background),
              greaterThanOrEqualTo(4.5),
            );
          }
        }
      }
    }
  });

  test('gray black strip reserves pine for a confirmed connection', () {
    for (final spec in [
      StaticThemeSpec.grayBlackLight,
      StaticThemeSpec.grayBlackDark,
    ]) {
      final surge = SurgeTheme.fromColors(
        spec.colors,
        stateColors: spec.stateColors,
      );
      HeroStatusCapsulePalette palette(HeroLinkState state) =>
          HeroStatusCapsulePalette.resolve(
            state: state,
            brightness: spec.brightness,
            surge: surge,
          );
      final idle = palette(HeroLinkState.idle);
      expect(HSLColor.fromColor(idle.medallionInk).saturation, lessThan(.08));
      expect(idle.medallionInk, surge.semantic.palette.idle);
      expect(idle.bgTop, isNot(palette(HeroLinkState.active).bgTop));
      final active = palette(HeroLinkState.active);
      for (final ink in [active.titleInk, active.medallionInk]) {
        expect(ink.b, greaterThan(ink.r));
        expect(ink.g, greaterThan(ink.b));
      }
      expect(palette(HeroLinkState.changing).medallionInk, idle.medallionInk);
      final paused = palette(HeroLinkState.paused);
      expect(paused.medallionInk, surge.semantic.palette.pausedMark);
    }
  });

  testWidgets('fixed ambient lighting leaves the status strip passive', (
    tester,
  ) async {
    var starts = 0;
    await tester.pumpWidget(
      host(
        HeroSessionPanel(
          layout: layout,
          session: HeroSession.idle,
          profileLabel: '订阅',
          mode: Mode.rule,

          onChangeMode: (_) {},
          onAction: () => starts++,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final strip = find.byType(HeroStatusGlassCapsule);
    expect(
      find.descendant(of: strip, matching: find.byType(GestureDetector)),
      findsNothing,
    );
    await tester.tapAt(tester.getCenter(strip));
    await tester.longPressAt(tester.getCenter(strip));
    await tester.pumpAndSettle();
    expect(starts, 0);
    final mode = tester.widget<HeroModeSegmentedControl>(
      find.byType(HeroModeSegmentedControl),
    );
    expect(mode.plate!.a, closeTo(.64, .001));
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(HeroSignal), findsOneWidget);
    final button = find.ancestor(
      of: find.text('启动'),
      matching: find.byType(SurgePressable),
    );
    expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
    await tester.tap(find.text('启动'));
    expect(starts, 1);
  });

  testWidgets(
    'narrow actions extend for breathing dots without moving their right edge',
    (tester) async {
      final narrow = DashboardResponsiveLayout.fromViewport(
        viewportWidth: 320,
        viewportHeight: 870,
        textScaler: TextScaler.noScaling,
      );
      Rect? first;
      double? previous;
      for (final phase in HeroSession.values) {
        await tester.pumpWidget(
          host(
            HeroSessionPanel(
              layout: narrow,
              session: phase,
              profileLabel: '跨区域订阅 · 长期套餐 02',
              mode: Mode.rule,

              onChangeMode: (_) {},
              onAction: () {},
            ),
            width: 320,
            reduced: false,
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        final action = find.byType(SurgePressable).at(1);
        final rect = tester.getRect(action);
        first ??= rect;
        expect(rect.right, first.right);
        expect(rect.top, first.top);
        final target = phase.busy ? 84.0 : 76.0;
        if (previous != null && previous != target) {
          expect(rect.width, inExclusiveRange(76, 84));
        }
        previous = target;
        expect(rect.height, greaterThanOrEqualTo(44));
        final visual = find.descendant(
          of: action,
          matching: find.byType(AnimatedContainer),
        );
        expect(tester.getSize(visual).height, 26);
        expect(
          (tester.getCenter(visual) - rect.center).distance,
          lessThan(.01),
        );
        expect(tester.widget<SurgePressable>(action).enabled, !phase.busy);
        expect(
          find.descendant(
            of: action,
            matching: find.byType(CircularProgressIndicator),
          ),
          findsNothing,
        );
        await tester.pump(const Duration(milliseconds: 250));
        final content = find.descendant(of: action, matching: find.byType(Row));
        final settled = tester.getRect(action);
        expect(settled.width, target);
        expect(tester.getCenter(content).dx, closeTo(settled.center.dx, .1));
        final caption = find.descendant(
          of: action,
          matching: find.byType(Text),
        );
        expect(
          tester.getCenter(caption).dx,
          closeTo(settled.center.dx - (phase.busy ? 12.5 : 0), .1),
        );
        expect(tester.widget<Text>(caption).style!.fontSize, 15);
        expect(tester.widget<Text>(caption).style!.fontWeight, FontWeight.w600);
        final dots = find.descendant(
          of: action,
          matching: find.byType(HeroSignalMotion),
        );
        expect(dots, phase.busy ? findsOneWidget : findsNothing);
        if (phase.busy) {
          expect(tester.getSize(dots).width, 20);
          expect(
            tester.getRect(dots).left - tester.getRect(caption).right,
            closeTo(5, .1),
          );
        }
        expect(
          tester.widget<HeroSignal>(find.byType(HeroSignal)).state,
          isNot(HeroLinkState.changing),
        );
      }
    },
  );

  testWidgets(
    'HeroModeSegmentedControl keeps the solid mode thumb centered without SurgeSelectionLens or BackdropFilter',
    (tester) async {
      final textTheme = buildSlclashTextTheme();
      for (final spec in [
        StaticThemeSpec.grayBlackLight,
        StaticThemeSpec.grayBlackDark,
      ]) {
        for (final direction in [TextDirection.ltr, TextDirection.rtl]) {
          var selected = Mode.rule;
          final taps = <Mode>[];
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(
                colorScheme: spec.colorScheme,
                textTheme: textTheme,
                extensions: [
                  SurgeTheme.fromColors(
                    spec.colors,
                    stateColors: spec.stateColors,
                  ),
                  SurgeTypography.fromTextTheme(textTheme),
                ],
              ),
              home: Directionality(
                textDirection: direction,
                child: Center(
                  child: SizedBox(
                    width: 306,
                    child: StatefulBuilder(
                      builder: (context, setState) => HeroModeSegmentedControl(
                        value: selected,
                        items: const [
                          SurgeSegmentedItem(value: Mode.rule, label: 'Rule'),
                          SurgeSegmentedItem(
                            value: Mode.direct,
                            label: 'Direct',
                          ),
                          SurgeSegmentedItem(
                            value: Mode.global,
                            label: 'Global',
                          ),
                        ],
                        onChanged: (mode) {
                          setState(() => selected = mode);
                          taps.add(mode);
                        },
                        hitHeight: 44,
                        trackHeight: 36,
                        outerRadius: 13,
                        thumbRadius: 10,
                        padding: const EdgeInsets.all(3),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );

          final control = find.byType(HeroModeSegmentedControl);
          final thumb = find
              .descendant(of: control, matching: find.byType(DecoratedBox))
              .last;
          expect(find.byType(SurgeSelectionLens), findsNothing);
          expect(find.byType(BackdropFilter), findsNothing);
          expect(tester.getSize(control), const Size(306, 44));
          expect(tester.getSize(thumb), const Size(100, 30));

          await tester.tap(find.text('Global'));
          await tester.pumpAndSettle();
          expect(taps, [Mode.global]);
          expect(
            tester.getCenter(thumb).dx,
            closeTo(tester.getCenter(find.text('Global')).dx, 0.5),
          );
          expect(
            tester.getCenter(thumb).dy,
            closeTo(tester.getCenter(find.text('Global')).dy, 0.5),
          );

          final thumbBox =
              tester.widget<DecoratedBox>(thumb).decoration as BoxDecoration;
          expect(
            thumbBox.color,
            spec.brightness == Brightness.dark
                ? const Color(0xFF3B3C3F)
                : Colors.white,
          );
          expect(thumbBox.boxShadow, isNull);
          expect(thumbBox.gradient, isNull);
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  testWidgets('all sessions keep the same dock geometry', (tester) async {
    for (final (width, scale) in [(384.0, 1.0), (320.0, 2.0)]) {
      final metrics = DashboardResponsiveLayout.fromViewport(
        viewportWidth: width,
        viewportHeight: 870,
        textScaler: TextScaler.linear(scale),
      );
      Rect? reference;
      for (final session in HeroSession.values) {
        await tester.pumpWidget(
          host(
            HeroSessionPanel(
              layout: metrics,
              session: session,
              profileLabel: '订阅',
              mode: Mode.rule,

              onChangeMode: (_) {},
              onAction: () {},
            ),
            width: width,
            scale: scale,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final strip = tester.getRect(find.byType(HeroStatusGlassCapsule));
        expect(strip.height, closeTo(metrics.controlRowHeight, .01));
        reference ??= strip;
        expect(strip, reference);
        expect(find.byType(HeroSignal), findsOneWidget);
        expect(find.byType(HeroIdentityMark), findsNothing);
      }
    }
  });

  testWidgets(
    'living surface and status capsule share selection duration without filters',
    (tester) async {
      Widget buildScene(HeroLinkState state) => HeroLivingSurface(
        state: state,
        child: HeroStatusGlassCapsule(
          state: state,
          builder: (_, _) => const SizedBox(height: 26),
        ),
      );

      // Keep the same app theme throughout the session transition.
      final session = ValueNotifier(HeroLinkState.idle);
      addTearDown(session.dispose);
      await tester.pumpWidget(
        host(
          ValueListenableBuilder(
            valueListenable: session,
            builder: (_, state, _) => buildScene(state),
          ),
          reduced: false,
        ),
      );
      final surfaceState = tester.state<HeroLivingSurfaceState>(
        find.byType(HeroLivingSurface),
      );
      final capsuleState = tester.state<HeroStatusGlassCapsuleState>(
        find.byType(HeroStatusGlassCapsule),
      );
      expect(find.byType(BackdropFilter), findsNothing);
      expect(surfaceState.debugIsTransitionAnimating, isFalse);
      expect(capsuleState.debugIsAnimating, isFalse);

      expect(HeroLivingSurface.transitionDuration, SurgeDurations.selection);
      session.value = HeroLinkState.active;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(surfaceState.debugIsTransitionAnimating, isTrue);
      expect(capsuleState.debugIsAnimating, isTrue);

      await tester.pump(const Duration(milliseconds: 41));
      expect(surfaceState.debugIsTransitionAnimating, isFalse);
      expect(capsuleState.debugIsAnimating, isFalse);

      // Reduced motion disables transition animations immediately.
      session.value = HeroLinkState.paused;
      await tester.pumpWidget(
        host(
          ValueListenableBuilder(
            valueListenable: session,
            builder: (_, state, _) => buildScene(state),
          ),
          reduced: true,
        ),
      );
      expect(surfaceState.debugIsTransitionAnimating, isFalse);
      expect(capsuleState.debugIsAnimating, isFalse);
    },
  );

  testWidgets('arrival light only follows a new connection once', (
    tester,
  ) async {
    Future<void> show(
      HeroLinkState state, {
      bool reduced = false,
      bool stopping = false,
    }) {
      // Keep Riverpod's own frame callbacks out of the ticker assertion.
      final app =
          host(
                HeroLivingSurface(
                  state: state,
                  disconnecting: stopping,
                  child: const SizedBox(height: 80),
                ),
                reduced: reduced,
              )
              as ProviderScope;
      return tester.pumpWidget(app.child);
    }

    await show(HeroLinkState.active);
    final surface = tester.state<HeroLivingSurfaceState>(
      find.byType(HeroLivingSurface),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(surface.debugArrivalProgress, 0);
    await show(HeroLinkState.idle);
    await show(HeroLinkState.active);
    await tester.pump(const Duration(milliseconds: 1200));
    expect(surface.debugArrivalProgress, closeTo(.5, .001));
    await show(HeroLinkState.active);
    await tester.pump(const Duration(milliseconds: 1200));
    expect(surface.debugArrivalProgress, 1);
    // Flutter completes a forward simulation on the first tick past its duration.
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.hasRunningAnimations, isFalse);
    await show(HeroLinkState.idle, stopping: true);
    await show(HeroLinkState.active);
    await tester.pump(const Duration(milliseconds: 500));
    expect(surface.debugArrivalProgress, 0);
    await show(HeroLinkState.paused);
    await show(HeroLinkState.active, reduced: true);
    await tester.pump(const Duration(milliseconds: 500));
    expect(surface.debugArrivalProgress, 0);
  });

  testWidgets('paused hero keeps clean reflow across narrow and large scales', (
    tester,
  ) async {
    for (final width in [320.0, 384.0]) {
      for (final scale in [1.2, 1.3, 1.5, 2.0]) {
        final large = DashboardResponsiveLayout.fromViewport(
          viewportWidth: width,
          viewportHeight: 870,
          textScaler: TextScaler.linear(scale),
        );
        await tester.pumpWidget(
          host(
            HeroSessionPanel(
              layout: large,
              session: HeroSession.paused,
              profileLabel:
                  'Example multi-region subscription with a long name',
              mode: Mode.rule,

              onChangeMode: (_) {},
              onAction: () {},
            ),
            width: width,
            scale: scale,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final status = tester.getRect(find.text('智能暂停'));
        final strip = tester.getRect(find.byType(HeroSignal));
        expect(find.text('出站流量'), findsNothing);
        expect(find.text('Rule Mode'), findsNothing);
        expect(status.left, closeTo(strip.left + 34, .1));
        expect(status.right, lessThanOrEqualTo(strip.right - 35.5));
        expect(large.controlRowHeight, greaterThanOrEqualTo(20 * scale));
      }
    }
  });

  testWidgets('narrow session changes keep the control dock in place', (
    tester,
  ) async {
    for (final scale in [1.1, 1.15, 1.2]) {
      final narrow = DashboardResponsiveLayout.fromViewport(
        viewportWidth: 320,
        viewportHeight: 870,
        textScaler: TextScaler.linear(scale),
      );
      double? dockTop;
      for (final mode in [Mode.rule, Mode.direct, Mode.global]) {
        for (final (session, label) in [
          (HeroSession.paused, '智能暂停'),
          (HeroSession.active, '已连接'),
          (HeroSession.failed, '连接失败'),
          (HeroSession.paused, '智能暂停'),
          (HeroSession.resuming, '智能暂停'),
        ]) {
          await tester.pumpWidget(
            host(
              HeroSessionPanel(
                layout: narrow,
                session: session,
                profileLabel: '跨区域长名称订阅 · 新加坡与香港中转及自动切换 07',
                mode: mode,

                onChangeMode: (_) {},
                onAction: () {},
              ),
              width: 320,
              scale: scale,
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          final strip = tester.getRect(find.byType(HeroSignal));
          final status = tester.getRect(find.text(label).last);
          expect(status.left, closeTo(strip.left + 34, .1));
          expect(status.right, lessThanOrEqualTo(strip.right - 35.5));
          final y = tester.getRect(find.byType(HeroControlDock)).top;
          dockTop ??= y;
          expect(y, closeTo(dockTop, .1));
        }
      }
    }
  });

  testWidgets('narrow English keeps status between the badge and sky', (
    tester,
  ) async {
    for (final scale in [1.2, 2.0]) {
      await tester.pumpWidget(
        host(
          HeroSessionPanel(
            layout: DashboardResponsiveLayout.fromViewport(
              viewportWidth: 320,
              viewportHeight: 870,
              textScaler: TextScaler.linear(scale),
            ),
            session: HeroSession.idle,
            profileLabel: 'Example',
            mode: Mode.global,

            onChangeMode: (_) {},
            onAction: () {},
          ),
          width: 320,
          scale: scale,
          locale: const Locale('en'),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final status = tester.getRect(find.text('Disconnected'));
      expect(find.text('Global Mode'), findsNothing);
      final strip = tester.getRect(find.byType(HeroSignal));
      expect(status.left, closeTo(strip.left + 34, .1));
      expect(status.right, lessThanOrEqualTo(strip.right - 35.5));
    }
  });

  testWidgets(
    'network transport and elapsed time never reach the status strip',
    (tester) async {
      const wifi = [ConnectivityResult.wifi, ConnectivityResult.vpn];
      const vpn = [ConnectivityResult.vpn];
      const mobile = [ConnectivityResult.mobile];
      const none = [ConnectivityResult.none];
      double? panelHeight;
      for (final (session, network) in [
        (HeroSession.idle, wifi),
        (HeroSession.starting, vpn),
        (HeroSession.active, mobile),
        (HeroSession.active, wifi),
        (HeroSession.paused, none),
        (HeroSession.resuming, vpn),
      ]) {
        await tester.pumpWidget(
          host(
            HeroSessionPanel(
              layout: layout,
              session: session,
              profileLabel: 'Example',
              mode: Mode.rule,

              onChangeMode: (_) {},
              onAction: () {},
            ),
            elapsed: const Duration(
              hours: 28,
              minutes: 2,
              seconds: 5,
            ).inMilliseconds,
            network: network,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        // The strip states the confirmed link only. Transport and the session
        // clock are secondary facts and are no longer surfaced anywhere in the
        // hero, so no session state can imply a running VPN from either.
        for (final absent in ['Wi-Fi', '移动网络', '接入未知', '无网络', '28时2分']) {
          expect(
            find.text(absent),
            findsNothing,
            reason: '$session must not surface "$absent"',
          );
        }

        final height = tester.getSize(find.byType(HeroSessionPanel)).height;
        panelHeight ??= height;
        expect(height, closeTo(panelHeight, .1));
        expect(height, inInclusiveRange(214, 240));
      }
    },
  );

  testWidgets(
    'status, action and remaining long-name space stay synchronized',
    (tester) async {
      const name = 'Example multi-region subscription with a long name';
      double? width;
      var taps = 0;
      for (final (phase, status, button, mark) in [
        (HeroSession.idle, '未连接', '启动', HeroLinkState.idle),
        (HeroSession.starting, '未连接', '启动', HeroLinkState.idle),
        (HeroSession.active, '已连接', '停止', HeroLinkState.active),
        (HeroSession.stopping, '已连接', '停止', HeroLinkState.active),
        (HeroSession.pausing, '已连接', '暂停', HeroLinkState.active),
        (HeroSession.paused, '智能暂停', '恢复', HeroLinkState.paused),
        (HeroSession.resuming, '智能暂停', '恢复', HeroLinkState.paused),
        (HeroSession.failed, '连接失败', '重试', HeroLinkState.failed),
      ]) {
        await tester.pumpWidget(
          host(
            HeroSessionPanel(
              layout: layout,
              session: phase,
              profileLabel: name,
              mode: Mode.rule,

              onChangeMode: (_) {},
              onAction: () => taps++,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.widget<HeroSignal>(find.byType(HeroSignal)).state, mark);
        expect(find.text(status), findsOneWidget);
        final arrow = find.byIcon(SurgeIcons.expand).first;
        expect(tester.widget<Icon>(arrow).size, layout.geometry(14));
        final profile = find.byTooltip(name);
        // A truncated name may lose a whole glyph. Measure its allocated slot.
        final selector = find.byType(SurgePressable).first;
        width ??= tester.getSize(selector).width;
        expect(
          tester.getSize(selector).width,
          closeTo(width - (phase.busy ? 8 : 0), .1),
        );
        final visual = find.descendant(
          of: find.byType(SurgePressable).at(1),
          matching: find.byType(AnimatedContainer),
        );
        final background =
            (tester.widget<AnimatedContainer>(visual).decoration!
                    as BoxDecoration)
                .color!;
        final ink = tester.widget<Text>(find.text(button).first).style!.color!;
        expect(background, switch (mark) {
          HeroLinkState.idle => const Color(0xFF00735A),
          HeroLinkState.paused => const Color(0xFFFFC15C),
          _ => const Color(0xFFBD2943),
        });
        expect(
          ink,
          mark == HeroLinkState.paused ? const Color(0xFF502B03) : Colors.white,
        );
        expect(_contrastRatio(ink, background), greaterThanOrEqualTo(4.5));
        expect(
          tester.getRect(arrow).left - tester.getRect(profile).right,
          closeTo(6, .1),
        );
        expect(
          tester
              .widget<EmojiText>(find.byType(EmojiText).first)
              .style!
              .fontSize,
          19,
        );
        final before = taps;
        if (phase == HeroSession.active) {
          final style = tester.widget<Text>(find.text(status)).style!;
          expect(style.fontSize, 15);
          expect(style.fontWeight, FontWeight.w500);
          await tester.tap(find.text(status));
          await tester.tapAt(tester.getCenter(find.byType(HeroSignal)));
          expect(taps, before);
        }
        await tester.tap(find.text(button).first, warnIfMissed: false);
        expect(taps, phase.busy ? before : before + 1);
      }
    },
  );

  testWidgets(
    'control dock puts zero-jitter mode above group/node and opens both sheets',
    (tester) async {
      const groupName = '自动选择';
      const nodeName = '新加坡 01';
      final modeTaps = <Mode>[];
      for (final session in [
        HeroSession.idle,
        HeroSession.active,
        HeroSession.paused,
      ]) {
        modeTaps.clear();
        await tester.pumpWidget(
          host(
            HeroSessionPanel(
              layout: layout,
              session: session,
              profileLabel: '示例订阅',
              mode: Mode.rule,

              onChangeMode: modeTaps.add,
              onAction: () {},
            ),
            groups: const [Group(name: groupName, type: GroupType.Selector)],
            selected: nodeName,
          ),
        );
        await tester.pumpAndSettle();
        globalState.container = ProviderScope.containerOf(
          tester.element(find.byType(HeroSessionPanel)),
        );

        // Hero uses zero-jitter sculpted mode control and status glass capsule
        // with no BackdropFilter or SurgeSelectionLens in any state.
        expect(find.byType(HeroStatusGlassCapsule), findsOneWidget);
        expect(find.byType(HeroModeSegmentedControl), findsOneWidget);
        expect(find.byType(SurgeSelectionLens), findsNothing);
        expect(find.byType(BackdropFilter), findsNothing);

        final ruleRect = tester.getRect(find.text('规则'));
        final directRect = tester.getRect(find.text('直连'));
        final globalRect = tester.getRect(find.text('全局'));
        await tester.tapAt(ruleRect.center);
        await tester.tapAt(directRect.center);
        await tester.tapAt(globalRect.center);
        await tester.pumpAndSettle();
        expect(modeTaps, [Mode.rule, Mode.direct, Mode.global]);

        final selectors = find.byType(EmojiText);
        expect(selectors, findsNWidgets(3));
        final headline = tester.widget<EmojiText>(selectors.first);
        expect(headline.style!.fontSize, 19);
        expect(headline.style!.fontWeight, FontWeight.w500);

        // 1 subscription arrow + 2 selector arrows = 3.
        expect(find.byIcon(SurgeIcons.expand), findsNWidgets(3));

        final rects = <Rect>[];
        for (final (i, (field, full)) in [
          ('策略组', groupName),
          ('节点', nodeName),
        ].indexed) {
          final name = selectors.at(i + 1);
          final fieldLabel = find.bySemanticsLabel(field);
          final data = tester.getSemantics(fieldLabel).getSemanticsData();
          expect(data.value, full);
          final rect = tester.getRect(fieldLabel);
          rects.add(rect);
          expect(rect.height, 44);
          expect(tester.widget<EmojiText>(name).style!.fontSize, 15);
          expect(find.text(field), findsNothing);
          // Mode row sits ABOVE group/node footer anchor.
          expect(rect.top, greaterThan(ruleRect.bottom));
        }
        expect(rects.first.width, closeTo(rects.last.width, 0.5));
        expect(rects.last.left - rects.first.right, closeTo(1, 0.5));

        await tester.tapAt(rects.first.center);
        await tester.pumpAndSettle();
        expect(find.byType(DashboardSelectionRow), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        await tester.tapAt(rects.last.center);
        await tester.pumpAndSettle();
        expect(find.byType(DashboardNodeSelectionSheet), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'long selectors keep numeric tails and full tooltip on narrow 1.2x',
    (tester) async {
      const groupName = '影音分流 · 东南亚专线策略 08';
      const nodeName = '新加坡国际优选 · 高速线路 17';
      const profileName = '跨区域长名称订阅 · 新加坡与香港中转及自动切换 07';
      final narrow = DashboardResponsiveLayout.fromViewport(
        viewportWidth: 320,
        viewportHeight: 870,
        textScaler: const TextScaler.linear(1.2),
      );
      await tester.pumpWidget(
        host(
          HeroSessionPanel(
            layout: narrow,
            session: HeroSession.active,
            profileLabel: profileName,
            mode: Mode.rule,

            onChangeMode: (_) {},
            onAction: () {},
          ),
          groups: const [Group(name: groupName, type: GroupType.Selector)],
          selected: nodeName,
          scale: 1.2,
          width: 320,
          network: const [ConnectivityResult.mobile],
          elapsed: const Duration(hours: 23, minutes: 56).inMilliseconds,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final names = find.byType(EmojiText);
      for (final (i, suffix) in ['07', '08', '17'].indexed) {
        final name = tester.widget<EmojiText>(names.at(i)).text;
        expect(name, endsWith(suffix));
        expect(name, isNot(contains('·…')));
      }
      await tester.longPress(names.last);
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text(nodeName, findRichText: true), findsOneWidget);
      expect(find.byType(DashboardNodeSelectionSheet), findsNothing);
      await tester.pumpAndSettle();
    },
  );
}
