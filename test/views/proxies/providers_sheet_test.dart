import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/core.dart';
import 'package:fl_clash/models/profile.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/proxies/providers.dart';
import 'package:fl_clash/widgets/sheet_surface.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_sheet_finish.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

ExternalProvider _provider(
  String name, {
  bool http = true,
  bool rule = false,
  int count = 88,
}) => ExternalProvider(
  name: name,
  type: rule ? 'Rule' : 'Proxy',
  count: count,
  vehicleType: http ? 'HTTP' : 'File',
  updateAt: DateTime.now().subtract(const Duration(hours: 2)),
  subscriptionInfo: rule
      ? null
      : const SubscriptionInfo(
          download: 5,
          upload: 1,
          total: 10,
          expire: 1900000000,
        ),
);

Widget _host(
  List<ExternalProvider> items, {
  StaticThemeSpec spec = StaticThemeSpec.grayBlackLight,
  bool updating = false,
  Widget child = const ProvidersView(glass: true),
}) {
  final text = buildSlclashTextTheme();
  return ProviderScope(
    overrides: [
      providersProvider.overrideWithBuild((_, _) => items),
      if (updating)
        isUpdatingProvider(
          items.first.updatingKey,
        ).overrideWithBuild((_, _) => true),
    ],
    child: MaterialApp(
      localizationsDelegates: const [AppLocalizations.delegate],
      theme: ThemeData(
        colorScheme: spec.colorScheme,
        textTheme: text,
        extensions: [
          SurgeTypography.fromTextTheme(text),
          SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
        ],
      ),
      home: SheetProvider(
        type: SheetType.bottomSheet,
        child: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(width: 352, child: child),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('default debug route uses original provider list', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host([_provider('Sample')], child: const ProvidersView()),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<AdaptiveSheetScaffold>(find.byType(AdaptiveSheetScaffold))
          .materialPreview,
      isFalse,
    );
    expect(find.byType(SoftOsControlDock), findsOneWidget);
  });

  testWidgets('empty sheet wraps its content', (tester) async {
    await tester.pumpWidget(_host([]));
    await tester.pumpAndSettle();
    expect(find.text('No data'), findsOneWidget);
    expect(find.byIcon(SurgeIcons.sync), findsNothing);
    expect(
      tester.getSize(find.byType(AdaptiveSheetScaffold)).height,
      lessThan(300),
    );
  });

  testWidgets('one file group wraps and only offers upload', (tester) async {
    await tester.pumpWidget(
      _host([_provider('Local', http: false, rule: true, count: 0)]),
    );
    await tester.pumpAndSettle();
    expect(find.text('Rule providers'), findsOneWidget);
    expect(find.byIcon(SurgeIcons.sync), findsNothing);
    expect(find.text('Proxy providers'), findsNothing);
    expect(find.textContaining('0 entries'), findsOneWidget);
    expect(find.byIcon(SurgeIcons.uploadFile), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(ProviderItem),
        matching: find.byIcon(SurgeIcons.sync),
      ),
      findsNothing,
    );
    expect(
      tester.getSize(find.byType(AdaptiveSheetScaffold)).height,
      lessThan(340),
    );
  });

  for (final spec in StaticThemeSpec.values) {
    testWidgets(
      '${spec.preset} ${spec.brightness} one filter, subscription and independent actions',
      (tester) async {
        const name = 'Example of a very long provider name with a suffix 123';
        final items = [
          _provider(name),
          _provider('File', http: false, rule: true),
        ];
        await tester.pumpWidget(_host(items, spec: spec));
        await tester.pumpAndSettle();
        final sheet = tester.widget<AdaptiveSheetScaffold>(
          find.byType(AdaptiveSheetScaffold),
        );
        expect(sheet.materialPreview, isTrue);
        // The profile route applies this surface; debug uses the original one.
        await tester.pumpWidget(
          _host(
            items,
            spec: spec,
            child: SheetSurface(
              finish: SheetFinish.layered,
              glass04: true,
              color: spec.colors.background,
              header: const SizedBox(height: 60),
              body: sheet.body,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(BackdropFilter), findsOneWidget);
        expect(find.byType(DecoratedSliver), findsNWidgets(2));
        expect(find.byTooltip(name), findsOneWidget);
        expect(find.textContaining('88 entries'), findsNWidgets(2));
        final progress = find.byType(LinearProgressIndicator);
        expect(
          tester.widget<LinearProgressIndicator>(progress).value,
          closeTo(.6, .001),
        );
        expect(
          ProgressIndicatorTheme.of(tester.element(progress)).borderRadius,
          BorderRadius.circular(3),
        );
        final upload = find.byTooltip('Upload').first;
        final sync = find.byTooltip('Sync');
        expect(tester.getSize(upload), const Size.square(44));
        expect(tester.getSize(sync), const Size.square(44));
        expect(tester.getRect(upload).overlaps(tester.getRect(sync)), isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('many rules remain scrollable while an HTTP provider updates', (
    tester,
  ) async {
    final items = List.generate(120, (i) => _provider('Rule $i', rule: true));
    await tester.pumpWidget(_host(items, updating: true));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Rule 119'), findsNothing);
    expect(
      tester.widgetList<ProviderItem>(find.byType(ProviderItem)).length,
      lessThan(30),
    );
    await tester.scrollUntilVisible(
      find.text('Rule 119'),
      350,
      maxScrolls: 100,
    );
    expect(find.text('Rule 119'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
