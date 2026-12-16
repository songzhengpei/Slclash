import 'package:fl_clash/common/icons.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _details = [
  SurgeIcons.account,
  SurgeIcons.accountBox,
  SurgeIcons.api,
  SurgeIcons.appearance,
  SurgeIcons.colorize,
  SurgeIcons.contrast,
  SurgeIcons.blur,
  SurgeIcons.themeLight,
  SurgeIcons.themeDark,
  SurgeIcons.language,
  SurgeIcons.keyboard,
  SurgeIcons.computer,
  SurgeIcons.memory,
  SurgeIcons.storage,
  SurgeIcons.library,
  SurgeIcons.list,
  SurgeIcons.twoColumns,
  SurgeIcons.timeline,
  SurgeIcons.schedule,
  SurgeIcons.timer,
  SurgeIcons.settings,
  SurgeIcons.build,
  SurgeIcons.developer,
  SurgeIcons.code,
  SurgeIcons.codeOff,
  SurgeIcons.compress,
  SurgeIcons.polymer,
  SurgeIcons.doubleArrow,
  SurgeIcons.water,
  SurgeIcons.map,
  SurgeIcons.explore,
  SurgeIcons.update,
  SurgeIcons.systemUpdate,
  SurgeIcons.password,
  SurgeIcons.lock,
  SurgeIcons.apps,
  SurgeIcons.agenda,
  SurgeIcons.alignLeft,
  SurgeIcons.dashboardCustomize,
  SurgeIcons.stars,
  SurgeIcons.rocket,
  SurgeIcons.autoAwesome,
  SurgeIcons.style,
  SurgeIcons.swap,
  SurgeIcons.emergency,
  SurgeIcons.verticalAlignTop,
  SurgeIcons.camera,
  SurgeIcons.flashAuto,
  SurgeIcons.flashOn,
  SurgeIcons.flashOff,
  SurgeIcons.monitorHealth,
  SurgeIcons.mediaCheck,
  SurgeIcons.gpt,
  SurgeIcons.youtube,
  SurgeIcons.health,
  SurgeIcons.wifiDisabled,
  SurgeIcons.photoLibrary,
  SurgeIcons.errorOutline,
  SurgeIcons.textFields,
  SurgeIcons.dataObject,
  SurgeIcons.findReplace,
  SurgeIcons.libraryOutline,
  SurgeIcons.expandLess,
  SurgeIcons.expandMore,
  SurgeIcons.verticalAlignBottom,
];

void main() {
  test('detail glyphs resolve while the link keeps its original shape', () {
    for (final icon in _details) {
      expect(SlIcon.supports(icon), isTrue, reason: icon.toString());
    }
    expect(SlIcon.supports(SurgeIcons.link), isFalse);
  });
  for (final dark in [false, true]) {
    testWidgets(
      'detail icons preserve size and render with and without accents, dark=$dark',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? ThemeData.dark() : ThemeData.light(),
            home: Scaffold(
              body: Wrap(
                children: [
                  for (final duotone in [true, false])
                    for (final icon in _details)
                      SlIcon(
                        icon,
                        renewal: true,
                        size: 24,
                        duotone: duotone,
                        color: dark ? Colors.white : Colors.black,
                      ),
                ],
              ),
            ),
          ),
        );
        final icons = find.byType(SlIcon);
        expect(icons, findsNWidgets(_details.length * 2));
        expect(tester.getSize(icons.first), const Size.square(24));
        expect(
          find.descendant(of: icons, matching: find.byType(CustomPaint)),
          findsNWidgets(_details.length * 2),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
