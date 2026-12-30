import 'tool_detail.dart';
import 'dart:io';

import 'package:fl_clash/widgets/sl_icon.dart';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/dav_client.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/services/backup/backup_file_guard.dart';
import 'package:fl_clash/services/backup/backup_transfer.dart';
import 'package:fl_clash/services/backup/unified_backup_service.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:fl_clash/state.dart';

import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/input.dart';

import 'package:fl_clash/widgets/scaffold.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_management_toolbar.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

import 'backup_restore_preview_dialog.dart';

export 'backup_restore_preview_dialog.dart';

part 'webdav_dialogs.dart';

class BackupAndRestore extends ConsumerStatefulWidget {
  const BackupAndRestore({super.key, this.connectionCheck});
  final Future<bool> Function()? connectionCheck;

  @override
  ConsumerState<BackupAndRestore> createState() => _BackupAndRestoreState();
}

class _BackupAndRestoreState extends ConsumerState<BackupAndRestore>
    with UniqueKeyStateMixin {
  DAVProps? _lastProps;
  DAVClient? _client;
  Future<bool>? _connection;

  Future<bool> _checkConnection() =>
      (widget.connectionCheck ?? _client!.ping)();

  void _updateDAVClient(DAVProps? props) {
    final rawProps = props?.copyWith(fileName: '');
    final rawLastProps = _lastProps?.copyWith(fileName: '');
    _lastProps = props;
    if (rawProps == rawLastProps && (_client != null) == (props != null)) {
      if (_client != null && props != null) {
        _client!.fileName = props.fileName;
      }
      return;
    }
    _client = props == null ? null : DAVClient(props);
    _connection = props == null ? null : _checkConnection();
  }

  void _retryConnection() {
    if (_client == null) return;
    setState(() {
      _connection = _checkConnection();
    });
  }

  @override
  void initState() {
    super.initState();
  }

  Future<void> _showAddWebDAV(DAVProps? dav) async {
    await globalState.showCommonDialog<String>(
      child: WebDAVFormDialog(dav: dav?.copyWith()),
    );
  }

  Future<bool> _showBackupConfirmation({
    required String title,
    required String message,
    String? confirmLabel,
  }) async {
    return await globalState.showMessage(
          title: title,
          danger: true,
          confirmText: confirmLabel,
          message: TextSpan(text: message),
        ) ??
        false;
  }

  Future<void> _showBackupInfo({
    required String title,
    required String message,
  }) => globalState
      .showMessage(
        title: title,
        message: TextSpan(text: message),
        cancelable: false,
      )
      .then<void>((_) {});

  Future<void> _backupOnWebDAV() async {
    final client = _client;
    if (client == null) return;
    final appLocalizations = context.appLocalizations;
    final res = await globalState.loadingRun<bool>(
      () async {
        final scope = BetaDiagnostics.scope();
        final path = await globalState.container
            .read(backupActionProvider.notifier)
            .backup();
        if (path.isEmpty) {
          return false;
        }
        try {
          final uploaded = await observeBackupTransfer(
            scope,
            BackupTransfer.upload,
            () => client.backup(path),
          );
          return uploaded;
        } finally {
          await File(path).safeDelete();
        }
      },
      tag: LoadingTag.backup_restore,
      title: appLocalizations.backup,
    );
    if (!mounted || res != true) return;
    _showBackupInfo(
      title: appLocalizations.backup,
      message: appLocalizations.backupSuccess,
    );
  }

  Future<void> _restoreOnWebDAV() async {
    final appLocalizations = context.appLocalizations;
    final client = _client;
    if (client == null) return;

    final files = await globalState.loadingRun<List<DAVFileEntry>>(
      client.listFiles,
      tag: LoadingTag.backup_restore,
      title: appLocalizations.readingBackups,
    );
    if (!mounted || files == null) return;
    if (files.isEmpty) {
      _showBackupInfo(
        title: appLocalizations.restore,
        message: appLocalizations.noAvailableBackups,
      );
      return;
    }

    final selected = await globalState.showCommonDialog<String>(
      child: WebDAVFileDialog(files: files),
    );
    if (selected == null || !mounted) return;
    await _restoreArchive(selected, client: client);
  }

  Future<void> _backupOnLocal() async {
    final appLocalizations = context.appLocalizations;
    final res = await globalState.loadingRun<bool>(
      () async {
        final scope = BetaDiagnostics.scope();
        final path = await globalState.container
            .read(backupActionProvider.notifier)
            .backup();
        if (path.isEmpty) {
          return false;
        }
        try {
          final saved = await observeBackupSave(
            scope,
            () => picker.saveFileWithPath(utils.getBackupFileName(), path),
          );
          return saved;
        } finally {
          await File(path).safeDelete();
        }
      },
      title: appLocalizations.backup,
      tag: LoadingTag.backup_restore,
    );
    if (res != true) return;
    _showBackupInfo(
      title: appLocalizations.backup,
      message: appLocalizations.backupSuccess,
    );
  }

  Future<void> _restoreOnLocal() async {
    final file = await globalState.safeRun(
      () => picker.pickerFile(withData: false),
      silence: false,
    );
    final path = file?.path;
    if (path == null || !mounted) return;
    await _restoreArchive(path);
  }

  Future<void> _restoreArchive(String path, {DAVClient? client}) async {
    final labels = context.appLocalizations;
    final scope = BetaDiagnostics.scope();
    final prepared = await globalState.loadingRun<PreparedRestore>(
      () async {
        final downloadedPath = client == null
            ? null
            : await appPath.backupFilePath;
        try {
          if (client != null) {
            final downloaded = await observeBackupTransfer(
              scope,
              BackupTransfer.download,
              () => client.restoreFile(path),
            );
            if (!downloaded) throw StateError(labels.noAvailableBackups);
          }
          final file = File(downloadedPath ?? path);
          late PreparedRestore archive;
          await observeBackupTransfer(scope, BackupTransfer.read, () async {
            await validateBackupArchiveFile(file);
            archive = await UnifiedBackupService.inspect(
              await file.readAsBytes(),
            );
            return true;
          });
          return archive;
        } finally {
          if (downloadedPath != null) {
            await File(downloadedPath).safeDelete();
          }
        }
      },
      tag: LoadingTag.backup_restore,
      title: labels.readingBackups,
    );
    if (prepared == null || !mounted) return;
    final strategy = await globalState.showCommonDialog<RestoreStrategy>(
      context: context,
      child: BackupRestorePreviewDialog(
        prepared: prepared,
        strategy: ref.read(appSettingProvider).restoreStrategy,
        fileName: p.basename(path),
      ),
    );
    if (strategy == null || !mounted) return;
    final outcome = await globalState.loadingRun<BackupRestoreOutcome>(
      () => globalState.container
          .read(backupActionProvider.notifier)
          .restore(prepared: prepared, strategy: strategy, scope: scope),
      tag: LoadingTag.backup_restore,
      title: labels.restore,
    );
    if (mounted && outcome != null) _showRestoreOutcome(outcome);
  }

  void _showRestoreOutcome(BackupRestoreOutcome outcome) {
    final appLocalizations = context.appLocalizations;
    final message = outcome.activationSucceeded
        ? appLocalizations.profilesRestored
        : appLocalizations.profilesRestoredProxyNotLoaded;
    _showBackupInfo(title: appLocalizations.restore, message: message);
  }

  Future<void> _handleFactoryReset() async {
    final res = await _showBackupConfirmation(
      title: context.appLocalizations.factoryReset,
      message: context.appLocalizations.confirmFactoryReset,
      confirmLabel: context.appLocalizations.factoryReset,
    );
    if (res != true) {
      return;
    }
    await globalState.container
        .read(storeActionProvider.notifier)
        .handleClear();
  }

  Widget _settings(DAVProps? dav) {
    final l = context.appLocalizations;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    return ToolDetailList(
      children: [
        ToolDetailGroup(
          title: zh ? '远程备份（WebDAV）' : 'Remote backup (WebDAV)',
          children: [
            // A new check must start without the previous account's snapshot.
            FutureBuilder<bool>(
              key: ObjectKey(_connection),
              future: _connection,
              builder: (_, snapshot) => _DavAccountRow(
                user: dav?.user,
                connected: snapshot.hasError ? false : snapshot.data,
                onTap: () => _showAddWebDAV(dav),
                onRetry: _retryConnection,
              ),
            ),
            if (dav != null) ...[
              ToolDetailRow(
                ToolSymbol.upload,
                l.backup,
                subtitle: l.remoteBackupDesc,
                onTap: _backupOnWebDAV,
              ),
              ToolDetailRow(
                ToolSymbol.download,
                l.restore,
                subtitle: l.restoreFromWebDAVDesc,
                onTap: _restoreOnWebDAV,
              ),
            ],
          ],
        ),
        ToolDetailGroup(
          title: zh ? '本地备份' : 'Local backup',
          children: [
            ToolDetailRow(
              ToolSymbol.upload,
              l.backup,
              subtitle: l.localBackupDesc,
              onTap: _backupOnLocal,
            ),
            ToolDetailRow(
              ToolSymbol.download,
              l.restore,
              subtitle: l.restoreFromFileDesc,
              onTap: _restoreOnLocal,
            ),
          ],
        ),
        ToolDetailGroup(
          title: zh ? '重置与危险操作' : 'Reset & danger zone',
          children: [
            ToolDetailRow(
              ToolSymbol.reset,
              l.factoryReset,
              subtitle: l.factoryResetDesc,
              onTap: _handleFactoryReset,
              danger: true,
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final dav = ref.watch(davSettingProvider);
    final isLoading = ref.watch(loadingProvider(LoadingTag.backup_restore));
    _updateDAVClient(dav);
    return CommonScaffold(
      isLoading: isLoading,
      title: appLocalizations.backupAndRestore,
      appBarActions: const [],
      backgroundColor: SurgeTheme.of(context).background,
      body: _settings(dav),
    );
  }
}
