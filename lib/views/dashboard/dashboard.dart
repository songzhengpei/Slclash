import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules_editor.dart';
import 'package:fl_clash/views/dashboard/widgets/network_overview_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'widgets/surge_dashboard_hero.dart';

class DashboardView extends ConsumerWidget {
  const DashboardView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (NavigationTrace.enabled) {
      NavigationTrace.noteHotspotBuild('dashboard_view');
    }
    final title = context.appLocalizations.dashboard;
    return DashboardModuleEditor(
      title: title,
      heroBuilder: (layout) => SurgeDashboardHero(layout: layout),
      moduleBuilder: (layout, module, {required preview, required sample}) =>
          OverviewModuleBlock(
            layout: layout,
            module: module,
            preview: preview,
            sample: sample,
          ),
    );
  }
}
