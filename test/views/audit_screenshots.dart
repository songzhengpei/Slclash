import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _shots = String.fromEnvironment('READINGS_SHOTS');
const _font = String.fromEnvironment('READINGS_FONT');

Future<void> captureAudit(WidgetTester tester, String label) async {
  if (_shots.isEmpty) return;
  await tester.runAsync(() async {
    final view = tester.binding.renderViews.single;
    final image = await (view.debugLayer! as OffsetLayer).toImage(
      view.paintBounds,
      pixelRatio: 2,
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await Directory(_shots).create(recursive: true);
    await File('$_shots/$label.png').writeAsBytes(bytes!.buffer.asUint8List());
  });
}

void configureAuditFonts() {
  if (_shots.isNotEmpty && _font.isNotEmpty) {
    setUpAll(() async {
      WidgetsApp.debugAllowBannerOverride = false;
      final data = ByteData.sublistView(await File(_font).readAsBytes());
      for (final name in ['Roboto', 'Ahem']) {
        await (FontLoader(name)..addFont(Future.value(data))).load();
      }
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    });
    tearDownAll(() => WidgetsApp.debugAllowBannerOverride = true);
  }
}
