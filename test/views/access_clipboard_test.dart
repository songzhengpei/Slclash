import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/manager/status_manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/access.dart';
import 'package:fl_clash/views/config/advanced_renewal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'audit_screenshots.dart';
import 'tools_settings_test.dart' show mountTools;

class _Apps extends SystemAction {
  @override
  Future<List<Package>> getPackages() async => const [];
}

const initial = AccessControlProps(
  enable: true,
  acceptList: ['test.accept'],
  rejectList: ['test.reject'],
);
const valid = 'com.Example2.Offline_app\r\n android \n\nandroid\n';

Future<ProviderContainer> _mount(
  WidgetTester tester, {
  AccessControlProps selection = initial,
  required Future<String?> Function() read,
  Future<void> Function(String)? write,
}) async {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      await write!((call.arguments as Map)['text'] as String);
      return null;
    }
    if (call.method != 'Clipboard.getData') return null;
    return {'text': await read()};
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  final local = ProviderContainer(
    overrides: [
      systemActionProvider.overrideWith(_Apps.new),
      vpnSettingProvider.overrideWithBuild(
        (_, _) => VpnProps(accessControlProps: selection),
      ),
    ],
  );
  addTearDown(local.dispose);
  tester.platformDispatcher.textScaleFactorTestValue = 1.3;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await mountTools(
    tester,
    width: 320,
    scale: 1.3,
    dark: selection.mode == AccessControlMode.rejectSelected,
    page: Builder(
      builder: (context) {
        globalState.measure = Measure.of(context, 1.3);
        return UncontrolledProviderScope(
          container: local,
          child: const StatusManager(renewal: true, child: AccessView()),
        );
      },
    ),
  );
  final labels = AppLocalizations.current;
  await tester.tap(find.byTooltip(labels.more).first);
  await tester.pumpAndSettle();
  if (!useR46) {
    await tester.tap(find.text(labels.action));
    await tester.pumpAndSettle();
  }
  await tester.tap(
    find.text(write == null ? labels.clipboardImport : labels.clipboardExport),
  );
  await tester.pumpAndSettle();
  return local;
}

void main() {
  configureAuditFonts();
  test(
    'accept Android IDs, preserve order and reject the whole malformed batch',
    () {
      expect(parseAccessClipboard(valid), [
        'com.Example2.Offline_app',
        'android',
      ]);
      expect(parseAccessClipboard('  \r\n\t'), isNull);
      expect(parseAccessClipboard(null), isNull);
      final longest = 'a.${'b' * 221}';
      expect(parseAccessClipboard(longest), [longest]);
      expect(parseAccessClipboard('${longest}c'), isNull);
      for (final invalid in [
        'payload',
        'https://test.invalid/private',
        'app.name?token=a',
        'com.bad-name',
        'android:foo',
        'abc.123',
        '.foo',
        'a.b.',
        'bad..name',
        '_foo.app',
        'a._app',
        'app.中文',
        'name.test\u0000',
        'a.b c.d',
      ]) {
        expect(parseAccessClipboard('android\r\n$invalid\nvalid.name'), isNull);
      }
    },
  );

  for (final mode in AccessControlMode.values) {
    for (final denied in [false, true]) {
      testWidgets('export active package list only $mode denied=$denied', (
        tester,
      ) async {
        final selection = initial.copyWith(
          mode: mode,
          acceptList: ['app.one', 'app.two'],
          rejectList: ['test.hidden', 'test.offline'],
        );
        final sent = <String>[];
        final container = await _mount(
          tester,
          selection: selection,
          read: () async => fail('Export must not read the clipboard'),
          write: (text) async {
            sent.add(text);
            if (denied) {
              throw PlatformException(code: 'denied', message: 'PRIVATE $text');
            }
          },
        );
        expect(sent, [
          mode == AccessControlMode.acceptSelected
              ? 'app.one\napp.two'
              : 'test.hidden\ntest.offline',
        ]);
        expect(container.read(accessControlStateProvider), selection);
        expect(
          container.read(vpnSettingProvider).accessControlProps,
          selection,
        );
        expect(
          find.textContaining('复制失败'),
          denied ? findsOneWidget : findsNothing,
        );
        expect(find.textContaining('PRIVATE'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
    testWidgets('replace only the $mode draft after confirmation at 320 dp', (
      tester,
    ) async {
      final selection = initial.copyWith(mode: mode);
      final container = await _mount(
        tester,
        selection: selection,
        read: () async => valid,
      );
      expect(container.read(accessControlStateProvider), selection);
      final label = mode == AccessControlMode.acceptSelected
          ? '白名单模式'
          : '黑名单模式';
      expect(
        find.textContaining('「$label」的 1 项全部替换为 2 项', findRichText: true),
        findsWidgets,
      );
      expect(
        find.textContaining('Offline_app', findRichText: true),
        findsNothing,
      );
      await captureAudit(tester, 'access-${mode.name}');
      await tester.tap(find.text('替换列表'));
      await tester.pumpAndSettle();
      expect(
        container.read(accessControlStateProvider),
        selection.copyWithNewList(['com.Example2.Offline_app', 'android']),
      );
      expect(container.read(vpnSettingProvider).accessControlProps, selection);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'a mixed batch does not leak a private value or replace any list',
    (tester) async {
      final container = await _mount(
        tester,
        read: () async => 'a.b\nhttps://test.invalid/PRIVATE',
      );
      expect(find.textContaining('本次未导入', findRichText: true), findsWidgets);
      expect(find.textContaining('PRIVATE', findRichText: true), findsNothing);
      expect(container.read(accessControlStateProvider), initial);
      expect(find.text('替换列表'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final phase in ['read', 'confirm', 'cancel']) {
    testWidgets('ignore stale clipboard state or dismissal at $phase', (
      tester,
    ) async {
      final reply = Completer<String?>();
      final container = await _mount(tester, read: () => reply.future);
      final other = initial.copyWith(mode: AccessControlMode.acceptSelected);
      final notifier = container.read(accessControlStateProvider.notifier);
      if (phase == 'read') notifier.value = other;
      reply.complete(valid);
      await tester.pumpAndSettle();
      if (phase == 'read') {
        expect(find.text('替换列表'), findsNothing);
      } else if (phase == 'confirm') {
        notifier.value = other;
        await tester.tap(find.text('替换列表'));
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();
      expect(
        container.read(accessControlStateProvider),
        phase == 'cancel' ? initial : other,
      );
      expect(container.read(vpnSettingProvider).accessControlProps, initial);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
