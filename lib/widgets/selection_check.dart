import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';

class SelectionCheck extends StatelessWidget {
  const SelectionCheck({super.key, this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 6),
        child: SlIcon(
          SurgeIcons.confirm,
          size: 16,
          color: color ?? surge.textPrimary,
        ),
      ),
    );
  }
}
