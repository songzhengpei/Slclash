import 'package:fl_clash/common/network_diagnostics_models.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/config.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/dashboard_surface.dart';
import 'package:fl_clash/views/dashboard/widgets/network_overview_card.dart';
import 'package:fl_clash/views/dashboard/widgets/overview_latency_bar.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Status = NetworkDiagnosticLatencyStatus;

NetworkDiagnosticTargetState _state(
  NetworkDiagnosticTarget target,
  _Status status, {
  int? ms,
  bool refreshing = false,
  String? country,
}) => NetworkDiagnosticTargetState(
  target: target,
  latencyStatus: status,
  latencyMs: ms,
  refreshing: refreshing,
  countryCode: country,
);

Widget _host(
  List<NetworkDiagnosticTargetState> results, {
  bool animate = false,
  VoidCallback? onRetest,
  double width = 384,
  double scale = 1,
  Locale locale = const Locale('en'),
  ColorScheme? scheme,
}) {
  final text = buildSlclashTextTheme();
  final colors = scheme ?? StaticThemeSpec.grayBlackLight.colorScheme;
  final scaler = TextScaler.linear(scale);
  final layout = DashboardResponsiveLayout.fromViewport(
    viewportWidth: width,
    viewportHeight: 850,
    textScaler: scaler,
  );
  return MaterialApp(
    locale: locale,
    supportedLocales: AppLocalizations.delegate.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    theme: ThemeData(
      colorScheme: colors,
      textTheme: text,
      extensions: [
        SurgeTheme.fromColorScheme(colors),
        SurgeTypography.fromTextTheme(text),
      ],
    ),
    home: MediaQuery(
      data: MediaQueryData(textScaler: scaler, boldText: scale > 1),
      child: Scaffold(
        body: Column(
          children: [
            SizedBox(
              width:
                  layout.cardInnerWidth -
                  1 -
                  (layout.requiresReflow ? 0 : layout.geometry(112)),
              child: OverviewLatencyPreview(
                results: {
                  for (final result in results) result.target.name: result,
                },
                onRetest: onRetest ?? () {},
                animate: animate,
                rowGap: layout.legacy(12),
                layout: layout,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

void main() {
  const github = NetworkDiagnosticTarget.github;
  const youtube = NetworkDiagnosticTarget.youtube;
  const gpt = NetworkDiagnosticTarget.chatgpt;
  final bars = find.byType(OverviewLatencyBar);

  testWidgets('only a latency refresh sweeps and each bar retests once', (
    tester,
  ) async {
    var taps = 0;
    final results = [
      _state(github, _Status.fresh, ms: 7, refreshing: true, country: 'JP'),
      _state(youtube, _Status.refreshing, ms: 180, refreshing: true),
      _state(gpt, _Status.refreshing, refreshing: true),
    ];
    await tester.pumpWidget(
      _host(results, animate: true, onRetest: () => taps++),
    );
    final controls = tester.widgetList<OverviewLatencyBar>(bars).toList();
    expect(controls.map((bar) => bar.pending), [false, true, true]);
    expect(controls.map((bar) => bar.fraction), [7 / 640, 180 / 640, null]);
    expect(controls.every((bar) => bar.animate), isTrue);
    expect(find.bySemanticsLabel('7ms'), findsOneWidget);
    expect(find.bySemanticsLabel('180ms'), findsOneWidget);
    expect(find.bySemanticsLabel('Checking'), findsOneWidget);
    expect(find.text('🇯🇵'), findsOneWidget);
    expect(find.byIcon(SurgeIcons.network), findsNWidgets(2));
    for (var i = 0; i < 3; i++) {
      expect(tester.getSize(find.byType(SurgePressable).at(i)).height, 24);
      await tester.tap(bars.at(i));
      await tester.pump();
      expect(taps, i + 1);
    }
    await tester.pumpWidget(_host(results));
    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('timeout and unavailable override previous measurements', (
    tester,
  ) async {
    final results = [
      _state(github, _Status.timeout, ms: 73, refreshing: true),
      _state(youtube, _Status.unavailable, ms: 12),
    ];
    await tester.pumpWidget(_host(results, animate: true));
    expect(find.text('Timeout'), findsOneWidget);
    expect(
      tester.getCenter(find.text('Timeout')).dy,
      closeTo(tester.getCenter(bars.first).dy, .01),
    );
    expect(find.bySemanticsLabel('Unavailable'), findsOneWidget);
    expect(find.bySemanticsLabel('No data'), findsOneWidget);
    for (final bar in tester.widgetList<OverviewLatencyBar>(bars)) {
      expect(bar.fraction, isNull);
      expect(bar.pending, isFalse);
    }
    await tester.pumpWidget(_host(results, locale: const Locale('zh', 'CN')));
    await tester.pumpAndSettle();
    expect(find.text('超时'), findsOneWidget);
    expect(
      tester.getCenter(find.text('超时')).dy,
      closeTo(tester.getCenter(bars.first).dy - .75, .01),
    );
    expect(find.bySemanticsLabel('不可用'), findsOneWidget);
    expect(find.bySemanticsLabel('暂无数据'), findsOneWidget);
  });

  testWidgets('dots and dashes follow the bar center, not the font baseline', (
    tester,
  ) async {
    for (final scale in [1.0, 2.0]) {
      for (final pending in [true, false]) {
        await tester.pumpWidget(
          _host(
            [
              if (pending)
                for (final target in NetworkDiagnosticTarget.all)
                  _state(target, _Status.refreshing, refreshing: true),
            ],
            scale: scale,
            locale: const Locale('zh', 'CN'),
            scheme: StaticThemeSpec.grayBlackDark.colorScheme,
          ),
        );
        await tester.pumpAndSettle();
        final labels = find.bySemanticsLabel(pending ? '检测中' : '暂无数据');
        expect(labels, findsNWidgets(3));
        final right = tester.getRect(find.byType(OverviewLatencyPreview)).right;
        for (var i = 0; i < 3; i++) {
          final center = tester.getCenter(bars.at(i)).dy;
          final rect = tester.getRect(labels.at(i));
          expect(rect.center.dy, closeTo(center, 0.01));
          expect(rect.right, closeTo(right, 0.01));
          expect(rect.width, closeTo(pending ? 12.4 : 8, 0.01));
          final shapes = find.descendant(
            of: labels.at(i),
            matching: find.byType(DecoratedBox),
          );
          expect(shapes, findsNWidgets(pending ? 3 : 1));
          for (var j = 0; j < (pending ? 3 : 1); j++) {
            final shape = shapes.at(j);
            final decoration =
                tester.widget<DecoratedBox>(shape).decoration as BoxDecoration;
            expect(
              decoration.color,
              StaticThemeSpec.grayBlackDark.colors.textSecondary,
            );
            expect(tester.getCenter(shape).dy, closeTo(center, 0.01));
            if (pending) {
              expect(decoration.shape, BoxShape.circle);
              expect(tester.getSize(shape), const Size.square(2.2));
            }
          }
        }
        expect(tester.binding.transientCallbackCount, 0);
      }
    }
  });

  testWidgets('readout and icons stay in fixed slots across refreshes', (
    tester,
  ) async {
    for (final width in [280.0, 300.0, 320.0, 384.0, 412.0]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        List<Rect>? previous;
        for (final ms in [1, 179, 180, 419, 420, 123456]) {
          await tester.pumpWidget(
            _host(
              [
                _state(github, _Status.fresh, ms: ms, country: 'DE'),
                _state(youtube, _Status.fresh, ms: 320),
                _state(gpt, _Status.fresh, ms: 640),
              ],
              width: width,
              scale: scale,
            ),
          );
          expect(tester.takeException(), isNull);
          final bar = tester.widget<OverviewLatencyBar>(bars.first);
          expect(bar.fraction, (ms / 640).clamp(0.0, 1.0));
          final middle = tester.widget<OverviewLatencyBar>(bars.at(1));
          final slow = tester.widget<OverviewLatencyBar>(bars.last);
          expect(bar.color == middle.color, ms >= 180 && ms < 420);
          expect(bar.color == slow.color, ms >= 420);
          final panel = tester.getRect(find.byType(OverviewLatencyPreview));
          final slots = [
            panel,
            for (var i = 0; i < 3; i++) tester.getRect(bars.at(i)),
          ];
          if (previous != null) expect(slots, previous);
          previous = slots;
          expect(panel.height, closeTo(99 * bar.height / 8, 0.01));
          expect(
            tester.getCenter(find.text('🇩🇪')).dy,
            closeTo(slots[1].center.dy, 0.01),
          );
          final text = find.byWidgetPredicate(
            (w) => w is Text && w.semanticsLabel == '${ms}ms',
          );
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: text, matching: find.byType(RichText)),
          );
          expect(paragraph.didExceedMaxLines, isFalse);
          final end = paragraph.localToGlobal(
            paragraph.size.bottomRight(Offset.zero),
          );
          expect(end.dx, closeTo(panel.right, 0.01));
          final widget = tester.widget<Text>(text);
          expect(widget.style!.fontSize, 13);
          expect(
            widget.style!.fontFeatures,
            contains(const FontFeature.tabularFigures()),
          );
          expect(
            (widget.textSpan! as TextSpan).children!.last.style!.fontSize,
            11,
          );
        }
      }
    }
  });

  testWidgets('readings and timeout keep contrast across card themes', (
    tester,
  ) async {
    for (final scheme in [
      for (final spec in StaticThemeSpec.values) spec.colorScheme,
      for (final variant in dynamicColorSchemeVariants)
        for (final brightness in Brightness.values)
          ColorScheme.fromSeed(
            seedColor: Colors.green,
            brightness: brightness,
            dynamicSchemeVariant: variant,
          ),
    ]) {
      final card = DashboardSurface.cardDecoration(
        surge: SurgeTheme.fromColorScheme(scheme),
        brightness: scheme.brightness,
        borderRadius: BorderRadius.zero,
        variant: DashboardSurfaceVariant.matte,
      );
      await tester.pumpWidget(
        _host([
          _state(github, _Status.fresh, ms: 66),
          _state(youtube, _Status.timeout),
        ], scheme: scheme),
      );
      await tester.pumpAndSettle();
      final readings = tester.widgetList<Text>(find.byType(Text));
      expect(readings.length, 2);
      final dash = tester.widget<DecoratedBox>(
        find.descendant(
          of: find.bySemanticsLabel('No data'),
          matching: find.byType(DecoratedBox),
        ),
      );
      for (final color in [
        for (final text in readings) text.style!.color!,
        (dash.decoration as BoxDecoration).color!,
      ]) {
        final ink = color.computeLuminance() + 0.05;
        for (final color in card.gradient!.colors) {
          final surface = color.computeLuminance() + 0.05;
          expect(
            ink > surface ? ink / surface : surface / ink,
            greaterThanOrEqualTo(4.5),
          );
        }
      }
    }
  });
}
