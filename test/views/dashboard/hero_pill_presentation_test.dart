import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/widgets/surge_dashboard_hero.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fl_clash/views/dashboard/hero_identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
  }) {
    const spec = StaticThemeSpec.grayBlackLight;
    final text = buildSlclashTextTheme();
    return ProviderScope(
      overrides: [
        profilesStreamProvider.overrideWith(
          (_) => Stream.value(const <Profile>[]),
        ),
        currentProfileProvider.overrideWithValue(null),
        currentGroupsStateProvider.overrideWithValue(
          const GroupsState(value: []),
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
            child: SizedBox(width: width - 36, child: child),
          ),
        ),
      ),
    );
  }

  testWidgets('paused hero keeps a common axis until accessibility reflow', (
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
              dynamicColor: false,
              fill: const AlwaysStoppedAnimation(1),
              onChangeMode: (_) {},
              onAction: () {},
            ),
            width: width,
            scale: scale,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final status = tester.getRect(find.text('已智能暂停'));
        final mode = tester.getRect(find.text('Rule Mode'));
        if (scale == 1.2) {
          final mark = tester.getCenter(find.byType(HeroIdentityMark));
          final title = tester.getRect(find.text('出站流量'));
          expect(status.center.dy, closeTo(mark.dy, .1));
          expect((title.top + mode.bottom) / 2, closeTo(mark.dy, .1));
          expect(status.left, greaterThan(mode.right));
          expect(status.top, lessThan(mode.top));
        } else {
          expect(status.top, greaterThan(mode.bottom));
        }
        expect(large.controlHeight, greaterThanOrEqualTo(20 * scale));
      }
    }
  });

  testWidgets('narrow session changes keep the selector in place', (
    tester,
  ) async {
    for (final scale in [1.1, 1.15, 1.2]) {
      final narrow = DashboardResponsiveLayout.fromViewport(
        viewportWidth: 320,
        viewportHeight: 870,
        textScaler: TextScaler.linear(scale),
      );
      double? selector;
      for (final mode in [Mode.rule, Mode.direct, Mode.global]) {
        for (final (session, label) in [
          (HeroSession.paused, '已智能暂停'),
          (HeroSession.active, '已连接'),
          (HeroSession.failed, '连接失败'),
          (HeroSession.resuming, '恢复中'),
        ]) {
          await tester.pumpWidget(
            host(
              HeroSessionPanel(
                layout: narrow,
                session: session,
                profileLabel: '跨区域长名称订阅 · 新加坡与香港中转及自动切换 07',
                mode: mode,
                dynamicColor: false,
                fill: const AlwaysStoppedAnimation(1),
                onChangeMode: (_) {},
                onAction: () {},
              ),
              width: 320,
              scale: scale,
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          final mark = tester.getCenter(find.byType(HeroIdentityMark));
          final status = tester.getRect(find.text(label).last);
          expect(status.center.dy, closeTo(mark.dy, .1));
          final y = tester
              .getCenter(find.byType(SurgeSlidingSegmentedControl<Mode>))
              .dy;
          selector ??= y;
          expect(y, closeTo(selector, .1));
        }
      }
    }
  });

  testWidgets('narrow English fallback groups status with the title', (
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
            dynamicColor: false,
            fill: const AlwaysStoppedAnimation(0),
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
      final mode = tester.getRect(find.text('Global Mode'));
      expect(status.top, greaterThan(mode.bottom));
      expect(status.left - mode.left, inInclusiveRange(0, 30));
    }
  });

  testWidgets(
    '06 mark, pill, enabled action and long-name width stay synchronized',
    (tester) async {
      const name = 'Example multi-region subscription with a long name';
      double? width;
      var taps = 0;
      for (final (phase, status, button, mark) in [
        (HeroSession.idle, '已断开', '启动', HeroLinkState.idle),
        (HeroSession.starting, '启动中', '启动中', HeroLinkState.changing),
        (HeroSession.active, '已连接', '停止', HeroLinkState.active),
        (HeroSession.stopping, '停止中', '停止中', HeroLinkState.changing),
        (HeroSession.pausing, '暂停中', '暂停中', HeroLinkState.changing),
        (HeroSession.paused, '已智能暂停', '恢复', HeroLinkState.paused),
        (HeroSession.resuming, '恢复中', '恢复中', HeroLinkState.changing),
        (HeroSession.failed, '连接失败', '重试', HeroLinkState.failed),
      ]) {
        await tester.pumpWidget(
          host(
            HeroSessionPanel(
              layout: layout,
              session: phase,
              profileLabel: name,
              mode: Mode.rule,
              dynamicColor: false,
              fill: const AlwaysStoppedAnimation(1),
              onChangeMode: (_) {},
              onAction: () => taps++,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester.widget<HeroIdentityMark>(find.byType(HeroIdentityMark)).state,
          mark,
        );
        expect(find.text(status), findsNWidgets(status == button ? 2 : 1));
        final arrow = find.byIcon(SurgeIcons.expand).first;
        final surge = SurgeTheme.of(tester.element(arrow));
        expect(tester.widget<Icon>(arrow).color, surge.textSecondary);
        expect(tester.widget<Icon>(arrow).size, layout.legacy(18));
        width ??= tester.getSize(find.text(name)).width;
        expect(tester.getSize(find.text(name)).width, width);
        final before = taps;
        await tester.tap(find.text(button).first, warnIfMissed: false);
        expect(taps, phase.busy ? before : before + 1);
      }
    },
  );

  testWidgets('legacy panel preserves the settled pill during core attach', (
    tester,
  ) async {
    final sheen = AnimationController(vsync: tester);
    addTearDown(sheen.dispose);
    for (final (active, paused, status) in [
      (false, false, '已断开'),
      (true, false, '已连接'),
      (false, true, '已智能暂停'),
    ]) {
      await tester.pumpWidget(
        host(
          HeroSessionPanel(
            layout: layout,
            session: null,
            profileLabel: 'Example',
            mode: Mode.rule,
            dynamicColor: false,
            fill: const AlwaysStoppedAnimation(1),
            onChangeMode: (_) {},
            onAction: () {},
            legacy: (
              core: CoreStatus.connecting,
              active: active,
              paused: paused,
              resuming: false,
              connecting: !paused,
              failed: false,
              loading: true,
              button: '启动中',
              sheen: sheen,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text(status), findsOneWidget);
      final arrow = find.byIcon(SurgeIcons.expand).first;
      final surge = SurgeTheme.of(tester.element(arrow));
      expect(
        tester.widget<Icon>(arrow).color,
        paused ? surge.orange : surge.semantic.connected,
      );
      expect(find.byType(HeroIdentityMark), findsNothing);
    }
  });
}
