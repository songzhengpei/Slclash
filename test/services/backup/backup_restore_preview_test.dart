import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:drift/native.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/services/backup/restore_service.dart';
import 'package:fl_clash/services/backup/unified_backup_service.dart';
import 'package:fl_clash/services/unified_backup_export/exporter.dart';
import 'package:fl_clash/services/unified_backup_export/models.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/backup_and_restore.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

Uint8List subscriptionArchive() => const UnifiedV1Exporter().build(
  UnifiedExportInput(
    profiles: [
      for (final id in [7, 8])
        UnifiedExportProfile(
          androidId: id,
          name: 'Test $id',
          sourceUrl: 'https://example.test/sub/$id',
          yaml: utf8.encode(
            'proxies:\n  - name: direct$id\n    type: direct\n',
          ),
          updated: 0,
          autoUpdate: true,
          updateIntervalMinutes: 60,
        ),
    ],
    currentAndroidId: 7,
    generatorVersion: '1.0.0',
    createdAt: DateTime.utc(2026, 7, 19),
  ),
);

Uint8List _legacy({bool settings = true}) {
  final metadata = {
    'backupType': 'profiles_only_v2',
    'currentProfileId': 7,
    'profiles': [
      {'id': 7, 'label': 'Test', 'url': 'https://example.test/sub/7'},
    ],
    'proxyGroups': [
      {
        'profileId': 7,
        'id': 70,
        'name': 'Custom',
        'type': 'select',
        'proxies': ['DIRECT'],
      },
    ],
    if (settings) 'config': {'currentProfileId': 7, 'overrideDns': true},
  };
  final archive = Archive()
    ..addFile(ArchiveFile.string('metadata.json', jsonEncode(metadata)))
    ..addFile(ArchiveFile.string('profiles/7.yaml', 'proxies: []\n'));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  for (final legacy in [false, true]) {
    test(
      'commits the inspected archive even after its bytes change (legacy=$legacy)',
      () async {
        final bytes = legacy ? _legacy() : subscriptionArchive();
        final prepared = await UnifiedBackupService.inspect(bytes);
        expect(prepared.subscriptions, legacy ? 1 : 2);
        expect(prepared.includesSettings, legacy);
        expect(prepared.includesPolicies, legacy);
        bytes.fillRange(0, bytes.length, 0);
        final temp = await Directory.systemTemp.createTemp('restore-preview-');
        final db = Database(NativeDatabase.memory());
        addTearDown(() async {
          await db.close();
          await temp.delete(recursive: true);
        });
        final result = await UnifiedBackupService(
          database: db,
          paths: RestorePaths(
            profilesDirectory: p.join(temp.path, 'profiles'),
            scriptsDirectory: p.join(temp.path, 'scripts'),
          ),
        ).restorePrepared(prepared, override: true);
        expect(result.restoredProfileIds.length, prepared.subscriptions);
        expect(result.config?.overrideDns, legacy ? true : null);
        expect((await db.proxyGroupsDao.query(7).get()).isNotEmpty, legacy);
      },
    );
  }

  testWidgets(
    'current export offers merge or replace without changing settings',
    (tester) async {
      final prepared = await UnifiedBackupService.inspect(
        subscriptionArchive(),
      );
      RestoreStrategy? result;
      await _open(tester, prepared, (choice) => result = choice);
      expect(find.byType(CommonDialog), findsOneWidget);
      expect(find.text('此备份仅包含 2 份订阅，不会改动本机应用设置。'), findsOneWidget);
      expect(find.text('合并'), findsOneWidget);
      await tester.tap(find.text('覆盖'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      await tester.tap(find.text('恢复'));
      await tester.pumpAndSettle();
      expect(result, RestoreStrategy.override);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'legacy settings and policy scope are explicit before confirmation',
    (tester) async {
      final prepared = await UnifiedBackupService.inspect(_legacy());
      RestoreStrategy? result = RestoreStrategy.override;
      await _open(tester, prepared, (choice) => result = choice);
      expect(find.text('此备份包含 1 份订阅及应用设置，恢复后将一并应用。'), findsOneWidget);
      expect(find.text('同时合并脚本、规则和自定义代理组。'), findsOneWidget);
      await tester.tap(find.text('覆盖'));
      await tester.pumpAndSettle();
      expect(find.text('同时替换本机脚本、规则和自定义代理组。'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('legacy policies alone do not imply app settings', (
    tester,
  ) async {
    final prepared = await UnifiedBackupService.inspect(
      _legacy(settings: false),
    );
    expect(prepared.includesSettings, isFalse);
    expect(prepared.includesPolicies, isTrue);
    await _open(tester, prepared, (_) {});
    expect(find.text('此备份包含 1 份订阅及覆写策略，不会改动本机应用设置。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _open(
  WidgetTester tester,
  PreparedRestore prepared,
  ValueChanged<RestoreStrategy?> complete,
) async {
  const size = Size(320, 720);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final text = buildSlclashTextTheme();
  const spec = StaticThemeSpec.grayBlackLight;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [viewSizeProvider.overrideWithBuild((_, _) => size)],
      child: MaterialApp(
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
      ),
    ),
  );
  await tester.pumpAndSettle();
  globalState
      .showCommonDialog<RestoreStrategy>(
        context: tester.element(find.byType(Scaffold)),
        child: BackupRestorePreviewDialog(
          prepared: prepared,
          strategy: RestoreStrategy.compatible,
          fileName: 'O-android-backup-20260719_000000.zip',
        ),
      )
      .then(complete);
  await tester.pumpAndSettle();
}
