part of 'tailscale.dart';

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

  List<Widget> wifiTiles(VoidCallback bind) => [
    ConfigSwitchTile(
      title: t('家庭网络本地优先', 'Prefer local Wi-Fi'),
      value: config.homeWifi != null,
      onChanged: (value) =>
          value ? bind() : save(config.copyWith(clearWifi: true)),
    ),
    if (config.homeWifi case final wifi?)
      ConfigSelectTile(
        title: t('家庭 Wi-Fi', 'Home Wi-Fi'),
        value: wifi.ssid,
        onTap: bind,
      ),
  ];

  Future<void> bindWifi(HomeNetworkService service, String? revision) async {
    final wifi = await service.currentWifi(requestPermission: true);
    if (!context.mounted) return;
    final rebind = config.homeWifi != null;
    final confirmed = await globalState.showCommonDialog<bool>(
      context: context,
      child: Builder(
        builder: (dialog) {
          Widget field(String label, String value) => SurgeField(
            label: label,
            child: InputDecorator(
              decoration: surgeInputDecoration(dialog, dialogGlass: true),
              child: Text(value, style: dialog.typography.rowTitle),
            ),
          );
          return CommonDialog(
            title: rebind
                ? t('重新绑定家庭 Wi-Fi', 'Rebind home Wi-Fi')
                : t('绑定家庭 Wi-Fi', 'Bind home Wi-Fi'),
            wide: true,
            actions: configDialogActions(
              dialog,
              confirm: rebind ? t('重新绑定', 'Rebind') : t('绑定', 'Bind'),
              onSave: () => Navigator.pop(dialog, true),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                field(t('当前 Wi-Fi', 'Current Wi-Fi'), wifi.ssid),
                field(t('默认网关', 'Gateway'), wifi.gateway),
              ],
            ),
          );
        },
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final current = await service.currentWifi(requestPermission: false);
    if (!context.mounted) return;
    if (current != wifi) throw const HomeNetworkException('wifiChanged');
    if (wifi == config.homeWifi) return;
    await service.save(
      config.copyWith(homeWifi: wifi),
      expectedRevision: revision,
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
                  host.isEmpty ||
                      validHomeProbe(
                        host,
                        port.clamp(1, 65535),
                        config.probeTargets,
                      )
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
              validator: (_) => host.isEmpty || (port >= 1 && port <= 65535)
                  ? null
                  : t('端口范围为 1–65535', 'Enter a port from 1 to 65535'),
            ),
          ),
        ],
      ),
      () => host == config.probeHost && port == config.probePort
          ? null
          : config.copyWith(
              probeHost: host,
              probePort: host.isEmpty ? 443 : port,
            ),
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
        builder: (context, update) {
          final surge = SurgeTheme.of(context);
          final list = profiles.entries.toList();
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, entry) in list.indexed) ...[
                if (i > 0)
                  Divider(
                    height: 0,
                    indent: 8,
                    endIndent: 8,
                    thickness: surge.spacing.hairline,
                    color: surge.separator.withValues(alpha: .65),
                  ),
                Semantics(
                  checked: selected.contains(entry.key),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => update(() {
                      if (!selected.add(entry.key)) selected.remove(entry.key);
                    }),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 50),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 10,
                      ),
                      child: Row(
                        spacing: 10,
                        children: [
                          Expanded(
                            child: Text(
                              entry.value,
                              style: context.typography.rowTitle.copyWith(
                                color: surge.textPrimary,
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
            ],
          );
        },
      ),
      () =>
          selected.length == config.scopes.length &&
              selected.containsAll(config.scopes) &&
              config.allProfiles == (selected.length == profiles.length)
          ? null
          : config.copyWith(
              scopes: selected.toList(),
              allProfiles: selected.length == profiles.length,
            ),
    );
  }

  void targets(List<String> routes) {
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
                final next = config.copyWith(
                  targets: targets,
                  autoTargets: false,
                );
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
                    for (final route in routes)
                      if (!entries.values.contains(route))
                        SurgeListTile(
                          title: route,
                          dense: true,
                          showDivider: false,
                          trailing: SlIcon(
                            SurgeIcons.add,
                            size: 18,
                            color: SurgeTheme.of(dialog).primary,
                          ),
                          onTap: () => update(() {
                            final draft = entries.remove(pending)!;
                            entries[UniqueKey()] = route;
                            entries[pending] = draft;
                          }),
                        ),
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
                          if (id == pending && value.isEmpty) {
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
