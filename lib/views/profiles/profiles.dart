import 'package:fl_clash/widgets/selection_check.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/services/profile_order.dart';
import 'package:fl_clash/services/profile_source_mutation.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/scan.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/typography/type_scale.dart';
import 'package:fl_clash/views/proxies/card.dart' show CompactProxyName;
import 'package:fl_clash/views/proxies/common.dart';
import 'package:fl_clash/views/proxies/proxy_delay_pill.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/sheet_glass_controls.dart';
import 'package:fl_clash/widgets/surge/surge_glass.dart';
import 'package:fl_clash/widgets/surge/surge_management_toolbar.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'edit.dart';
import 'media_check.dart';
import 'overwrite/overwrite.dart';
import 'overwrite/renewal.dart' show overwriteCopy;
import 'preview.dart';
import 'profile_form.dart';

part 'profile_node_preview.dart';
part 'profile_management.dart';
part 'profile_summary.dart';
part 'profile_list.dart';
part 'profile_labels.dart';
part 'profile_reorder.dart';

typedef SyncSubscription =
    Future<ProfileSourceMutationOutcome> Function(Profile);

Future<bool> _syncSubscriptions(
  BuildContext context,
  List<Profile> profiles,
  SyncSubscription sync,
) async {
  final results = await Future.wait(
    profiles.where((profile) => profile.type == ProfileType.url).map((
      profile,
    ) async {
      try {
        return await sync(profile) == ProfileSourceMutationOutcome.committed;
      } catch (_) {
        // Do not put subscription URLs or download errors in the notice.
        return false;
      }
    }),
  );
  if (!context.mounted || results.isEmpty) return false;
  final failed = results.where((committed) => !committed).length;
  if (failed == 0) return true;
  final zh = Localizations.localeOf(context).languageCode == 'zh';
  context.showNotifier(
    zh
        ? '订阅同步失败 $failed/${results.length}'
        : 'Sync failed for $failed/${results.length}',
    tag: 'profiles-sync',
    compact: true,
  );
  return false;
}

class ProfilesToolbar extends StatefulWidget {
  const ProfilesToolbar({
    super.key,
    required this.profiles,
    required this.onSync,
    required this.onManage,
  });

  final List<Profile> profiles;
  final SyncSubscription onSync;
  final VoidCallback onManage;

  @override
  State<ProfilesToolbar> createState() => _ProfilesToolbarState();
}

class _ProfilesToolbarState extends State<ProfilesToolbar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rotation;
  bool _busy = false;
  Timer? _confirmation;

  @override
  void initState() {
    super.initState();
    _rotation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
  }

  @override
  void dispose() {
    _confirmation?.cancel();
    _rotation.dispose();
    super.dispose();
  }

  Future<void> _sync() async {
    if (_busy || _confirmation != null) return;
    setState(() => _busy = true);
    if (!MediaQuery.disableAnimationsOf(context)) _rotation.repeat();
    final success = await _syncSubscriptions(
      context,
      widget.profiles,
      widget.onSync,
    );
    if (!mounted) return;
    _rotation.stop();
    setState(() {
      _busy = false;
      if (success) {
        _confirmation = Timer(const Duration(milliseconds: 1050), () {
          setState(() => _confirmation = null);
          _rotation.reset();
        });
      } else {
        _rotation.reset();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final complete = _confirmation != null;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final label = switch ((_busy, complete)) {
      (true, _) => zh ? '同步中' : 'Syncing',
      (_, true) => zh ? '已同步全部订阅' : 'Subscriptions synced',
      _ => zh ? '同步全部订阅' : 'Sync all subscriptions',
    };
    return SurgeManagementToolbar(
      label: context.appLocalizations.profileManagement,
      onManage: widget.onManage,
      leading: widget.profiles.any((profile) => profile.type == ProfileType.url)
          ? (ink) => ManagementButton(
              enabled: !_busy && !complete,
              tooltip: label,
              onTap: _sync,
              icon: AnimatedSwitcher(
                duration: reduced ? Duration.zero : SurgeDurations.selection,
                child: complete
                    ? CustomPaint(
                        size: const Size.square(20),
                        painter: ManagementSync(
                          SurgeTheme.of(context).semantic.palette.check,
                          complete: true,
                        ),
                      )
                    : RotationTransition(
                        turns: reduced
                            ? const AlwaysStoppedAnimation(0.0)
                            : _rotation,
                        child: CustomPaint(
                          size: const Size.square(20),
                          painter: ManagementSync(ink),
                        ),
                      ),
              ),
            )
          : null,
    );
  }
}

class ProfilesView extends StatefulWidget {
  const ProfilesView({super.key});

  @override
  State<ProfilesView> createState() => _ProfilesViewState();
}

class _ProfilesViewState extends State<ProfilesView> {
  bool _isCurrentExpanded = false;

  Future<ProfileSourceMutationOutcome> _updateSubscription(Profile profile) {
    final container = globalState.container;
    if (container.read(isUpdatingProvider(profile.updatingKey))) {
      return Future.value(ProfileSourceMutationOutcome.superseded);
    }
    return container
        .read(profilesActionProvider.notifier)
        .updateProfile(profile, showLoading: true, publishInput: false);
  }

  void _showManagement(List<Profile> profiles) {
    showSheet(
      context: context,
      props: const SheetProps(isScrollControlled: true, materialPreview: true),
      builder: (_) => AdaptiveSheetScaffold(
        materialPreview: true,
        body: ProfilesManageSheet(
          profiles: profiles,
          currentProfileId: globalState.container.read(
            currentProfileIdProvider,
          ),
          onReordered: (list) => globalState.container
              .read(profilesProvider.notifier)
              .reorder(list),
        ),
        title: context.appLocalizations.profileManagement,
        appBarActions: const [],
      ),
    );
  }

  Widget _buildEmpty(List<Profile> profiles) {
    final strings = context.appLocalizations;

    return NullStatus(
      emptyIcon: SurgeIcons.profiles,
      label: strings.noProfiles,
      action: EmptyStatusAction(
        icon: SurgeIcons.add,
        label: strings.addProfileTitle,
        onPressed: () => _showManagement(profiles),
      ),
    );
  }

  AppBar _buildAppBar(List<Profile> profiles) {
    return AppBar(
      automaticallyImplyLeading: false,
      centerTitle: false,
      title: Text(
        context.appLocalizations.profiles,
        style: context.typography.rootAppBarTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        softWrap: false,
      ),
      actions: [
        ProfilesToolbar(
          profiles: profiles,
          onManage: () => _showManagement(profiles),
          onSync: _updateSubscription,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (_, ref, _) {
        final surge = SurgeTheme.of(context);
        final isLoading = ref.watch(loadingProvider(LoadingTag.profiles));
        final state = ref.watch(profilesStateProvider);
        final currentProfile = state.profiles.getProfile(
          state.currentProfileId,
        );
        return CommonScaffold(
          backgroundColor: surge.background,
          isLoading: isLoading,
          title: context.appLocalizations.profiles,
          appBar: _buildAppBar(state.profiles),
          appBarActions: const [],
          titleVariant: SlAppBarTitleVariant.root,
          body: state.profiles.isEmpty
              ? _buildEmpty(state.profiles)
              : Align(
                  alignment: Alignment.topCenter,
                  child: SingleChildScrollView(
                    key: profilesStoreKey,
                    padding: EdgeInsets.only(
                      left: 16,
                      right: 16,
                      top: 16,
                      bottom: SurgeBottomNavLayout.mainPageBottomPadding(
                        context,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (currentProfile != null)
                          _CurrentProfileSummary(
                            profile: currentProfile,
                            profiles: state.profiles,
                            expanded: _isCurrentExpanded,
                            onExpandChanged: () {
                              setState(() {
                                _isCurrentExpanded = !_isCurrentExpanded;
                              });
                            },
                          ),
                        const SizedBox(height: 14),
                        SurgeSection(
                          title: context.appLocalizations.subscriptions,
                          margin: const EdgeInsets.only(bottom: 14),
                          children: [
                            _ProfileListContainer(
                              profiles: state.profiles,
                              currentProfileId: state.currentProfileId,
                              onSelect: (profileId) {
                                if (profileId == null ||
                                    profileId == state.currentProfileId) {
                                  return;
                                }
                                ref.read(providersProvider.notifier).clear();
                                ref.read(groupsProvider.notifier).value =
                                    const [];
                                ref
                                    .read(groupsOwnerProfileIdProvider.notifier)
                                    .set(null);
                                ref
                                    .read(proxiesActionProvider.notifier)
                                    .beginRuntimeProfileTransition(profileId);
                                ref
                                        .read(currentProfileIdProvider.notifier)
                                        .value =
                                    profileId;
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
        );
      },
    );
  }
}

class _ProfileRoundIcon extends StatelessWidget {
  const _ProfileRoundIcon(this.icon, {this.iconSize = 16, this.ink});

  final IconData icon;
  final double iconSize;
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return SizedBox.square(
      dimension: 44,
      child: Center(
        child: Container(
          width: 28,
          height: 28,
          decoration: managementSurfaceDecoration(context),
          child: SlIcon(
            icon,
            size: iconSize,
            color: ink ?? surge.textPrimary.withValues(alpha: .72),
          ),
        ),
      ),
    );
  }
}

class _ProfileEntryIcon extends StatelessWidget {
  const _ProfileEntryIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SlIcon(
      icon,
      size: 18,
      color: SurgeTheme.of(context).semantic.palette.url,
      duotone: false,
    );
  }
}

class _MediaCheckCompactRow extends StatelessWidget {
  const _MediaCheckCompactRow({required this.profile, required this.profiles});

  final Profile profile;
  final List<Profile> profiles;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final profileCount = profiles.length;
    return SurgePressable(
      behavior: HitTestBehavior.opaque,
      scaleFeedback: false,
      overlayInsets: EdgeInsets.symmetric(vertical: surge.spacing.hairline),
      overlayBaseColor: surge.card,
      onTap: () {
        BaseNavigator.push(
          context,
          ProfileMediaCheckView(profiles: profiles, initialProfile: profile),
        );
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            const _ProfileEntryIcon(SurgeIcons.mediaCheck),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.appLocalizations.mediaCheck,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.typography.itemLabel.copyWith(
                      color: surge.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    profileCount > 1
                        ? context.appLocalizations.mediaCheckByProfileDesc
                        : context.appLocalizations.mediaCheckDesc,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.typography.compactDescription.copyWith(
                      color: surge.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _ProfileRoundIcon(
              SurgeIcons.chevronRight,
              ink: surge.semantic.palette.url,
            ),
          ],
        ),
      ),
    );
  }
}
