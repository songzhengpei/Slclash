import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/config/config_field_tile.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() async {
    // Real Latin glyph metrics for the mixed Chinese/English titles.
    final font = FontLoader('TileTest')
      ..addFont(rootBundle.load('assets/fonts/JetBrainsMono-Regular.ttf'));
    await font.load();
  });

  Future<void> mount(
    WidgetTester tester,
    Widget tile, {
    double scale = 1,
    double width = 320,
    Locale locale = const Locale('zh', 'CN'),
  }) async {
    final text = buildSlclashTextTheme().apply(fontFamily: 'TileTest');
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        supportedLocales: const [Locale('en'), Locale('zh', 'CN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(
          textTheme: text,
          extensions: [SurgeTheme.light(), SurgeTypography.fromTextTheme(text)],
        ),
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: SizedBox(
              width: width,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: tile,
              ),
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
    testWidgets('320dp keeps $title aligned beside the source badge', (
      tester,
    ) async {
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
      double caretY(int i) =>
          paragraph.getOffsetForCaret(TextPosition(offset: i), Rect.zero).dy;
      expect(caretY(0), closeTo(caretY(title.length), 1));
      expect(paragraph.didExceedMaxLines, isFalse);
      final badge = find.byType(ConfigSourceBadge);
      expect(find.text('已修改'), findsOneWidget);
      final rect = tester.getRect(badge);
      expect(rect.left, greaterThan(tester.getTopRight(label).dx));
      expect(rect.center.dy, closeTo(tester.getCenter(label).dy, 1));
      expect(
        tester.getTopLeft(find.text(subtitle)).dy,
        greaterThan(rect.bottom),
      );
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

  testWidgets(
    'a visible badge stays on the first line without secondary text',
    (tester) async {
      for (final source in FieldSource.values) {
        await mount(
          tester,
          ConfigSwitchTile(
            title: '代理',
            source: source,
            value: true,
            onChanged: (_) {},
          ),
        );
        if (source == FieldSource.profile ||
            source == FieldSource.coreDefault) {
          expect(find.byType(ConfigSourceBadge), findsNothing);
        } else {
          final badge = tester.getRect(find.byType(ConfigSourceBadge));
          expect(
            badge.left,
            greaterThan(tester.getTopRight(find.text('代理')).dx),
          );
          expect(
            badge.center.dy,
            closeTo(tester.getCenter(find.text('代理')).dy, 1),
          );
        }
      }
    },
  );

  testWidgets(
    'read-only tiles retain inspection and notify on locked edits without mutating',
    (tester) async {
      var writes = 0;
      var views = 0;
      var hints = 0;
      await mount(
        tester,
        Column(
          children: [
            ConfigSwitchTile(
              title: '开关',
              value: false,
              readOnly: true,
              onReadOnlyTap: () => hints++,
              onChanged: (_) => writes++,
              onReset: () => writes++,
            ),
            ConfigSelectTile(
              title: '查看',
              readOnly: true,
              onView: () => views++,
              onReadOnlyTap: () => hints++,
              onTap: () => writes++,
              onReset: () => writes++,
              subtitle: 'dns.nameserver',
              preview: 'private.example',
            ),
          ],
        ),
      );
      expect(find.text('private.example'), findsNothing);
      await tester.tap(find.text('开关'));
      await tester.tapAt(
        tester.getCenter(find.byType(ConfigSwitchTile)) + const Offset(112, 0),
      );
      await tester.longPress(find.text('开关'));
      await tester.tap(find.text('查看'));
      await tester.longPress(find.text('查看'));
      expect(writes, 0);
      expect(hints, 3);
      expect(views, 2); // A held view-only tap may inspect, but never resets.
    },
  );

  testWidgets('editable overridden row exposes a visible 44dp reset button', (
    tester,
  ) async {
    var resets = 0;
    var toggles = 0;
    await mount(
      tester,
      ConfigSwitchTile(
        title: 'IPv6',
        value: true,
        source: FieldSource.profileOverride,
        onChanged: (_) => toggles++,
        onReset: () => resets++,
      ),
    );
    final reset = find.byTooltip('恢复订阅默认');
    expect(reset, findsOneWidget);
    expect(tester.getSize(reset).shortestSide, greaterThanOrEqualTo(44));
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(resets, 1);
    expect(toggles, 0);
  });

  testWidgets('source badges and reset tooltips localize cleanly in English', (
    tester,
  ) async {
    await mount(
      tester,
      Column(
        children: [
          ConfigSwitchTile(
            title: 'Auto field',
            value: true,
            source: FieldSource.appDefault,
            onChanged: (_) {},
          ),
          ConfigSwitchTile(
            title: 'Shared field',
            value: true,
            source: FieldSource.globalOverride,
            onChanged: (_) {},
            onReset: () {},
          ),
          ConfigSwitchTile(
            title: 'Profile field',
            value: true,
            source: FieldSource.profileOverride,
            onChanged: (_) {},
            onReset: () {},
          ),
        ],
      ),
      locale: const Locale('en'),
    );
    expect(find.text('Auto'), findsOneWidget);
    expect(find.text('Shared'), findsOneWidget);
    expect(find.text('Modified'), findsOneWidget);
    expect(find.byTooltip('Clear override'), findsOneWidget);
    expect(find.byTooltip('Reset to profile default'), findsOneWidget);
    for (final zh in ['自动补全', '共用设置', '已修改', '清除覆写', '恢复订阅默认']) {
      expect(find.text(zh), findsNothing);
      expect(find.byTooltip(zh), findsNothing);
    }
  });
}
