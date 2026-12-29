import 'package:fl_clash/views/config/rules.dart';
import 'package:flutter/material.dart';

class StandardContent extends StatelessWidget {
  const StandardContent({super.key, required this.profileId});
  final int? profileId;

  @override
  Widget build(BuildContext context) => SliverMainAxisGroup(
    slivers: [
      if (profileId != null)
        AddedRulesView(profileId: profileId, shared: false),
      AddedRulesView(profileId: profileId, shared: true),
    ],
  );
}
