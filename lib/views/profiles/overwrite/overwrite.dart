import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/database/database.dart' show database;
import 'package:fl_clash/models/models.dart' show ProxyGroup;
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:fl_clash/views/profiles/preview.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'renewal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'custom/custom.dart';
import 'script.dart';
import 'standard.dart';

// The editing notifiers expose optimistic values. React only to committed
// rows, otherwise a failed write and its rollback can both reload the VPN.
final _savedGroups = StreamProvider.autoDispose.family<List<ProxyGroup>, int>(
  (_, id) => database.proxyGroupsDao.query(id).watch(),
);
final _savedRuleIds = StreamProvider.autoDispose.family<List<int>, int>(
  (_, id) => database.rulesDao
      .queryProfileCustomRules(id)
      .watch()
      .map((rules) => rules.map((rule) => rule.id).toList()),
);

class OverwriteView extends ConsumerStatefulWidget {
  final int? profileId;

  const OverwriteView({
    super.key,
    required this.profileId,
    this.renewal = useR47,
  });
  final bool renewal;

  @override
  ConsumerState<OverwriteView> createState() => _OverwriteViewState();
}

class _OverwriteViewState extends ConsumerState<OverwriteView> {
  // Subscribe only while editing the active profile. The first stream
  // emission initializes the view and is never itself an edit.
  void _observeWrites() {
    final id = widget.profileId;
    if (id == null || ref.watch(currentProfileIdProvider) != id) return;
    void changed() {
      if (ref.read(currentProfileIdProvider) == id) {
        ref.read(settingsApplyProvider.notifier).savedEdit(id, () async {});
      }
    }

    ref.listen(profilesStreamProvider, (before, after) {
      final previous = before?.asData?.value
          .where((p) => p.id == id)
          .firstOrNull;
      final next = after.asData?.value.where((p) => p.id == id).firstOrNull;
      if (previous == null || next == null || previous.url != next.url) return;
      if (previous.overwriteType != next.overwriteType ||
          (next.overwriteType == OverwriteType.script &&
              previous.scriptId != next.scriptId)) {
        changed();
      }
    });
    final mode = ref.watch(overwriteTypeProvider(id));
    if (mode == OverwriteType.standard) {
      // The committed, merged stream excludes disabled shared rules.
      ref.listen(addedRulesStreamProvider(id), (previous, next) {
        if (previous?.asData != null &&
            next.asData != null &&
            !listEquals(previous!.requireValue, next.requireValue)) {
          changed();
        }
      });
    } else if (mode == OverwriteType.custom) {
      ref.listen(_savedGroups(id), (previous, next) {
        if (previous?.asData != null &&
            next.asData != null &&
            !listEquals(previous!.requireValue, next.requireValue)) {
          changed();
        }
      });
      ref.listen(_savedRuleIds(id), (previous, next) {
        final old = previous?.asData?.value;
        final rules = next.asData?.value;
        // Insert/update already report savedEdit with a rollback in the DAO
        // notifier. Only removal and reordering need a notification here.
        if (old != null &&
            rules != null &&
            rules.length <= old.length &&
            !listEquals(old, rules)) {
          changed();
        }
      });
    }
  }

  OverwriteType? _browsing;

  @override
  Widget build(BuildContext context) {
    _observeWrites();
    final id = widget.profileId;
    final labels = context.appLocalizations;
    final profile = id == null ? null : ref.watch(profileProvider(id));
    final active = profile?.overwriteType;
    final mode = _browsing ?? active ?? OverwriteType.standard;
    if (id != null) ref.listen(clashConfigProvider(id), (_, _) {});
    final modes = [
      labels.standard,
      labels.script,
      if (id != null) labels.overwriteTypeCustom,
    ];
    final page = CommonScaffold(
      backgroundColor: SurgeTheme.of(context).background,
      title: settingsText(context, '订阅覆写', 'Profile overrides'),
      appBarActions: [
        if (profile != null)
          SlAppBarIconAction(
            icon: SurgeIcons.visibility,
            tooltip: labels.preview,
            onPressed: () => BaseNavigator.push<String>(
              context,
              PreviewProfileView(profile: profile),
            ),
          ),
      ],
      body: CustomScrollView(
        slivers: [
          OverwriteTabs(
            value: mode,
            labels: modes,
            active: active,
            onChanged: (type) => setState(() => _browsing = type),
            onApply: profile == null
                ? null
                : () {
                    ref
                        .read(profilesProvider.notifier)
                        .updateProfile(
                          profile.id,
                          (state) => state.url == profile.url
                              ? state.copyWith(overwriteType: mode)
                              : state,
                        );
                  },
          ),
          switch (mode) {
            OverwriteType.standard => StandardContent(profileId: id),
            OverwriteType.script => ScriptContent(profileId: id),
            OverwriteType.custom => CustomContent(renewal: widget.renewal),
          },
          SliverToBoxAdapter(
            child: SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom),
          ),
        ],
      ),
    );
    return id == null ? page : ProfileIdProvider(profileId: id, child: page);
  }
}
