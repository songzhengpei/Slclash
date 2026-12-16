import 'dart:ui' as ui;

import 'package:fl_clash/common/icons.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

const _navigation = [
  SurgeIcons.dashboardOutlined,
  SurgeIcons.proxiesOutlined,
  SurgeIcons.profilesOutlined,
  SurgeIcons.toolsOutlined,
  SurgeIcons.dashboardFilled,
  SurgeIcons.proxiesFilled,
  SurgeIcons.profilesFilled,
  SurgeIcons.toolsFilled,
];
const _network = [
  SurgeIcons.network,
  SurgeIcons.traffic,
  SurgeIcons.networkCheck,
  SurgeIcons.outboundMode,
  SurgeIcons.requests,
  SurgeIcons.connections,
  SurgeIcons.resources,
  SurgeIcons.logs,
  SurgeIcons.proxyGroup,
  SurgeIcons.selector,
  SurgeIcons.route,
  SurgeIcons.rule,
  SurgeIcons.networkPing,
  SurgeIcons.speed,
  SurgeIcons.dns,
  SurgeIcons.vpn,
  SurgeIcons.vpnKey,
  SurgeIcons.connection,
  SurgeIcons.localNetwork,
  SurgeIcons.hub,
  SurgeIcons.block,
  SurgeIcons.target,
  SurgeIcons.dashboard,
  SurgeIcons.profiles,
  SurgeIcons.tools,
  SurgeIcons.fallback,
];

void main() {
  test('All network and navigation glyphs resolve', () {
    for (final icon in [..._network, ..._navigation]) {
      expect(SlIcon.supports(icon), isTrue, reason: icon.toString());
    }
  });
  for (final brightness in Brightness.values) {
    testWidgets(
      'Monochrome navigation, distinct selection and two-tone titles in $brightness',
      (tester) async {
        final dark = brightness == Brightness.dark;
        const icons = [..._navigation, ..._network];
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(brightness: brightness),
            home: Center(
              child: RepaintBoundary(
                key: const ValueKey('network'),
                child: ColoredBox(
                  color: dark ? Colors.black : Colors.white,
                  child: SizedBox(
                    width: 320,
                    child: Wrap(
                      children: [
                        for (final icon in icons)
                          SizedBox.square(
                            dimension: 40,
                            child: Center(
                              child: SlIcon(
                                icon,
                                renewal: true,
                                size: 24,
                                color: dark ? Colors.white : Colors.black,
                                duotone: !_navigation.contains(icon),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('network')),
        );
        final pixels = await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          try {
            return (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!.buffer.asUint8List();
          } finally {
            image.dispose();
          }
        });
        final data = pixels!;
        final coverage = <int>[];
        for (var index = 0; index < icons.length; index++) {
          var colored = false;
          var filled = 0;
          for (var y = 0; y < 80; y++) {
            for (var x = 0; x < 80; x++) {
              final i = ((index ~/ 8 * 80 + y) * 640 + index % 8 * 80 + x) * 4;
              colored |= data[i] != data[i + 1] || data[i] != data[i + 2];
              if (dark ? data[i] > 120 : data[i] < 135) filled++;
            }
          }
          coverage.add(filled);
          expect(filled, greaterThan(10), reason: icons[index].toString());
          if (index < 8) expect(colored, isFalse);
          if (index >= 8 && index < 12) expect(colored, isTrue);
        }
        for (var i = 0; i < 4; i++) {
          expect(
            coverage[i + 4],
            greaterThan(coverage[i]),
            reason: icons[i].toString(),
          );
        }
      },
    );
  }
}
