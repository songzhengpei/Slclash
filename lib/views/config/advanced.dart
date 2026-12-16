import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/views/config/scripts.dart';
import 'package:fl_clash/views/access.dart';
import 'package:fl_clash/widgets/list.dart';
import 'package:fl_clash/widgets/scaffold.dart';
import 'package:flutter/material.dart';

import 'rules.dart';
import 'settings_groups.dart';

class AdvancedConfigView extends StatelessWidget {
  const AdvancedConfigView({super.key, this.renewal = useR43});

  final bool renewal;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    Widget entry(SettingsGlyph glyph, ListItem item) => renewal
        ? Builder(builder: (context) => settingsRow(context, glyph, item))
        : item;
    final List<Widget> items = [
      if (system.isAndroid)
        entry(
          SettingsGlyph.access,
          ListItem.open(
            title: Text(appLocalizations.accessControl),
            subtitle: Text(appLocalizations.accessControlDesc),
            leading: const SlIcon(SurgeIcons.list),
            delegate: const OpenDelegate(blur: false, widget: AccessView()),
          ),
        ),
      entry(
        SettingsGlyph.rules,
        ListItem.open(
          title: Text(appLocalizations.addedRules),
          subtitle: Text(appLocalizations.controlGlobalAddedRules),
          leading: const SlIcon(SurgeIcons.library),
          delegate: const OpenDelegate(widget: AddedRulesView(), blur: false),
        ),
      ),
      entry(
        SettingsGlyph.script,
        ListItem.open(
          title: Text(appLocalizations.script),
          subtitle: Text(appLocalizations.overrideScript),
          leading: const SlIcon(SurgeIcons.rocket),
          delegate: const OpenDelegate(widget: ScriptsView(), blur: false),
        ),
      ),
    ];
    return CommonScaffold(
      title: appLocalizations.advancedConfig,
      body: renewal ? SettingsGroups(groups: [items]) : generateListView(items),
    );
  }
}
