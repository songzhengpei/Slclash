import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:fl_clash/services/profile_source_mutation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config.dart';
import 'state.dart';

/// Read the committed lifetime marker without materializing a profile or
/// creating an owner just to display an override count.
Future<String?> readOverrideScope(int id) async {
  final home = await appPath.homeDirPath;
  return profileSourceMutationOwner.readCommitted(id, () async {
    await requireSettledProfileSource(home, id);
    final owner = await readProfileOwner(home, id);
    return owner == null ? null : profileScopeKey(id, owner);
  });
}

final overrideScopeProvider = FutureProvider.autoDispose<String?>((ref) {
  final profile = ref.watch(currentProfileProvider);
  if (profile == null) return null;
  // A first edit on another route may have created the owner.
  ref.watch(configOverridesProvider.select((data) => data.profiles.length));
  return readOverrideScope(profile.id);
});
