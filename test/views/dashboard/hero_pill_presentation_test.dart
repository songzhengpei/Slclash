import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/text.dart';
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
    int? elapsed,
    List<Group> groups = const [],
    String selected = '',
    List<ConnectivityResult> network = const [ConnectivityResult.wifi],
  }) {
    const spec = StaticThemeSpec.grayBlackLight;
    final text = buildSlclashTextTheme();
    return ProviderScope(
      key: ValueKey((network, elapsed)),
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
        final status = tester.getRect(find.text('智能暂停'));
        final mark = tester.getCenter(find.byType(HeroIdentityMark));
        final network = tester.getRect(find.text('Wi-Fi'));
        expect((status.top + network.bottom) / 2, closeTo(mark.dy, .1));
        expect(find.text('出站流量'), findsNothing);
        expect(find.text('Rule Mode'), findsNothing);
        expect(network.top, greaterThanOrEqualTo(status.bottom));
        expect(network.left, closeTo(status.left, .1));
        expect(status.right, lessThan(mark.dx));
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
          (HeroSession.paused, '智能暂停'),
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
          expect(
            (status.top + tester.getRect(find.text('Wi-Fi')).bottom) / 2,
            closeTo(mark.dy, .1),
          );
          final y = tester
              .getCenter(find.byType(SurgeSlidingSegmentedControl<Mode>))
              .dy;
          selector ??= y;
          expect(y, closeTo(selector, .1));
        }
      }
    }
  });

  testWidgets('narrow English groups status with the 06 mark', (tester) async {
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
      expect(find.text('Global Mode'), findsNothing);
      final mark = tester.getCenter(find.byType(HeroIdentityMark));
      expect(
        (status.top + tester.getRect(find.text('Wi-Fi')).bottom) / 2,
        closeTo(mark.dy, .1),
      );
      final access = tester.getRect(find.text('Wi-Fi'));
      expect(access.overlaps(status), isFalse);
    }
  });

  testWidgets(
    'network does not imply a running VPN, elapsed requires confirmation',
    (tester) async {
      const wifi = [ConnectivityResult.wifi, ConnectivityResult.vpn];
      const vpn = [ConnectivityResult.vpn];
      const mobile = [ConnectivityResult.mobile];
      const none = [ConnectivityResult.none];
      for (final (session, network, label) in [
        (HeroSession.idle, wifi, 'Wi-Fi'),
        (HeroSession.starting, vpn, '接入未知'),
        (HeroSession.active, mobile, '移动网络'),
        (HeroSession.active, wifi, 'Wi-Fi'),
        (HeroSession.paused, none, '无网络'),
        (HeroSession.resuming, vpn, '接入未知'),
      ]) {
        await tester.pumpWidget(
          host(
            HeroSessionPanel(
              layout: layout,
              session: session,
              profileLabel: 'Example',
              mode: Mode.rule,
              dynamicColor: false,
              fill: const AlwaysStoppedAnimation(1),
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
        expect(find.text(label), findsOneWidget);
        expect(
          find.text('28时2分'),
          session == HeroSession.active ? findsOneWidget : findsNothing,
        );
        expect(find.byType(HeroActiveFill), findsNothing);
        expect(
          tester.getSize(find.byType(HeroSessionPanel)).height,
          closeTo(253, .1),
        );
      }
    },
  );

  testWidgets(
    '06 mark, status, enabled action and long-name width stay synchronized',
    (tester) async {
      const name = 'Example multi-region subscription with a long name';
      double? width;
      var taps = 0;
      for (final (phase, status, button, mark) in [
        (HeroSession.idle, '未连接', '启动', HeroLinkState.idle),
        (HeroSession.starting, '启动中', '启动中', HeroLinkState.changing),
        (HeroSession.active, '已连接', '停止', HeroLinkState.active),
        (HeroSession.stopping, '停止中', '停止中', HeroLinkState.changing),
        (HeroSession.pausing, '暂停中', '暂停中', HeroLinkState.changing),
        (HeroSession.paused, '智能暂停', '恢复', HeroLinkState.paused),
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
        final profile = find.byTooltip(name);
        width ??= tester.getSize(profile).width;
        expect(tester.getSize(profile).width, width);
        expect(
          tester.getRect(arrow).left - tester.getRect(profile).right,
          closeTo(4, .1),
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
          expect(style.fontSize, 18);
          expect(style.fontWeight, FontWeight.w500);
          await tester.tap(find.text(status));
          await tester.tap(find.byType(HeroIdentityMark));
          expect(taps, before);
        }
        await tester.tap(find.text(button).first, warnIfMissed: false);
        expect(taps, phase.busy ? before : before + 1);
      }
    },
  );

  testWidgets(
    'paired selectors precede the mode track and expose full spoken values',
    (tester) async {
      const groupName = '自动选择';
      final modeTaps = <Mode>[];
      const nodeName = '新加坡 01';
      await tester.pumpWidget(
        host(
          HeroSessionPanel(
            layout: layout,
            session: HeroSession.active,
            profileLabel: '示例订阅',
            mode: Mode.rule,
            dynamicColor: false,
            fill: const AlwaysStoppedAnimation(1),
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
      final modeBounds = tester.getRect(
        find.byType(SurgeSlidingSegmentedControl<Mode>),
      );
      expect(modeBounds.height, 44);
      await tester.tapAt(modeBounds.topLeft + const Offset(1, 1));
      await tester.tapAt(modeBounds.bottomCenter - const Offset(0, 1));
      await tester.tapAt(modeBounds.bottomRight - const Offset(1, 1));
      await tester.dragFrom(modeBounds.center, const Offset(-100, 0));
      await tester.pumpAndSettle();
      expect(modeTaps, [Mode.rule, Mode.direct, Mode.global]);
      final selectors = find.byType(EmojiText);
      expect(selectors, findsNWidgets(3));
      final headline = tester.widget<EmojiText>(selectors.first);
      expect(headline.style!.fontSize, 19);
      expect(headline.style!.fontWeight, FontWeight.w500);
      final arrows = find.byIcon(SurgeIcons.expand);
      final rects = <Rect>[];
      for (final (i, (field, full)) in [
        ('策略组', groupName),
        ('节点', nodeName),
      ].indexed) {
        final name = selectors.at(i + 1);
        final arrow = arrows.at(i + 1);
        final fieldLabel = find.bySemanticsLabel(field);
        final data = tester.getSemantics(fieldLabel).getSemanticsData();
        expect(data.value, full);
        final rect = tester.getRect(fieldLabel);
        rects.add(rect);
        expect(rect.height, 44);
        expect(tester.widget<EmojiText>(name).style!.fontSize, 15);
        expect(find.text(field), findsNothing);
        final line = tester
            .getRect(name)
            .expandToInclude(tester.getRect(arrow));
        final inset = i == 0 ? line.left - rect.left : rect.right - line.right;
        expect(inset, inInclusiveRange(0, 8.1));
        expect(
          rect.bottom,
          lessThan(
            tester.getRect(find.byType(SurgeSlidingSegmentedControl<Mode>)).top,
          ),
        );
        expect(
          tester.getRect(arrow).left - tester.getRect(name).right,
          closeTo(3, .1),
        );
      }
      expect(rects.first.width, rects.last.width);
      expect(rects.last.left - rects.first.right, 1);
      await tester.tapAt(rects.first.centerRight + const Offset(.5, 0));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      await tester.tapAt(rects.first.topLeft + const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(find.byType(DashboardSelectionRow), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tapAt(rects.last.bottomRight - const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(find.byType(DashboardNodeSelectionSheet), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(modeTaps, [Mode.rule, Mode.direct, Mode.global]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'long selectors keep numeric tails, inline arrows and full tooltip',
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
            dynamicColor: false,
            fill: const AlwaysStoppedAnimation(1),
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
      final names = find.byType(EmojiText);
      final arrows = find.byIcon(SurgeIcons.expand);
      for (final (i, suffix) in ['07', '08', '17'].indexed) {
        final name = tester.widget<EmojiText>(names.at(i)).text;
        expect(name, endsWith(suffix));
        expect(name, isNot(contains('·…')));
        expect(
          tester.getRect(arrows.at(i)).left - tester.getRect(names.at(i)).right,
          closeTo(i == 0 ? narrow.geometry(4) : 3, .1),
        );
      }
      final mark = tester.getRect(find.byType(HeroIdentityMark));
      expect(
        tester.getRect(find.text('23时56分')).right,
        lessThanOrEqualTo(mark.left - narrow.geometry(9) + .1),
      );
      await tester.longPress(names.last);
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text(nodeName, findRichText: true), findsOneWidget);
      expect(find.byType(DashboardNodeSelectionSheet), findsNothing);
      await tester.pumpAndSettle();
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
