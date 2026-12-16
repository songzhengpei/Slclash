import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/widgets/surge_dashboard_hero.dart';
import 'package:fl_clash/widgets/selection_check.dart';
import 'package:fl_clash/widgets/sheet_glass_scope.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host({
  required Widget child,
  double width = 344,
  double scale = 1,
  bool dark = false,
}) {
  final text = buildSlclashTextTheme();
  final spec = dark
      ? StaticThemeSpec.grayBlackDark
      : StaticThemeSpec.grayBlackLight;
  return MaterialApp(
    theme: ThemeData(
      colorScheme: spec.colorScheme,
      textTheme: text,
      extensions: [
        SurgeTypography.fromTextTheme(text),
        SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
      ],
    ),
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: SheetGlassScope(
          child: Center(
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    ),
  );
}

void main() {
  for (final (type, delay) in <(String?, int?)>[
    ('URL', null),
    ('Selector', null),
    (null, 37),
    (null, -1),
    (null, null),
  ]) {
    testWidgets(
      'selection follows the name and keeps right alignment for $type and $delay',
      (tester) async {
        var taps = 0;
        Widget row(String name, bool selected, {bool renewal = true}) =>
            DashboardSelectionRow(
              name: name,
              type: type,
              delay: delay,
              selected: selected,
              renewal: renewal,
              onTap: () {
                taps++;
              },
            );
        await tester.pumpWidget(
          _host(child: Column(children: [row('HK', true), row('JP', false)])),
        );
        final check = find.byIcon(SurgeIcons.confirm);
        expect(check, findsOneWidget);
        expect(find.byIcon(SurgeIcons.success), findsNothing);
        final label = find.text('HK');
        expect(
          tester.getTopLeft(check).dx - tester.getTopRight(label).dx,
          closeTo(6, .01),
        );
        expect(tester.getSize(check), const Size.square(16));
        expect(
          tester.getTopLeft(label).dx,
          closeTo(tester.getTopLeft(find.text('JP')).dx, .51),
        );
        expect(
          tester
              .widgetList<SurgeSelectableRow>(find.byType(SurgeSelectableRow))
              .map((e) => e.selected),
          [true, false],
        );
        if (type != null || delay != null) {
          final trailing = find.text(
            type ?? (delay! < 0 ? 'Timeout' : '${delay}ms'),
          );
          expect(
            tester.getTopRight(trailing.first).dx,
            closeTo(tester.getTopRight(trailing.last).dx, .51),
          );
        }
        await tester.tap(find.text('JP'));
        await tester.pumpAndSettle();
        expect(taps, 1);
        await tester.pumpWidget(_host(child: row('HK', true, renewal: false)));
        expect(find.byIcon(SurgeIcons.success), findsOneWidget);
        expect(find.byType(SelectionCheck), findsNothing);
        await tester.pumpWidget(
          _host(
            child: row('Long name ' * 12, true),
            dark: true,
            width: 280,
            scale: 1.4,
          ),
        );
        expect(tester.takeException(), isNull);
        expect(check, findsOneWidget);
        expect(
          tester.getTopRight(check).dx,
          lessThanOrEqualTo(
            tester.getTopRight(find.byType(SurgeSelectableRow)).dx - 12,
          ),
        );
      },
    );
  }
}
