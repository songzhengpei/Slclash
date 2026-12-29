part of 'profiles.dart';

class _ProfileListContainer extends StatelessWidget {
  const _ProfileListContainer({
    required this.profiles,
    required this.currentProfileId,
    required this.onSelect,
  });

  final List<Profile> profiles;
  final int? currentProfileId;
  final void Function(int? profileId) onSelect;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(surge.radii.list),
      child: Column(
        children: [
          for (var i = 0; i < profiles.length; i++)
            _ProfileListItem(
              profile: profiles[i],
              isSelected: profiles[i].id == currentProfileId,
              showDivider: i != profiles.length - 1,
              isFirst: i == 0,
              isLast: i == profiles.length - 1,
              onTap: () => onSelect(profiles[i].id),
            ),
        ],
      ),
    );
  }
}

class _ProfileListItem extends StatelessWidget {
  const _ProfileListItem({
    required this.profile,
    required this.isSelected,
    required this.showDivider,
    required this.isFirst,
    required this.isLast,
    required this.onTap,
  });

  final Profile profile;
  final bool isSelected;
  final bool showDivider;
  final bool isFirst;
  final bool isLast;
  final VoidCallback onTap;

  Future<void> _handleDeleteProfile(BuildContext context) async {
    final appLocalizations = context.appLocalizations;
    final res = await globalState.showMessage(
      danger: true,
      confirmText: appLocalizations.delete,
      title: appLocalizations.tip,
      message: TextSpan(
        text: appLocalizations.deleteTip(appLocalizations.profile),
      ),
    );
    if (res != true) return;
    await globalState.container
        .read(profilesActionProvider.notifier)
        .deleteProfile(profile.id);
  }

  Future<void> _handlePreview(BuildContext context) async {
    BaseNavigator.push<String>(context, PreviewProfileView(profile: profile));
  }

  void _handleOverwrite(BuildContext context) {
    BaseNavigator.push(context, OverwriteView(profileId: profile.id));
  }

  Future<void> _updateProfile() async {
    if (profile.type == ProfileType.file) return;
    await globalState.loadingRun(() async {
      await globalState.container
          .read(profilesActionProvider.notifier)
          .updateProfile(profile, showLoading: true, publishInput: false);
    }, tag: LoadingTag.profiles);
  }

  void _handleShowEditExtendPage(BuildContext context) {
    showSheet(
      context: context,
      props: const SheetProps(isScrollControlled: true, materialPreview: true),
      builder: (_) {
        return EditProfileView(profile: profile, context: context);
      },
    );
  }

  Future<void> _handleCopyLink(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: profile.url));
    if (context.mounted) {
      context.showNotifier(context.appLocalizations.copySuccess);
    }
  }

  Future<void> _handleExportFile(BuildContext context) async {
    final appLocalizations = context.appLocalizations;
    final res = await globalState.safeRun<bool>(() async {
      final mFile = await profile.file;
      final bytes = await mFile.readAsBytes();
      final value = await picker.saveFile(
        buildExportProfileFileName(profile),
        bytes,
      );
      if (value == null) return false;
      return true;
    }, title: appLocalizations.tip);
    if (res == true && context.mounted) {
      context.showNotifier(appLocalizations.exportSuccess);
    }
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final hasTraffic =
        profile.subscriptionInfo != null && profile.subscriptionInfo!.total > 0;
    final trailingAction = SizedBox.square(
      dimension: 44,
      child: Consumer(
        builder: (_, ref, _) {
          final isUpdating = ref.watch(isUpdatingProvider(profile.updatingKey));
          return FadeThroughBox(
            child: isUpdating
                ? Center(
                    key: const ValueKey('loading'),
                    child: SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: surge.textSecondary,
                      ),
                    ),
                  )
                : _ProfileActionButton(
                    onEdit: () {
                      _handleShowEditExtendPage(context);
                    },
                    onPreview: () {
                      _handlePreview(context);
                    },
                    onOverwrite: () {
                      _handleOverwrite(context);
                    },
                    onSync: profile.type == ProfileType.url
                        ? _updateProfile
                        : null,
                    onCopyLink: profile.type == ProfileType.url
                        ? () {
                            _handleCopyLink(context);
                          }
                        : null,
                    onExport: () {
                      _handleExportFile(context);
                    },
                    onDelete: () {
                      _handleDeleteProfile(context);
                    },
                  ),
          );
        },
      ),
    );
    return SurgeSelectableRow(
      selected: isSelected,
      onTap: onTap,
      presentation: SurgeSelectionPresentation.subtle,
      position: isFirst
          ? isLast
                ? SurgeSelectableRowPosition.single
                : SurgeSelectableRowPosition.first
          : isLast
          ? SurgeSelectableRowPosition.last
          : SurgeSelectableRowPosition.middle,
      radius: surge.radii.list,
      showDivider: showDivider,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: hasTraffic ? 92 : 74,
          maxHeight: double.infinity,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: hasTraffic
                    ? Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _ProfileTextBlock(
                            profile: profile,
                            showTypePill: true,
                            selected: isSelected,
                            info: [_ProfileListSummary(profile: profile)],
                          ),
                          const SizedBox(height: 7),
                          SizedBox(
                            width: double.infinity,
                            child: _ProfileCombinedSummary(profile: profile),
                          ),
                        ],
                      )
                    : _ProfileTextBlock(
                        profile: profile,
                        showTypePill: true,
                        selected: isSelected,
                        info: [_ProfileListSummary(profile: profile)],
                      ),
              ),
              const SizedBox(width: 10),
              trailingAction,
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileActionButton extends StatelessWidget {
  const _ProfileActionButton({
    required this.onEdit,
    required this.onPreview,
    required this.onOverwrite,
    required this.onExport,
    required this.onDelete,
    this.onSync,
    this.onCopyLink,
  });

  final VoidCallback onEdit;
  final VoidCallback onPreview;
  final VoidCallback onOverwrite;
  final VoidCallback? onSync;
  final VoidCallback? onCopyLink;
  final VoidCallback onExport;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return CommonPopupBox(
      key: const ValueKey('menu'),
      popup: _ProfileActionMenu(
        children: [
          _ProfileActionMenuItem(
            icon: SurgeIcons.editFilled,
            label: appLocalizations.edit,
            onTap: onEdit,
          ),
          _ProfileActionMenuItem(
            icon: SurgeIcons.visibilityFilled,
            label: appLocalizations.preview,
            onTap: onPreview,
          ),
          _ProfileActionMenuItem(
            icon: SurgeIcons.tune,
            label: overwriteCopy(context, '订阅覆写', 'Profile overrides'),
            onTap: onOverwrite,
          ),
          if (onSync != null)
            _ProfileActionMenuItem(
              icon: SurgeIcons.sync,
              label: appLocalizations.sync,
              onTap: onSync!,
            ),
          if (onCopyLink != null)
            _ProfileActionMenuItem(
              icon: SurgeIcons.link,
              label: appLocalizations.copyLink,
              onTap: onCopyLink!,
            ),
          _ProfileActionMenuItem(
            icon: SurgeIcons.share,
            label: appLocalizations.exportFile,
            onTap: onExport,
          ),
          Divider(
            height: 7,
            thickness: .5,
            indent: 14,
            endIndent: 14,
            color: SurgeTheme.of(context).textPrimary.withValues(alpha: .13),
          ),
          _ProfileActionMenuItem(
            icon: SurgeIcons.delete,
            label: appLocalizations.delete,
            danger: true,
            onTap: onDelete,
          ),
        ],
      ),
      targetBuilder: (open) {
        return SurgePressable(
          semanticLabel: appLocalizations.more,
          onTap: open,
          borderRadius: BorderRadius.circular(22),
          compact: true,
          scaleFeedback: false,
          child: const _ProfileRoundIcon(SurgeIcons.more, iconSize: 18),
        );
      },
    );
  }
}

class _ProfileActionMenu extends StatelessWidget {
  const _ProfileActionMenu({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(16);
    final menu = Material(
      color: surge.card.withValues(alpha: dark ? .72 : .67),
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: IntrinsicWidth(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 188),
            child: Column(mainAxisSize: MainAxisSize.min, children: children),
          ),
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        // CommonPopupRoute reserves 16 dp at the bottom and right.
        // Extend its measured footprint to clear the navigation bar.
        return Padding(
          padding: const EdgeInsets.only(bottom: 60),
          child: Container(
            constraints: BoxConstraints(
              maxWidth: math.max(0, bounds.maxWidth - 16),
              maxHeight: math.max(0, bounds.maxHeight - 76),
            ),
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? .2 : .09),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(
                color: surge.textPrimary.withValues(alpha: dark ? .16 : .12),
                width: .5,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: BackdropFilter(filter: SurgeGlass.filter, child: menu),
          ),
        );
      },
    );
  }
}

class _ProfileActionMenuItem extends StatelessWidget {
  const _ProfileActionMenuItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final color = danger
        ? surge.red.withValues(alpha: 0.88)
        : surge.textPrimary.withValues(alpha: 0.72);
    return InkWell(
      onTap: () {
        Navigator.of(context).pop();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: danger
                    ? surge.red.withValues(alpha: 0.075)
                    : surge.textSecondary.withValues(alpha: 0.055),
                shape: BoxShape.circle,
                borderRadius: null,
              ),
              child: SlIcon(icon, size: 15.5, color: color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.typography.controlLabel.copyWith(
                  color: danger ? color : surge.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

@visibleForTesting
String buildExportProfileFileName(Profile profile) {
  final raw = profile.realLabel
      .replaceAll(RegExp(r'[\/\\:*?"<>|\x00-\x1f\x7f]'), '_')
      .trim()
      .replaceAll(RegExp(r'^\.+|\.+$'), '');
  final base = raw.isEmpty ? 'profile_${profile.id}' : raw;
  final lower = base.toLowerCase();
  if (lower.endsWith('.yaml') || lower.endsWith('.yml')) {
    return base;
  }
  return '$base.yaml';
}
