import 'package:fl_clash/common/update.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'audit_screenshots.dart';
import 'tools_settings_test.dart' show mountTools;

Future<void> _mount(
  WidgetTester tester, {
  bool zh = true,
  double height = 540,
  double scale = 1.35,
}) async {
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await mountTools(
    tester,
    width: 320,
    dark: zh,
    blue: !zh,
    locale: zh ? const Locale('zh', 'CN') : const Locale('en'),
    page: const Scaffold(body: Text('open')),
  );
  tester.view.physicalSize = Size(320, height);
  await tester.pumpAndSettle();
}

Future<bool?> _open(WidgetTester tester, Widget content) => showDialog<bool>(
  context: tester.element(find.text('open')),
  builder: (_) => content,
);

UpdateAvailableDialog _update({
  UpdateChannel? channel,
  bool hasApk = true,
  bool automatic = false,
  bool zh = true,
  bool renewal = true,
}) => UpdateAvailableDialog(
  tagName: 'v2.3.0',
  submits: List.generate(
    16,
    (i) => zh ? '优化设置页面布局和按钮间距。' : 'Improved spacing on the settings page.',
  ),
  isUser: !automatic,
  hasApk: hasApk,
  switchTo: channel,
  renewal: renewal,
);

void main() {
  configureAuditFonts();
  for (final zh in [true, false]) {
    final language = zh ? 'zh' : 'en';
    testWidgets(
      'channel notice stays by the download button at 320px ($language)',
      (tester) async {
        await _mount(tester, zh: zh);
        final result = _open(
          tester,
          _update(
            channel: zh ? UpdateChannel.beta : UpdateChannel.stable,
            zh: zh,
          ),
        );
        await tester.pumpAndSettle();
        final notice = find.text(
          zh
              ? '安装后将改为自动检查 Beta 版。'
              : 'After installation, automatic checks will use Stable.',
        );
        final submit = find.text(zh ? '下载 Beta 版' : 'Download Stable');
        final y = tester.getTopLeft(notice);
        expect(y.dy, lessThan(tester.getTopLeft(submit).dy));
        await captureAudit(tester, 'update-$language');
        await tester.drag(
          find.byKey(const ValueKey('update-changes')),
          const Offset(0, -420),
        );
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(notice), y);
        expect(submit.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(await result, isTrue);
      },
    );
    testWidgets(
      'no package links to releases without promising channel change ($language)',
      (tester) async {
        await _mount(tester, zh: zh);
        final result = _open(
          tester,
          _update(channel: UpdateChannel.beta, hasApk: false, zh: zh),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('update-channel-notice')),
          findsNothing,
        );
        await tester.tap(find.text(zh ? '查看发布页' : 'View releases'));
        await tester.pumpAndSettle();
        expect(await result, isTrue);
      },
    );
    testWidgets(
      'current and incompatible releases have distinct icons ($language)',
      (tester) async {
        await _mount(tester, zh: zh);
        for (final current in [true, false]) {
          _open(tester, UpdateStatusDialog(current: current, renewal: true));
          await tester.pumpAndSettle();
          expect(
            find.byIcon(current ? SurgeIcons.verified : SurgeIcons.info),
            findsOneWidget,
          );
          expect(
            find.byIcon(current ? SurgeIcons.info : SurgeIcons.verified),
            findsNothing,
          );
          if (!current) await captureAudit(tester, 'update-kept-$language');
          await tester.tap(find.text(zh ? '关闭' : 'Close'));
          await tester.pumpAndSettle();
        }
      },
    );
  }
  testWidgets('auto check turns off only by the explicit action', (
    tester,
  ) async {
    await _mount(tester);
    for (final dismiss in [true, false]) {
      final result = _open(tester, _update(automatic: true));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('update-channel-notice')), findsNothing);
      if (dismiss) {
        await tester.tapAt(const Offset(6, 6));
      } else {
        await tester.tap(find.text('关闭自动检查'));
      }
      await tester.pumpAndSettle();
      expect(await result, dismiss ? isNull : isFalse);
    }
  });
  testWidgets(
    'installer handoff does not claim success or offer cancellation',
    (tester) async {
      await _mount(tester);
      final progress = ValueNotifier<double?>(1);
      addTearDown(progress.dispose);
      _open(
        tester,
        UpdateDownloadProgressDialog(progress: progress, installing: true),
      );
      await tester.pumpAndSettle();
      expect(find.text('正在打开安装程序'), findsOneWidget);
      expect(find.text('取消'), findsNothing);
    },
  );
  testWidgets('download remains reachable with large text and limited height', (
    tester,
  ) async {
    await _mount(tester, height: 350, scale: 1.7);
    final result = _open(tester, _update(channel: UpdateChannel.stable));
    await tester.pumpAndSettle();
    final submit = find.text('下载正式版');
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    expect(submit.hitTestable(), findsOneWidget);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(await result, isTrue);
  });
}
