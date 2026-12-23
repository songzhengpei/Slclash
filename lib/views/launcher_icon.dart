import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/widgets/sheet.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'tool_detail.dart';

const _original = 'default';
const _colors = {'04': '翡翠', '06': '钛银', '09': '绯红', '10': '日落'};
const _finishes = {'a': '纯渐变', 'b': '柔光玻璃', 'c': '折射玻璃'};
final _names = {
  _original: '默认蓝紫',
  for (final color in _colors.entries)
    for (final finish in _finishes.entries)
      color.key + finish.key: '${color.value} · ${finish.value}',
};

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
      actual = await App().getLauncherIcon();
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
        if (actual == id) context.showNotifier('已更换应用图标，桌面稍后刷新');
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
  Widget build(BuildContext context) => ToolDetailRow(
    ToolSymbol.launcher,
    '应用图标',
    detail: _names[_current] ?? (_loading ? '读取中' : '点按重试'),
    onTap: _loading || _applying ? null : _open,
  );
}

class CurrentLauncherIcon extends StatefulWidget {
  const CurrentLauncherIcon({super.key, required this.size});

  final double size;

  @override
  State<CurrentLauncherIcon> createState() => _CurrentLauncherIconState();
}

class _CurrentLauncherIconState extends State<CurrentLauncherIcon> {
  late final _icon = App().getLauncherIcon();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _icon,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return SizedBox.square(dimension: widget.size);
        }
        final id = snapshot.data;
        return _Thumbnail(
          _names.containsKey(id) ? id! : _original,
          widget.size,
        );
      },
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
    return Semantics(
      container: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: SurgePressable(
        key: ValueKey('launcher-$id'),
        semanticLabel: _names[id],
        enabled: !_saving,
        borderRadius: radius,
        onTap: () => setState(() {
          _draft = id;
          _failed = false;
        }),
        child: SizedBox(
          height: 64,
          child: Row(
            children: [
              const Spacer(),
              _Thumbnail(id, 46),
              Expanded(
                child: Center(
                  child: selected
                      ? ExcludeSemantics(
                          child: SlIcon(
                            SurgeIcons.confirm,
                            size: 16,
                            color: surge.semantic.palette.check,
                          ),
                        )
                      : null,
                ),
              ),
            ],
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
    return AdaptiveSheetScaffold(
      title: '应用图标',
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
                        _names[_draft]!,
                        textAlign: TextAlign.center,
                        style: type.cardTitle.copyWith(
                          color: surge.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final columns = (constraints.maxWidth / 82)
                            .floor()
                            .clamp(1, 4);
                        final width = constraints.maxWidth / columns;
                        return Wrap(
                          alignment: WrapAlignment.center,
                          children: [
                            for (final id in _names.keys)
                              SizedBox(width: width, child: _option(id)),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
            if (_failed)
              Semantics(
                liveRegion: true,
                child: Text(
                  '更换失败，请重试',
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
                _saving ? '正在应用' : '应用所选图标',
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
