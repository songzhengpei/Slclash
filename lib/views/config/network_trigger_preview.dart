import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class NetworkTriggerPreview extends ConsumerWidget {
  const NetworkTriggerPreview({super.key, this.iconLoader});

  final Future<ImageProvider?> Function(String)? iconLoader;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(
      vpnSettingProvider.select((vpn) => vpn.smartAutoStopApplications),
    );
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final muted = SurgeTheme.of(context).textSecondary;
    if (selected.isEmpty) {
      return Text(
        zh ? '未设置' : 'Not set',
        style: context.typography.supporting.copyWith(color: muted),
      );
    }

    final visible = selected.take(3).toList();
    final labels = {
      for (final package in ref.watch(packagesProvider))
        if (visible.contains(package.packageName) && package.label.isNotEmpty)
          package.packageName: package.label,
    };
    final more = selected.length > visible.length;
    return Semantics(
      label: [
        for (final name in visible) labels[name] ?? name,
        if (more) zh ? '还有其他应用' : 'and more apps',
      ].join(zh ? '、' : ', '),
      excludeSemantics: true,
      child: Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 5,
        runSpacing: 4,
        children: [
          for (final name in visible)
            _TriggerIcon(key: ValueKey(name), name: name, loader: iconLoader),
          if (more) SlIcon(SurgeIcons.more, size: 16, color: muted),
        ],
      ),
    );
  }
}

class _TriggerIcon extends StatefulWidget {
  const _TriggerIcon({
    required super.key,
    required this.name,
    required this.loader,
  });

  final String name;
  final Future<ImageProvider?> Function(String)? loader;

  @override
  State<_TriggerIcon> createState() => _TriggerIconState();
}

class _TriggerIconState extends State<_TriggerIcon> {
  // Each keyed preview keeps one lookup across settings and theme rebuilds.
  late final _icon = (widget.loader ?? app?.getPackageIcon)?.call(widget.name);

  @override
  Widget build(BuildContext context) {
    final fallback = SlIcon(
      SurgeIcons.apps,
      color: SurgeTheme.of(context).textSecondary,
      size: 20,
    );
    return SizedBox.square(
      dimension: 22,
      child: FutureBuilder<ImageProvider?>(
        future: _icon,
        builder: (context, snapshot) {
          final image = snapshot.data;
          if (image == null) return fallback;
          return ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: Image(
              image: image,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => fallback,
            ),
          );
        },
      ),
    );
  }
}
