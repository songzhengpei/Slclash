part of 'backup_and_restore.dart';

class _DavAccountRow extends StatelessWidget {
  const _DavAccountRow({
    required this.user,
    required this.connected,
    required this.onTap,
    this.onRetry,
  });

  final String? user;
  final bool? connected;
  final VoidCallback onTap;
  final VoidCallback? onRetry;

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
              if (bound && connected == false && onRetry != null) ...[
                Tooltip(
                  message: zh ? '重试' : 'Retry',
                  child: SurgePressable(
                    onTap: onRetry,
                    scaleFeedback: false,
                    borderRadius: BorderRadius.circular(18),
                    child: Container(
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 36,
                      ),
                      alignment: Alignment.center,
                      child: SlIcon(
                        SurgeIcons.refresh,
                        size: 18,
                        color: surge.textSecondary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
              ],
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
      uri: _uriController.text.trim(),
      user: _userController.text.trim(),
      password: _passwordController.text.trim(),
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
              final uri = value?.trim() ?? '';
              if (uri.isEmpty || !uri.isUrl) {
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
              final user = value?.trim() ?? '';
              if (user.isEmpty) {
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
                  final password = value?.trim() ?? '';
                  if (password.isEmpty) {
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
