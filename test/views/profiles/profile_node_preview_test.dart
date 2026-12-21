import 'dart:async';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/profiles/profiles.dart';
import 'package:fl_clash/views/proxies/card.dart';
import 'package:fl_clash/views/proxies/proxy_delay_pill.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

List<Proxy> _nodes(int count) => List.generate(
  count,
  (i) => Proxy(
    name: 'An intentionally long test proxy name for the preview 00$i',
    type: 'SS',
  ),
);

Widget _host(
  Future<List<Proxy>> Function(int, List<Group>) load, {
  bool expanded = true,
  int id = 1,
  String url = '',
  int? owner,
  List<Group> groups = const [],
  double scale = 1,
  int? delay,
  ProxyGroupsFreshnessState freshness = ProxyGroupsFreshnessState.fresh,
}) {
  final spec = scale == 1
      ? StaticThemeSpec.grayBlackLight
      : StaticThemeSpec.grayBlackDark;
  final text = buildSlclashTextTheme();
  return ProviderScope(
    overrides: [delayProvider.overrideWith((_, _) => delay)],
    child: MaterialApp(
      localizationsDelegates: const [AppLocalizations.delegate],
      themeAnimationDuration: Duration.zero,
      theme: ThemeData(
        colorScheme: spec.colorScheme,
        textTheme: text,
        extensions: [
          SurgeTypography.fromTextTheme(text),
          SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
        ],
      ),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 288,
              child: ProfileNodePreview(
                profileId: id,
                source: (url, null),
                owner: owner ?? id,
                groups: groups,
                freshness: freshness,
                expanded: expanded,
                load: load,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'a replacement under the same profile ID rejects the prior node list',
    (tester) async {
      final previous = Completer<List<Proxy>>();
      await tester.pumpWidget(
        _host((_, _) => previous.future, url: 'https://example.org/a'),
      );
      await tester.pump();
      await tester.pumpWidget(
        _host((_, _) async => _nodes(2), url: 'https://example.org/b'),
      );
      await tester.pumpAndSettle();
      previous.complete(_nodes(4));
      await tester.pumpAndSettle();
      expect(find.byType(ProxyDelayPill), findsNWidgets(2));
    },
  );
  testWidgets(
    'one latency action per runtime name, including provider leaves',
    (tester) async {
      await tester.pumpWidget(
        _host(
          (_, _) async => const [
            Proxy(name: 'one', type: 'SS'),
            Proxy(name: 'one', type: 'Trojan'),
            Proxy(name: 'provider', type: 'Vless'),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ProxyDelayPill), findsNWidgets(2));
      final names = tester.widgetList<CompactProxyName>(
        find.byType(CompactProxyName),
      );
      expect(names.map((item) => item.name), ['one', 'provider']);
    },
  );
  for (final scale in [1.0, 2.0]) {
    for (final delay in [null, 0, -1, 1684]) {
      testWidgets('preview first line at scale $scale, delay $delay', (
        tester,
      ) async {
        await tester.pumpWidget(
          _host((_, _) async => _nodes(1), scale: scale, delay: delay),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        double baseline(Finder finder) {
          final box = tester.renderObject<RenderBox>(finder);
          final y = box.getDryBaseline(
            box.constraints,
            TextBaseline.alphabetic,
          )!;
          return box.localToGlobal(Offset(0, y)).dy;
        }

        final heading = find.text('Node list');
        expect(baseline(heading), closeTo(baseline(find.text('1')), .01));
        final context = tester.element(heading);
        final label = tester.widget<Text>(heading).style!;
        expect(label.fontSize, context.typography.itemLabel.fontSize);
        expect(label.fontWeight, context.typography.itemLabel.fontWeight);
        final name = find.descendant(
          of: find.byType(CompactProxyName),
          matching: find.byType(RichText),
        );
        final target = find.byType(ProxyDelayPill);
        expect(tester.getSize(target).shortestSide, greaterThanOrEqualTo(44));
        if (delay == 0) {
          expect(
            tester.getCenter(find.byType(CircularProgressIndicator)).dy,
            closeTo(tester.getCenter(name).dy, 1),
          );
        } else {
          final reading = find.descendant(
            of: target,
            matching: find.byType(RichText),
          );
          expect(baseline(reading), closeTo(baseline(name), .01));
        }
      });
    }
  }
  const owned = [
    Group(
      type: GroupType.Selector,
      name: 'group',
      all: [
        Proxy(name: 'DIRECT', type: 'Direct'),
        Proxy(name: 'cached', type: 'SS'),
      ],
    ),
  ];

  testWidgets(
    'owned groups allow runtime reads despite snapshot refresh failure',
    (tester) async {
      var calls = 0;
      Future<List<Proxy>> load(int id, List<Group> groups) async =>
          _nodes(++calls + 1);
      for (final state in [
        ProxyGroupsFreshnessState.refreshing,
        ProxyGroupsFreshnessState.failed,
      ]) {
        await tester.pumpWidget(_host(load, groups: owned, freshness: state));
        await tester.pumpAndSettle();
        expect(find.text('2'), findsOneWidget);
        expect(calls, 1);
      }
      await tester.pumpWidget(
        _host(
          load,
          owner: 2,
          groups: owned,
          freshness: ProxyGroupsFreshnessState.failed,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ListView), findsNothing);
      expect(calls, 1);
      await tester.pumpWidget(
        _host(load, groups: owned, freshness: ProxyGroupsFreshnessState.failed),
      );
      await tester.pumpAndSettle();
      expect(find.text('3'), findsOneWidget);
      expect(calls, 2);
    },
  );

  testWidgets(
    'empty runtime falls back only to real owned leaves until fresh',
    (tester) async {
      var calls = 0;
      Future<List<Proxy>> load(int id, List<Group> groups) async =>
          ++calls <= 3 ? [] : _nodes(4);
      await tester.pumpWidget(
        _host(load, groups: owned, freshness: ProxyGroupsFreshnessState.failed),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 410));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(calls, 3);
      expect(find.text('1'), findsOneWidget);
      expect(
        tester.widget<CompactProxyName>(find.byType(CompactProxyName)).name,
        'cached',
      );
      await tester.pumpWidget(_host(load, groups: owned));
      await tester.pumpAndSettle();
      expect(find.text('4'), findsOneWidget);
      expect(calls, 4);
    },
  );

  testWidgets('five complete rows at both ends, separate test targets', (
    tester,
  ) async {
    await tester.pumpWidget(_host((_, _) async => _nodes(17)));
    await tester.pumpAndSettle();
    final list = find.byType(ListView);
    final extent = tester.widget<ListView>(list).itemExtent!;
    expect(tester.getSize(list).height, 5 * extent);
    expect(find.text('17'), findsOneWidget);
    final all = find.byIcon(SurgeIcons.networkPing);
    expect(tester.getCenter(all).dx, tester.getTopRight(list).dx - 22);
    final tap = find.byType(ProxyDelayPill).first;
    expect(tester.getSize(tap).shortestSide, greaterThanOrEqualTo(44));
    expect(find.byType(SurgeSelectableRow), findsNothing);
    expect(find.byType(ProxyCard), findsNothing);
    expect(tester.widget<ProxyDelayPill>(tap).delay, isNull);
    final controller = tester.widget<ListView>(list).controller!;
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pumpAndSettle();
    final last = find.descendant(of: list, matching: find.byType(Row)).last;
    expect(
      tester.getCenter(last).dy,
      closeTo(tester.getBottomLeft(list).dy - extent / 2, .01),
    );
  });

  testWidgets('empty results retry, successful short preview is reused', (
    tester,
  ) async {
    var calls = 0;
    Future<List<Proxy>> load(int id, List<Group> groups) async =>
        ++calls <= 3 ? [] : _nodes(2);
    await tester.pumpWidget(_host(load));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 410));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(calls, 3);
    expect(find.text('No nodes to display'), findsOneWidget);
    for (var i = 0; i < 2; i++) {
      await tester.pumpWidget(_host(load, expanded: false));
      await tester.pumpAndSettle();
      await tester.pumpWidget(_host(load, scale: 2));
      await tester.pumpAndSettle();
      final list = find.byType(ListView);
      final extent = tester.widget<ListView>(list).itemExtent!;
      expect(extent, greaterThan(54));
      expect(tester.getSize(list).height, extent * 2);
      expect(calls, 4);
    }
  });

  testWidgets(
    'wait for readiness, distinguish failures and discard stale response',
    (tester) async {
      final stale = Completer<List<Proxy>>();
      var calls = 0;
      Future<List<Proxy>> load(int id, List<Group> groups) async {
        calls++;
        if (id == 1) return stale.future;
        if (id == 2) throw StateError('unavailable');
        return _nodes(1);
      }

      await tester.pumpWidget(
        _host(load, freshness: ProxyGroupsFreshnessState.refreshing),
      );
      await tester.pumpAndSettle();
      expect(find.text('Not ready'), findsOneWidget);
      expect(calls, 0);
      await tester.pumpWidget(_host(load));
      await tester.pump();
      expect(find.text('Reading profile nodes...'), findsOneWidget);
      await tester.pumpWidget(_host(load, id: 2));
      await tester.pumpAndSettle();
      expect(find.text('Unavailable'), findsOneWidget);
      await tester.pumpWidget(_host(load, id: 3));
      await tester.pumpAndSettle();
      stale.complete(_nodes(12));
      await tester.pumpAndSettle();
      expect(find.text('1'), findsOneWidget);
      expect(find.text('12'), findsNothing);
    },
  );
}
