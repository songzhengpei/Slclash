import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_nav_lab.dart';
import 'package:fl_clash/widgets/surge/surge_nav_lens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final finish in NavFinish.values) {
    for (final dark in [false, true]) {
      testWidgets('$finish dark=$dark preserves geometry and taps', (
        tester,
      ) async {
        final taps = <int>[];
        final inset = dark ? 24.0 : 0.0;
        final bottom = dark ? 24.0 : 12.0;
        final nav = SurgeBottomNav(
          currentIndex: 0,
          items: const [
            SurgeBottomNavItem(
              icon: Icons.home,
              iconOutlined: Icons.home_outlined,
              label: 'Home',
            ),
            SurgeBottomNavItem(
              icon: Icons.settings,
              iconOutlined: Icons.settings_outlined,
              label: 'Settings',
            ),
          ],
          onTap: taps.add,
        );
        final textTheme = buildSlclashTextTheme();
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              textTheme: textTheme,
              brightness: dark ? Brightness.dark : Brightness.light,
              extensions: [
                dark ? SurgeTheme.dark() : SurgeTheme.light(),
                SurgeTypography.fromTextTheme(textTheme),
              ],
            ),
            home: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => taps.add(-1),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: MediaQuery(
                    data: MediaQueryData(
                      size: const Size(800, 600),
                      viewPadding: EdgeInsets.only(bottom: inset),
                    ),
                    child: Builder(
                      builder: (context) => nav.buildForFinish(context, finish),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        final rect = Rect.fromLTWH(21, 600 - bottom - 56, 758, 56);
        expect(tester.getRect(find.byType(ClipRRect)), rect);
        expect(find.byIcon(Icons.home), findsOneWidget);
        expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
        final sampled = {
          NavFinish.gaussian,
          NavFinish.glass,
          NavFinish.lens,
        }.contains(finish);
        final filter = find.byType(BackdropFilter);
        expect(filter, sampled ? findsOneWidget : findsNothing);
        if (sampled) {
          expect(tester.getRect(filter), rect);
          expect(
            find.ancestor(of: filter, matching: find.byType(ClipRRect)),
            findsOneWidget,
          );
        }
        expect(
          find.byType(SurgeNavLens),
          finish == NavFinish.lens ? findsOneWidget : findsNothing,
        );
        final mask = find.byWidgetPredicate(
          (widget) => widget is IgnorePointer && widget.child is CustomPaint,
        );
        if (finish == NavFinish.original) {
          expect(mask, findsNothing);
        } else {
          expect(
            tester.getRect(mask),
            Rect.fromLTRB(0, rect.top - 12, 800, 600),
          );
          expect(
            mask,
            paints..path(
              includes: [
                const Offset(5, 40),
                const Offset(400, 72),
                if (!sampled) const Offset(400, 40),
              ],
              excludes: [if (sampled) const Offset(400, 40)],
            ),
          );
        }
        await tester.tap(find.text('Home'));
        await tester.tap(find.text('Settings'));
        await tester.tapAt(Offset(5, rect.center.dy));
        await tester.tapAt(const Offset(400, 598));
        expect(taps, [0, 1, -1, -1]);
      });
    }
  }
}
