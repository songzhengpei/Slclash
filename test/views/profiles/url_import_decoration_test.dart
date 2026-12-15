import 'dart:ui' show Tristate;

import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/profiles/url_import_decoration.dart';
import 'package:fl_clash/widgets/input.dart';
import 'package:fl_clash/widgets/list.dart';
import 'package:fl_clash/widgets/sheet_glass_scope.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color text, Color background) {
  final a = Color.alphaBlend(text, background).computeLuminance() + 0.05;
  final b = background.computeLuminance() + 0.05;
  return a > b ? a / b : b / a;
}

void main() {
  for (final spec in StaticThemeSpec.values) {
    testWidgets('URL update switch on ${spec.preset} ${spec.brightness}', (
      tester,
    ) async {
      final surge = SurgeTheme.fromColors(
        spec.colors,
        stateColors: spec.stateColors,
      );
      final textTheme = buildSlclashTextTheme();
      var enabled = false;
      Widget host(bool glass) {
        final row = StatefulBuilder(
          builder: (_, setState) => SurgeToggleFieldRow(
            label: 'Update',
            value: enabled,
            onChanged: (value) => setState(() => enabled = value),
          ),
        );
        return MaterialApp(
          theme: ThemeData(
            colorScheme: spec.colorScheme,
            textTheme: textTheme,
            extensions: [surge, SurgeTypography.fromTextTheme(textTheme)],
          ),
          home: Scaffold(body: glass ? SheetGlassScope(child: row) : row),
        );
      }

      final toggle = find.byType(SurgeSwitch);
      BoxDecoration surface(BoxShape shape) => tester
          .widgetList<Container>(
            find.descendant(of: toggle, matching: find.byType(Container)),
          )
          .map((widget) => widget.decoration)
          .whereType<BoxDecoration>()
          .singleWhere((decoration) => decoration.shape == shape);
      Tristate state() => tester
          .getSemantics(toggle)
          .getSemanticsData()
          .flagsCollection
          .isToggled;

      await tester.pumpWidget(host(false));
      final normal = surface(BoxShape.circle);
      expect(normal.color, surge.elevatedCard);
      expect(surface(BoxShape.rectangle).color, surge.fill);

      await tester.pumpWidget(host(true));
      await tester.pumpAndSettle();
      expect(tester.getSize(toggle), const Size(48, 28));
      expect(state(), Tristate.isFalse);
      final knob = surface(BoxShape.circle);
      final track = surface(BoxShape.rectangle).color!;
      expect(_contrast(knob.color!, track), greaterThanOrEqualTo(3));
      expect(track.r, track.g);
      expect(track.b, track.g);
      expect(
        knob.boxShadow!.single.color.a,
        lessThan(normal.boxShadow!.single.color.a),
      );
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(state(), Tristate.isTrue);
      expect(
        surface(BoxShape.circle).color,
        surge.semantic.state.onToggleActive,
      );
      expect(
        surface(BoxShape.rectangle).color,
        surge.semantic.state.toggleActive,
      );
      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();
      expect(state(), Tristate.isFalse);
    });

    testWidgets('URL import hints on ${spec.preset} ${spec.brightness}', (
      tester,
    ) async {
      final surge = SurgeTheme.fromColors(spec.colors);
      final textTheme = buildSlclashTextTheme();
      final dark = spec.brightness == Brightness.dark;
      late InputDecoration ordinary;
      late InputDecoration url;
      for (final glass in [false, true]) {
        final fields = Builder(
          builder: (context) {
            ordinary = surgeInputDecoration(context, hintText: 'URL');
            url = urlImportDecoration(context, hintText: 'URL');
            return TextFormField(decoration: url);
          },
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              colorScheme: spec.colorScheme,
              textTheme: textTheme,
              extensions: [surge, SurgeTypography.fromTextTheme(textTheme)],
            ),
            home: Scaffold(
              body: glass ? SheetGlassScope(child: fields) : fields,
            ),
          ),
        );
        if (!glass) {
          expect(url, ordinary);
          continue;
        }

        final border = url.enabledBorder!.borderSide;
        expect(border.width, ordinary.enabledBorder!.borderSide.width);
        if (dark) {
          expect(url.enabledBorder, ordinary.enabledBorder);
        } else {
          expect(border.color.computeLuminance(), 0);
          expect(border.color.a, inExclusiveRange(0.10, 0.20));
        }
        expect(
          url.copyWith(
            hintStyle: ordinary.hintStyle,
            enabledBorder: ordinary.enabledBorder,
          ),
          ordinary,
        );
        // Nested sheet above the subscription list, below the header highlight.
        final backdrop = Color.alphaBlend(
          Colors.black.withValues(alpha: dark ? 0.20 : 0.16),
          surge.elevatedCard,
        );
        final sheet = Color.alphaBlend(
          surge.elevatedCard.withValues(alpha: dark ? 0.69 : 0.76),
          backdrop,
        );
        final fill = Color.alphaBlend(url.fillColor!, sheet);
        final ratio = _contrast(url.hintStyle!.color!, fill);
        expect(ratio, greaterThanOrEqualTo(4.8));
        expect(ratio, lessThan(_contrast(surge.textPrimary, fill)));
      }
    });
  }
}
