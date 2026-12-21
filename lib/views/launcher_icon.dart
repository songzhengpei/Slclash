import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/widgets/sheet.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

const _original = 'default';
const _colors = {'04': '翡翠', '06': '钛银', '09': '绯红', '10': '日落'};
const _finishes = {'a': '纯渐变', 'b': '柔光玻璃', 'c': '折射玻璃'};
final _names = {
  _original: '默认蓝紫',
  for (final color in _colors.entries)
    for (final finish in _finishes.entries)
      color.key + finish.key: '${color.value} · ${finish.value}',
};

String _label(BuildContext context, String text) {
  if (Localizations.localeOf(context).languageCode == 'zh') return text;
  const translations = {
    '默认蓝紫': 'Original',
    '应用图标': 'App icon',
    '翡翠': 'Jade',
    '钛银': 'Silver',
    '绯红': 'Crimson',
    '日落': 'Sunset',
    '纯渐变': 'Gradient',
    '柔光玻璃': 'Frosted',
    '折射玻璃': 'Prism',
    '已更换应用图标，桌面稍后刷新':
        'Icon changed. Your launcher may take a moment to refresh.',
    '读取中': 'Loading',
    '点按重试': 'Tap to retry',
    '更换失败，请重试': 'Could not change the icon. Try again.',
    '正在更换': 'Changing icon',
    '更换图标': 'Change icon',
  };
  return text.split(' · ').map((key) => translations[key] ?? key).join(' · ');
}

class LauncherIconItem extends StatefulWidget {
  const LauncherIconItem({super.key});

  @override
  State<LauncherIconItem> createState() => _LauncherIconItemState();
}

class _LauncherIconItemState extends State<LauncherIconItem> {
  String? _current;
  bool _loading = true;
  bool _applying = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    String? actual;
    try {
      actual = await App().getLauncherIcon().timeout(
        const Duration(seconds: 8),
      );
    } catch (_) {
      // A failed read must not make the default look like the applied icon.
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _current = _names.containsKey(actual) ? actual : null;
    });
  }

  Future<bool> _apply(String id) async {
    if (_applying) return false;
    setState(() => _applying = true);
    try {
      final actual = await App().setLauncherIcon(id);
      if (mounted) {
        setState(() => _current = _names.containsKey(actual) ? actual : null);
        if (actual == id) {
          context.showNotifier(_label(context, '已更换应用图标，桌面稍后刷新'));
        }
      }
      return actual == id;
    } catch (_) {
      return false;
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  void _open() {
    final current = _current;
    if (current == null) {
      setState(() => _loading = true);
      _read();
      return;
    }
    showSheet<void>(
      context: context,
      props: const SheetProps(isScrollControlled: true, materialPreview: true),
      builder: (_) => _IconSheet(current: current, apply: _apply),
    );
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final style = context.typography;
    return SurgePressable(
      onTap: _open,
      enabled: !_loading && !_applying,
      scaleFeedback: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 11, 14, 11),
        child: Row(
          children: [
            if (_current case final id?)
              _Thumbnail(id, 32)
            else
              SlIcon(
                SurgeIcons.themeLight,
                size: 32,
                color: surge.textSecondary,
              ),
            const SizedBox(width: 12),
            Expanded(
              child: OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                spacing: 10,
                overflowSpacing: 3,
                children: [
                  Text(
                    _label(context, '应用图标'),
                    style: style.toolTileTitle.copyWith(
                      color: surge.textPrimary,
                    ),
                  ),
                  Text(
                    _label(
                      context,
                      _names[_current] ?? (_loading ? '读取中' : '点按重试'),
                    ),
                    style: style.supporting.copyWith(
                      color: surge.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 5),
            SlIcon(
              SurgeIcons.chevronRight,
              size: 18,
              color: surge.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail(this.id, this.size);
  final String id;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(size * .245),
          child: ColoredBox(
            color: const Color(0xfffafafa),
            // Android masks a 108 dp foreground to a 72 dp viewport.
            child: OverflowBox(
              minWidth: size * 1.5,
              maxWidth: size * 1.5,
              minHeight: size * 1.5,
              maxHeight: size * 1.5,
              child: id == _original
                  ? Image.asset('assets/images/icon/launcher_default.png')
                  : SvgPicture.asset('assets/images/icon/launcher_$id.svg'),
            ),
          ),
        ),
      ),
    );
  }
}

class _IconSheet extends StatefulWidget {
  const _IconSheet({required this.current, required this.apply});
  final String current;
  final Future<bool> Function(String id) apply;

  @override
  State<_IconSheet> createState() => _IconSheetState();
}

class _IconSheetState extends State<_IconSheet> {
  late String _draft = widget.current;
  bool _saving = false;
  bool _failed = false;

  Future<void> _save() async {
    if (_saving || _draft == widget.current) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    final success = await widget.apply(_draft);
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (success) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _saving = false;
        _failed = true;
      });
    }
  }

  Widget _option(String id) {
    final surge = SurgeTheme.of(context);
    final selected = id == _draft;
    final radius = BorderRadius.circular(16);
    final original = id == _original;
    final check = ExcludeSemantics(
      child: SlIcon(
        SurgeIcons.confirm,
        size: original ? 16 : 14,
        color: surge.primary,
      ),
    );
    return Semantics(
      container: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: SurgePressable(
        key: ValueKey('launcher-$id'),
        semanticLabel: original ? null : _label(context, _names[id]!),
        enabled: !_saving,
        borderRadius: radius,
        onTap: () => setState(() {
          _draft = id;
          _failed = false;
        }),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected ? surge.selectedFill : null,
            borderRadius: radius,
          ),
          child: original
              ? Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      _Thumbnail(id, 36),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _label(context, _names[id]!),
                          style: context.typography.sheetRowTitle.copyWith(
                            color: surge.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (selected) check else const SizedBox(width: 16),
                    ],
                  ),
                )
              : SizedBox(
                  height: 62,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      // Equal gutters keep the image on the column axis.
                      final size = (constraints.maxWidth - 36).clamp(0.0, 46.0);
                      return Row(
                        children: [
                          const Spacer(),
                          _Thumbnail(id, size),
                          Expanded(
                            child: Center(child: selected ? check : null),
                          ),
                        ],
                      );
                    },
                  ),
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final type = context.typography;
    final label = type.supporting.copyWith(color: surge.textSecondary);
    final rowLabelWidth = MediaQuery.textScalerOf(
      context,
    ).scale(30).clamp(52.0, 68.0);
    return AdaptiveSheetScaffold(
      title: _label(context, '应用图标'),
      materialPreview: true,
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    _Thumbnail(_draft, 84),
                    const SizedBox(height: 10),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        _label(context, _names[_draft]!),
                        textAlign: TextAlign.center,
                        style: type.cardTitle.copyWith(
                          color: surge.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _option(_original),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        SizedBox(width: rowLabelWidth),
                        for (final name in _finishes.values)
                          Expanded(
                            child: Text(
                              _label(context, name),
                              textAlign: TextAlign.center,
                              style: label,
                            ),
                          ),
                      ],
                    ),
                    for (final color in _colors.entries)
                      Row(
                        children: [
                          SizedBox(
                            width: rowLabelWidth,
                            child: Text(
                              _label(context, color.value),
                              textAlign: TextAlign.center,
                              style: label,
                            ),
                          ),
                          for (final finish in _finishes.keys)
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 3,
                                  horizontal: 2,
                                ),
                                child: _option(color.key + finish),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            if (_failed)
              Semantics(
                liveRegion: true,
                child: Text(
                  _label(context, '更换失败，请重试'),
                  textAlign: TextAlign.center,
                  style: label.copyWith(color: surge.red),
                ),
              ),
            const SizedBox(height: 10),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 48),
                backgroundColor: surge.primary,
                foregroundColor: surge.onPrimary,
                textStyle: type.controlLabel,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(surge.radii.button),
                ),
              ),
              onPressed: _saving || _draft == widget.current ? null : _save,
              child: Text(
                _label(context, _saving ? '正在更换' : '更换图标'),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
