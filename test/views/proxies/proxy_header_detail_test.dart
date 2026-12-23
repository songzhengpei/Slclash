import 'dart:math' as math;

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/proxies/list.dart';
import 'package:fl_clash/views/proxies/proxy_header_detail.dart';
import 'package:fl_clash/views/proxies/proxy_polish.dart';
import 'package:fl_clash/views/proxies/scrolling_label.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(
  Widget child, {
  bool reduced = false,
  bool zh = true,
  StaticThemeSpec spec = StaticThemeSpec.blueWhiteLight,
}) {
  final text = buildSlclashTextTheme();
  return MaterialApp(
    locale: zh ? const Locale('zh', 'CN') : const Locale('en'),
    supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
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
      data: MediaQueryData(
        size: const Size(384, 800),
        disableAnimations: reduced,
      ),
      child: Scaffold(body: Center(child: child)),
    ),
  );
}

void main() {
  test(
    'header detail is profile only',
    () => expect(proxyDetailEnabled, isFalse),
  );

  testWidgets('group types sit next to the title and retain full semantics', (
    tester,
  ) async {
    for (final spec in StaticThemeSpec.values) {
      for (final (type, zh, en) in [
        (GroupType.Selector, '手动', 'Manual'),
        (GroupType.URLTest, '自动', 'Auto'),
        (GroupType.Fallback, '故障转移', 'Fallback'),
        (GroupType.LoadBalance, '负载均衡', 'Balance'),
        (GroupType.Relay, '链式', 'Relay'),
      ]) {
        for (final chinese in [true, false]) {
          await tester.pumpWidget(
            _host(
              SizedBox(
                width: 200,
                child: ProxyGroupTitle(name: 'ABC', type: type),
              ),
              zh: chinese,
              spec: spec,
            ),
          );
          await tester.pump();
          final label = find.text(chinese ? zh : en);
          final title = find.byType(EmojiText);
          expect(find.bySemanticsLabel(RegExp(type.name)), findsOneWidget);
          final badge = find
              .ancestor(of: label, matching: find.byType(DecoratedBox))
              .first;
          expect(
            tester.getTopLeft(badge).dx - tester.getTopRight(title).dx,
            closeTo(5, .01),
          );
          expect(
            tester.getCenter(badge).dy,
            greaterThan(tester.getCenter(title).dy),
          );
          final ink = tester.widget<Text>(label).style!.color!;
          final fill =
              (tester.widget<DecoratedBox>(badge).decoration as BoxDecoration)
                  .color!;
          final a = ink.computeLuminance() + .05;
          final b = fill.computeLuminance() + .05;
          expect(math.max(a / b, b / a), greaterThanOrEqualTo(4.5));
        }
      }
    }
  });

  testWidgets('dense strategy labels align optically with the group name', (
    tester,
  ) async {
    double baseline(Finder finder) {
      final box = tester.renderObject<RenderBox>(finder);
      return tester.getTopLeft(finder).dy +
          box.getDryBaseline(box.constraints, TextBaseline.alphabetic)!;
    }

    for (final type in GroupType.values) {
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 320,
            child: ProxyGroupTitle(
              name: 'Final',
              type: type,
              dense: true,
              refined: true,
            ),
          ),
        ),
      );
      final title = find.byType(EmojiText);
      final label = find.text(type.name);
      expect(baseline(title) - baseline(label), closeTo(.66, .01));
      expect(
        tester.getTopLeft(label).dx - tester.getTopRight(title).dx,
        closeTo(8, .01),
      );
    }
  });

  testWidgets('narrow title keeps a line and full path has no type suffix', (
    tester,
  ) async {
    final coordinator = ProxyLabelPlaybackCoordinator();
    addTearDown(coordinator.dispose);
    for (final width in [64.0, 160.0]) {
      for (final path in ['', 'A / B / C / D / long node name']) {
        await tester.pumpWidget(
          _host(
            SizedBox(
              width: width,
              height: 50,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ProxyGroupTitle(
                    name: 'long title ' * 10,
                    type: GroupType.LoadBalance,
                  ),
                  const SizedBox(height: 4),
                  Flexible(
                    child: ProxyHeaderSubtitle(
                      groupType: 'LoadBalance',
                      displayLabel: path,
                      ownerKey: 'A',
                      order: 2,
                      coordinator: coordinator,
                      expanded: true,
                      hierarchy: true,
                      detail: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.bySemanticsLabel(RegExp('LoadBalance')), findsOneWidget);
        expect(find.text('负载均衡'), width == 64 ? findsNothing : findsOneWidget);
        expect(find.text('LoadBalance'), findsNothing);
        final caption = find.byType(ScrollingProxyLabel);
        if (path.isEmpty) {
          expect(caption, findsNothing);
        } else {
          final label = tester.widget<ScrollingProxyLabel>(caption);
          expect(label.text, path);
          expect(label.coordinator, same(coordinator));
          expect(label.enableInternalLongPress, isFalse);
          expect(label.replayToken, true);
        }
        expect(tester.takeException(), isNull);
      }
    }
  });

  for (final reduced in [false, true]) {
    testWidgets(
      'glass extends left and reverses on a fixed axis, reduced=$reduced',
      (tester) async {
        final taps = <String>[];
        Future<void> pump(bool expanded) => tester.pumpWidget(
          _host(
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                ProxyHeaderActions(
                  detail: true,
                  hierarchy: true,
                  expanded: expanded,
                  toggleLabel: expanded ? 'Collapse' : 'Expand',
                  onToggle: () => taps.add('toggle'),
                  expandedActions: [
                    SoftOsDockButton(
                      tooltip: 'Locate',
                      icon: Icons.place,
                      onTap: () => taps.add('locate'),
                    ),
                    const SoftOsDockDivider(height: 18),
                    SoftOsDockButton(
                      tooltip: 'Test',
                      icon: Icons.network_check,
                      onTap: () => taps.add('test'),
                    ),
                    const SoftOsDockDivider(height: 18),
                  ],
                ),
              ],
            ),
            reduced: reduced,
          ),
        );
        await pump(false);
        await tester.pumpAndSettle();
        final glass = find.byType(ProxyActionGlass);
        final toggle = find.byKey(const ValueKey('proxy-fold-toggle'));
        final center = tester.getCenter(toggle);
        expect(tester.getSize(toggle), const Size(36, 44));
        expect(find.byType(BackdropFilter), findsNothing);
        expect(find.byType(SoftOsDockButton), findsOneWidget);
        final base = find
            .descendant(of: glass, matching: find.byType(DecoratedBox))
            .first;
        expect(tester.getSize(base), const Size.square(34));
        await pump(true);
        await tester.pump(const Duration(milliseconds: 70));
        expect(tester.getCenter(toggle), center);
        expect(
          tester.getSize(glass).width,
          reduced ? equals(110) : inExclusiveRange(36, 110),
        );
        await pump(false);
        await tester.pump(const Duration(milliseconds: 30));
        expect(tester.getCenter(toggle), center);
        await pump(true);
        await tester.pump(SurgeDurations.slide);
        expect(tester.getCenter(toggle), center);
        expect(tester.getSize(glass).width, 110);
        for (final action in ['Locate', 'Test', 'Collapse']) {
          await tester.tap(find.byTooltip(action));
        }
        expect(taps, ['locate', 'test', 'toggle']);
        await pump(false);
        await tester.pumpAndSettle();
        expect(tester.getCenter(toggle), center);
        expect(find.byType(SoftOsDockButton), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
