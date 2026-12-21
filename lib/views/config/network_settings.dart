part of 'network.dart';

class _NetworkSettings extends ConsumerWidget {
  const _NetworkSettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(
      vpnSettingProvider.select((vpn) => vpn.smartAutoStop),
    );
    final customRoute = ref.watch(
      networkSettingProvider.select(
        (network) => network.routeMode != RouteMode.bypassPrivate,
      ),
    );
    final surge = SurgeTheme.of(context);
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    Widget section(String name) => Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 6),
      child: Text(
        name,
        style: context.typography.sectionTitle.copyWith(
          color: surge.textSecondary,
        ),
      ),
    );
    Widget group(List<Widget> rows) => SurgeListSurface(
      child: Column(
        children: [
          for (final (i, row) in rows.indexed) ...[
            if (i > 0)
              Divider(
                height: 0,
                indent: 48,
                thickness: surge.spacing.hairline,
                color: surge.separator,
              ),
            row,
          ],
        ],
      ),
    );
    return ColoredBox(
      color: surge.background,
      child: _NetworkStyle(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            32 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            // Keep the expandable receipt and its settings together while
            // scrolling. Disposing only the first row would collapse it.
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const NetworkVpnCheck(),
                section(zh ? 'VPN 与应用' : 'VPN & apps'),
                group(const [
                  VPNItem(),
                  VpnSystemProxyItem(),
                  BypassDomainItem(),
                  AllowBypassItem(),
                ]),
                const SizedBox(height: 14),
                section(zh ? '自动暂停' : 'Automatic pause'),
                group([
                  const SmartAutoStopItem(),
                  if (enabled) ...[
                    const SmartAutoStopNetworksItem(),
                    Builder(
                      builder: (context) => _networkRow(
                        context,
                        _NetworkGlyph.apps,
                        ListItem.open(
                          title: Text(
                            zh ? '打开这些应用时暂停' : 'Pause for selected apps',
                          ),
                          delegate: const OpenDelegate(
                            blur: false,
                            widget: SmartPauseApplicationsPage(),
                          ),
                        ),
                      ),
                    ),
                  ],
                ]),
                const SizedBox(height: 14),
                section(zh ? '高级网络设置' : 'Advanced networking'),
                group([
                  const Ipv6Item(),
                  const TunStackItem(),
                  const RouteModeItem(),
                  if (customRoute) const RouteAddressItem(),
                ]),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// Keep standalone settings items and the legacy list on their existing layout.
class _NetworkStyle extends InheritedWidget {
  const _NetworkStyle({required super.child});
  @override
  bool updateShouldNotify(_NetworkStyle oldWidget) => false;
}

Widget _networkRow<T>(
  BuildContext context,
  _NetworkGlyph glyph,
  ListItem<T> item, {
  List<String> values = const [],
}) {
  if (context.dependOnInheritedWidgetOfExactType<_NetworkStyle>() == null) {
    return item;
  }
  final surge = SurgeTheme.of(context);
  final zh = Localizations.localeOf(context).languageCode == 'zh';
  final leading = CustomPaint(
    size: const Size.square(20),
    painter: _NetworkIconPainter(
      glyph,
      surge.textPrimary.withValues(alpha: .85),
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xff5ed9bd)
          : const Color(0xff198d79),
    ),
  );
  const padding = EdgeInsets.only(left: 16, right: 12);
  final delegate = item.delegate;
  if (delegate is SwitchDelegate) {
    final note = switch (glyph) {
      _NetworkGlyph.pause => item.subtitle,
      _NetworkGlyph.ipv6 => Text(
        zh
            ? '让 VPN 处理 IPv6 流量。代理的 IPv6 需单独设置。'
            : 'Handle IPv6 traffic in the VPN. Proxy IPv6 is configured separately.',
      ),
      _NetworkGlyph.vpn => Text(
        zh ? '通过 VPN 接管设备流量' : 'Route device traffic through VPN',
      ),
      _ => null,
    };
    return MergeSemantics(
      child: Semantics(
        toggled: delegate.value,
        child: ListItem(
          leading: leading,
          title: item.title,
          subtitle: note,
          padding: padding,
          minTileHeight: note == null ? 51 : 60,
          minVerticalPadding: 9,
          onTap: () => delegate.onChanged?.call(!delegate.value),
          trailing: ExcludeSemantics(
            child: IgnorePointer(
              child: SurgeSwitch(
                glass: true,
                value: delegate.value,
                onChanged: delegate.onChanged,
              ),
            ),
          ),
        ),
      ),
    );
  }
  Widget titleWithValue(Widget value) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final detail = DefaultTextStyle.merge(
          style: context.typography.supporting.copyWith(
            color: surge.textSecondary,
          ),
          child: value,
        );
        if (constraints.maxWidth <
            MediaQuery.textScalerOf(context).scale(15) * 14) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [item.title, const SizedBox(height: 3), detail],
          );
        }
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            if (zh) item.title else Flexible(child: item.title),
            const SizedBox(width: 8),
            Flexible(child: detail),
          ],
        );
      },
    );
  }

  if (delegate is OpenDelegate) {
    final domains = glyph == _NetworkGlyph.domains;
    Widget preview() => Text(
      values.isEmpty ? (zh ? '未设置' : 'Not set') : values.join(' · '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    return ListItem<T>.open(
      leading: leading,
      title: domains
          ? item.title
          : titleWithValue(
              glyph == _NetworkGlyph.apps
                  ? const NetworkTriggerPreview()
                  : preview(),
            ),
      trailing: const SlIcon(SurgeIcons.chevronRight, size: 18),
      padding: padding,
      minTileHeight: 51,
      minVerticalPadding: 9,
      delegate: delegate,
    );
  }
  if (delegate is OptionsDelegate<T>) {
    return ListItem<T>.options(
      leading: leading,
      title: titleWithValue(item.subtitle!),
      trailing: const SlIcon(SurgeIcons.expand, size: 18),
      padding: padding,
      minTileHeight: 51,
      minVerticalPadding: 9,
      delegate: delegate,
    );
  }
  return item;
}

enum _NetworkGlyph {
  vpn,
  systemProxy,
  domains,
  bypass,
  pause,
  trusted,
  apps,
  ipv6,
  stack,
  route,
  address,
}

class _NetworkIconPainter extends CustomPainter {
  const _NetworkIconPainter(this.glyph, this.color, this.accent);
  final _NetworkGlyph glyph;
  final Color color;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    void line(double x, double y, double u, double v) =>
        canvas.drawLine(Offset(x, y), Offset(u, v), pen);
    void circle(double x, double y, double r) =>
        canvas.drawCircle(Offset(x, y), r, pen);
    void box(double x, double y, double w, double h, double r) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, w, h),
            Radius.circular(r),
          ),
          pen,
        );
    switch (glyph) {
      case _NetworkGlyph.vpn:
        canvas.drawPath(
          Path()
            ..moveTo(10, 1.5)
            ..lineTo(17, 4.5)
            ..lineTo(17, 9)
            ..quadraticBezierTo(17, 15, 10, 18.5)
            ..quadraticBezierTo(3, 15, 3, 9)
            ..lineTo(3, 4.5)
            ..close(),
          pen,
        );
        circle(10, 9, 1.7);
        line(10, 11, 10, 13);
      case _NetworkGlyph.systemProxy:
        canvas.drawPath(
          Path()
            ..moveTo(2, 6)
            ..lineTo(17, 6)
            ..lineTo(13, 2)
            ..moveTo(18, 14)
            ..lineTo(3, 14)
            ..lineTo(7, 18),
          pen,
        );
      case _NetworkGlyph.domains:
        circle(9, 9, 7.2);
        canvas.drawOval(const Rect.fromLTWH(6, 1.8, 6, 14.4), pen);
        line(2, 9, 16, 9);
        line(14, 17.5, 19, 17.5);
      case _NetworkGlyph.bypass:
        canvas.drawPath(
          Path()
            ..moveTo(3, 17)
            ..lineTo(3, 14)
            ..cubicTo(3, 6, 17, 13, 17, 5)
            ..lineTo(17, 2)
            ..moveTo(13, 5)
            ..lineTo(17, 2)
            ..lineTo(19, 6),
          pen,
        );
        line(3, 3, 3, 6);
        line(17, 14, 17, 17);
      case _NetworkGlyph.pause:
        circle(10, 10, 8);
        pen
          ..color = accent
          ..strokeWidth = 2.2;
        line(7.7, 7, 7.7, 13);
        line(12.3, 7, 12.3, 13);
      case _NetworkGlyph.trusted:
        canvas.drawPath(
          Path()
            ..moveTo(1.5, 6.5)
            ..quadraticBezierTo(10, -.5, 18.5, 6.5)
            ..moveTo(4, 10)
            ..quadraticBezierTo(10, 5, 16, 10)
            ..moveTo(7, 13.5)
            ..quadraticBezierTo(10, 11, 13, 13.5),
          pen,
        );
        circle(10, 16.5, .65);
      case _NetworkGlyph.apps:
        for (final x in [2.5, 11.5]) {
          for (final y in [2.5, 11.5]) {
            box(x, y, 6, 6, 1.5);
          }
        }
      case _NetworkGlyph.ipv6:
        canvas.drawPath(
          Path()
            ..moveTo(10, 1.5)
            ..lineTo(17.5, 5.7)
            ..lineTo(17.5, 14.3)
            ..lineTo(10, 18.5)
            ..lineTo(2.5, 14.3)
            ..lineTo(2.5, 5.7)
            ..close()
            ..moveTo(11, 6)
            ..quadraticBezierTo(7.5, 8, 7.5, 11.5),
          pen,
        );
        circle(10, 11.5, 2.5);
      case _NetworkGlyph.stack:
        canvas.drawPath(
          Path()
            ..moveTo(10, 2)
            ..lineTo(18, 6)
            ..lineTo(10, 10)
            ..lineTo(2, 6)
            ..close()
            ..moveTo(2, 10)
            ..lineTo(10, 14)
            ..lineTo(18, 10)
            ..moveTo(2, 14)
            ..lineTo(10, 18)
            ..lineTo(18, 14),
          pen,
        );
      case _NetworkGlyph.route:
        circle(4, 15.5, 2);
        circle(16, 4.5, 2);
        canvas.drawPath(
          Path()
            ..moveTo(6, 15.5)
            ..lineTo(14, 15.5)
            ..cubicTo(18, 15.5, 18, 10, 14, 10)
            ..lineTo(6, 10)
            ..cubicTo(2, 10, 2, 4.5, 6, 4.5)
            ..lineTo(14, 4.5),
          pen,
        );
      case _NetworkGlyph.address:
        canvas.drawPath(
          Path()
            ..moveTo(10, 18)
            ..cubicTo(7, 15, 3.5, 11, 3.5, 8)
            ..cubicTo(3.5, -.3, 16.5, -.3, 16.5, 8)
            ..cubicTo(16.5, 11, 13, 15, 10, 18)
            ..close(),
          pen,
        );
        circle(10, 8, 2.4);
    }
  }

  @override
  bool shouldRepaint(_NetworkIconPainter oldDelegate) =>
      oldDelegate.glyph != glyph ||
      oldDelegate.color != color ||
      oldDelegate.accent != accent;
}
