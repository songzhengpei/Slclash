import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/profiles/overwrite/overwrite.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ProfileOverwritePage extends ConsumerWidget {
  const ProfileOverwritePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(
      currentProfileProvider.select((profile) => profile?.id),
    );
    return OverwriteView(key: ValueKey(id), profileId: id);
  }
}
