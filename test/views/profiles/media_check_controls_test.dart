import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/providers/provider_readiness_service.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/theme/typography/type_scale.dart';
import 'package:fl_clash/views/config/config_dialogs.dart';
import 'package:fl_clash/views/profiles/media_check.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const local = Proxy(name: 'Selected', type: 'Vless');
  const provider = Proxy(name: 'Provider', type: 'Trojan');

  test(
    'cold start prepares providers once, preserving only the runtime node set',
    () async {
      var attempts = 0;
      var active = false;
      final reads = <String>[];
      final nodes = await loadMediaCheckNodes(
        profileId: 37,
        ensureReady: () async => ++attempts == 2,
        isCurrent: () => true,
        ownsRuntime: () => active,
        prepareCurrent: () async {
          reads.add('prepare');
          active = true;
          return ProviderReadinessStatus.ready;
        },
        runtimeLoader: () async {
          reads.add('runtime');
          return [provider, local];
        },
        resolveProfile: (id) async {
          reads.add('profile-$id');
          return [
            local,
            const Proxy(name: 'Filtered', type: 'Vless'),
            provider,
          ];
        },
      );
      expect(attempts, 2);
      expect(reads, ['prepare', 'runtime', 'profile-37']);
      expect(nodes, [local, provider]);
    },
  );

  test(
    'an empty current runtime cannot borrow cached provider nodes',
    () async {
      var profileReads = 0;
      Future<List<Proxy>> read(ProviderReadinessStatus status) =>
          loadMediaCheckNodes(
            profileId: 37,
            ensureReady: () async => true,
            isCurrent: () => true,
            ownsRuntime: () => true,
            prepareCurrent: () async => status,
            runtimeLoader: () async => [],
            resolveProfile: (id) async {
              profileReads++;
              return [local];
            },
          );
      for (final status in ProviderReadinessStatus.values) {
        if (status == ProviderReadinessStatus.noProviders) continue;
        await expectLater(read(status), throwsStateError);
      }
      expect(profileReads, 0);
      expect(await read(ProviderReadinessStatus.noProviders), [local]);
    },
  );

  test('failed initialization never enters either IPC read', () async {
    var attempts = 0;
    var reads = 0;
    await expectLater(
      loadMediaCheckNodes(
        profileId: 1,
        ensureReady: () async {
          if (++attempts == 1) throw TimeoutException('init');
          return false;
        },
        isCurrent: () => true,
        ownsRuntime: () => true,
        prepareCurrent: () async => fail('uninitialized core'),
        runtimeLoader: () async {
          reads++;
          return [];
        },
        resolveProfile: (_) async {
          reads++;
          return [];
        },
      ),
      throwsStateError,
    );
    expect(attempts, 2);
    expect(reads, 0);
  });

  test('ownership and generation protect against stale runtime data', () async {
    var owns = false;
    var current = true;
    var runtimeReads = 0;
    var profileReads = 0;
    Future<List<Proxy>> read({bool changeOwner = false, bool cancel = false}) =>
        loadMediaCheckNodes(
          profileId: 1,
          ensureReady: () async => true,
          isCurrent: () => current,
          ownsRuntime: () => owns,
          prepareCurrent: owns
              ? () async => fail('runtime already active')
              : null,
          runtimeLoader: () async {
            runtimeReads++;
            if (changeOwner) owns = false;
            if (cancel) current = false;
            return [provider, local];
          },
          resolveProfile: (_) async {
            profileReads++;
            return [local];
          },
        );
    expect(await read(), [local]);
    expect(runtimeReads, 0);
    owns = true;
    expect(await read(), [local, provider]);
    await expectLater(read(changeOwner: true), throwsStateError);
    owns = true;
    expect(await read(cancel: true), isEmpty);
    expect(profileReads, 2);
  });
  final themes = [
    for (final spec in StaticThemeSpec.values)
      (
        spec.colorScheme,
        SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
      ),
    for (final brightness in Brightness.values)
      (
        ColorScheme.fromSeed(seedColor: Colors.teal, brightness: brightness),
        null,
      ),
  ];
  for (final (scheme, theme) in themes) {
    final surge = theme ?? SurgeTheme.fromColorScheme(scheme);
    testWidgets(
      'mode isolation, coverage, cancellation and large type ${surge.family} ${scheme.brightness}',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final previous = preferences.sharedPreferencesCompleter;
        if (!previous.isCompleted) await previous.future;
        preferences.sharedPreferencesCompleter = Completer<SharedPreferences?>()
          ..complete(prefs);
        addTearDown(() => preferences.sharedPreferencesCompleter = previous);
        final container = ProviderContainer();
        globalState.container = container;
        addTearDown(container.dispose);
        await tester.binding.setSurfaceSize(const Size(384, 854));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        const profile = Profile(
          id: 1,
          label: 'Daily',
          autoUpdateDuration: Duration.zero,
        );
        var pending = Completer<String>();
        final requests = <String>[];
        var loads = 0;
        final text = buildSlclashTextTheme();
        final result = MediaCheckResult.fromJson({
          'name': 'JP01',
          'chatgpt': {'status': 'clean', 'region': 'JP'},
          'youtube': {'status': 'skipped'},
        });
        final store = MediaCheckCacheStore.isolated();
        await store.save(
          const MediaCheckCache(entries: {}).addResult(
            key: '1::JP01',
            profileId: 1,
            profileLabel: 'Daily',
            proxyName: 'JP01',
            result: result,
            mode: 'gpt',
          ),
        );
        Widget host({bool large = false}) => UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: large ? const Locale('zh', 'CN') : const Locale('en'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.delegate.supportedLocales,
            theme: ThemeData(
              colorScheme: scheme,
              textTheme: text,
              extensions: [surge, SurgeTypography.fromTextTheme(text)],
            ),
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(large ? 2 : 1)),
                child: ProfileMediaCheckView(
                  testCacheStore: store,
                  profiles: const [
                    profile,
                    Profile(
                      id: 2,
                      label: 'Second',
                      autoUpdateDuration: Duration.zero,
                    ),
                  ],
                  initialProfile: profile,
                  configLoader: (_) async {
                    if (++loads == 1) {
                      throw StateError('simulated read failure');
                    }
                    return {
                      'proxies': [
                        for (final name in ['JP01', 'HK01'])
                          {'name': name, 'type': 'Vless'},
                      ],
                    };
                  },
                  request:
                      (
                        name, {
                        required profileId,
                        required healthOnly,
                        required mode,
                      }) {
                        requests.add('$mode:$name');
                        return pending.future;
                      },
                ),
              ),
            ),
          ),
        );
        await tester.pumpWidget(host());
        await tester.pumpAndSettle();
        final run = find.byKey(const Key('media-check-run-button'));
        final capsule = find.byKey(const Key('media-action-capsule'));
        ShapeDecoration actionDecoration() =>
            tester.widget<Container>(capsule).decoration! as ShapeDecoration;
        Finder mode(String id) => find.byKey(ValueKey('media-mode-$id'));
        final progress = find.byKey(const Key('media-check-progress'));
        final slider = find.byType(Slider);
        final interval = find.byKey(const Key('media-observation-interval'));
        final toggle = find.byType(SurgeSwitch);
        final sliderLabel = find.text('Workers');
        expect(find.byTooltip('Settings'), findsNothing);
        expect(tester.getSize(slider).height, greaterThanOrEqualTo(44));
        expect(tester.getSize(interval).height, greaterThanOrEqualTo(44));

        expect(find.text('Could not read nodes'), findsOneWidget);
        expect(tester.widget<SurgePressable>(run).enabled, isFalse);
        expect(requests, isEmpty);
        await tester.tap(find.text('Reload'));
        await tester.pumpAndSettle();
        expect(loads, 2);
        expect(find.text('2 Nodes  ·  Cache 1'), findsOneWidget);
        expect(find.text('GPT results'), findsOneWidget);
        expect(find.text('Region found'), findsOneWidget);
        expect(progress, findsNothing);
        expect(tester.getSize(run).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(capsule).height, inInclusiveRange(26, 28));
        expect(tester.getSize(capsule).width, greaterThanOrEqualTo(76));
        expect(actionDecoration().color, surge.semantic.palette.start);
        expect(actionDecoration().shape, isA<StadiumBorder>());
        expect(actionDecoration().shadows, isNull);
        expect(actionDecoration().gradient, isNull);
        final glow = tester.widget<TweenAnimationBuilder<Color?>>(
          find.descendant(
            of: find.byType(SurgeCard).first,
            matching: find.byType(TweenAnimationBuilder<Color?>),
          ),
        );
        expect(glow.tween.end, surge.readableInk(surge.primary, surge.card));
        expect(
          tester.getCenter(capsule).dy,
          closeTo(tester.getCenter(find.text('Daily')).dy, .5),
        );
        final metric = find.descendant(
          of: mode('gpt'),
          matching: find.text('1'),
        );
        expect(
          tester.widget<Text>(metric).style!.fontFeatures,
          SlclashTypeScale.tabularFigures,
        );
        expect(tester.getSize(mode('youtube')), tester.getSize(mode('gpt')));
        expect(toggle, findsOneWidget);
        expect(tester.widget<SurgeSwitch>(toggle).glass, isTrue);
        expect(sliderLabel, findsOneWidget);
        expect(
          tester.getTopLeft(toggle).dx - tester.getTopRight(interval).dx,
          greaterThanOrEqualTo(12),
        );
        final card = find.ancestor(
          of: slider,
          matching: find.byType(SurgeCard),
        );
        expect(card, findsOneWidget);
        expect(tester.widget<SurgeCard>(card).shadow, isTrue);
        expect(find.descendant(of: card, matching: slider), findsOneWidget);
        expect(
          find.descendant(of: mode('youtube'), matching: find.text('—')),
          findsOneWidget,
        );
        final track = tester.getRect(slider);
        final control = tester.widget<Slider>(slider);
        expect((control.min, control.max, control.divisions), (1, 10, 9));
        final theme = SliderTheme.of(tester.element(slider));
        expect(theme.trackHeight, inInclusiveRange(3, 3.5));
        expect(theme.tickMarkShape, isA<RoundSliderTickMarkShape>());
        expect(theme.activeTickMarkColor, surge.onPrimary);
        expect(theme.inactiveTickMarkColor, surge.primary);
        var haptics = 0;
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'HapticFeedback.vibrate' &&
              call.arguments == 'HapticFeedbackType.selectionClick') {
            haptics++;
          }
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        await tester.dragFrom(track.center, Offset(track.width, 0));
        await tester.pumpAndSettle();
        expect(haptics, isPositive);
        haptics = 0;
        expect(tester.widget<Slider>(slider).value, 10);
        expect(tester.getRect(slider), track);
        await tester.tapAt(track.topLeft + const Offset(14, 3));
        await tester.pumpAndSettle();
        expect(tester.widget<Slider>(slider).value, 1);
        expect(haptics, 1);
        await tester.tapAt(track.topLeft + const Offset(14, 3));
        await tester.pumpAndSettle();
        expect(haptics, 1);
        await tester.tapAt(track.center);
        await tester.pumpAndSettle();
        expect(haptics, 2);
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
        expect(tester.widget<SurgeSwitch>(toggle).value, isFalse);
        expect(find.text('Every 1 hr'), findsOneWidget);
        await tester.tap(interval);
        await tester.pumpAndSettle();
        expect(find.text('Every 2 hr'), findsOneWidget);
        expect(tester.widget<SurgeSwitch>(toggle).value, isFalse);
        final switchTarget = find.ancestor(
          of: toggle,
          matching: find.byWidgetPredicate(
            (w) => w is SurgePressable && w.semanticLabel != null,
          ),
        );
        expect(tester.getSize(switchTarget), const Size.square(48));
        await tester.tap(switchTarget);
        await tester.pumpAndSettle();
        expect(tester.widget<SurgeSwitch>(toggle).value, isTrue);
        await tester.tapAt(
          tester.getTopLeft(switchTarget) + const Offset(6, 3),
        );
        await tester.pumpAndSettle();
        expect(tester.widget<SurgeSwitch>(toggle).value, isFalse);
        for (final id in ['youtube', 'health', 'gpt', 'youtube']) {
          await tester.tap(mode(id));
          await tester.pumpAndSettle();
          expect(requests, isEmpty);
          expect(
            find.text('2 Nodes  ·  Cache ${id == 'gpt' ? 1 : 0}'),
            findsOneWidget,
          );
        }
        await tester.tap(run);
        await tester.pump();
        expect(requests, ['youtube:JP01', 'youtube:HK01']);
        expect(find.text('Checking'), findsNWidgets(2));
        expect(tester.widget<LinearProgressIndicator>(progress).value, 0);
        expect(tester.widget<Slider>(slider).onChanged, isNull);
        expect(actionDecoration().color, surge.semantic.palette.stop);
        await tester.tap(find.text('Daily'));
        await tester.pump();
        expect(find.byType(ConfigOptionDialog<int>), findsNothing);
        expect(tester.widget<SurgePressable>(interval).onTap, isNull);
        expect(
          tester.widget<SurgeSwitch>(find.byType(SurgeSwitch)).onChanged,
          isNull,
        );
        await tester.tap(mode('health'));
        await tester.pump();
        expect(find.text('Stop'), findsOneWidget);
        await tester.tap(run);
        await tester.pumpAndSettle();
        pending.complete(jsonEncode(result));
        await tester.pumpAndSettle();
        expect(progress, findsNothing);
        expect(find.text('Checking'), findsNothing);
        expect(find.text('2 Nodes  ·  Cache 0'), findsOneWidget);
        expect((await store.load()).entries.length, 1);
        await tester.binding.setSurfaceSize(const Size(320, 854));
        await tester.pumpWidget(host(large: true));
        await tester.pumpAndSettle();
        expect(find.text('健康'), findsOneWidget);
        expect(find.text('每 2 小时'), findsOneWidget);
        expect(find.text('开始'), findsOneWidget);
        expect(tester.widget<Slider>(slider).onChanged, isNotNull);
        await tester.tap(find.text('Daily'));
        await tester.pumpAndSettle();
        final dialog = find.byType(ConfigOptionDialog<int>);
        expect(
          tester.widget<ConfigOptionDialog<int>>(dialog).selected,
          profile.id,
        );
        await tester.tap(find.text('Second'));
        await tester.pumpAndSettle();
        expect(find.text('Second'), findsOneWidget);
        expect(loads, 3);
        expect(requests, hasLength(2));
        pending = Completer<String>();
        await tester.tap(run);
        await tester.pump();
        expect(find.text('停止'), findsOneWidget);
        await tester.tap(run);
        await tester.pumpAndSettle();
        pending.complete('');
        await tester.pumpAndSettle();
        expect(find.text('开始'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
