import 'package:fl_clash/views/config/scripts.dart';
import 'package:flutter/material.dart';

class ScriptContent extends StatelessWidget {
  const ScriptContent({super.key, required this.profileId});
  final int? profileId;

  @override
  Widget build(BuildContext context) => ScriptsView(profileId: profileId);
}
