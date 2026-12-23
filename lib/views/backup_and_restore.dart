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

  Future<void> _updateDAVClient(DAVProps? props) async {
    _client = props == null ? null : DAVClient(props);
    final rawProps = props?.copyWith(fileName: '');
    final rawLastProps = _lastProps?.copyWith(fileName: '');
    _lastProps = props;
    if (rawProps == rawLastProps) {
      return;
    }
    _connection = props == null
        ? null
        : (widget.connectionCheck ?? _client!.ping)();
    return;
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
        return observeBackupTransfer(
          scope,
          BackupTransfer.upload,
          () => _client!.backup(path),
        );
      },
      tag: LoadingTag.backup_restore,
      title: appLocalizations.backup,
    );
    if (res != true) return;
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
        return observeBackupSave(
          scope,
          () => picker.saveFileWithPath(utils.getBackupFileName(), path),
        );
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
    final file = await picker.pickerFile(withData: false);
    final path = file?.path;
    if (path == null || !mounted) return;
    await _restoreArchive(path);
  }

  Future<void> _restoreArchive(String path, {DAVClient? client}) async {
    final labels = context.appLocalizations;
    final scope = BetaDiagnostics.scope();
    final prepared = await globalState.loadingRun<PreparedRestore>(
      () async {
        if (client != null) {
          final downloaded = await observeBackupTransfer(
            scope,
            BackupTransfer.download,
            () => client.restoreFile(path),
          );
          if (!downloaded) throw StateError(labels.noAvailableBackups);
        }
        final file = File(client == null ? path : await appPath.backupFilePath);
        late PreparedRestore archive;
        await observeBackupTransfer(scope, BackupTransfer.read, () async {
          await validateBackupArchiveFile(file);
          archive = await UnifiedBackupService.inspect(
            await file.readAsBytes(),
          );
          return true;
        });
        return archive;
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
          title: zh ? '恢复选项' : 'Restore options',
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
        ? (zh ? '未绑定' : 'Not linked')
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
                      user ?? 'WebDAV',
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
                  bound ? l.edit : l.bind,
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

class WebDAVFileDialog extends StatefulWidget {
  const WebDAVFileDialog({super.key, required this.files});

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
      title: l.selectBackup,
      overrideScroll: true,
      actions: [
        DialogActions(
          cancel: l.cancel,
          onCancel: () => Navigator.pop(context),
          confirm: Localizations.localeOf(context).languageCode == 'zh'
              ? '下一步'
              : 'Next',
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
                        Rect.fromLTWH(0, bounds.bottom - 24, bounds.width, 24),
                      ),
                  child: list,
                )
              : list,
        ),
      ),
    );
  }
}

class WebDAVFormDialog extends ConsumerStatefulWidget {
  final DAVProps? dav;

  const WebDAVFormDialog({super.key, this.dav});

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
    ref.read(davSettingProvider.notifier).value = DAVProps(
      uri: _uriController.text,
      user: _userController.text,
      password: _passwordController.text,
    );
    Navigator.pop(context);
  }

  void _delete() {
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
            textInputAction: TextInputAction.next,
            maxLines: 5,
            minLines: 1,
            keyboardType: TextInputType.url,
            decoration: surgeInputDecoration(
              context,
              dialogGlass: true,
              hintText: appLocalizations.address,
              prefixIcon: const SlIcon(SurgeIcons.link),
            ),
            validator: (String? value) {
              if (value == null || value.isEmpty || !value.isUrl) {
                return appLocalizations.addressTip;
              }
              return null;
            },
          ),
          TextFormField(
            controller: _userController,
            textInputAction: TextInputAction.next,
            decoration: surgeInputDecoration(
              context,
              dialogGlass: true,
              hintText: appLocalizations.account,
              prefixIcon: const SlIcon(SurgeIcons.account),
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
                  dialogGlass: true,
                  hintText: appLocalizations.password,
                  prefixIcon: const SlIcon(SurgeIcons.password),
                  suffixIcon: IconButton(
                    tooltip: (zh
                        ? (obscure ? '显示密码' : '隐藏密码')
                        : (obscure ? 'Show password' : 'Hide password')),
                    icon: SlIcon(
                      obscure
                          ? SurgeIcons.visibility
                          : SurgeIcons.visibilityOff,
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
    return CommonDialog(
      wide: true,
      title: appLocalizations.webDAVConfiguration,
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
              icon: const SlIcon(SurgeIcons.delete),
              label: Text(zh ? '移除本机配置' : 'Remove local configuration'),
              onPressed: () async {
                final confirmed = await globalState.showMessage(
                  title: appLocalizations.webDAVConfiguration,
                  confirmText: appLocalizations.delete,
                  danger: true,
                  message: TextSpan(
                    text: zh
                        ? '删除本机保存的 WebDAV 配置？远端备份将保留。'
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
