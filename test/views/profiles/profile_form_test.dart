import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/profiles/profile_form.dart';
import 'package:fl_clash/widgets/sheet_glass_scope.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final importing in [true, false]) {
    for (final zh in [true, false]) {
      testWidgets(
        'URL form importing=$importing zh=$zh handles disabled interval',
        (tester) async {
          final label = TextEditingController();
          final url = TextEditingController();
          final minutes = TextEditingController(text: '1440');
          final key = GlobalKey<FormState>();
          final spec = importing
              ? (zh
                    ? StaticThemeSpec.grayBlackLight
                    : StaticThemeSpec.grayBlackDark)
              : (zh
                    ? StaticThemeSpec.blueWhiteLight
                    : StaticThemeSpec.blueWhiteDark);
          final text = buildSlclashTextTheme();
          var enabled = false;
          addTearDown(label.dispose);
          addTearDown(url.dispose);
          addTearDown(minutes.dispose);
          addTearDown(() => tester.binding.setSurfaceSize(null));
          await tester.binding.setSurfaceSize(const Size(384, 854));
          Widget host({double scale = 1, bool file = false}) => MaterialApp(
            locale: zh ? const Locale('zh', 'CN') : const Locale('en'),
            supportedLocales: AppLocalizations.delegate.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
            ],
            theme: ThemeData(
              colorScheme: spec.colorScheme,
              textTheme: text,
              extensions: [
                SurgeTheme.fromColors(
                  spec.colors,
                  stateColors: spec.stateColors,
                ),
                SurgeTypography.fromTextTheme(text),
              ],
            ),
            home: Scaffold(
              body: SheetGlassScope(
                child: StatefulBuilder(
                  builder: (context, setState) => MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(textScaler: TextScaler.linear(scale)),
                    child: Form(
                      key: key,
                      child: ProfileFormFields(
                        label: label,
                        url: file ? null : url,
                        minutes: minutes,
                        autoUpdate: enabled,
                        onUpdateChanged: (value) =>
                            setState(() => enabled = value),
                        onImport: importing ? () {} : null,
                        fileActions: file ? const Text('File controls') : null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpWidget(host());
          await tester.pumpAndSettle();
          final fields = find.byType(TextField);
          final scroll = find.byType(SingleChildScrollView);
          final compact = tester.getSize(scroll).height;
          expect(compact, lessThan(430));
          expect(tester.widget<TextField>(fields.at(1)).maxLines, 4);
          expect(
            find.text('https://…'),
            importing ? findsOneWidget : findsNothing,
          );
          for (final invalid in [
            'invalid',
            'ftp://example.org',
            'https://example.org:65536',
            'https://example.org/a b',
            'http://',
          ]) {
            url.text = invalid;
            expect(key.currentState!.validate(), isFalse, reason: invalid);
          }
          url.text = 'https://example.com';
          expect(key.currentState!.validate(), importing);
          label.text = 'Test';
          expect(key.currentState!.validate(), isTrue);
          await tester.pumpAndSettle();
          final toggle = find.byType(SurgeSwitch);
          await tester.tap(toggle);
          await tester.pumpAndSettle();
          expect(tester.getSize(scroll).height, greaterThan(compact));
          expect(
            tester.widget<TextField>(fields.last).decoration!.suffixText,
            zh ? ' 分钟' : ' min',
          );
          for (final invalid in [
            'invalid',
            '0',
            '-5',
            '0x10',
            '9223372036854775807',
          ]) {
            minutes.text = invalid;
            expect(key.currentState!.validate(), isFalse, reason: invalid);
          }
          minutes.clear();
          expect(key.currentState!.validate(), isFalse);
          await tester.pumpAndSettle();
          await tester.tap(toggle);
          await tester.pump();
          expect(key.currentState!.validate(), isTrue);
          final fallback = importing
              ? defaultUpdateDuration
              : const Duration(minutes: 97);
          expect(
            profileUpdateDuration(
              enabled: enabled,
              minutes: minutes.text,
              fallback: fallback,
            ),
            fallback,
          );
          await tester.pumpAndSettle();
          expect(tester.getSize(scroll).height, compact);
          await tester.tap(toggle);
          await tester.pumpAndSettle();
          await tester.binding.setSurfaceSize(const Size(280, 250));
          await tester.pumpWidget(host(scale: 2));
          await tester.pumpAndSettle();
          await tester.ensureVisible(fields.last);
          await tester.pumpAndSettle();
          await tester.enterText(fields.last, '90');
          expect(key.currentState!.validate(), isTrue);
          expect(
            profileUpdateDuration(
              enabled: enabled,
              minutes: minutes.text,
              fallback: fallback,
            ),
            const Duration(minutes: 90),
          );
          if (!importing) {
            await tester.pumpWidget(host(file: true));
            await tester.pumpAndSettle();
            expect(fields, findsOneWidget);
            expect(toggle, findsNothing);
            expect(find.text('File controls'), findsOneWidget);
          }
        },
      );
    }
  }
}
