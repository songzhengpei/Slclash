import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/profiles/profile_form.dart';
import 'package:fl_clash/widgets/sheet_surface.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_sheet_finish.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _url =
    'https://example.org/subscription?template=example&name=personal&region=sample&example=long-text-for-local-preview';
const _error =
    'Check the address and enter a valid host name before continuing.';

Widget _host(
  Widget child, {
  required double scale,
  required double ime,
  bool reduced = false,
  bool zh = false,
}) {
  final spec = scale == 2
      ? StaticThemeSpec.grayBlackDark
      : StaticThemeSpec.grayBlackLight;
  final text = buildSlclashTextTheme();
  final surge = SurgeTheme.fromColors(
    spec.colors,
    stateColors: spec.stateColors,
  );
  return ProviderScope(
    child: MaterialApp(
      locale: zh ? const Locale('zh', 'CN') : const Locale('en'),
      supportedLocales: AppLocalizations.delegate.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      theme: ThemeData(
        colorScheme: spec.colorScheme,
        textTheme: text,
        extensions: [surge, SurgeTypography.fromTextTheme(text)],
      ),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: reduced,
            viewInsets: EdgeInsets.only(bottom: ime),
            viewPadding: const EdgeInsets.only(bottom: 24),
            padding: EdgeInsets.only(bottom: ime == 0 ? 24 : 0),
          ),
          child: Material(
            color: surge.background,
            child: Align(alignment: Alignment.bottomCenter, child: child),
          ),
        ),
      ),
    ),
  );
}

void main() {
  for (final (size, scale, ime) in [
    (const Size(384, 854), 1.5, 300.0),
    (const Size(320, 640), 2.0, 380.0),
  ]) {
    testWidgets(
      'mapping validation and cancel are reachable at $size x$scale',
      (t) async {
        await t.binding.setSurfaceSize(size);
        addTearDown(() => t.binding.setSurfaceSize(null));
        final dialog = AddDialog(
          renewal: true,
          title: 'Add host mapping',
          keyField: const Field(label: 'Host', value: 'demo.example.org'),
          valueField: Field(
            label: 'Target address',
            value: '',
            validator: (_) => _error,
          ),
        );
        await t.pumpWidget(_host(dialog, scale: scale, ime: 0));
        final field = find.byType(TextFormField).last;
        await t.ensureVisible(field);
        await t.tap(field);
        await t.enterText(field, _url);
        await t.pumpAndSettle();
        t.view.viewInsets = FakeViewPadding(
          bottom: ime * t.view.devicePixelRatio,
        );
        addTearDown(t.view.resetViewInsets);
        await t.pumpWidget(_host(dialog, scale: scale, ime: ime));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.byType(EditableText).last.hitTestable(), findsOneWidget);
        expect(
          t.getBottomLeft(find.byType(EditableText).last).dy,
          lessThanOrEqualTo(size.height - ime),
        );
        expect(
          t.widget<TextField>(find.byType(TextField).last).controller!.text,
          _url,
        );
        for (final item in [
          find.text(_error),
          find.byType(FilledButton).last,
          find.byType(FilledButton).first,
        ]) {
          await t.ensureVisible(item);
          await t.pumpAndSettle();
          expect(
            t.getBottomLeft(item).dy,
            lessThanOrEqualTo(size.height - ime),
          );
          expect(item.hitTestable(), findsOneWidget);
        }
      },
    );
    for (final importing in [true, false]) {
      testWidgets(
        'profile importing=$importing at $size x$scale keeps IME clearance',
        (t) async {
          await t.binding.setSurfaceSize(size);
          addTearDown(() => t.binding.setSurfaceSize(null));
          final label = TextEditingController(text: 'Example');
          final url = TextEditingController();
          final minutes = TextEditingController(text: 'bad');
          final form = GlobalKey<FormState>();
          addTearDown(label.dispose);
          addTearDown(url.dispose);
          addTearDown(minutes.dispose);
          var active = true;
          final sheet = SheetSurface(
            finish: SheetFinish.layered,
            glass04: true,
            color: Colors.grey,
            header: SizedBox(
              height: 72,
              child: Row(
                children: [
                  const Icon(Icons.close),
                  Expanded(
                    child: Text(
                      importing ? 'Import URL' : 'Edit',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const Icon(Icons.check),
                ],
              ),
            ),
            body: StatefulBuilder(
              builder: (_, update) => Form(
                key: form,
                child: ProfileFormFields(
                  label: label,
                  url: url,
                  minutes: minutes,
                  autoUpdate: active,
                  onUpdateChanged: (v) => update(() => active = v),
                  onImport: importing ? () {} : null,
                ),
              ),
            ),
          );
          await t.pumpWidget(
            _host(
              sheet,
              scale: scale,
              ime: 0,
              reduced: !importing,
              zh: scale == 1.5,
            ),
          );
          final scroll = find.byType(SingleChildScrollView);
          expect(t.getBottomLeft(scroll).dy, size.height - 24);
          final fields = find.byType(TextField);
          await t.enterText(fields.at(1), _url);
          await t.pumpWidget(
            _host(
              sheet,
              scale: scale,
              ime: ime,
              reduced: !importing,
              zh: scale == 1.5,
            ),
          );
          expect(form.currentState!.validate(), isFalse);
          await t.pumpAndSettle();
          await t.ensureVisible(fields.last);
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
          expect(url.text, _url);
          expect(t.getBottomLeft(scroll).dy, size.height - ime);
          expect(fields.last.hitTestable(), findsOneWidget);
          final interval = find.text(scale == 1.5 ? '间隔' : 'Interval');
          final input = find.byType(EditableText).last;
          if (scale == 2) {
            expect(
              t.getBottomLeft(interval).dy,
              lessThan(t.getTopLeft(input).dy),
            );
          } else {
            expect(t.getCenter(interval).dy, closeTo(t.getCenter(input).dy, 5));
          }
          await t.ensureVisible(find.byType(SurgeSwitch));
          await t.tap(find.byType(SurgeSwitch));
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
          expect(fields, findsNWidgets(2));
          expect(minutes.text, 'bad');
          await t.pumpWidget(
            _host(
              sheet,
              scale: scale,
              ime: 0,
              reduced: !importing,
              zh: scale == 1.5,
            ),
          );
          await t.pumpAndSettle();
          expect(t.getBottomLeft(scroll).dy, size.height - 24);
          expect(url.text, _url);
        },
      );
    }
  }
}
