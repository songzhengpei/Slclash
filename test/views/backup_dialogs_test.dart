import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/backup/unified_backup_service.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fl_clash/common/dav_client.dart';
import 'package:fl_clash/views/backup_and_restore.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/widgets/dialog.dart';

import '../services/backup/backup_restore_preview_test.dart'
    show subscriptionArchive;

const _size = Size(384, 803);
const _dav = WebDAVFormDialog(
  renewal: true,
  dav: DAVProps(
    uri: 'https://example.org/dav/',
    user: 'sample',
    password: 'example',
  ),
);
WebDAVFileDialog _files() => WebDAVFileDialog(
  renewal: true,
  files: List.generate(
    25,
    (i) => DAVFileEntry(
      name: 'android-backup-$i.zip',
      size: 2345678,
      lastModified: DateTime(2026, 12, 12, 16, i),
    ),
  ),
);

void main() {
  testWidgets('WebDAV visibility leaves the other fields and password intact', (
    tester,
  ) async {
    await _mount(tester, _dav);
    final fields = find.byType(TextField);
    expect(tester.widget<TextField>(fields.last).obscureText, isTrue);
    await tester.tap(find.byTooltip('显示密码'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(fields.last).obscureText, isFalse);
    expect(
      tester.widgetList<TextField>(fields).map((f) => f.controller!.text),
      ['https://example.org/dav/', 'sample', 'example'],
    );
    await tester.tap(find.byTooltip('隐藏密码'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(fields.last).obscureText, isTrue);
  });
  testWidgets('compact WebDAV form scrolls to validation errors', (
    tester,
  ) async {
    await _mount(
      tester,
      const WebDAVFormDialog(renewal: true),
      size: const Size(320, 254),
    );
    await tester.ensureVisible(find.text('保存'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(tester.state<FormState>(find.byType(Form)).validate(), isFalse);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'restore preview uses saved strategy and returns only the confirmed choice',
    (tester) async {
      await _mount(tester, const SizedBox.shrink());
      final settings = globalState.container.read(appSettingProvider);
      final preview = BackupRestorePreviewDialog(
        prepared: await UnifiedBackupService.inspect(subscriptionArchive()),
        strategy: settings.restoreStrategy,
      );
      final replace = settings.restoreStrategy == RestoreStrategy.override;
      final other = replace
          ? RestoreStrategy.compatible
          : RestoreStrategy.override;
      bool selected(String name) =>
          tester.widget<ListTile>(find.widgetWithText(ListTile, name)).selected;

      for (final confirm in [false, true]) {
        final result = globalState.showCommonDialog<RestoreStrategy>(
          child: preview,
        );
        await tester.pumpAndSettle();
        expect(selected('覆盖'), replace);
        expect(selected('合并'), !replace);
        await tester.tap(find.text(replace ? '合并' : '覆盖'));
        await tester.pumpAndSettle();
        expect(selected('覆盖'), !replace);
        expect(selected('合并'), replace);
        await tester.tap(find.text(confirm ? '恢复' : '取消'));
        await tester.pumpAndSettle();
        expect(await result, confirm ? other : isNull);
        expect(
          globalState.container.read(appSettingProvider).restoreStrategy,
          settings.restoreStrategy,
        );
      }
    },
  );
  testWidgets('remote backup requires selection and supports long lists', (
    tester,
  ) async {
    await _mount(tester, _files());
    DialogActions actions() =>
        tester.widget<DialogActions>(find.byType(DialogActions));
    expect(actions().onConfirm, isNull);
    final fade = find.ancestor(
      of: find.byType(ListView),
      matching: find.byType(ShaderMask),
    );
    expect(fade, findsOneWidget);
    expect(tester.widget<ShaderMask>(fade).blendMode, BlendMode.dstIn);
    await tester.scrollUntilVisible(
      find.text('android-backup-24.zip'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.drag(find.byType(ListView), const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(fade, findsNothing);
    await tester.tap(find.text('android-backup-24.zip'));
    await tester.pumpAndSettle();
    expect(actions().onConfirm, isNotNull);
  });
}

Future<void> _mount(
  WidgetTester tester,
  Widget page, {
  Size size = _size,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [viewSizeProvider.overrideWithBuild((_, _) => size)],
  );
  globalState.container = container;
  addTearDown(container.dispose);
  final text = buildSlclashTextTheme();
  const spec = StaticThemeSpec.grayBlackLight;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: globalState.navigatorKey,
        theme: ThemeData(
          colorScheme: spec.colorScheme,
          textTheme: text,
          extensions: [
            SurgeTypography.fromTextTheme(text),
            SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
          ],
        ),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        locale: const Locale('zh', 'CN'),
        home: const Scaffold(),
        initialRoute: '/view',
        routes: {
          '/view': (_) => RepaintBoundary(key: const Key('page'), child: page),
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
}
