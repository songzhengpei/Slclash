import 'package:fl_clash/common/context.dart';
import 'package:fl_clash/views/config/general.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';

import 'settings_groups.dart';

class ConfigView extends StatelessWidget {
  const ConfigView({super.key, this.renewal = useR43});

  final bool renewal;

  @override
  Widget build(BuildContext context) {
    return CommonScaffold(
      title: context.appLocalizations.basicConfig,
      body: renewal
          ? const SettingsGroups(
              groups: [
                [
                  PortItem(),
                  AllowLanItem(),
                  ExternalControllerItem(),
                  Ipv6Item(),
                ],
                [
                  TestUrlItem(),
                  UnifiedDelayItem(),
                  TcpConcurrentItem(),
                ],
                [
                  LogLevelItem(),
                  UaItem(),
                  FindProcessItem(),
                  GeodataLoaderItem(),
                ],
              ],
            )
          : generateListView([
              for (final item in generalItems)
                if (item is! Divider &&
                    item is! HostsItem &&
                    item is! AppendSystemDNSItem)
                  item,
            ]),
    );
  }
}
