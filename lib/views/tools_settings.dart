part of 'tools.dart';

List<Widget> _settings(WidgetRef ref, bool developer) {
  final context = ref.context;
  final state = ref.watch(moreToolsSelectorStateProvider);
  final mode = ref.watch(
    themeSettingProvider.select((value) => value.themeMode),
  );
  final labels = context.appLocalizations;
  String copy(String zh, String en) => settingsText(context, zh, en);
  return [
    if (state.navigationItems.isNotEmpty) ...[
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 7),
        child: Text(
          copy('运行工具', 'Runtime tools'),
          style: context.typography.sectionTitle.copyWith(
            color: SurgeTheme.of(context).textSecondary,
          ),
        ),
      ),
      ToolsShortcuts(items: state.navigationItems),
    ],
    _SettingsGroup(
      title: copy('网络与内核', 'Network & core'),
      top: state.navigationItems.isEmpty ? 0 : 16,
      entries: [
        _ToolsEntry(
          _Glyph.runtime,
          copy('来源与覆写', 'Values & edits'),
          const _RuntimeItem(),
        ),
        _ToolsEntry(
          _Glyph.network,
          copy('VPN 与智能暂停', 'VPN & smart pause'),
          const _NetworkItem(),
        ),
        _ToolsEntry(
          _Glyph.dns,
          copy('覆写与解析', 'Override & resolution'),
          const _DnsItem(),
        ),
        _ToolsEntry(
          _Glyph.config,
          copy('端口与日志', 'Ports & logs'),
          const _ConfigItem(),
        ),
        _ToolsEntry(
          _Glyph.advanced,
          copy('规则与脚本', 'Rules & scripts'),
          const _AdvancedConfigItem(),
        ),
      ],
    ),
    _SettingsGroup(
      title: copy('应用与维护', 'App & maintenance'),
      entries: [
        _ToolsEntry(
          _Glyph.app,
          copy('启动与统计', 'Startup & usage'),
          const _SettingItem(),
        ),
        _ToolsEntry(_Glyph.theme, switch (mode) {
          ThemeMode.system => labels.auto,
          ThemeMode.light => labels.light,
          ThemeMode.dark => labels.dark,
        }, const _ThemeItem()),
        const _ToolsEntry(_Glyph.language, null, _LocaleItem()),
        _ToolsEntry(
          _Glyph.backup,
          'WebDAV / ${labels.file}',
          const _BackupItem(),
        ),
        if (system.isDesktop)
          const _ToolsEntry(_Glyph.keyboard, null, _HotkeyItem()),
        if (developer)
          const _ToolsEntry(_Glyph.developer, null, _DeveloperItem()),
        _ToolsEntry(
          _Glyph.about,
          copy('版本与项目', 'Version & links'),
          const _InfoItem(),
        ),
      ],
    ),
  ];
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({
    required this.title,
    required this.entries,
    this.top = 12,
  });
  final String title;
  final List<_ToolsEntry> entries;
  final double top;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, top, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 7),
            child: Text(
              title,
              style: context.typography.sectionTitle.copyWith(
                color: surge.textSecondary,
              ),
            ),
          ),
          SurgeListSurface(
            child: Column(
              children: [
                for (final (index, entry) in entries.indexed) ...[
                  if (index != 0)
                    Divider(
                      height: 0,
                      thickness: surge.spacing.hairline,
                      indent: 48,
                      color: surge.separator,
                    ),
                  entry,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// Keep each destination's existing open action, dialog and reset guards.
class _ToolsEntry extends InheritedWidget {
  const _ToolsEntry(this.glyph, this.hint, Widget child) : super(child: child);
  final _Glyph glyph;
  final String? hint;

  static _ToolsEntry? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ToolsEntry>();

  @override
  bool updateShouldNotify(_ToolsEntry oldWidget) =>
      glyph != oldWidget.glyph || hint != oldWidget.hint;
}

class _ToolsRow extends StatelessWidget {
  const _ToolsRow({
    required this.entry,
    required this.title,
    required this.onTap,
    this.localeLabel,
  });
  final _ToolsEntry entry;
  final String title;
  final String? localeLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final hint = localeLabel ?? entry.hint;
    final label = Text(
      title,
      style: context.typography.rowTitle.copyWith(color: surge.textPrimary),
    );
    final detail = hint == null
        ? null
        : Text(
            hint,
            style: context.typography.supporting.copyWith(
              color: surge.textSecondary,
            ),
          );
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 46),
          padding: const EdgeInsets.fromLTRB(16, 9, 12, 9),
          child: Row(
            children: [
              CustomPaint(
                size: const Size.square(20),
                painter: _ToolIconPainter(
                  entry.glyph,
                  surge.textPrimary.withValues(alpha: .85),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    if (detail == null) return label;
                    if (constraints.maxWidth <
                        MediaQuery.textScalerOf(context).scale(15) * 16) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [label, const SizedBox(height: 3), detail],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: label),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: detail,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(width: 5),
              SlIcon(
                localeLabel == null
                    ? SurgeIcons.chevronRight
                    : SurgeIcons.expand,
                size: 18,
                color: surge.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _Glyph {
  runtime,
  network,
  dns,
  config,
  advanced,
  app,
  theme,
  language,
  backup,
  keyboard,
  developer,
  about,
}

class _ToolIconPainter extends CustomPainter {
  const _ToolIconPainter(this.glyph, this.color);
  final _Glyph glyph;
  final Color color;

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
      case _Glyph.runtime:
        for (final y in [3.0, 13.0]) {
          box(2, y, 16, 5, 2);
          line(5, y + 2.5, 7, y + 2.5);
        }
        line(10, 8, 10, 13);
      case _Glyph.network:
        circle(10, 10, 8);
        canvas.drawOval(const Rect.fromLTWH(6.4, 2, 7.2, 16), pen);
        line(2, 10, 18, 10);
      case _Glyph.dns:
        for (final y in [2.5, 11.5]) {
          box(2, y, 16, 6, 2);
          line(5.3, y + 3, 6.1, y + 3);
          line(12, y + 3, 14.7, y + 3);
        }
      case _Glyph.config:
        for (final (x, y) in [(7.0, 4.0), (13.0, 10.0), (8.0, 16.0)]) {
          line(2, y, x - 2, y);
          circle(x, y, 2);
          line(x + 2, y, 18, y);
        }
      case _Glyph.advanced:
        box(2, 2, 6, 6, 1.5);
        box(12, 12, 6, 6, 1.5);
        canvas.drawPath(
          Path()
            ..moveTo(8, 5)
            ..lineTo(15, 5)
            ..lineTo(15, 12),
          pen,
        );
        canvas.drawPath(
          Path()
            ..moveTo(5, 8)
            ..lineTo(5, 15)
            ..lineTo(12, 15),
          pen,
        );
      case _Glyph.app:
        for (final x in [2.5, 11.5]) {
          for (final y in [2.5, 11.5]) {
            box(x, y, 6, 6, 1.5);
          }
        }
      case _Glyph.theme:
        circle(10, 10, 8);
        canvas.drawArc(
          const Rect.fromLTWH(4.5, 4.5, 11, 11),
          -1.5708,
          3.1416,
          true,
          Paint()..color = color,
        );
      case _Glyph.language:
        line(2, 5, 12, 5);
        line(7, 2, 7, 5);
        canvas.drawPath(
          Path()
            ..moveTo(10, 5)
            ..quadraticBezierTo(9, 11, 2, 15)
            ..moveTo(4, 8)
            ..quadraticBezierTo(6, 12, 9, 13),
          pen,
        );
        canvas.drawPath(
          Path()
            ..moveTo(9.5, 18)
            ..lineTo(14, 7)
            ..lineTo(18.5, 18),
          pen,
        );
        line(11, 15, 17, 15);
      case _Glyph.backup:
        canvas.drawPath(
          Path()
            ..moveTo(6, 14)
            ..cubicTo(0, 14, 0, 6.5, 5, 6.5)
            ..cubicTo(7, 0.5, 15, 2, 15.4, 7)
            ..cubicTo(20, 8, 19, 14, 14, 14),
          pen,
        );
        line(10, 18, 10, 9);
        canvas.drawPath(
          Path()
            ..moveTo(7, 12)
            ..lineTo(10, 9)
            ..lineTo(13, 12),
          pen,
        );
      case _Glyph.keyboard:
        box(1, 4, 18, 12, 2);
        for (final x in [5.0, 10.0, 15.0]) {
          line(x - 0.5, 8, x + 0.5, 8);
        }
        line(6, 12, 14, 12);
      case _Glyph.developer:
        canvas.drawPath(
          Path()
            ..moveTo(6, 6)
            ..lineTo(2, 10)
            ..lineTo(6, 14)
            ..moveTo(14, 6)
            ..lineTo(18, 10)
            ..lineTo(14, 14),
          pen,
        );
        line(12, 3, 8, 17);
      case _Glyph.about:
        circle(10, 10, 8);
        line(10, 6, 10, 6.4);
        line(10, 9.5, 10, 14);
    }
  }

  @override
  bool shouldRepaint(_ToolIconPainter oldDelegate) =>
      oldDelegate.glyph != glyph || oldDelegate.color != color;
}
