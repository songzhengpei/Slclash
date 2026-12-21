import 'package:fl_clash/common/task.dart';
import 'package:fl_clash/models/profile.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/runtime_outbound.dart';
import 'package:fl_clash/views/config/runtime_view.dart';
import 'package:flutter/material.dart';

import 'profile_form.dart' show useR38;

Future<bool> _ensurePreviewCore() =>
    globalState.container.read(coreActionProvider.notifier).ensureCoreReady();

typedef ProfilePreview = ({String yaml, RuntimeDocument document});

Future<ProfilePreview> _generatePreview(int id) async {
  // Mirror getProfileWithId without presenting raw configuration errors.
  // getProfile already returns the materialized YAML and its digest.
  final container = globalState.container;
  final settings = container
      .read(configProvider)
      .copyWith(currentProfileId: id);
  final setup = await container.read(setupStateProvider(id).future);
  late RuntimeDocument snapshot;
  final config = await container
      .read(setupActionProvider.notifier)
      .getProfile(
        setupState: setup,
        preview: true,
        settingsSnapshot: settings,
        patchConfig: settings.patchClashConfig.copyWith.tun(enable: false),
        onDocument: (doc) => snapshot = doc,
      );
  return (yaml: config.a, document: snapshot);
}

class PreviewProfileView extends StatefulWidget {
  final Profile profile;
  final bool previewStyle;
  final Future<bool> Function() ensureCoreReady;
  final Future<String> Function(int)? generateYaml;
  final Future<ProfilePreview> Function(int) generatePreview;

  const PreviewProfileView({
    super.key,
    required this.profile,
    this.previewStyle = useR38,
    this.ensureCoreReady = _ensurePreviewCore,
    this.generateYaml,
    this.generatePreview = _generatePreview,
  });

  @override
  State<PreviewProfileView> createState() => _PreviewProfileViewState();
}

class _PreviewProfileViewState extends State<PreviewProfileView> {
  final contentNotifier = ValueNotifier<String?>(null);
  int _request = 0;
  bool _failed = false;
  RuntimeDocument? _document;

  Future<void> _openRuntime() async {
    if (globalState.container.read(currentProfileIdProvider) !=
        widget.profile.id) {
      return;
    }
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => const RuntimeView()));
    if (!mounted) return;
    _document = null;
    contentNotifier.value = null;
    await _generate();
  }

  Future<void> _generate() async {
    final request = ++_request;
    try {
      // Normalization uses Core even when VPN startup was skipped. Never
      // activate a profile or apply it just to display its YAML.
      final ready = await widget.ensureCoreReady();
      if (!mounted || request != _request) return;
      if (!ready) {
        setState(() => _failed = true);
        return;
      }
      final id = widget.profile.id;
      final generate = widget.generateYaml;
      final preview = generate == null
          ? await widget.generatePreview(id)
          : null;
      final yaml = preview?.yaml ?? await generate!(id);
      if (!mounted || request != _request) return;
      _document = preview?.document;
      contentNotifier.value = yaml.trim().isEmpty ? '' : yaml;
    } catch (_) {
      if (mounted && request == _request) setState(() => _failed = true);
    }
  }

  @override
  void didUpdateWidget(PreviewProfileView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.previewStyle && oldWidget.profile != widget.profile) {
      _failed = false;
      _document = null;
      contentNotifier.value = null;
      _generate();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (widget.previewStyle) {
        await _generate();
        return;
      }
      final configMap = await globalState.container
          .read(setupActionProvider.notifier)
          .getProfileWithId(widget.profile.id);
      final content = await encodeYamlTask(configMap);
      if (!mounted) {
        return;
      }
      contentNotifier.value = content;
    });
  }

  @override
  void dispose() {
    contentNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: contentNotifier,
      builder: (_, content, _) {
        final title = widget.profile.realLabel;

        if (widget.previewStyle) {
          return EditorPage(
            key: ValueKey((widget.profile.id, content != null)),
            profilePreview: true,
            previewHeader: _document == null || content?.isNotEmpty != true
                ? null
                : RuntimeOutboundRow.preview(
                    document: _document!,
                    selections: widget.profile.selectedMap,
                    openRuntime:
                        globalState.container.read(currentProfileIdProvider) ==
                            widget.profile.id
                        ? _openRuntime
                        : null,
                  ),
            title: title,
            content: content,
            onPreviewRetry: _failed || content == ''
                ? () {
                    setState(() => _failed = false);
                    contentNotifier.value = null;
                    _generate();
                  }
                : null,
          );
        }
        return EditorPage(
          key: const Key('content'),
          title: title,
          content: content,
        );
      },
    );
  }
}
