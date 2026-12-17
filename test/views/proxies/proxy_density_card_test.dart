import 'dart:math' as math;

import 'package:fl_clash/common/measure.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart'
    show Group, Proxy, SelectedProxyState;
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/proxies/card.dart';
import 'package:fl_clash/views/proxies/proxy_delay_pill.dart';
import 'package:fl_clash/views/proxies/proxy_header_detail.dart';
import 'package:fl_clash/views/proxies/proxy_polish.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(
  Widget child, {
  double scale = 1,
  StaticThemeSpec spec = StaticThemeSpec.grayBlackLight,
}) {
  final text = buildSlclashTextTheme();
  return MaterialApp(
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
      data: MediaQueryData(
        size: const Size(384, 800),
        textScaler: TextScaler.linear(scale),
      ),
      child: Scaffold(body: Center(child: child)),
    ),
  );
}

void main() {
  testWidgets('renewed single column preserves distinct numeric ends', (
    tester,
  ) async {
    const path = '模拟 · 山岚 Horizon · 同名长路径对照 · Bluebird Panorama · 末尾';
    const mixed = '🇨🇳 测试 👩🏽‍💻 é Example long label';
    for (final (prefix, digits, scale, renewal) in [
      (path, '06', 1.0, true),
      (path, '07', 1.0, true),
      (path, '01234567', 1.2, true),
      (mixed, '08', 1.2, true),
      (mixed, '012345678901234567890123456789', 1.2, true),
      ('短', '01', 1.2, true),
      (path, '06', 1.0, false),
      (path, 'East', 1.0, true),
    ]) {
      final name = '$prefix $digits';
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey((name, renewal)),
          overrides: [
            selectedProxyNameProvider.overrideWith((_, _) => name),
            realSelectedProxyStateProvider(
              name,
            ).overrideWithValue(SelectedProxyState(proxyName: name)),
            delayProvider(
              proxyName: name,
              testUrl: null,
            ).overrideWithValue(9999),
          ],
          child: _host(
            Builder(
              builder: (context) {
                final measure = Measure.of(context, scale);
                return SizedBox(
                  width: 352,
                  // Match getProxyTileHeight at the current text scale.
                  height:
                      29 + measure.bodyMediumHeight + measure.bodySmallHeight,
                  child: ProxyCard(
                    groupName: 'G',
                    testUrl: null,
                    proxy: Proxy(name: name, type: 'Socks5'),
                    groupType: GroupType.Selector,
                    type: ProxyCardType.min,
                    renewal: renewal,
                  ),
                );
              },
            ),
            scale: scale,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final title = find.byType(EmojiText);
      final label = tester.widget<EmojiText>(title).text;
      if (!renewal || digits == 'East' || prefix == '短') {
        expect(label, name);
      } else {
        final parts = label.split('…');
        expect(parts, hasLength(2));
        expect(
          prefix.characters.take(parts.first.characters.length).toString(),
          parts.first,
        );
        if (digits.length <= 8) {
          expect(parts.first, isNotEmpty);
          expect(parts.last, digits);
        } else {
          expect(parts.last, isNotEmpty);
          expect(digits, endsWith(parts.last));
        }
        final paragraph = tester.renderObject<RenderParagraph>(title);
        expect(paragraph.didExceedMaxLines, isFalse);
        expect(
          find.bySemanticsLabel(RegExp(RegExp.escape(name))),
          findsWidgets,
        );
      }
      expect(
        tester
            .widget<LongPressFullText>(find.byType(LongPressFullText))
            .message,
        name,
      );
      expect(find.text('9999 ms'), findsOneWidget);
      expect(
        tester.getTopRight(title).dx,
        lessThan(tester.getTopLeft(find.byType(SurgeDelayPill)).dx),
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'nested compact cards expose the resolved target or fall back to the type',
    (tester) async {
      const name = 'Group';
      const target = '🌐 Example long target 03';
      for (final resolved in [target, '', name]) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              selectedProxyNameProvider.overrideWith((_, _) => null),
              realSelectedProxyStateProvider(name).overrideWithValue(
                SelectedProxyState(group: true, proxyName: resolved),
              ),
              delayProvider(
                proxyName: name,
                testUrl: null,
              ).overrideWithValue(1928),
            ],
            child: _host(
              const SizedBox(
                width: 176,
                height: 61,
                child: ProxyCard(
                  groupName: 'G',
                  testUrl: null,
                  proxy: Proxy(name: name, type: 'Selector'),
                  groupType: GroupType.Selector,
                  type: ProxyCardType.expand,
                  compactColumn: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('1928 ms'), findsOneWidget);
        if (resolved == target) {
          expect(find.text('Selector'), findsNothing);
          expect(
            tester.widgetList<EmojiText>(find.byType(EmojiText)).last.text,
            '03',
          );
          expect(
            find.bySemanticsLabel(
              RegExp('Selector, 🌐 Example long target 03'),
            ),
            findsOneWidget,
          );
          expect(
            tester
                .widget<LongPressFullText>(find.byType(LongPressFullText))
                .message,
            '$name: $target · Selector',
          );
        } else {
          expect(find.text('Selector'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      }
    },
  );

  test(
    'dense header stays profile only',
    () => expect(proxyDensityEnabled, isFalse),
  );
  testWidgets('all group types use one baseline and unboxed English names', (
    tester,
  ) async {
    for (final spec in StaticThemeSpec.values) {
      for (final type in GroupType.values) {
        await tester.pumpWidget(
          _host(
            SizedBox(
              width: 240,
              child: ProxyGroupTitle(name: 'A', type: type, dense: true),
            ),
            spec: spec,
          ),
        );
        await tester.pump();
        final title = find.byType(EmojiText);
        final tag = find.text(type.name);
        expect(
          tester.getTopLeft(tag).dx - tester.getTopRight(title).dx,
          closeTo(8, .01),
        );
        double baseline(Finder element) {
          final box = tester.renderObject<RenderBox>(element);
          return tester.getTopLeft(element).dy +
              box.getDryBaseline(box.constraints, TextBaseline.alphabetic)!;
        }

        expect(baseline(title), closeTo(baseline(tag), .01));
        expect(
          find.descendant(
            of: find.byType(ProxyGroupTitle),
            matching: find.byType(DecoratedBox),
          ),
          findsNothing,
        );
        final a =
            tester.widget<Text>(tag).style!.color!.computeLuminance() + .05;
        final b = spec.colors.card.computeLuminance() + .05;
        expect(math.max(a / b, b / a), greaterThanOrEqualTo(4.5));
        expect(find.bySemanticsLabel('A, ${type.name}'), findsOneWidget);
      }
    }
  });

  testWidgets(
    'compact card preserves suffix, selection, fixed mark and full delay',
    (tester) async {
      const name = '🌐 示例长线路 Example Node 0123';
      const node = Proxy(name: name, type: 'VLESS');
      for (final (width, scale) in [(176.0, 1.0), (160.0, 1.1)]) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              selectedProxyNameProvider.overrideWith((_, _) => name),
              realSelectedProxyStateProvider(
                name,
              ).overrideWithValue(const SelectedProxyState(proxyName: name)),
              groupsProvider.overrideWithBuild(
                (_, _) => const [
                  Group(name: 'G', type: GroupType.URLTest, fixed: name),
                ],
              ),
              delayProvider(
                proxyName: name,
                testUrl: null,
              ).overrideWithValue(9999),
            ],
            child: _host(
              SizedBox(
                width: width,
                height: 61,
                child: const ProxyCard(
                  groupName: 'G',
                  testUrl: null,
                  proxy: node,
                  groupType: GroupType.URLTest,
                  type: ProxyCardType.expand,
                  compactColumn: true,
                ),
              ),
              scale: scale,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final card = tester.widget<SurgeSelectableRow>(
          find.byType(SurgeSelectableRow),
        );
        expect(card.selected, isTrue);
        expect(card.showBorder, isFalse);
        expect(card.showDivider, isFalse);
        expect(card.position, SurgeSelectableRowPosition.middle);
        expect(
          tester
              .widget<LongPressFullText>(find.byType(LongPressFullText))
              .message,
          name,
        );
        expect(find.byIcon(SurgeIcons.autoAwesome), findsOneWidget);
        expect(
          tester.widgetList<EmojiText>(find.byType(EmojiText)).last.text,
          '0123',
        );
        final pill = find.byType(ProxyDelayPill);
        expect(pill.hitTestable(), findsOneWidget);
        expect(find.text('9999 ms'), findsOneWidget);
        expect(
          tester.getBottomLeft(find.byType(CompactProxyName)).dy,
          lessThanOrEqualTo(tester.getTopLeft(pill).dy),
        );
        expect(
          tester.getTopRight(find.text('VLESS')).dx,
          lessThan(tester.getTopLeft(pill).dx),
        );
        expect(tester.takeException(), isNull);
      }
    },
  );
}
