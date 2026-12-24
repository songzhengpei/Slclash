part of 'tailscale.dart';

void _editKey(BuildContext context, ValueChanged<String> onSubmit) {
  globalState.showCommonDialog<void>(
    context: context,
    child: _KeyDialog(onSubmit),
  );
}

// The key is never part of route results, settings drafts or restoration data.
class _KeyDialog extends StatefulWidget {
  const _KeyDialog(this.onSubmit);
  final ValueChanged<String> onSubmit;

  @override
  State<_KeyDialog> createState() => _KeyDialogState();
}

class _KeyDialogState extends State<_KeyDialog> {
  final _key = TextEditingController();
  final _form = GlobalKey<FormState>();

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String t(String zh, String en) => settingsText(context, zh, en);
    return CommonDialog(
      title: t('一次性授权密钥', 'One-time auth key'),
      wide: true,
      actions: configDialogActions(
        context,
        confirm: t('授权并开启', 'Link & enable'),
        onSave: () {
          if (!_form.currentState!.validate()) return;
          final key = _key.text.trim();
          _key.clear();
          Navigator.pop(context);
          widget.onSubmit(key);
        },
      ),
      child: Form(
        key: _form,
        child: TextFormField(
          controller: _key,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          decoration: surgeInputDecoration(context, dialogGlass: true),
          validator: (value) => (value ?? '').trim().isEmpty
              ? t('请输入授权密钥', 'Enter your auth key')
              : null,
        ),
      ),
    );
  }
}

class _Editors {
  const _Editors(this.context, this.config, this.save);

  final BuildContext context;
  final HomeNetworkConfig config;
  final ValueChanged<HomeNetworkConfig> save;
  String t(String zh, String en) => settingsText(context, zh, en);

  void _show(
    String title,
    WidgetBuilder fields,
    HomeNetworkConfig? Function() result,
  ) {
    final form = GlobalKey<FormState>();
    globalState.showCommonDialog<void>(
      context: context,
      child: Builder(
        builder: (dialog) => CommonDialog(
          title: title,
          wide: true,
          actions: configDialogActions(
            dialog,
            confirm: t('保存', 'Save'),
            onSave: () {
              if (!form.currentState!.validate()) return;
              final next = result();
              final error = next == null ? null : homeNetworkValidation(next);
              if (error != null) {
                showSettingsMessage(_failure(dialog, error));
                return;
              }
              Navigator.pop(dialog);
              if (next != null) save(next);
            },
          ),
          child: Form(
            key: form,
            child: Builder(builder: fields),
          ),
        ),
      ),
    );
  }

  void hostname() {
    var name = config.hostname;
    _show(
      t('设备名', 'Device name'),
      (dialog) => TextFormField(
        initialValue: name,
        autocorrect: false,
        enableSuggestions: false,
        onChanged: (text) => name = text.trim(),
        decoration: surgeInputDecoration(
          dialog,
          dialogGlass: true,
        ).copyWith(errorMaxLines: 3),
        validator: (_) =>
            name.isEmpty ||
                homeNetworkValidation(config.copyWith(hostname: name)) ==
                    'hostname'
            ? t('请输入有效的设备名', 'Enter a valid device name')
            : null,
      ),
      () => name == config.hostname ? null : config.copyWith(hostname: name),
    );
  }

  void probe() {
    var host = config.probeHost;
    var port = config.probePort;
    _show(
      t('检测服务', 'Service'),
      (dialog) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          SurgeField(
            label: t('IP 或 MagicDNS 全名', 'IP or full MagicDNS name'),
            child: TextFormField(
              initialValue: host,
              autocorrect: false,
              enableSuggestions: false,
              maxLines: 3,
              minLines: 1,
              textInputAction: TextInputAction.next,
              onChanged: (value) => host = value.trim(),
              decoration: surgeInputDecoration(
                dialog,
                dialogGlass: true,
              ).copyWith(errorMaxLines: 4),
              validator: (_) =>
                  host.isEmpty && !config.enabled ||
                      validHomeProbe(host, port.clamp(1, 65535), config.targets)
                  ? null
                  : t(
                      '请输入目标地址范围内的 IP 或完整 .ts.net 域名',
                      'Enter an allowed IP or full .ts.net name',
                    ),
            ),
          ),
          SurgeField(
            label: t('端口', 'Port'),
            child: TextFormField(
              initialValue: '$port',
              keyboardType: TextInputType.number,
              onChanged: (value) =>
                  port = int.tryParse(value.trim(), radix: 10) ?? 0,
              decoration: surgeInputDecoration(
                dialog,
                dialogGlass: true,
              ).copyWith(errorMaxLines: 3),
              validator: (_) => port >= 1 && port <= 65535
                  ? null
                  : t('端口范围为 1–65535', 'Enter a port from 1 to 65535'),
            ),
          ),
        ],
      ),
      () => host == config.probeHost && port == config.probePort
          ? null
          : config.copyWith(probeHost: host, probePort: port),
    );
  }

  void profiles(Map<String, String> profiles) {
    final selected = config.scopes.where(profiles.containsKey).toSet();
    final title = t('允许订阅', 'Allowed profiles');
    if (profiles.isEmpty) {
      showSettingsMessage(t('暂无订阅', 'No profiles'));
      return;
    }
    _show(
      title,
      (dialog) => StatefulBuilder(
        builder: (context, update) => SurgeListSurface(
          child: Column(
            children: [
              for (final entry in profiles.entries)
                Semantics(
                  checked: selected.contains(entry.key),
                  child: InkWell(
                    onTap: () => update(() {
                      if (!selected.add(entry.key)) selected.remove(entry.key);
                    }),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 50),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        spacing: 10,
                        children: [
                          Expanded(
                            child: Text(
                              entry.value,
                              style: context.typography.rowTitle.copyWith(
                                color: SurgeTheme.of(context).textPrimary,
                              ),
                            ),
                          ),
                          SurgeSelectIndicator(
                            selected: selected.contains(entry.key),
                            size: 21,
                            iconSize: 14,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      () =>
          selected.length == config.scopes.length &&
              selected.containsAll(config.scopes)
          ? null
          : config.copyWith(scopes: selected.toList()),
    );
  }

  void targets() {
    final entries = {
      for (final address in config.targets) UniqueKey(): address,
      UniqueKey(): '',
    };
    final original = entries.keys.last;
    final form = GlobalKey<FormState>();
    globalState.showCommonDialog<void>(
      context: context,
      child: StatefulBuilder(
        builder: (dialog, update) {
          final pending = entries.keys.last;
          void add() {
            if (!form.currentState!.validate()) return;
            if (entries[pending]!.isEmpty) return;
            update(() => entries[UniqueKey()] = '');
          }

          return CommonDialog(
            title: t('目标地址', 'Targets'),
            wide: true,
            actions: configDialogActions(
              dialog,
              confirm: t('保存', 'Save'),
              onSave: () {
                if (!form.currentState!.validate()) return;
                final targets = entries.values
                    .where((s) => s.isNotEmpty)
                    .toList();
                final next = config.copyWith(targets: targets);
                final error = homeNetworkValidation(next);
                if (error != null) {
                  showSettingsMessage(
                    error == 'probe'
                        ? t(
                            '请先更换检测服务，或保留其目标地址',
                            'Change the service first or keep its target',
                          )
                        : _failure(dialog, error),
                  );
                  return;
                }
                Navigator.pop(dialog);
                if (!listEquals(config.targets, targets)) save(next);
              },
            ),
            child: Form(
              key: form,
              child: SurgeField(
                label: 'IP / CIDR / MagicDNS',
                child: Column(
                  spacing: 8,
                  children: [
                    for (final id in entries.keys)
                      TextFormField(
                        key: id,
                        autofocus: id == pending && id != original,
                        initialValue: entries[id],
                        autocorrect: false,
                        enableSuggestions: false,
                        minLines: 1,
                        maxLines: 3,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: id == pending ? (_) => add() : null,
                        onChanged: (value) => entries[id] = value.trim(),
                        decoration: surgeInputDecoration(
                          dialog,
                          dialogGlass: true,
                          suffixIcon: IconButton(
                            tooltip: id == pending
                                ? t('添加地址', 'Add address')
                                : t('删除地址', 'Remove address'),
                            icon: SlIcon(
                              id == pending ? SurgeIcons.add : SurgeIcons.close,
                              color: id == pending
                                  ? SurgeTheme.of(dialog).primary
                                  : SurgeTheme.of(dialog).textSecondary,
                            ),
                            onPressed: id == pending
                                ? add
                                : () => update(() => entries.remove(id)),
                          ),
                        ).copyWith(errorMaxLines: 4),
                        validator: (_) {
                          final value = entries[id]!;
                          if (id == pending &&
                              value.isEmpty &&
                              (!config.enabled || entries.length > 1)) {
                            return null;
                          }
                          if (!validHomeTarget(value)) {
                            return t(
                              '请输入有效的内网 IP、网段或完整 .ts.net 域名',
                              'Enter a private IP, CIDR or full .ts.net name',
                            );
                          }
                          if (entries.values
                                  .where(
                                    (s) =>
                                        s.toLowerCase() == value.toLowerCase(),
                                  )
                                  .length >
                              1) {
                            return t('地址重复', 'Duplicate address');
                          }
                          return null;
                        },
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
