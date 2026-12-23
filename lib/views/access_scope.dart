part of 'access.dart';

class AccessControlPanel extends ConsumerStatefulWidget {
  const AccessControlPanel({super.key});

  @override
  ConsumerState createState() => _AccessControlPanelState();
}

class _AccessControlPanelState extends ConsumerState<AccessControlPanel> {
  IconData _getIconWithAccessControlMode(AccessControlMode mode) {
    return switch (mode) {
      AccessControlMode.acceptSelected => SurgeIcons.selector,
      AccessControlMode.rejectSelected => SurgeIcons.block,
    };
  }

  String _getTextWithAccessControlMode(AccessControlMode mode) {
    final appLocalizations = context.appLocalizations;
    return switch (mode) {
      AccessControlMode.acceptSelected => appLocalizations.whitelistMode,
      AccessControlMode.rejectSelected => appLocalizations.blacklistMode,
    };
  }

  String _getTextWithAccessSortType(AccessSortType type) {
    final appLocalizations = context.appLocalizations;
    return switch (type) {
      AccessSortType.none => appLocalizations.defaultText,
      AccessSortType.name => appLocalizations.name,
      AccessSortType.time => appLocalizations.time,
    };
  }

  IconData _getIconWithProxiesSortType(AccessSortType type) {
    return switch (type) {
      AccessSortType.none => SurgeIcons.sort,
      AccessSortType.name => SurgeIcons.sortAlphabetically,
      AccessSortType.time => SurgeIcons.timeline,
    };
  }

  List<Widget> _buildModeSetting() {
    final appLocalizations = context.appLocalizations;
    return [
      Consumer(
        builder: (_, ref, _) {
          final accessControlMode = ref.watch(
            accessControlStateProvider.select((state) => state.mode),
          );
          return SurgeSettingSection(
            title: appLocalizations.mode,
            children: [
              for (
                var index = 0;
                index < AccessControlMode.values.length;
                index++
              )
                SurgeSettingOption(
                  leading: SlIcon(
                    _getIconWithAccessControlMode(
                      AccessControlMode.values[index],
                    ),
                  ),
                  title: _getTextWithAccessControlMode(
                    AccessControlMode.values[index],
                  ),
                  selected:
                      accessControlMode == AccessControlMode.values[index],
                  showDivider: false,
                  dense: true,
                  onTap: () {
                    ref
                        .read(accessControlStateProvider.notifier)
                        .update(
                          (state) => state.copyWith(
                            mode: AccessControlMode.values[index],
                          ),
                        );
                  },
                ),
            ],
          );
        },
      ),
    ];
  }

  List<Widget> _buildSortSetting() {
    final appLocalizations = context.appLocalizations;
    return [
      Consumer(
        builder: (_, ref, _) {
          final accessSortType = ref.watch(
            accessControlStateProvider.select((state) => state.sort),
          );
          return SurgeSettingSection(
            title: appLocalizations.sort,
            children: [
              for (var index = 0; index < AccessSortType.values.length; index++)
                SurgeSettingOption(
                  leading: SlIcon(
                    _getIconWithProxiesSortType(AccessSortType.values[index]),
                  ),
                  title: _getTextWithAccessSortType(
                    AccessSortType.values[index],
                  ),
                  selected: accessSortType == AccessSortType.values[index],
                  showDivider: false,
                  dense: true,
                  onTap: () {
                    ref
                        .read(accessControlStateProvider.notifier)
                        .update(
                          (state) => state.copyWith(
                            sort: AccessSortType.values[index],
                          ),
                        );
                  },
                ),
            ],
          );
        },
      ),
    ];
  }

  List<Widget> _buildSourceSetting() {
    final appLocalizations = context.appLocalizations;
    return [
      Consumer(
        builder: (_, ref, _) {
          final vm2 = ref.watch(
            accessControlStateProvider.select(
              (state) =>
                  VM2(state.isFilterSystemApp, state.isFilterNonInternetApp),
            ),
          );
          return SurgeSettingSection(
            title: appLocalizations.source,
            children: [
              SurgeSettingOption(
                leading: const SlIcon(SurgeIcons.apps),
                title: appLocalizations.systemApp,
                selected: vm2.a == false,
                showDivider: false,
                dense: true,
                onTap: () {
                  ref
                      .read(accessControlStateProvider.notifier)
                      .update(
                        (state) => state.copyWith(isFilterSystemApp: !vm2.a),
                      );
                },
              ),
              SurgeSettingOption(
                leading: const SlIcon(SurgeIcons.wifiDisabled),
                title: appLocalizations.noNetworkApp,
                selected: vm2.b == false,
                showDivider: false,
                dense: true,
                onTap: () {
                  ref
                      .read(accessControlStateProvider.notifier)
                      .update(
                        (state) =>
                            state.copyWith(isFilterNonInternetApp: !vm2.b),
                      );
                },
              ),
            ],
          );
        },
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ..._buildModeSetting(),
            ..._buildSortSetting(),
            ..._buildSourceSetting(),
          ],
        ),
      ),
    );
  }
}

class AccessScopeHeader extends StatelessWidget {
  const AccessScopeHeader({
    super.key,
    required this.enabled,
    required this.mode,
    required this.count,
    required this.hidden,
    required this.onToggle,
    required this.onFilter,
  });
  final bool enabled;
  final AccessControlMode mode;
  final int count;
  final int hidden;
  final VoidCallback onToggle;
  final VoidCallback onFilter;
  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final strings = context.appLocalizations;
    final accept = mode == AccessControlMode.acceptSelected;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final secondary = context.typography.supporting.copyWith(
      color: surge.textSecondary,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: SurgeListSurface(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: OverflowBar(
                      alignment: MainAxisAlignment.start,
                      spacing: 10,
                      children: [
                        Text(
                          accept
                              ? strings.whitelistMode
                              : strings.blacklistMode,
                          style: context.typography.toolTileTitle.copyWith(
                            color: surge.textPrimary,
                          ),
                        ),
                        Text('${strings.selected} $count', style: secondary),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: strings.accessControlSettings,
                    onPressed: onFilter,
                    icon: SlIcon(
                      SurgeIcons.tune,
                      size: 21,
                      color: surge.textPrimary,
                    ),
                  ),
                  Semantics(
                    label: strings.accessControl,
                    child: SurgeSwitch(
                      value: enabled,
                      onChanged: (_) => onToggle(),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
              ),
              Text(
                accept
                    ? strings.accessControlAllowDesc
                    : strings.accessControlNotAllowDesc,
                style: secondary,
              ),
              if (hidden > 0)
                Text(
                  zh
                      ? '已保留 $hidden 个未显示的已选应用'
                      : '$hidden hidden selections retained',
                  style: secondary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class AccessPackageList extends StatelessWidget {
  const AccessPackageList({
    super.key,
    required this.controller,
    required this.packages,
    required this.selected,
    required this.onToggle,
  });
  final ScrollController controller;
  final List<Package> packages;
  final List<String> selected;
  final ValueChanged<String> onToggle;
  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final selection = selected.toSet();
    return CommonScrollBar(
      controller: controller,
      child: ListView.builder(
        controller: controller,
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          88 + MediaQuery.paddingOf(context).bottom,
        ),
        itemCount: packages.length,
        itemBuilder: (_, index) {
          final package = packages[index];
          final checked = selection.contains(package.packageName);
          return AdvancedListRow(
            key: ValueKey(package.packageName),
            index: index,
            count: packages.length,
            indent: 62,
            child: Semantics(
              checked: checked,
              child: SurgePressable(
                onTap: () => onToggle(package.packageName),
                scaleFeedback: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      _PackageIcon(
                        key: ValueKey(package.packageName),
                        name: package.packageName,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              package.label,
                              style: context.typography.toolTileTitle.copyWith(
                                color: surge.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              package.packageName,
                              style: context.typography.techLabel.copyWith(
                                color: surge.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      SurgeSelectIndicator(
                        selected: checked,
                        size: 22,
                        iconSize: 14,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PackageIcon extends StatefulWidget {
  const _PackageIcon({super.key, required this.name});
  final String name;
  @override
  State<_PackageIcon> createState() => _PackageIconState();
}

class _PackageIconState extends State<_PackageIcon> {
  late final _icon = app?.getPackageIcon(widget.name);
  @override
  Widget build(BuildContext context) {
    final fallback = SlIcon(
      SurgeIcons.apps,
      color: SurgeTheme.of(context).textSecondary,
    );
    return SizedBox.square(
      dimension: 36,
      child: FutureBuilder<ImageProvider?>(
        future: _icon,
        builder: (_, snapshot) => snapshot.data == null
            ? fallback
            : Image(image: snapshot.data!, errorBuilder: (_, _, _) => fallback),
      ),
    );
  }
}
