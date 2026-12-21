import 'dart:ui' as ui;

import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/widgets/network_overview_card.dart';
import 'package:fl_clash/widgets/loading.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/dashboard_frosted_surface.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

const _v4 = IpInfo(ip: '198.51.100.142', countryCode: 'hk');
const _v6 = IpInfo(
  ip: '2001:0db8:42ab:6899:e8c1:ffff:0210:beef',
  countryCode: 'DE',
);
final _row = find.byType(OverviewDetectionRow);

Future<void> _pump(
  WidgetTester tester, {
  IpInfo? info,
  bool loading = false,
  bool checked = false,
  bool animate = false,
  bool reduced = false,
  bool enabled = true,
  double width = 384,
  double scale = 1,
  bool zh = true,
  bool dark = false,
  StaticThemePreset preset = StaticThemePreset.grayBlack,
}) async {
  final scaler = TextScaler.linear(scale);
  final layout = DashboardResponsiveLayout.fromViewport(
    viewportWidth: width,
    viewportHeight: 850,
    textScaler: scaler,
  );
  final spec = StaticThemeSpec.resolve(
    preset,
    dark ? Brightness.dark : Brightness.light,
  );
  final style = buildSlclashTextTheme();
  await tester.pumpWidget(
    MaterialApp(
      locale: zh ? const Locale('zh', 'CN') : const Locale('en'),
      supportedLocales: AppLocalizations.delegate.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        colorScheme: spec.colorScheme,
        textTheme: style,
        extensions: [
          SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
          SurgeTypography.fromTextTheme(style),
        ],
      ),
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(
            textScaler: scaler,
            boldText: scale > 1,
            disableAnimations: reduced,
          ),
          child: TickerMode(
            enabled: enabled,
            child: Center(
              child: SizedBox(
                width: layout.cardInnerWidth - 1,
                child: OverviewDetectionRow(
                  layout: layout,
                  ipInfo: info,
                  isLoading: loading,
                  hasChecked: checked,
                  shouldAnimate: animate,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  if (!animate || !loading || info != null || reduced || !enabled) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
  expect(tester.takeException(), isNull);
  expect(
    tester.getSize(_row).height,
    NetworkOverviewCardLayoutCalculator.detectionBarHeightFor(layout),
  );
}

Rect _painted(WidgetTester tester, Finder target) {
  final box = tester.renderObject<RenderBox>(target);
  return MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );
}

void main() {
  testWidgets('renewed addresses use proportional figures and keep both ends', (
    tester,
  ) async {
    debugNetworkDetectionRenewal = true;
    addTearDown(() => debugNetworkDetectionRenewal = null);
    for (final info in [_v4, _v6]) {
      await _pump(tester, info: info, width: 320, scale: 1.5);
      final address = find.byWidgetPredicate(
        (widget) => widget is Text && widget.semanticsLabel == info.ip,
      );
      final text = tester.widget<Text>(address);
      expect(text.textDirection, TextDirection.ltr);
      expect(text.style!.fontFeatures, [
        const FontFeature.proportionalFigures(),
      ]);
      expect(text.style!.fontSize, 14);
      expect(text.style!.letterSpacing, isNegative);
      expect(tester.getSemantics(address).label, contains(info.ip));
      expect(
        tester.widget<SlIcon>(find.byIcon(SurgeIcons.networkCheck)).renewal,
        isTrue,
      );
      if (info == _v6) {
        expect(text.data, startsWith('2001'));
        expect(text.data, endsWith('beef'));
        expect(tester.widget<Tooltip>(find.byType(Tooltip)).message, info.ip);
      } else {
        expect(text.data, info.ip);
      }
    }
  });

  for (final spec in StaticThemeSpec.values) {
    testWidgets(
      'quiet but distinct detection fill ${spec.preset} ${spec.brightness}',
      (tester) async {
        await _pump(
          tester,
          info: _v4,
          dark: spec.brightness == Brightness.dark,
          preset: spec.preset,
        );
        final surface = find.byType(DashboardFrostedSurface);
        final box =
            tester
                    .widget<DecoratedBox>(
                      find
                          .descendant(
                            of: surface,
                            matching: find.byType(DecoratedBox),
                          )
                          .first,
                    )
                    .decoration
                as BoxDecoration;
        final stops = box.gradient!.colors;
        final card = spec.colors.card;
        final label = tester.widget<Text>(find.text('网络检测')).style!.color!;
        final ip = tester.widget<Text>(find.text(_v4.ip)).style!.color!;
        var sum = 0.0;
        for (final stop in stops) {
          final tone = Color.alphaBlend(stop, card).computeLuminance();
          sum += tone;
          for (final ink in [label, ip]) {
            final ratio = (ink.computeLuminance() + .05) / (tone + .05);
            expect(ratio < 1 ? 1 / ratio : ratio, greaterThanOrEqualTo(4.5));
          }
        }
        // Compare the tinted plate with its own palette before adding glints.
        final base = card.computeLuminance();
        final solid = spec.colors.fill.computeLuminance();
        expect(
          (sum / stops.length - base) / (solid - base),
          inExclusiveRange(.35, 1),
        );
      },
    );
  }

  for (final dark in [false, true]) {
    testWidgets('rim fades between opposite arcs, dark=$dark', (tester) async {
      await _pump(tester, info: _v4, dark: dark);
      final surface = find.byType(DashboardFrostedSurface);
      expect(tester.widget<DashboardFrostedSurface>(surface).track, isFalse);
      final rim = tester
          .widget<CustomPaint>(
            find
                .descendant(of: surface, matching: find.byType(CustomPaint))
                .first,
          )
          .painter!;
      final recorder = ui.PictureRecorder();
      rim.paint(Canvas(recorder)..scale(3), const Size(311, 34));
      final picture = recorder.endRecording();
      final pixels = await tester.runAsync(() async {
        final image = await picture.toImage(933, 102);
        final data = await image.toByteData();
        image.dispose();
        return data!;
      });
      picture.dispose();
      int alpha(int x, int y) => pixels!.getUint8(4 * (933 * y + x) + 3);
      expect(alpha(120, 2), greaterThan(alpha(780, 99)));
      expect(alpha(780, 99), greaterThan(10));
      expect(alpha(740, 2), 0);
      expect(alpha(170, 99), lessThan(alpha(780, 99) / 3));
      expect(alpha(0, 0), 0);
      // Composite the reflection over the sampled warm-gray fill.
      final base = dark ? 54 : 239;
      double lift(int x, int y) => (255 - base) * alpha(x, y) / 255;
      expect(lift(320, 10) - lift(320, 91), inInclusiveRange(5, 9));
      expect(lift(320, 51), lessThan(lift(320, 10)));
      expect(lift(320, 51), greaterThan(lift(320, 91)));
      expect(lift(620, 10), lessThan(lift(320, 10) / 2));
      expect(lift(810, 91), inInclusiveRange(1, 3));
      expect(lift(810, 10).round(), 0);
      expect(rim.hitTest(const Offset(120, 2)), isFalse);
    });

    testWidgets(
      'glass matches card content width with symmetric insets, dark=$dark',
      (tester) async {
        for (final width in [280.0, 384.0, 412.0]) {
          for (final scale in [1.0, 2.0]) {
            await _pump(
              tester,
              info: _v6,
              width: width,
              scale: scale,
              dark: dark,
            );
            final layout = tester.widget<OverviewDetectionRow>(_row).layout;
            final row = tester.getRect(_row);
            final plate = find.descendant(
              of: _row,
              matching: find.byWidgetPredicate(
                (w) =>
                    w is DecoratedBox &&
                    w.decoration is BoxDecoration &&
                    (w.decoration as BoxDecoration).gradient != null,
              ),
            );
            expect(plate, findsOneWidget);
            final rect = tester.getRect(plate);
            final inset = layout.geometry(14);
            expect(rect, row);
            expect(rect.width, closeTo(layout.cardInnerWidth - 1, .01));
            if (width == 384 && scale == 1) {
              expect(tester.getSize(plate), const Size(315, 34));
            }
            final surface =
                tester.widget<DecoratedBox>(plate).decoration as BoxDecoration;
            expect(
              surface.borderRadius,
              BorderRadius.circular(tester.getSize(plate).height / 2),
            );
            expect(surface.border!.top.width, .5);
            expect(surface.boxShadow, isNull);
            expect(
              find.descendant(of: _row, matching: find.byType(BackdropFilter)),
              findsNothing,
            );
            final gradient = surface.gradient! as LinearGradient;
            expect(gradient.begin, Alignment.topLeft);
            expect(gradient.end, Alignment.bottomRight);
            expect(gradient.colors.every((color) => color.a < 1), isTrue);
            final card = SurgeTheme.of(tester.element(_row)).card;
            final tones = gradient.colors
                .map(
                  (color) => Color.alphaBlend(color, card).computeLuminance(),
                )
                .toList();
            expect(tones[1], greaterThan(tones.first));
            expect(tones[1], greaterThan(tones[2]));
            tones.sort();
            expect((tones.last + .05) / (tones.first + .05), lessThan(1.15));
            expect(
              tones,
              everyElement(
                dark
                    ? greaterThan(card.computeLuminance())
                    : lessThan(card.computeLuminance()),
              ),
            );
            final address = find.byWidgetPredicate(
              (w) => w is Text && w.semanticsLabel == _v6.ip,
            );
            expect(
              _painted(tester, address).right,
              closeTo(row.right - inset, .01),
            );
            expect(
              _painted(tester, find.byIcon(SurgeIcons.networkCheck)).left,
              closeTo(row.left + inset, .01),
            );
          }
        }
      },
    );
  }

  for (final zh in [true, false]) {
    testWidgets('address, flag and edges stay aligned, zh=$zh', (tester) async {
      for (final width in [280.0, 320.0, 384.0]) {
        for (final scale in [1.0, 1.5, 2.0]) {
          for (final ip in [_v4, _v6]) {
            await _pump(
              tester,
              info: ip,
              width: width,
              scale: scale,
              zh: zh,
              dark: scale > 1,
            );
            final row = tester.getRect(_row);
            final icon = _painted(tester, find.byIcon(SurgeIcons.networkCheck));
            final label = _painted(tester, find.text(zh ? '网络检测' : 'IP check'));
            final flag = _painted(
              tester,
              find.text(ip == _v4 ? '🇭🇰' : '🇩🇪'),
            );
            final address = find.byWidgetPredicate(
              (w) => w is Text && w.semanticsLabel == ip.ip,
            );
            final number = _painted(tester, address);
            final inset = tester
                .widget<OverviewDetectionRow>(_row)
                .layout
                .geometry(14);
            expect(icon.left, closeTo(row.left + inset, .01));
            expect(number.right, closeTo(row.right - inset, .01));
            expect(label.right, lessThan(flag.left));
            expect(flag.right, lessThan(number.left));
            for (final item in [icon, label, flag, number]) {
              expect(item.center.dy, closeTo(row.center.dy, .01));
              expect(item.height, lessThanOrEqualTo(row.height + .01));
            }
            if (zh && width == 384 && scale == 1) {
              expect(label.left - row.left, closeTo(14 + 18 + 8, .01));
            }
            final text = tester.widget<Text>(address);
            expect(
              text.style!.fontFeatures,
              contains(const FontFeature.tabularFigures()),
            );
            expect(tester.getSemantics(address).label, contains(ip.ip));
            if (ip == _v6) {
              expect(text.data, startsWith('2001'));
              expect(text.data, contains('…'));
              expect(text.data, endsWith('beef'));
              expect(
                tester.widget<Tooltip>(find.byType(Tooltip)).message,
                ip.ip,
              );
            } else {
              expect(text.data, ip.ip);
            }
          }
        }
      }
    });

    testWidgets('empty, failed and pending remain distinct, zh=$zh', (
      tester,
    ) async {
      await _pump(tester, zh: zh, width: 280, scale: 2);
      expect(find.bySemanticsLabel(zh ? '暂无数据' : 'No data'), findsOneWidget);
      await _pump(tester, zh: zh, width: 280, scale: 2, checked: true);
      expect(find.text(zh ? '检测失败' : 'Check failed'), findsOneWidget);
      await _pump(
        tester,
        zh: zh,
        width: 280,
        scale: 2,
        checked: true,
        loading: true,
      );
      expect(find.text(AppLocalizations.current.loading), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);
      await _pump(
        tester,
        zh: zh,
        info: _v4,
        checked: true,
        loading: true,
        animate: true,
      );
      expect(find.text(_v4.ip), findsOneWidget);
      expect(find.byType(CommonCircleLoading), findsNothing);
    });
  }

  testWidgets('long press exposes the complete IPv6 address', (tester) async {
    await _pump(tester, info: _v6, width: 320);
    await tester.longPress(find.byType(Tooltip));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text(_v6.ip), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('loading stops in background and honors reduced motion', (
    tester,
  ) async {
    for (var i = 0; i < 3; i++) {
      await _pump(tester, loading: true, animate: true);
      expect(tester.hasRunningAnimations, isTrue);
      await _pump(
        tester,
        loading: true,
        animate: i != 0,
        reduced: i == 1,
        enabled: i != 2,
      );
      expect(tester.hasRunningAnimations, isFalse);
    }
  });
}
