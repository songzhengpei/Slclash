import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/config/config_field_tile.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() async {
    // Real Latin glyph metrics for the mixed Chinese/English titles.
    final font = FontLoader('TileTest')..addFont(rootBundle.load('assets/fonts/JetBrainsMono-Regular.ttf'));
    await font.load();
  });

  Future<void> mount(WidgetTester tester, Widget tile, {double scale = 1, double width = 320}) async {
    final text = buildSlclashTextTheme().apply(fontFamily: 'TileTest');
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          textTheme: text,
          extensions: [SurgeTheme.light(), SurgeTypography.fromTextTheme(text)],
        ),
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: SizedBox(
              width: width,
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: tile),
            ),
          ),
        ),
      ),
    );
  }

  for (final (title, subtitle, value) in [
    ('全局用户代理（UA）', 'global-ua', 'clash-verge/v2.4.2'),
    ('独立 HTTP / SOCKS 端口', 'port · socks-port', 'HTTP 18080\nSOCKS 11080'),
  ]) {
    testWidgets('320dp keeps $title complete above the source badge', (tester) async {
      final row = ConfigSelectTile(
        title: title,
        subtitle: subtitle,
        value: value,
        source: FieldSource.profileOverride,
        onTap: () {},
      );
      await mount(tester, row);
      final label = find.text(title);
      final paragraph = tester.renderObject<RenderParagraph>(label);
      double caretY(int i) => paragraph.getOffsetForCaret(TextPosition(offset: i), Rect.zero).dy;
      expect(caretY(0), closeTo(caretY(title.length), 1));
      expect(paragraph.didExceedMaxLines, isFalse);
      final badge = find.byType(ConfigSourceBadge);
      expect(find.text('已修改'), findsOneWidget);
      final rect = tester.getRect(badge);
      expect(rect.left, tester.getTopLeft(label).dx);
      expect(rect.top, closeTo(tester.getBottomLeft(label).dy + 3, 1));
      final detail = tester.widget<Wrap>(find.ancestor(of: badge, matching: find.byType(Wrap)));
      expect(detail.children.first, isA<ConfigSourceBadge>());
      expect((detail.children[1] as Text).data, subtitle);
      expect(tester.takeException(), isNull);
      await mount(tester, row, scale: 1.5);
      expect(tester.takeException(), isNull);
      await mount(tester, row, width: 450);
      expect(
        tester.getCenter(find.text(value)).dy,
        closeTo(tester.getCenter(find.byType(ConfigSelectTile)).dy, 1),
      );
    });
  }

  testWidgets('a visible badge gets a second line even without secondary text', (tester) async {
    for (final source in FieldSource.values) {
      await mount(tester, ConfigSwitchTile(title: '代理', source: source, value: true, onChanged: (_) {}));
      if (source == FieldSource.profile || source == FieldSource.coreDefault) {
        expect(find.byType(ConfigSourceBadge), findsNothing);
      } else {
        final badge = tester.getRect(find.byType(ConfigSourceBadge));
        expect(badge.left, tester.getTopLeft(find.text('代理')).dx);
        expect(badge.top, greaterThan(tester.getBottomLeft(find.text('代理')).dy));
      }
    }
  });
}
