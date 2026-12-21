import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fl_clash/common/dav_client.dart';
import 'package:fl_clash/common/update.dart';
import 'package:fl_clash/views/resources.dart';
import 'package:fl_clash/views/backup_and_restore.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/widgets/dialog.dart';

const _size = Size(384, 803);
const _dav = WebDAVFormDialog(
  renewal: true,
  dav: DAVProps(
    uri: 'https://example.org/dav/',
    user: 'sample',
    password: 'example',
  ),
);
const _strategy = RestoreStrategyDialog(
  value: RestoreStrategy.compatible,
  renewal: true,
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
  testWidgets(
    'permission denial requires explicit retry, back and cancel are safe',
    (tester) async {
      await _mount(
        tester,
        const Scaffold(),
        size: const Size(320, 600),
        spec: StaticThemeSpec.blueWhiteDark,
        scale: 1.35,
      );
      for (final choice in ['back', '取消', '重新下载']) {
        final retry = confirmUpdateRetry(
          UpdateInstallOutcome.permissionRequired,
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('授权后', findRichText: true), findsWidgets);
        if (choice == 'back') {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(find.text(choice));
        }
        await tester.pumpAndSettle();
        expect(await retry, choice == '重新下载');
      }
      for (final result in [
        UpdateInstallOutcome.busy,
        UpdateInstallOutcome.cancelled,
        UpdateInstallOutcome.launched,
      ]) {
        expect(await confirmUpdateRetry(result), isFalse);
        expect(find.text('重新下载'), findsNothing);
      }
      expect(tester.takeException(), isNull);
    },
  );
  for (final spec in StaticThemeSpec.values) {
    final theme = '${spec.preset.name}-${spec.brightness.name}';
    testWidgets('update progress and cancel with large text $theme', (
      tester,
    ) async {
      final progress = ValueNotifier<double?>(0.42);
      addTearDown(progress.dispose);
      await _mount(
        tester,
        UpdateDownloadProgressDialog(progress: progress, installing: false),
        spec: spec,
        scale: 1.4,
        size: const Size(320, 540),
      );
      expect(find.textContaining('42'), findsOneWidget);
      await tester.ensureVisible(find.text('取消'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.byType(UpdateDownloadProgressDialog), findsNothing);
      expect(tester.takeException(), isNull);
    });
    testWidgets('backup selection stays local with large text $theme', (
      tester,
    ) async {
      await _mount(
        tester,
        _strategy,
        spec: spec,
        scale: 1.4,
        size: const Size(320, 540),
      );
      expect(find.text('合并'), findsOneWidget);
      expect(find.text('恢复方式'), findsOneWidget);
      await tester.tap(find.text('替换'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.byType(RestoreStrategyDialog), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'WebDAV edit cancellation keeps account and rejects embedded secrets',
    (tester) async {
      await _mount(tester, _dav);
      final state = globalState.container.read(davSettingProvider);
      for (final address in [
        'ftp://example.org',
        'https://user:password@example.org',
      ]) {
        await tester.enterText(find.byType(TextField).first, address);
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(find.text('请输入不含账号和密码的 HTTP 或 HTTPS 地址'), findsOneWidget);
        expect(globalState.container.read(davSettingProvider), state);
      }
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(globalState.container.read(davSettingProvider), state);
    },
  );
  testWidgets('invalid resource URL stays editable, cancel returns unchanged', (
    tester,
  ) async {
    await _mount(
      tester,
      const UpdateGeoUrlFormDialog(title: 'GeoIP', url: 'https://example.org'),
    );
    await tester.enterText(find.byType(TextField), 'ftp://example.org');
    await tester.tap(find.text('提交'));
    await tester.pumpAndSettle();
    expect(find.textContaining('HTTP 或 HTTPS'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(UpdateGeoUrlFormDialog), findsNothing);
  });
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
  testWidgets('strategy selection is staged until save', (tester) async {
    await _mount(tester, _strategy);
    await tester.tap(find.text('替换'));
    await tester.pumpAndSettle();
    expect(find.text('保存'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(RestoreStrategyDialog), findsNothing);
  });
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
  StaticThemeSpec spec = StaticThemeSpec.grayBlackLight,
  double scale = 1,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [viewSizeProvider.overrideWithBuild((_, _) => size)],
  );
  globalState.container = container;
  addTearDown(container.dispose);
  final text = buildSlclashTextTheme();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: globalState.navigatorKey,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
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
