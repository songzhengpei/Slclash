import 'package:fl_clash/views/config/scripts.dart';
import 'package:flutter/material.dart';

class ScriptContent extends StatelessWidget {
  const ScriptContent({
    super.key,
    required this.profileId,
    this.onScriptContentChanged,
    this.scriptError,
    this.onDismissError,
  });
  final int? profileId;
  final VoidCallback? onScriptContentChanged;
  final String? scriptError;
  final VoidCallback? onDismissError;

  @override
  Widget build(BuildContext context) => ScriptsView(
    profileId: profileId,
    onScriptContentChanged: onScriptContentChanged,
    scriptError: scriptError,
    onDismissError: onDismissError,
  );
}
