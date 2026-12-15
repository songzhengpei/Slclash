import 'dart:ui' as ui;

import 'package:fl_clash/views/proxies/header_material.dart';
import 'package:fl_clash/views/proxies/scrolling_label.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

const radius = BorderRadius.vertical(top: Radius.circular(16));
const key = ValueKey('sample');

Future<void> pumpHeader(
  WidgetTester tester,
  HeaderMaterial mode, {
  bool dark = false,
  double reveal = 1,
  Widget child = const SizedBox.expand(),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? ThemeData.dark() : ThemeData.light(),
      home: Center(
        child: RepaintBoundary(
          key: key,
          child: SizedBox(
            width: 384,
            height: 74,
            child: ColoredBox(
              color: const Color(0xffd04050),
              child: HeaderSurface(
                card: dark ? Colors.black : Colors.white,
                background: const Color(0xff285060),
                radius: radius,
                material: mode,
                reveal: reveal,
                child: child,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  test('pin uses padded list origin and hands off at the next real row', () {
    HeaderPosition? at(double scroll) =>
        pinnedHeaderPosition([0, 684, 941], scroll, 74);
    expect(pinnedHeaderPosition([], 500, 74), isNull);
    expect(at(-20), isNull);
    expect(at(16.5), isNull);
    expect(at(16.6), (index: 0, push: 0.0, reveal: 0.0));
    expect(at(90)!.reveal, 0);
    expect(at(98)!.reveal, .5);
    expect(at(106)!.reveal, 1);
    expect(at(300), at(106));
    expect(at(626)!.push, 0);
    expect(at(663)!.push, 37);
    expect(at(699.9)!.push, closeTo(73.9, .001));
    expect(at(700), isNull);
    expect(at(701), (index: 1, push: 0.0, reveal: 0.0));
    expect(at(1200), (index: 2, push: 0.0, reveal: 1.0));
  });

  test('04 keeps its baseline blur and luma-preserving color matrix', () {
    expect(SurgeGlass.enabled, isFalse);
    const red = .2126 * .12;
    const green = .7152 * .12;
    const blue = .0722 * .12;
    expect(
      SurgeGlass.filter,
      ui.ImageFilter.compose(
        inner: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        outer: const ColorFilter.matrix([
          1.12 - red, -green, -blue, 0, 0, //
          -red, 1.12 - green, -blue, 0, 0, //
          -red, -green, 1.12 - blue, 0, 0, //
          0, 0, 0, 1, 0,
        ]),
      ),
    );
    expect(SurgeGlass.shieldOpacity, .75);
    expect(SurgeGlass.tint(false), .44);
    expect(SurgeGlass.tint(true), .52);
    expect(HeaderMaterial.clear.filter, same(SurgeGlass.filter));
    expect(HeaderMaterial.values.where((mode) => mode.protectsActions), [
      HeaderMaterial.glass,
      HeaderMaterial.clear,
    ]);
  });

  test('03 and 04 share the exact filter, only the tint changes', () {
    expect(HeaderMaterial.glass.filter, same(HeaderMaterial.clear.filter));
    expect(
      HeaderMaterial.frost.filter,
      ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
    );
    for (final dark in [false, true]) {
      expect(HeaderMaterial.solid.tint(dark), 1);
      expect(HeaderMaterial.clear.tint(dark), SurgeGlass.tint(dark));
      expect(
        HeaderMaterial.glass.tint(dark) - HeaderMaterial.clear.tint(dark),
        closeTo(.08, 1e-9),
      );
    }
  });

  for (final dark in [false, true]) {
    testWidgets('one clipped background only, dark=$dark', (tester) async {
      for (final mode in HeaderMaterial.values) {
        await pumpHeader(tester, mode, dark: dark, reveal: 0);
        expect(find.byType(BackdropFilter), findsNothing);
        await pumpHeader(tester, mode, dark: dark);
        final filter = find.byType(BackdropFilter);
        if (mode == HeaderMaterial.solid) {
          expect(filter, findsNothing);
          continue;
        }
        expect(filter, findsOneWidget);
        expect(tester.widget<BackdropFilter>(filter).filter, same(mode.filter));
        expect(tester.getSize(filter), const Size(352, 74));
        final clip = find.ancestor(
          of: filter,
          matching: find.byType(ClipRRect),
        );
        expect(tester.widget<ClipRRect>(clip).borderRadius, radius);
        final tint = tester.widget<BackdropFilter>(filter).child! as ColoredBox;
        final expected = switch (mode) {
          HeaderMaterial.frost => dark ? .82 : .78,
          HeaderMaterial.glass => dark ? .60 : .52,
          _ => dark ? .52 : .44,
        };
        expect(tint.color.a, closeTo(expected, 1e-9));
      }
    });
  }

  testWidgets('outside corners mask the list while center passes its color', (
    tester,
  ) async {
    Future<Color> sample(double reveal, int x, int y) async {
      await pumpHeader(tester, HeaderMaterial.glass, reveal: reveal);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(key),
      );
      final color = await tester.runAsync(() async {
        final image = await boundary.toImage();
        final data = await image.toByteData();
        image.dispose();
        final i = (384 * y + x) * 4;
        return Color.fromARGB(
          255,
          data!.getUint8(i),
          data.getUint8(i + 1),
          data.getUint8(i + 2),
        );
      });
      return color!;
    }

    expect(await sample(0, 192, 37), Colors.white);
    expect(await sample(1, 4, 37), const Color(0xff285060));
    expect(await sample(1, 17, 1), const Color(0xff285060));
    final center = await sample(1, 192, 37);
    expect(center.r, greaterThan(center.g + .15));
    expect(center.g, inInclusiveRange(.57, .69));
  });

  testWidgets('live label and press state survive changing the surface', (
    tester,
  ) async {
    final coordinator = ProxyLabelPlaybackCoordinator()..setPageActive(true);
    addTearDown(coordinator.dispose);
    int taps = 0;
    Widget content() => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => taps++,
      child: Center(
        child: SizedBox(
          width: 96,
          child: ScrollingProxyLabel(
            text: 'A long node name playing across each material',
            style: const TextStyle(fontSize: 12),
            coordinator: coordinator,
            replayToken: true,
          ),
        ),
      ),
    );
    await pumpHeader(tester, HeaderMaterial.glass, child: content());
    await tester.pump(const Duration(milliseconds: 700));
    final label = find.byType(ScrollingProxyLabel);
    final original = tester.state(label);
    expect(coordinator.hasActivePlayback, isTrue);
    final press = await tester.startGesture(
      tester.getCenter(find.byKey(key)) + const Offset(120, 0),
    );
    for (final mode in HeaderMaterial.values) {
      await pumpHeader(tester, mode, child: content());
      expect(tester.state(label), same(original));
      expect(coordinator.hasActivePlayback, isTrue);
      expect(
        find.ancestor(of: label, matching: find.byType(BackdropFilter)),
        findsNothing,
      );
    }
    await press.up();
    expect(taps, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('shield follows real control size and does not change tap area', (
    tester,
  ) async {
    final theme = ThemeData.light();
    int taps = 0;
    for (final count in [1, 3]) {
      for (final width in [320.0, 384.0, 480.0]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme.copyWith(
              extensions: [SurgeTheme.fromColorScheme(theme.colorScheme)],
            ),
            home: MediaQuery(
              data: MediaQueryData(size: Size(width, 800)),
              child: Builder(
                builder: (context) => Row(
                  children: [
                    HeaderActionShield(
                      card: Colors.white,
                      enabled: true,
                      height: SoftOsMetrics.of(context).value(34),
                      child: SoftOsControlDock(
                        height: 34,
                        children: [
                          for (int i = 0; i < count; i++) ...[
                            if (i > 0) const SoftOsDockDivider(),
                            SoftOsDockButton(
                              tooltip: 'button $i',
                              icon: Icons.arrow_upward,
                              onTap: () => taps++,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final mask = find
            .descendant(
              of: find.byType(HeaderActionShield),
              matching: find.byType(DecoratedBox),
            )
            .first;
        final dock = find
            .descendant(
              of: find.byType(SoftOsControlDock),
              matching: find.byType(DecoratedBox),
            )
            .first;
        expect(tester.getRect(mask), tester.getRect(dock));
        final decoration =
            tester.widget<DecoratedBox>(mask).decoration as BoxDecoration;
        expect(decoration.color!.a, .75);
        expect(
          decoration.borderRadius,
          BorderRadius.circular(tester.getSize(dock).height / 2),
        );
        await tester.tap(find.byType(SoftOsDockButton).last);
        await tester.pumpAndSettle();
      }
    }
    expect(taps, 6);
  });
}
