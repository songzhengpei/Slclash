import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/profiles/overwrite/overwrite.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ProfileOverwritePage extends ConsumerWidget {
  const ProfileOverwritePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider);
    if (profile != null) {
      return OverwriteView(key: ValueKey(profile.id), profileId: profile.id);
    }
    return CommonScaffold(
      title: settingsText(context, '订阅覆写', 'Profile overrides'),
      body: NullStatus(
        renewed: true,
        label: settingsText(context, '请先在配置页选择订阅', 'Select a profile in Profiles first'),
      ),
    );
  }
}
