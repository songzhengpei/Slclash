part of 'access.dart';

class ApplicationsEmpty extends StatelessWidget {
  const ApplicationsEmpty({super.key, required this.filtered});

  final bool filtered;

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    return NullStatus(
      compact: true,
      emptyIcon: filtered ? SurgeIcons.search : SurgeIcons.apps,
      label: filtered
          ? (zh ? '没有匹配的应用' : 'No matching apps')
          : (zh ? '暂无应用' : 'No apps available'),
    );
  }
}

/// The same grouped app list surface is used by access control and smart pause.
class PackageSelectionList extends StatelessWidget {
  final bool filtered;
  const PackageSelectionList({
    this.filtered = false,
    super.key,
    required this.controller,
    required this.packages,
    required this.selected,
    required this.onChanged,
  });

  final ScrollController controller;
  final List<Package> packages;
  final List<String> selected;
  final void Function(String packageName, bool? checked) onChanged;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    if (packages.isEmpty) {
      return ApplicationsEmpty(filtered: filtered);
    }
    return CommonScrollBar(
      controller: controller,
      child: ListView.separated(
        controller: controller,
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          32 + MediaQuery.paddingOf(context).bottom,
        ),
        itemCount: packages.length,
        separatorBuilder: (_, _) => ColoredBox(
          color: surge.card,
          child: Divider(height: 0, color: surge.separator),
        ),
        itemBuilder: (_, index) {
          final package = packages[index];
          return ClipRRect(
            borderRadius: BorderRadius.vertical(
              top: index == 0 ? Radius.circular(surge.radii.list) : Radius.zero,
              bottom: index == packages.length - 1
                  ? Radius.circular(surge.radii.list)
                  : Radius.zero,
            ),
            child: ColoredBox(
              color: surge.card,
              child: PackageListItem(
                key: Key(package.packageName),
                package: package,
                value: selected.contains(package.packageName),
                onChanged: (checked) => onChanged(package.packageName, checked),
              ),
            ),
          );
        },
      ),
    );
  }
}

class PackageListItem extends StatelessWidget {
  final Package package;
  final bool value;
  final void Function(bool?) onChanged;

  const PackageListItem({
    super.key,
    required this.package,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return ListItem.checkbox(
      leading: SizedBox(
        width: 48,
        height: 48,
        child: FutureBuilder<ImageProvider?>(
          future: app?.getPackageIcon(package.packageName),
          builder: (_, snapshot) {
            if (!snapshot.hasData && snapshot.data == null) {
              return Container();
            } else {
              return Image(
                image: snapshot.data!,
                gaplessPlayback: true,
                width: 48,
                height: 48,
              );
            }
          },
        ),
      ),
      title: Text(package.label, maxLines: 1),
      subtitle: Text(package.packageName, maxLines: 1),
      delegate: CheckboxDelegate(value: value, onChanged: onChanged),
    );
  }
}
