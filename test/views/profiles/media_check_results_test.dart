import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/profile.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/theme/typography/type_scale.dart';
import 'package:fl_clash/views/profiles/media_check.dart';
import 'package:fl_clash/views/proxies/card.dart' show CompactProxyName;
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _profile = Profile(
  id: 7,
  label: '示例订阅',
  autoUpdateDuration: Duration.zero,
);
const _names = [
  '新加坡 01',
  '美国 02',
  '日本 03',
  '德国 04',
  '韩国 05',
  '英国 06',
  '法国 07',
  '加拿大 08',
];

MediaCheckCache _cache(
  List<String> names, {
  String evidence = 'google-cn',
  List<MediaCheckItem>? youtube,
  List<int>? history,
  bool skipped = false,
}) {
  final now = DateTime.now().millisecondsSinceEpoch;
  final entries = <String, MediaCheckCacheEntry>{};
  for (final (i, name) in names.indexed) {
    final key = '7::$name';
    final delay = 82 + 13 * i;
    final region = ['SG', 'US', 'JP', 'DE', 'KR', 'GB', 'FR', 'CA'][i % 8];
    final result = MediaCheckResult(
      name: name,
      chatGPT: MediaCheckItem(
        status: skipped
            ? 'skipped'
            : ['clean', 'clean', 'blocked', 'timeout'][i % 4],
        region: region,
      ),
      youTube:
          youtube?[i] ??
          MediaCheckItem(status: 'cn_inferred', evidence: evidence),
      https: MediaHTTPSResult(delay: delay, success: 3, total: 3),
      region: youtube?[i].region ?? region,
      score: 0,
      checkedAt: now,
    );
    entries[key] = MediaCheckCacheEntry(
      key: key,
      profileId: 7,
      profileLabel: _profile.label,
      proxyName: name,
      modeTimes: {
        'gpt': i == 1 ? now - const Duration(days: 4).inMilliseconds : now,
        'youtube': now,
        'health': now,
      },
      lastResult: result,
      samples: history == null
          ? List.generate(3, (_) => MediaHealthSample.fromResult(result))
          : [
              for (final (j, ms) in history.indexed)
                MediaHealthSample(
                  checkedAt: now - history.length + j,
                  delay: ms,
                  green: ms > 0,
                  chatGPT: false,
                ),
            ],
    );
  }
  return MediaCheckCache(entries: entries);
}

Future<void> _mount(
  WidgetTester tester, {
  List<String> names = _names,
  MediaCheckCache cache = const MediaCheckCache(entries: {}),
  bool dark = false,
  SurgeColorFamily family = SurgeColorFamily.grayBlack,
  MediaCheckConfigLoader? loader,
  double scale = 1,
  double width = 384,
  double bottomInset = 0,
}) async {
  globalState.container = ProviderContainer();
  addTearDown(globalState.container.dispose);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final previous = preferences.sharedPreferencesCompleter;
  if (!previous.isCompleted) await previous.future;
  preferences.sharedPreferencesCompleter = Completer<SharedPreferences?>()
    ..complete(prefs);
  addTearDown(() => preferences.sharedPreferencesCompleter = previous);
  final store = MediaCheckCacheStore.isolated();
  await store.save(cache);
  await tester.binding.setSurfaceSize(Size(width, 854));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final text = buildSlclashTextTheme();
  final brightness = dark ? Brightness.dark : Brightness.light;
  final spec = StaticThemeSpec.values
      .where((s) => s.colors.family == family && s.brightness == brightness)
      .singleOrNull;
  final scheme =
      spec?.colorScheme ??
      ColorScheme.fromSeed(seedColor: Colors.teal, brightness: brightness);
  final surge = spec == null
      ? SurgeTheme.fromColorScheme(scheme)
      : SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: globalState.container,
      child: MaterialApp(
        theme: ThemeData(
          colorScheme: scheme,
          textTheme: text,
          extensions: [SurgeTypography.fromTextTheme(text), surge],
        ),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        locale: const Locale('zh', 'CN'),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              padding: EdgeInsets.only(bottom: bottomInset),
              viewPadding: EdgeInsets.only(bottom: bottomInset),
            ),
            child: ProfileMediaCheckView(
              testCacheStore: store,
              profiles: const [_profile],
              initialProfile: _profile,
              configLoader:
                  loader ??
                  (_) async => {
                    'proxies': [
                      for (final name in names) {'name': name, 'type': 'Vless'},
                    ],
                  },
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('last row clears the system gesture inset', (tester) async {
    final names = List.generate(36, (i) => 'Node $i');
    await _mount(tester, names: names, cache: _cache(names), bottomInset: 36);
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    for (var i = 0; i < 3; i++) {
      scroll.position.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
    }
    final last = find.byType(SurgeSelectableRow).last;
    expect(
      tester.widget<SurgeSelectableRow>(last).position,
      SurgeSelectableRowPosition.last,
    );
    expect(854 - tester.getBottomLeft(last).dy, greaterThanOrEqualTo(36 + 24));
  });

  for (final family in SurgeColorFamily.values) {
    for (final dark in [false, true]) {
      testWidgets('result card ink and mode changes on $family dark=$dark', (
        tester,
      ) async {
        final names = _names.take(4).toList();
        await _mount(
          tester,
          names: names,
          cache: _cache(names),
          family: family,
          dark: dark,
        );
        final rows = find.byType(SurgeSelectableRow);
        final surge = SurgeTheme.of(tester.element(rows.first));
        expect(surge.family, family);
        expect(tester.getRect(rows.first).left, 16);
        expect(tester.getRect(rows.first).right, 368);
        final cards = tester.widgetList<SurgeSelectableRow>(rows).toList();
        expect(cards.map((row) => row.position), [
          SurgeSelectableRowPosition.first,
          SurgeSelectableRowPosition.middle,
          SurgeSelectableRowPosition.middle,
          SurgeSelectableRowPosition.last,
        ]);
        expect(cards.map((row) => row.showDivider), [true, true, true, false]);
        void checkInk(TextStyle style) {
          final ink = Color.alphaBlend(style.color!, surge.card);
          final ratio =
              (ink.computeLuminance() + .05) /
              (surge.card.computeLuminance() + .05);
          expect(ratio >= 4.5 || 1 / ratio >= 4.5, isTrue);
          expect(style.fontFeatures, SlclashTypeScale.tabularFigures);
        }

        for (final label in ['已识别', '超时']) {
          checkInk(tester.widget<Text>(find.text(label).first).style!);
        }
        await tester.tap(find.byKey(const ValueKey('media-mode-youtube')));
        await tester.pumpAndSettle();
        checkInk(tester.widget<Text>(find.text('疑似送中').first).style!);
        await tester.tap(find.byKey(const ValueKey('media-mode-health')));
        await tester.pumpAndSettle();
        checkInk(tester.widget<Text>(find.text('100%').first).style!);
        final latency = tester.widget<Text>(
          find.byWidgetPredicate(
            (w) => w is Text && w.textSpan?.toPlainText() == '82 ms',
          ),
        );
        checkInk(latency.style!);
        final unit = (latency.textSpan! as TextSpan).children!.single.style!;
        expect(unit.fontSize, lessThan(latency.style!.fontSize!));
        expect(unit.color, surge.readableInk(surge.textSecondary, surge.card));
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('empty mode hints match the available action', (tester) async {
    await _mount(tester);
    expect(find.text('尚未检测 GPT'), findsOneWidget);
    expect(find.text('已识别地区'), findsOneWidget);
    expect(find.textContaining('点「开始」'), findsOneWidget);
    expect(
      find.ancestor(
        of: find.text('尚未检测 GPT'),
        matching: find.byType(SurgeCard),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('YouTube').first);
    await tester.pumpAndSettle();
    expect(find.text('尚未检测 YouTube'), findsOneWidget);
    await tester.tap(find.text('健康').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('稳定性需多次观察'), findsOneWidget);
    expect(find.byType(CompactProxyName), findsNothing);
  });

  testWidgets('missing targets do not suggest starting', (tester) async {
    await _mount(tester, names: const []);
    expect(find.text('没有可检测节点'), findsOneWidget);
    expect(find.textContaining('点「开始」'), findsNothing);
  });

  testWidgets('unmatched results differ from an unchecked mode', (
    tester,
  ) async {
    await _mount(tester, cache: _cache(_names, skipped: true));
    expect(find.text('暂无GPT结果'), findsOneWidget);
    expect(find.textContaining('点「开始」'), findsNothing);
    expect(find.byType(CompactProxyName), findsNothing);
  });

  testWidgets('failure stays in a card and retries without a probe', (
    tester,
  ) async {
    var loads = 0;
    await _mount(
      tester,
      loader: (_) async {
        if (++loads == 1) throw StateError('test');
        return {
          'proxies': [
            {'name': '节点 01', 'type': 'Vless'},
          ],
        };
      },
    );
    final card = find.ancestor(
      of: find.text('节点读取失败'),
      matching: find.byType(SurgeCard),
    );
    expect(card, findsOneWidget);
    expect(find.text('没有可检测节点'), findsNothing);
    await tester.tap(
      find.descendant(of: card, matching: find.byType(TextButton)),
    );
    await tester.pumpAndSettle();
    expect(loads, 2);
    expect(find.text('尚未检测 GPT'), findsOneWidget);
  });

  testWidgets('mode cache clear leaves YouTube evidence and health history', (
    tester,
  ) async {
    await _mount(tester, cache: _cache(_names));
    expect(find.text(_profile.label), findsOneWidget);
    expect(find.text('GPT 检测结果'), findsOneWidget);
    expect(find.text('已识别地区'), findsOneWidget);
    expect(find.text('SG'), findsOneWidget);
    final expired = find.text('已过期');
    expect(expired, findsOneWidget);
    final staleStatus = find
        .text('已识别')
        .evaluate()
        .map((e) => e.widget as Text)
        .where(
          (text) =>
              text.style!.color ==
              StaticThemeSpec.grayBlackLight.colors.textSecondary,
        );
    expect(staleStatus, hasLength(1));
    expect(
      tester.widget<Text>(expired).style!.color,
      StaticThemeSpec.grayBlackLight.colors.textSecondary,
    );
    expect(find.text('已识别'), findsNWidgets(4));
    expect(find.textContaining('上次 '), findsOneWidget);
    await tester.tap(find.byTooltip('清除GPT检测缓存'));
    await tester.pumpAndSettle();
    expect(find.text('尚未检测 GPT'), findsOneWidget);
    await tester.tap(find.text('YouTube').first);
    await tester.pumpAndSettle();
    expect(find.byTooltip('google-cn'), findsWidgets);
    expect(find.textContaining('google-cn'), findsNothing);
    await tester.tap(find.text('健康').first);
    await tester.pumpAndSettle();
    expect(find.text('82 ms', findRichText: true), findsOneWidget);
    expect(find.text('HTTPS'), findsWidgets);
    expect(find.text('3 次 · 连绿 3'), findsWidgets);
    expect(find.text('100%'), findsWidgets);
  });

  testWidgets('mode-specific regions use the same axis and GL is evidence', (
    tester,
  ) async {
    const names = ['跨区节点 01'];
    await _mount(
      tester,
      names: names,
      cache: _cache(
        names,
        youtube: const [
          MediaCheckItem(status: 'available', region: 'HK', evidence: 'GL'),
        ],
      ),
    );
    expect(find.textContaining('HK'), findsNothing);
    expect(find.text('新加坡'), findsOneWidget);
    final axis = tester.getCenter(find.text('SG')).dx;
    final card = tester.widget<SurgeSelectableRow>(
      find.byType(SurgeSelectableRow),
    );
    expect(card.position, SurgeSelectableRowPosition.single);
    expect(card.showDivider, isFalse);
    expect(axis, closeTo(32 + (384 - 64) * .62, 1));
    expect(tester.getCenter(find.text('新加坡')).dx, closeTo(axis, 1));
    await tester.tap(find.byKey(const ValueKey('media-mode-youtube')));
    await tester.pumpAndSettle();
    expect(find.text('YouTube 检测结果'), findsOneWidget);
    expect(find.text('香港'), findsOneWidget);
    expect(tester.getCenter(find.text('HK')).dx, closeTo(axis, 1));
    expect(find.text('GL 字段'), findsNothing);
    expect(find.text('Premium'), findsNothing);
    expect(find.text('GL', findRichText: true), findsNothing);
    await tester.longPress(find.text('香港'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('GL', findRichText: true), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('格陵兰'), findsNothing);
    expect(find.textContaining('SG'), findsNothing);
    expect(find.text('已识别'), findsOneWidget);
    expect(find.text('解锁'), findsNothing);
  });

  testWidgets('YouTube unavailable, timeout and unknown are distinct from CN', (
    tester,
  ) async {
    final names = _names.take(5).toList();
    await _mount(
      tester,
      names: names,
      cache: _cache(
        names,
        youtube: const [
          MediaCheckItem(status: 'cn_confirmed', region: 'CN'),
          MediaCheckItem(status: 'cn_inferred'),
          MediaCheckItem(status: 'unavailable'),
          MediaCheckItem(status: 'timeout'),
          MediaCheckItem(status: 'unknown'),
        ],
      ),
    );
    await tester.tap(find.byKey(const ValueKey('media-mode-youtube')));
    await tester.pumpAndSettle();
    for (final status in ['送中', '疑似送中', '不可用', '超时', '未知', '中国大陆', 'CN']) {
      expect(find.text(status), findsOneWidget);
    }
  });

  for (final samples in [
    <int>[82],
    <int>[0, 95, 110, 82],
  ]) {
    testWidgets(
      'health separates HTTPS and ${samples.length} history samples',
      (tester) async {
        const names = ['节点 01'];
        await _mount(
          tester,
          names: names,
          cache: _cache(names, history: samples),
          width: 320,
          scale: 1.6,
          dark: true,
        );
        await tester.tap(find.byKey(const ValueKey('media-mode-health')));
        await tester.pumpAndSettle();
        expect(find.text('健康检测结果'), findsOneWidget);
        expect(find.text('82 ms', findRichText: true), findsOneWidget);
        expect(find.text('历史达标率'), findsOneWidget);
        expect(find.text(samples.length == 1 ? '100%' : '75%'), findsOneWidget);
        if (samples.length == 1) {
          expect(find.textContaining('中位'), findsNothing);
        } else {
          expect(find.text('中位延迟 95 ms'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('long YouTube evidence wraps in narrow large text', (
    tester,
  ) async {
    final evidence = 'sample-evidence-' * 6;
    await _mount(
      tester,
      cache: _cache(_names, evidence: evidence),
      width: 320,
      scale: 1.6,
    );
    await tester.tap(find.byKey(const ValueKey('media-mode-youtube')));
    await tester.pumpAndSettle();
    final detail = find.textContaining(evidence).first;
    expect(tester.widget<Text>(detail).maxLines, isNull);
    expect(tester.getSize(detail).height, greaterThan(40));
    expect(tester.takeException(), isNull);
  });

  testWidgets('results share one lazy scroll surface with the controls', (
    tester,
  ) async {
    final names = List.generate(
      80,
      (i) => 'A very long sample proxy display name with a number $i',
    );
    await _mount(
      tester,
      names: names,
      cache: _cache(names),
      dark: true,
      scale: 1.6,
      width: 320,
    );
    expect(
      find.byType(CompactProxyName).evaluate().length,
      lessThan(names.length),
    );
    expect(find.byType(ListView), findsNothing);
    expect(find.byType(CustomScrollView), findsOneWidget);
    final page = find.byType(CustomScrollView);
    await tester.drag(page, const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.byType(CompactProxyName), findsWidgets);
    expect(
      find.byKey(const ValueKey('media-mode-gpt')).hitTestable(),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });
}
