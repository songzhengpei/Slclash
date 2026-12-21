import 'local_data_notice.dart';
import 'tool_detail.dart';
import 'package:fl_clash/services/backup/unified_backup_service.dart';
import 'dart:io';

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/dav_client.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/services/backup/backup_file_guard.dart';
import 'package:fl_clash/services/backup/backup_transfer.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/fade_box.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/input.dart';
import 'package:fl_clash/widgets/list.dart';
import 'package:fl_clash/widgets/scaffold.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_management_toolbar.dart';
import 'package:fl_clash/widgets/text.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart' show settingsText;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

String _restoreMethod(BuildContext context) =>
    settingsText(context, '恢复方式', 'Restore method');

String _strategyLabel(BuildContext context, RestoreStrategy strategy) =>
    switch (strategy) {
      RestoreStrategy.override => settingsText(context, '替换', 'Replace'),
      RestoreStrategy.compatible => settingsText(context, '合并', 'Merge'),
    };

String _davTitle(BuildContext context) =>
    settingsText(context, 'WebDAV 设置', 'WebDAV settings');

const _renewDialogs = uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R52');

// A dialog can outlive the binding that supplied its fields.
bool _sameAccount(BuildContext context, WidgetRef ref, DAVProps? expected) {
  if (ref.read(davSettingProvider) == expected) return true;
  final zh = Localizations.localeOf(context).languageCode == 'zh';
  globalState.showMessage(
    title: _davTitle(context),
    cancelable: false,
    message: TextSpan(
      text: zh
          ? '本机 WebDAV 配置已变更。未执行此操作，请关闭后重新打开。'
          : 'The local WebDAV configuration changed. No action was taken. Close and reopen the editor.',
    ),
  );
  return false;
}

Future<bool> confirmBackupAction(
  BuildContext context, {
  required RestoreStrategy strategy,
  required String title,
  required String message,
  String? confirmLabel,
  String? fileName,
}) async {
  final detail = fileName == null
      ? message
      : '${_backupFileLabel(fileName)}\n\n$message';
  if (_renewDialogs) {
    return await globalState.showMessage(
          title: title,
          danger: fileName == null || strategy == RestoreStrategy.override,
          confirmText: confirmLabel,
          message: TextSpan(text: detail),
        ) ??
        false;
  }
  return await globalState.showCommonDialog<bool>(
        child: _SoftOsBackupDialog(
          title: title,
          message: detail,
          actions: [
            _SoftOsDialogAction(
              label: context.appLocalizations.cancel,
              onPressed: () => Navigator.pop(context, false),
            ),
            _SoftOsDialogAction(
              label: confirmLabel ?? context.appLocalizations.confirm,
              primary: true,
              onPressed: () => Navigator.pop(context, true),
            ),
          ],
        ),
      ) ??
      false;
}

class BackupAndRestore extends ConsumerStatefulWidget {
  const BackupAndRestore({
    super.key,
    this.renewal = useR44,
    this.connectionCheck,
  });
  final bool renewal;
  final Future<bool> Function()? connectionCheck;

  @override
  ConsumerState<BackupAndRestore> createState() => _BackupAndRestoreState();
}

class _BackupAndRestoreState extends ConsumerState<BackupAndRestore>
    with UniqueKeyStateMixin {
  final _isCompleter = ValueNotifier<bool?>(null);
  DAVProps? _lastProps;
  DAVClient? _client;
  Future<bool>? _connection;

  Future<void> _updateDAVClient(DAVProps? props) async {
    if (props == _lastProps) return;
    _client = props == null ? null : DAVClient(props);
    final rawProps = props?.copyWith(fileName: '');
    final rawLastProps = _lastProps?.copyWith(fileName: '');
    _lastProps = props;
    if (rawProps == rawLastProps) {
      return;
    }
    if (widget.renewal) {
      _connection = props == null
          ? null
          : (widget.connectionCheck ?? _client!.ping)();
      return;
    }
    final res = await _client?.ping() ?? false;
    if (mounted && _lastProps == props) {
      _isCompleter.value = res;
    }
  }

  @override
  void dispose() {
    _isCompleter.dispose();
    super.dispose();
  }

  Future<void> _showAddWebDAV(DAVProps? dav) async {
    await globalState.showCommonDialog<String>(
      child: WebDAVFormDialog(dav: dav?.copyWith()),
    );
  }

  Future<void> _showBackupInfo({
    required String title,
    required String message,
  }) => _renewDialogs
      ? globalState
            .showMessage(
              title: title,
              message: TextSpan(text: message),
              cancelable: false,
            )
            .then<void>((_) {})
      : globalState.showCommonDialog<void>(
          child: _SoftOsBackupDialog(
            title: title,
            message: message,
            actions: [
              _SoftOsDialogAction(
                label: context.appLocalizations.cancel,
                onPressed: () => Navigator.pop(context),
              ),
              _SoftOsDialogAction(
                label: context.appLocalizations.confirm,
                primary: true,
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        );

  Future<void> _backupOnWebDAV() async {
    final client = _client;
    if (client == null) return;
    final appLocalizations = context.appLocalizations;
    final transferError = _webDavError;
    final res = await globalState.loadingRun<bool>(
      () async {
        final scope = BetaDiagnostics.scope();
        final path = await globalState.container
            .read(backupActionProvider.notifier)
            .backup();
        if (path.isEmpty) return false;
        try {
          if (!mounted || client != _client) return false;
          return await observeBackupTransfer(
            scope,
            BackupTransfer.upload,
            () => client.backup(path),
          );
        } catch (_) {
          throw transferError;
        } finally {
          await File(path).safeDelete();
        }
      },
      tag: LoadingTag.backup_restore,
      title: appLocalizations.backup,
    );
    if (!mounted || client != _client || res != true) return;
    _showBackupInfo(
      title: appLocalizations.backup,
      message: appLocalizations.backupSuccess,
    );
  }

  String get _webDavError =>
      Localizations.localeOf(context).languageCode == 'zh'
      ? 'WebDAV 操作失败，请检查网络、地址和账号权限。'
      : 'WebDAV failed. Check the connection, address and account permissions.';

  Future<void> _restoreOnWebDAV() async {
    final appLocalizations = context.appLocalizations;
    final client = _client;
    if (client == null) return;

    final transferError = _webDavError;
    final files = await globalState.loadingRun<List<DAVFileEntry>>(
      () async {
        try {
          return await client.listFiles();
        } catch (_) {
          throw transferError;
        }
      },
      tag: LoadingTag.backup_restore,
      title: appLocalizations.readingBackups,
    );
    if (!mounted || files == null || client != _client) return;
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
    if (selected == null || !mounted || client != _client) return;

    await _previewRestore(selected, client: client);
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
          try {
            if (!mounted) return false;
            return await observeBackupSave(
              scope,
              () => picker.saveFileWithPath(utils.getBackupFileName(), path),
            );
          } finally {
            await File(path).safeDelete();
          }
        } catch (_) {
          // Picker and file errors can contain private paths.
          if (!mounted) return false;
          final zh = Localizations.localeOf(context).languageCode == 'zh';
          throw zh
              ? '无法确认备份已保存，请检查目标文件。'
              : 'Could not confirm the backup was saved. Check the destination.';
        }
      },
      title: appLocalizations.backup,
      tag: LoadingTag.backup_restore,
    );
    if (!mounted || res != true) return;
    _showBackupInfo(
      title: appLocalizations.backup,
      message: appLocalizations.backupSuccess,
    );
  }

  Future<void> _restoreOnLocal() async {
    final String path;
    try {
      final file = await picker.pickerFile(withData: false);
      if (!mounted || file == null) return;
      path = file.path ?? '';
      if (path.isEmpty) throw const FormatException();
    } catch (_) {
      if (!mounted || ModalRoute.isCurrentOf(context) == false) return;
      final zh = Localizations.localeOf(context).languageCode == 'zh';
      await _showBackupInfo(
        title: context.appLocalizations.restore,
        message: zh
            ? '无法打开备份文件，请重新选择。'
            : 'Could not open the backup. Select the file again.',
      );
      return;
    }
    if (!mounted || ModalRoute.isCurrentOf(context) == false) return;
    await _previewRestore(path);
  }

  Future<void> _previewRestore(String path, {DAVClient? client}) async {
    final labels = context.appLocalizations;
    final transferError = _webDavError;
    final scope = BetaDiagnostics.scope();
    final prepared = await globalState.loadingRun<PreparedRestore>(
      () async {
        final temp = client == null
            ? null
            : await Directory.systemTemp.createTemp('restore-preview-');
        try {
          final file = File(
            temp == null ? path : p.join(temp.path, 'archive.zip'),
          );
          if (client != null) {
            try {
              await observeBackupTransfer(
                scope,
                BackupTransfer.download,
                () => client.restoreFile(path, destination: file.path),
              );
            } catch (_) {
              throw transferError;
            }
          }
          try {
            return await observeRestoreInput(file, scope);
          } catch (_) {
            throw labels.restoreException;
          }
        } finally {
          await temp?.delete(recursive: true);
        }
      },
      tag: LoadingTag.backup_restore,
      title: labels.restore,
    );
    if (!mounted || prepared == null || (client != null && client != _client)) {
      return;
    }
    final strategy = ref.read(appSettingProvider).restoreStrategy;
    final summary = restoreScopeText(
      prepared,
      replace: strategy == RestoreStrategy.override,
      zh: Localizations.localeOf(context).languageCode == 'zh',
    );
    final confirmed = await confirmBackupAction(
      context,
      strategy: strategy,
      fileName: path,
      title: labels.restore,
      message: summary,
      confirmLabel: labels.restore,
    );
    if (!confirmed || !mounted || (client != null && client != _client)) return;
    final outcome = await globalState.loadingRun<BackupRestoreOutcome>(
      () async {
        try {
          return await globalState.container
              .read(backupActionProvider.notifier)
              .restore(prepared, strategy, scope: scope);
        } catch (_) {
          throw labels.restoreException;
        }
      },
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

  void _handleChange(String? value, DAVProps expected) {
    if (!mounted || value == null || !_sameAccount(context, ref, expected)) {
      return;
    }
    ref
        .read(davSettingProvider.notifier)
        .update((state) => state?.copyWith(fileName: value));
  }

  Future<void> _handleUpdateRestoreStrategy() async {
    final restoreStrategy = ref.read(
      appSettingProvider.select((state) => state.restoreStrategy),
    );
    final res = await globalState.showCommonDialog(
      child: RestoreStrategyDialog(value: restoreStrategy),
    );
    if (!mounted || res == null) {
      return;
    }
    ref
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(restoreStrategy: res));
  }

  Future<void> _handleFactoryReset() async {
    final res = await confirmBackupAction(
      context,
      strategy: RestoreStrategy.override,
      title: localDataTitle(context),
      message: localDataWarning(context),
      confirmLabel: settingsText(context, '清除并退出', 'Clear and exit'),
    );
    if (!mounted || res != true) {
      return;
    }
    await globalState.container
        .read(storeActionProvider.notifier)
        .handleClear();
  }

  String _exportDetail({required bool remote}) => remote
      ? settingsText(
          context,
          '上传订阅和节点，不含应用设置和本机修改',
          'Upload subscriptions and nodes without app settings or local overrides.',
        )
      : settingsText(
          context,
          '保存订阅和节点，不含应用设置和本机修改',
          'Save subscriptions and nodes without app settings or local overrides.',
        );

  Widget _settings(DAVProps? dav) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final surge = SurgeTheme.of(context);
    final strategy = ref.watch(
      appSettingProvider.select((state) => state.restoreStrategy),
    );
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
              ),
            ),
            if (dav != null) ...[
              ListItem.input(
                leading: const ToolSymbolIcon(ToolSymbol.file),
                horizontalTitleGap: 12,
                minTileHeight: 52,
                title: Text(
                  settingsText(context, '备份文件名', 'Backup file name'),
                  style: context.typography.toolTileTitle.copyWith(
                    color: surge.textPrimary,
                  ),
                ),
                trailing: SlIcon(
                  SurgeIcons.chevronRight,
                  size: 18,
                  color: surge.textSecondary,
                ),
                subtitle: Text(
                  _backupFileLabel(dav.fileName),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.typography.supporting.copyWith(
                    color: surge.textSecondary,
                  ),
                ),
                delegate: InputDelegate(
                  title: settingsText(context, '备份文件名', 'Backup file name'),
                  value: dav.fileName,
                  resetValue: defaultDavFileName,
                  onChanged: (value) => _handleChange(value, dav),
                ),
              ),
              ToolDetailRow(
                ToolSymbol.upload,
                settingsText(context, '备份到 WebDAV', 'Back up to WebDAV'),
                subtitle: _exportDetail(remote: true),
                onTap: _backupOnWebDAV,
              ),
              ToolDetailRow(
                ToolSymbol.download,
                settingsText(context, '从 WebDAV 恢复', 'Restore from WebDAV'),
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
              settingsText(context, '备份到文件', 'Back up to file'),
              subtitle: _exportDetail(remote: false),
              onTap: _backupOnLocal,
            ),
            ToolDetailRow(
              ToolSymbol.download,
              settingsText(context, '从文件恢复', 'Restore from file'),
              onTap: _restoreOnLocal,
            ),
          ],
        ),
        ToolDetailGroup(
          title: zh ? '恢复与清除' : 'Restore and reset',
          children: [
            ToolDetailRow(
              ToolSymbol.strategy,
              _restoreMethod(context),
              detail: _strategyLabel(context, strategy),
              onTap: _handleUpdateRestoreStrategy,
            ),
            ToolDetailRow(
              ToolSymbol.reset,
              localDataTitle(context),
              subtitle: zh
                  ? '清除数据并退出应用，保留外部备份'
                  : 'Clear data and exit. External backups are kept.',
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
      backgroundColor: widget.renewal
          ? SurgeTheme.of(context).background
          : null,
      body: widget.renewal
          ? _settings(dav)
          : ListView(
              padding: EdgeInsets.only(
                top: 12,
                bottom: 32 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                SurgeSection(
                  title: appLocalizations.remote,
                  showDividers: true,
                  children: [
                    if (dav == null)
                      ListItem(
                        leading: const SlIcon(SurgeIcons.accountBox),
                        title: const Text('WebDAV'),
                        subtitle: Text(
                          settingsText(context, '尚未设置', 'Not set up'),
                        ),
                        trailing: _BackupPillButton(
                          label: settingsText(context, '设置', 'Set up'),
                          onPressed: () {
                            _showAddWebDAV(dav);
                          },
                        ),
                      )
                    else ...[
                      ListItem(
                        leading: const SlIcon(SurgeIcons.accountBox),
                        title: TooltipText(
                          text: Text(
                            dav.user,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Text(appLocalizations.connectivity),
                              const SizedBox(width: 8),
                              ValueListenableBuilder(
                                valueListenable: _isCompleter,
                                builder: (_, isCompleter, _) {
                                  return Center(
                                    child: FadeThroughBox(
                                      child: isCompleter == null
                                          ? const SizedBox(
                                              width: 12,
                                              height: 12,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 1,
                                              ),
                                            )
                                          : Container(
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                color: !isCompleter
                                                    ? context.colorScheme.error
                                                    : Colors.green
                                                          .harmonizeWith(
                                                            context
                                                                .colorScheme
                                                                .primary,
                                                          ),
                                              ),
                                              width: 12,
                                              height: 12,
                                            ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                        trailing: _BackupPillButton(
                          label: appLocalizations.edit,
                          onPressed: () {
                            _showAddWebDAV(dav);
                          },
                        ),
                      ),
                      ListItem.input(
                        title: Text(
                          settingsText(context, '备份文件名', 'Backup file name'),
                        ),
                        subtitle: Text(dav.fileName),
                        delegate: InputDelegate(
                          title: settingsText(
                            context,
                            '备份文件名',
                            'Backup file name',
                          ),
                          value: dav.fileName,
                          resetValue: defaultDavFileName,
                          onChanged: (value) {
                            _handleChange(value, dav);
                          },
                        ),
                      ),
                      ListItem(
                        onTap: () {
                          _backupOnWebDAV();
                        },
                        title: Text(
                          settingsText(
                            context,
                            '备份到 WebDAV',
                            'Back up to WebDAV',
                          ),
                        ),
                        subtitle: Text(_exportDetail(remote: true)),
                      ),
                      ListItem(
                        onTap: () {
                          _restoreOnWebDAV();
                        },
                        title: Text(
                          settingsText(
                            context,
                            '从 WebDAV 恢复',
                            'Restore from WebDAV',
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                SurgeSection(
                  title: appLocalizations.local,
                  showDividers: true,
                  children: [
                    ListItem(
                      onTap: () {
                        _backupOnLocal();
                      },
                      title: Text(
                        settingsText(context, '备份到文件', 'Back up to file'),
                      ),
                      subtitle: Text(_exportDetail(remote: false)),
                    ),
                    ListItem(
                      onTap: () {
                        _restoreOnLocal();
                      },
                      title: Text(
                        settingsText(context, '从文件恢复', 'Restore from file'),
                      ),
                    ),
                  ],
                ),
                SurgeSection(
                  title: appLocalizations.options,
                  showDividers: true,
                  children: [
                    Consumer(
                      builder: (_, ref, _) {
                        final restoreStrategy = ref.watch(
                          appSettingProvider.select(
                            (state) => state.restoreStrategy,
                          ),
                        );
                        return ListItem(
                          onTap: () {
                            _handleUpdateRestoreStrategy();
                          },
                          title: Text(_restoreMethod(context)),
                          trailing: _BackupPillButton(
                            label: _strategyLabel(context, restoreStrategy),
                            onPressed: _handleUpdateRestoreStrategy,
                          ),
                        );
                      },
                    ),
                    ListItem(
                      onTap: _handleFactoryReset,
                      title: Text(localDataTitle(context)),
                      subtitle: Text(
                        settingsText(
                          context,
                          '清除数据并退出应用，保留外部备份',
                          'Clear data and exit. External backups are kept.',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

String _backupFileLabel(String value) {
  final path = value.trim().replaceAll('\\', '/');
  final uri = Uri.tryParse(path);
  final name = p.posix.basename(
    uri != null && uri.hasAuthority ? uri.path : path,
  );
  return name.isEmpty ? defaultDavFileName : name;
}

String _maskedAccount(String value) {
  final name = value.trim().split('@').first;
  if (name.isEmpty || name.contains(RegExp(r'[/\\:?&#]'))) return 'WebDAV';
  final letters = name.characters;
  if (letters.length == 1) return '•••';
  final edge = letters.length >= 6 ? 2 : 1;
  final suffix = letters.length > 2 ? letters.takeLast(edge).toString() : '';
  return '${letters.take(edge)}•••$suffix';
}

class _DavAccountRow extends StatelessWidget {
  const _DavAccountRow({
    required this.user,
    required this.connected,
    required this.onTap,
  });

  final String? user;
  final bool? connected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final surge = SurgeTheme.of(context);
    final bound = user != null;
    final status = !bound
        ? (zh ? '尚未设置' : 'Not set up')
        : switch (connected) {
            true => zh ? '连接正常' : 'Connected',
            false => zh ? '无法连接' : 'Connection failed',
            null => zh ? '检查中' : 'Checking',
          };
    return MergeSemantics(
      child: SurgePressable(
        onTap: onTap,
        scaleFeedback: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              const ToolSymbolIcon(ToolSymbol.cloud),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bound ? _maskedAccount(user!) : 'WebDAV',
                      style: context.typography.toolTileTitle.copyWith(
                        color: surge.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        if (bound) ...[
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: switch (connected) {
                                true => surge.green,
                                false => surge.red,
                                null => surge.textSecondary,
                              },
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Text(
                            status,
                            style: context.typography.supporting.copyWith(
                              color: surge.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 7,
                ),
                decoration: managementSurfaceDecoration(context),
                child: Text(
                  bound ? l.edit : settingsText(context, '设置', 'Set up'),
                  style: context.typography.itemLabel.copyWith(
                    color: surge.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WebDAVFileList extends StatelessWidget {
  const _WebDAVFileList({
    required this.files,
    required this.selected,
    required this.onSelected,
  });

  final List<DAVFileEntry> files;
  final String? selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      primary: false,
      physics: const ClampingScrollPhysics(),
      padding: EdgeInsets.zero,
      itemCount: files.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, index) => _WebDAVFileItem(
        entry: files[index],
        selected: selected == files[index].name,
        onTap: () => onSelected(files[index].name),
      ),
    );
  }
}

class WebDAVFileDialog extends StatefulWidget {
  final bool renewal;
  const WebDAVFileDialog({
    super.key,
    this.renewal = _renewDialogs,
    required this.files,
  });

  final List<DAVFileEntry> files;

  @override
  State<WebDAVFileDialog> createState() => _WebDAVFileDialogState();
}

class _WebDAVFileDialogState extends State<WebDAVFileDialog> {
  // Preserve the list position as the fade appears and disappears.
  final _listKey = GlobalKey();
  bool _fade = false;

  bool _updateFade(ScrollMetrics metrics) {
    final fade = metrics.extentAfter > .5;
    if (_fade != fade) setState(() => _fade = fade);
    return false;
  }

  String? selected;

  @override
  Widget build(BuildContext context) {
    if (widget.renewal) {
      final l = context.appLocalizations;
      final list = ListView.builder(
        primary: false,
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        key: _listKey,
        itemCount: widget.files.length,
        itemBuilder: (_, index) {
          final file = widget.files[index];
          return _BackupChoice(
            title: p.basename(file.name),
            detail:
                "${DateFormat('yyyy-MM-dd HH:mm').format(file.lastModified)}  ·  ${file.size >= 1048576 ? '${(file.size / 1048576).toStringAsFixed(1)} MB' : '${(file.size / 1024).ceil()} KB'}",
            selected: selected == file.name,
            onTap: () => setState(() => selected = file.name),
          );
        },
      );
      return CommonDialog(
        renewal: true,
        title: l.selectBackup,
        overrideScroll: true,
        actions: [
          DialogActions(
            cancel: l.cancel,
            onCancel: () => Navigator.pop(context),
            confirm: Localizations.localeOf(context).languageCode == 'zh'
                ? '查看恢复内容'
                : 'Review backup',
            onConfirm: selected == null
                ? null
                : () => Navigator.pop(context, selected),
          ),
        ],
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (event) => _updateFade(event.metrics),
          child: NotificationListener<ScrollNotification>(
            onNotification: (event) => _updateFade(event.metrics),
            child: _fade
                ? ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (bounds) =>
                        const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.white, Colors.transparent],
                        ).createShader(
                          Rect.fromLTWH(
                            0,
                            bounds.bottom - 24,
                            bounds.width,
                            24,
                          ),
                        ),
                    child: list,
                  )
                : list,
          ),
        ),
      );
    }
    return _SoftOsBackupDialog(
      title: context.appLocalizations.selectBackup,
      maxContentHeight: 350,
      childScrolls: true,
      actions: [
        _SoftOsDialogAction(
          label: context.appLocalizations.cancel,
          onPressed: () => Navigator.pop(context),
        ),
        _SoftOsDialogAction(
          label: settingsText(context, '查看恢复内容', 'Review backup'),
          primary: true,
          onPressed: selected == null
              ? null
              : () => Navigator.pop(context, selected),
        ),
      ],
      child: _WebDAVFileList(
        files: widget.files,
        selected: selected,
        onSelected: (value) => setState(() => selected = value),
      ),
    );
  }
}

class _WebDAVFileItem extends StatelessWidget {
  const _WebDAVFileItem({
    required this.entry,
    required this.selected,
    required this.onTap,
  });

  final DAVFileEntry entry;
  final bool selected;
  final VoidCallback onTap;

  String _clientLabel(String name) {
    if (name.contains('android')) return 'Android';
    if (name.contains('windows')) return 'Windows';
    return 'Worker';
  }

  Color _clientColor(String name, SurgeTheme surge) {
    if (name.contains('android')) return surge.green;
    if (name.contains('windows')) return surge.primary;
    return surge.purple;
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final label = _clientLabel(entry.name);
    final color = _clientColor(entry.name, surge);
    final dateStr = DateFormat('MM-dd HH:mm').format(entry.lastModified);
    final sizeStr = entry.size > 1024 * 1024
        ? '${(entry.size / 1024 / 1024).toStringAsFixed(1)}MB'
        : '${(entry.size / 1024).toStringAsFixed(0)}KB';

    return SurgePressable(
      onTap: onTap,
      semanticLabel: context.appLocalizations.restoreNamedBackup(entry.name),
      borderRadius: BorderRadius.circular(surge.radii.list),
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        decoration: BoxDecoration(
          color: selected
              ? surge.primary.withValues(alpha: 0.10)
              : surge.fill.withValues(alpha: 0.62),
          borderRadius: BorderRadius.circular(surge.radii.list),
          border: Border.all(
            color: selected
                ? surge.primary.withValues(alpha: 0.28)
                : surge.separator,
            width: surge.spacing.hairline,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.typography.rowTitle,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$dateStr  ·  $sizeStr',
                      style: context.typography.supporting,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(surge.radii.button),
                  border: Border.all(
                    color: color.withValues(alpha: 0.20),
                    width: 0.5,
                  ),
                ),
                child: Text(
                  label,
                  style: context.typography.badgeLabel.copyWith(color: color),
                ),
              ),
              const SizedBox(width: 4),
              SlIcon(
                selected ? SurgeIcons.confirm : SurgeIcons.chevronRight,
                size: SurgeIconSize.compact,
                color: selected ? surge.primary : surge.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BackupPillButton extends StatelessWidget {
  const _BackupPillButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: surge.textPrimary,
        backgroundColor: surge.textSecondary.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(surge.radii.button),
        ),
      ),
      child: Text(
        label,
        style: context.typography.badgeLabel.copyWith(color: surge.textPrimary),
      ),
    );
  }
}

class WebDAVFormDialog extends ConsumerStatefulWidget {
  final DAVProps? dav;

  final bool renewal;
  const WebDAVFormDialog({super.key, this.dav, this.renewal = _renewDialogs});

  @override
  ConsumerState<WebDAVFormDialog> createState() => _WebDAVFormDialogState();
}

class _WebDAVFormDialogState extends ConsumerState<WebDAVFormDialog> {
  late TextEditingController _uriController;
  late TextEditingController _userController;
  late TextEditingController _passwordController;
  final _obscureController = ValueNotifier<bool>(true);
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _uriController = TextEditingController(text: widget.dav?.uri);
    _userController = TextEditingController(text: widget.dav?.user);
    _passwordController = TextEditingController(text: widget.dav?.password);
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    if (!_sameAccount(context, ref, widget.dav)) return;
    ref.read(davSettingProvider.notifier).value = DAVProps(
      uri: _uriController.text.trim(),
      fileName: widget.dav?.fileName ?? defaultDavFileName,
      user: _userController.text,
      password: _passwordController.text,
    );
    Navigator.pop(context);
  }

  void _delete() {
    if (!_sameAccount(context, ref, widget.dav)) return;
    ref.read(davSettingProvider.notifier).value = null;
    Navigator.pop(context);
  }

  @override
  void dispose() {
    _obscureController.dispose();
    _uriController.dispose();
    _userController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final form = Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          TextFormField(
            controller: _uriController,
            textInputAction: widget.renewal ? TextInputAction.next : null,
            maxLines: 5,
            minLines: 1,
            keyboardType: TextInputType.url,
            decoration: surgeInputDecoration(
              context,
              dialogGlass: widget.renewal,
              hintText: settingsText(context, '服务器地址', 'Server address'),
              prefixIcon: SlIcon(
                SurgeIcons.link,
                renewal: widget.renewal || useR49,
              ),
            ),
            validator: (String? value) {
              final uri = Uri.tryParse(value?.trim() ?? '');
              if (uri == null ||
                  !{'http', 'https'}.contains(uri.scheme) ||
                  uri.host.isEmpty ||
                  uri.userInfo.isNotEmpty) {
                return settingsText(
                  context,
                  '请输入不含账号和密码的 HTTP 或 HTTPS 地址',
                  'Enter an HTTP or HTTPS address without a username or password.',
                );
              }
              return null;
            },
          ),
          TextFormField(
            controller: _userController,
            textInputAction: widget.renewal ? TextInputAction.next : null,
            decoration: surgeInputDecoration(
              context,
              dialogGlass: widget.renewal,
              hintText: appLocalizations.account,
              prefixIcon: SlIcon(
                SurgeIcons.account,
                renewal: widget.renewal || useR49,
              ),
            ),
            validator: (String? value) {
              if (value == null || value.isEmpty) {
                return appLocalizations.emptyTip(appLocalizations.account);
              }
              return null;
            },
          ),
          ValueListenableBuilder(
            valueListenable: _obscureController,
            builder: (_, obscure, _) {
              return TextFormField(
                controller: _passwordController,
                obscureText: obscure,
                autocorrect: false,
                enableSuggestions: false,
                decoration: surgeInputDecoration(
                  context,
                  dialogGlass: widget.renewal,
                  hintText: appLocalizations.password,
                  prefixIcon: SlIcon(
                    SurgeIcons.password,
                    renewal: widget.renewal || useR49,
                  ),
                  suffixIcon: IconButton(
                    tooltip: widget.renewal
                        ? (zh
                              ? (obscure ? '显示密码' : '隐藏密码')
                              : (obscure ? 'Show password' : 'Hide password'))
                        : null,
                    icon: SlIcon(
                      obscure
                          ? SurgeIcons.visibility
                          : SurgeIcons.visibilityOff,
                      renewal: widget.renewal || useR49,
                    ),
                    onPressed: () {
                      _obscureController.value = !obscure;
                    },
                  ),
                ),
                validator: (String? value) {
                  if (value == null || value.isEmpty) {
                    return appLocalizations.emptyTip(appLocalizations.password);
                  }
                  return null;
                },
              );
            },
          ),
        ],
      ),
    );
    if (widget.renewal) {
      return CommonDialog(
        renewal: true,
        wide: true,
        title: _davTitle(context),
        actions: [
          DialogActions(
            cancel: appLocalizations.cancel,
            onCancel: () => Navigator.pop(context),
            confirm: appLocalizations.save,
            onConfirm: _submit,
          ),
        ],
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            form,
            if (widget.dav != null)
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: SurgeTheme.of(context).red,
                ),
                icon: const SlIcon(SurgeIcons.delete, renewal: true),
                label: Text(zh ? '移除 WebDAV 设置' : 'Remove WebDAV settings'),
                onPressed: () async {
                  final confirmed = await globalState.showMessage(
                    title: _davTitle(context),
                    confirmText: appLocalizations.delete,
                    danger: true,
                    message: TextSpan(
                      text: zh
                          ? '移除此设备上的 WebDAV 设置？服务器上的备份会保留。'
                          : 'Delete the WebDAV configuration on this device? Remote backups will be kept.',
                    ),
                  );
                  if (mounted && confirmed == true) _delete();
                },
              ),
          ],
        ),
      );
    }
    return _SoftOsBackupDialog(
      title: _davTitle(context),
      actions: [
        _SoftOsDialogAction(
          label: widget.dav == null
              ? appLocalizations.cancel
              : appLocalizations.delete,
          destructive: widget.dav != null,
          onPressed: widget.dav == null
              ? () => Navigator.pop(context)
              : _delete,
        ),
        _SoftOsDialogAction(
          label: appLocalizations.save,
          primary: true,
          onPressed: _submit,
        ),
      ],
      child: form,
    );
  }
}

class _SoftOsBackupDialog extends StatelessWidget {
  const _SoftOsBackupDialog({
    required this.title,
    required this.actions,
    this.message,
    this.child,
    this.maxContentHeight = 500,
    this.childScrolls = false,
  });

  final String title;
  final String? message;
  final Widget? child;
  final List<Widget> actions;
  final double maxContentHeight;
  final bool childScrolls;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return CommonDialog(
      title: title,
      overrideScroll: true,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (message != null && message!.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(bottom: child == null ? 0 : 18),
              child: Container(
                constraints: const BoxConstraints(minHeight: 56),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: surge.fill.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(surge.radii.card),
                  border: Border.all(
                    color: surge.separator,
                    width: surge.spacing.hairline,
                  ),
                ),
                child: Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: context.typography.supporting.copyWith(
                    color: surge.textPrimary,
                  ),
                ),
              ),
            ),
          if (child != null)
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxContentHeight),
                child: childScrolls
                    ? child
                    : SingleChildScrollView(child: child),
              ),
            ),
          const SizedBox(height: 20),
          if (actions.length == 2)
            Row(
              children: [
                Expanded(child: actions.first),
                const SizedBox(width: 14),
                Expanded(child: actions.last),
              ],
            )
          else
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: actions,
            ),
        ],
      ),
    );
  }
}

class _SoftOsDialogAction extends StatelessWidget {
  const _SoftOsDialogAction({
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.destructive = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final enabled = onPressed != null;
    final background = destructive
        ? surge.red.withValues(alpha: 0.10)
        : primary
        ? enabled
              ? surge.primary
              : surge.primary.withValues(alpha: 0.14)
        : surge.fill;
    final foreground = destructive
        ? surge.red
        : primary
        ? enabled
              ? surge.onPrimary
              : surge.textSecondary.withValues(alpha: 0.72)
        : surge.textPrimary;
    return Semantics(
      button: true,
      label: label,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          minimumSize: const Size.fromHeight(45),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          foregroundColor: foreground,
          backgroundColor: background,
          disabledForegroundColor: foreground,
          disabledBackgroundColor: background,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(surge.radii.button),
            side: primary
                ? BorderSide.none
                : BorderSide(
                    color: destructive
                        ? surge.red.withValues(alpha: 0.18)
                        : surge.separator,
                    width: surge.spacing.hairline,
                  ),
          ),
          textStyle: context.typography.controlLabel,
        ),
        child: Text(label),
      ),
    );
  }
}

class RestoreStrategyDialog extends StatefulWidget {
  final bool renewal;
  const RestoreStrategyDialog({
    super.key,
    this.renewal = _renewDialogs,
    required this.value,
  });

  final RestoreStrategy value;

  @override
  State<RestoreStrategyDialog> createState() => _RestoreStrategyDialogState();
}

class _RestoreStrategyDialogState extends State<RestoreStrategyDialog> {
  late RestoreStrategy selected = widget.value;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    if (widget.renewal) {
      final l = context.appLocalizations;
      return CommonDialog(
        renewal: true,
        title: _restoreMethod(context),
        actions: [
          DialogActions(
            cancel: l.cancel,
            onCancel: () => Navigator.pop(context),
            confirm: l.save,
            onConfirm: () => Navigator.pop(context, selected),
          ),
        ],
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final strategy in RestoreStrategy.values)
              _BackupChoice(
                title: _strategyLabel(context, strategy),
                detail: _strategyDetail(context, strategy),
                selected: selected == strategy,
                onTap: () => setState(() => selected = strategy),
              ),
          ],
        ),
      );
    }
    return _SoftOsBackupDialog(
      title: _restoreMethod(context),
      message: currentAppLocalizations.selectRestoreStrategy,
      actions: [
        _SoftOsDialogAction(
          label: context.appLocalizations.cancel,
          onPressed: () => Navigator.pop(context),
        ),
        _SoftOsDialogAction(
          label: context.appLocalizations.submit,
          primary: true,
          onPressed: () => Navigator.pop(context, selected),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final strategy in RestoreStrategy.values) ...[
            SurgePressable(
              onTap: () => setState(() => selected = strategy),
              semanticLabel: _strategyLabel(context, strategy),
              borderRadius: BorderRadius.circular(surge.radii.list),
              child: Container(
                constraints: const BoxConstraints(minHeight: 52),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: strategy == selected
                      ? surge.primary.withValues(alpha: 0.10)
                      : surge.fill.withValues(alpha: 0.62),
                  borderRadius: BorderRadius.circular(surge.radii.list),
                  border: Border.all(
                    color: strategy == selected
                        ? surge.primary.withValues(alpha: 0.24)
                        : surge.separator,
                    width: surge.spacing.hairline,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _strategyLabel(context, strategy),
                        style: context.typography.rowTitle,
                      ),
                    ),
                    if (strategy == selected)
                      SlIcon(
                        SurgeIcons.confirm,
                        color: surge.primary,
                        size: SurgeIconSize.regular,
                      ),
                  ],
                ),
              ),
            ),
            if (strategy != RestoreStrategy.values.last)
              const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}

Future<PreparedRestore> observeRestoreInput(
  File file,
  DiagnosticScope scope,
) async {
  late PreparedRestore prepared;
  await observeBackupTransfer(scope, BackupTransfer.read, () async {
    await validateBackupArchiveFile(file);
    prepared = await UnifiedBackupService.inspect(await file.readAsBytes());
    return true;
  });
  return prepared;
}

String restoreScopeText(
  PreparedRestore input, {
  required bool replace,
  required bool zh,
}) {
  final count = input.subscriptions;
  return [
    zh ? '订阅数量：$count' : 'Subscriptions: $count',
    restoreStrategyText(replace: replace, zh: zh),
    zh
        ? '当前订阅将按恢复结果重新选择。'
        : 'The current subscription will be set from the restored list.',
    if (input.includesPolicies)
      if (replace)
        zh
            ? '同时替换本机脚本、规则和自定义代理组。'
            : 'Local scripts, rules and custom groups will also be replaced.'
      else
        zh
            ? '同时合并脚本、规则和自定义代理组。'
            : 'Scripts, rules and custom groups will also be merged.'
    else
      zh
          ? '不导入脚本、规则或自定义代理组。'
          : 'No scripts, rules or custom groups will be imported.',
    if (input.includesSettings)
      zh
          ? '将恢复应用设置，保留本机 WebDAV 凭据。'
          : 'App settings will be restored. Local WebDAV credentials are kept.'
    else
      zh ? '保留本机应用设置。' : 'Local app settings will be kept.',
  ].join('\n');
}

String _strategyDetail(BuildContext context, RestoreStrategy strategy) {
  final zh = Localizations.localeOf(context).languageCode == 'zh';
  return restoreStrategyText(
    replace: strategy == RestoreStrategy.override,
    zh: zh,
  );
}

String restoreStrategyText({required bool replace, required bool zh}) {
  return replace
      ? (zh
            ? '替换本机订阅列表，移除备份之外的订阅。'
            : 'Replace the subscription list and remove subscriptions absent from the backup.')
      : (zh
            ? '合并备份，保留备份之外的订阅。'
            : 'Merge and keep subscriptions absent from the backup.');
}

class _BackupChoice extends StatelessWidget {
  const _BackupChoice({
    required this.title,
    required this.detail,
    required this.selected,
    required this.onTap,
  });
  final String title, detail;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: SurgePressable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(surge.radii.list),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: selected ? surge.primary.withValues(alpha: .09) : null,
            borderRadius: BorderRadius.circular(surge.radii.list),
          ),
          width: double.infinity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style:
                    (selected
                            ? context.typography.selectedRowTitle
                            : context.typography.rowTitle)
                        .copyWith(color: surge.textPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                detail,
                style: context.typography.supporting.copyWith(
                  color: surge.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
