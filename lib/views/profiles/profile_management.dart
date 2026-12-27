part of 'profiles.dart';

class ProfilesManageSheet extends StatefulWidget {
  const ProfilesManageSheet({
    super.key,

    required this.profiles,
    required this.currentProfileId,
    required this.onReordered,
  });

  final List<Profile> profiles;
  final int? currentProfileId;
  final ValueChanged<List<Profile>> onReordered;

  @override
  State<ProfilesManageSheet> createState() => _ProfilesManageSheetState();
}

class _ProfilesManageSheetState extends State<ProfilesManageSheet> {
  late List<Profile> _profiles;

  @override
  void initState() {
    super.initState();
    _profiles = List.from(widget.profiles);
  }

  @override
  void didUpdateWidget(covariant ProfilesManageSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!profileListEquality.equals(oldWidget.profiles, widget.profiles)) {
      _profiles = List.from(widget.profiles);
    }
  }

  Future<void> _handleAddProfileFormFile() async {
    await globalState.container
        .read(profilesActionProvider.notifier)
        .addProfileFormFile();
  }

  Future<void> _handleAddProfileFormURL(
    String url, {
    String? label,
    bool autoUpdate = true,
    Duration autoUpdateDuration = defaultUpdateDuration,
  }) async {
    await globalState.container
        .read(profilesActionProvider.notifier)
        .addProfileFormURL(
          url,
          label: label,
          autoUpdate: autoUpdate,
          autoUpdateDuration: autoUpdateDuration,
        );
  }

  Future<void> _toScan() async {
    final link = await BaseNavigator.push<SubscriptionLink>(
      context,
      const ScanPage(),
    );
    if (link == null || !mounted) return;
    await _handleAddProfileFormURL(link.url, label: link.name);
  }

  Future<void> _toAddUrl() async {
    final result = await showSheet<_AddUrlProfileResult>(
      context: context,
      props: const SheetProps(
        isScrollControlled: true,
        materialPreview: true,
        nestedPreview: true,
      ),
      builder: (_) {
        return const _AddUrlProfileSheet();
      },
    );
    if (result != null) {
      await _handleAddProfileFormURL(
        result.url,
        label: result.label,
        autoUpdate: result.autoUpdate,
        autoUpdateDuration: result.autoUpdateDuration,
      );
    }
  }

  void _handleReorder(int oldIndex, int newIndex) {
    setState(() {
      reorderProfileList(_profiles, oldIndex, newIndex);
    });
    widget.onReordered(_profiles);
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ProfileSettingSection(
            title: context.appLocalizations.addProfileTitle,
            children: [
              _ProfileSettingOption(
                icon: SurgeIcons.scanProfile,
                label: appLocalizations.qrcode,
                subtitle: appLocalizations.qrcodeDesc,
                onTap: _toScan,
              ),
              _ProfileSettingOption(
                icon: SurgeIcons.profileFile,
                label: appLocalizations.file,
                subtitle: appLocalizations.fileDesc,
                onTap: _handleAddProfileFormFile,
              ),
              _ProfileSettingOption(
                icon: SurgeIcons.link,
                label: appLocalizations.url,
                subtitle: appLocalizations.urlDesc,
                onTap: _toAddUrl,
              ),
            ],
          ),
          if (_profiles.isNotEmpty) ...[
            const SizedBox(height: 14),
            _ProfileSettingSection(
              title: context.appLocalizations.profileSort,
              subtitle: '${_profiles.length}',
              children: [
                ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  proxyDecorator: (child, index, animation) {
                    final surge = SurgeTheme.of(context);
                    return Material(
                      color: surge.card.withValues(alpha: .9),
                      shadowColor: surge.shadow,
                      elevation: 3,
                      borderRadius: BorderRadius.circular(14),
                      child: child,
                    );
                  },
                  onReorderItem: (from, to) =>
                      _handleReorder(from, to > from ? to + 1 : to),
                  itemBuilder: (_, index) {
                    final profile = _profiles[index];
                    return _ProfileSortOption(
                      key: ValueKey(profile.id),
                      selected: profile.id == widget.currentProfileId,
                      profile: profile,
                      index: index,
                    );
                  },
                  itemCount: _profiles.length,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _AddUrlProfileResult {
  const _AddUrlProfileResult({
    required this.url,
    required this.autoUpdate,
    required this.autoUpdateDuration,
    this.label,
  });

  final String url;
  final String? label;
  final bool autoUpdate;
  final Duration autoUpdateDuration;
}

class _AddUrlProfileSheet extends StatefulWidget {
  const _AddUrlProfileSheet();

  @override
  State<_AddUrlProfileSheet> createState() => _AddUrlProfileSheetState();
}

class _AddUrlProfileSheetState extends State<_AddUrlProfileSheet> {
  final _formKey = GlobalKey<FormState>();
  final _labelController = TextEditingController();
  final _urlController = TextEditingController();
  final _autoUpdateDurationController = TextEditingController(
    text: defaultUpdateDuration.inMinutes.toString(),
  );
  bool _autoUpdate = false;

  void _handleSubmit() {
    if (_formKey.currentState?.validate() == false) return;
    final rawUrl = _urlController.text.trim();
    final link = SubscriptionLink.parse(rawUrl);
    final typedLabel = _labelController.text.trim();
    Navigator.of(context).pop(
      _AddUrlProfileResult(
        url: link?.url ?? rawUrl,
        label: typedLabel.isNotEmpty ? typedLabel : link?.name,
        autoUpdate: _autoUpdate,
        autoUpdateDuration: profileUpdateDuration(
          enabled: _autoUpdate,
          minutes: _autoUpdateDurationController.text,
          fallback: defaultUpdateDuration,
        ),
      ),
    );
  }

  void _setAutoUpdate(bool value) {
    if (_autoUpdate == value) return;
    setState(() {
      _autoUpdate = value;
    });
  }

  @override
  void dispose() {
    _labelController.dispose();
    _urlController.dispose();
    _autoUpdateDurationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return AdaptiveSheetScaffold(
      materialPreview: true,
      title: appLocalizations.importFromURL,
      appBarActions: [
        SlAppBarIconAction(
          icon: SurgeIcons.confirm,
          tooltip: appLocalizations.confirm,
          onPressed: _handleSubmit,
        ),
      ],
      body: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUnfocus,
        child: ProfileFormFields(
          label: _labelController,
          url: _urlController,
          minutes: _autoUpdateDurationController,
          autoUpdate: _autoUpdate,
          onUpdateChanged: _setAutoUpdate,
          onImport: _handleSubmit,
        ),
      ),
    );
  }
}

class _ProfileSettingSection extends StatelessWidget {
  const _ProfileSettingSection({
    required this.title,
    required this.children,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final radius = BorderRadius.circular(18);
    final glass = sheetGlassDecoration(
      context,
      radius: radius,
      borderWidth: .5,
    );
    final gradient = glass?.gradient;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Text(
                  title,
                  style: context.typography.cardTitle.copyWith(
                    color: surge.textPrimary,
                  ),
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(width: 8),
                Text(
                  subtitle!,
                  style: context.typography.chartLabel.copyWith(
                    color: surge.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (glass != null && gradient is LinearGradient)
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: glass.copyWith(
              gradient: LinearGradient(
                begin: gradient.begin,
                end: gradient.end,
                stops: gradient.stops,
                colors: [
                  Color.lerp(gradient.colors[1], gradient.colors.first, .2)!,
                  ...gradient.colors.skip(1),
                ],
              ),
            ),
            child: Column(children: children),
          )
        else
          SurgeCard(
            padding: EdgeInsets.zero,
            borderRadius: 18,
            shadow: true,
            child: Column(children: children),
          ),
      ],
    );
  }
}

class _ProfileSettingOption extends StatelessWidget {
  const _ProfileSettingOption({
    required this.label,
    required this.onTap,
    required this.icon,
    required this.subtitle,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              SlIcon(icon, size: 18, color: surge.textSecondary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.typography.rowTitle.copyWith(
                        color: surge.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.typography.supporting.copyWith(
                        color: surge.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              SlIcon(
                SurgeIcons.chevronRight,
                color: surge.textSecondary.withValues(alpha: 0.75),
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileSortOption extends StatelessWidget {
  const _ProfileSortOption({
    super.key,
    required this.profile,
    required this.index,
    required this.selected,
  });

  final Profile profile;
  final int index;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);

    return Semantics(
      selected: selected,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 14, end: 4),
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 11),
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        profile.realLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            (selected
                                    ? context.typography.selectedRowTitle
                                    : context.typography.rowTitle)
                                .copyWith(color: surge.textPrimary),
                      ),
                    ),
                    if (selected)
                      SelectionCheck(color: surge.semantic.palette.check),
                  ],
                ),
              ),
            ),
            ReorderableDragStartListener(
              index: index,
              child: Container(
                width: 44,
                height: 44,
                color: Colors.transparent,
                child: SlIcon(
                  SurgeIcons.reorderGrip,
                  size: 20,
                  color: surge.textSecondary.withValues(alpha: .8),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
