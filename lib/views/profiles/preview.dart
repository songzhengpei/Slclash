import 'dart:async';

import 'package:fl_clash/common/javascript.dart';
import 'package:fl_clash/models/profile.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/authentication_mask.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

Future<bool> _ensurePreviewCore() =>
    globalState.container.read(coreActionProvider.notifier).ensureCoreReady();

Future<String> _generateYaml(int id) async {
  // Use the same preview pipeline as YamlStudioPage so previews never touch
  // ownership markers, core sessions, or desktop TUN enablement.
  final container = globalState.container;
  final setup = await container.read(setupStateProvider(id).future);
  final config = await container
      .read(setupActionProvider.notifier)
      .getProfile(
        setupState: setup,
        patchConfig: container
            .read(patchClashConfigProvider)
            .copyWith
            .tun(enable: false),
        preview: true,
      );
  final yaml = config.a;
  return yaml.length > 32000
      ? compute(maskAuthenticationYaml, yaml)
      : maskAuthenticationYaml(yaml);
}

String? _previewErrorMessage(Object error) {
  if (error is ScriptEvaluationException) return error.message;
  if (error is TimeoutException) return error.message ?? 'Script evaluation timed out';
  if (error is FormatException && error.message.startsWith('Script ')) {
    return error.message;
  }
  return null;
}

class PreviewProfileView extends StatefulWidget {
  final Profile profile;
  final Future<bool> Function() ensureCoreReady;
  final Future<String> Function(int) generateYaml;

  const PreviewProfileView({
    super.key,
    required this.profile,

    this.ensureCoreReady = _ensurePreviewCore,
    this.generateYaml = _generateYaml,
  });

  @override
  State<PreviewProfileView> createState() => _PreviewProfileViewState();
}

class _PreviewProfileViewState extends State<PreviewProfileView> {
  final contentNotifier = ValueNotifier<String?>(null);
  int _request = 0;
  bool _failed = false;
  String? _errorMessage;

  Future<void> _generate() async {
    final request = ++_request;
    try {
      // Normalization uses Core even when VPN startup was skipped. Never
      // activate a profile or apply it just to display its YAML.
      final ready = await widget.ensureCoreReady();
      if (!mounted || request != _request) return;
      if (!ready) {
        setState(() {
          _failed = true;
          _errorMessage = null;
        });
        return;
      }
      final yaml = await widget.generateYaml(widget.profile.id);
      if (!mounted || request != _request) return;
      _errorMessage = null;
      contentNotifier.value = yaml.trim().isEmpty ? '' : yaml;
    } catch (error) {
      if (mounted && request == _request) {
        setState(() {
          _failed = true;
          _errorMessage = _previewErrorMessage(error);
        });
      }
    }
  }

  @override
  void didUpdateWidget(PreviewProfileView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile.id != widget.profile.id) {
      _failed = false;
      _errorMessage = null;
      contentNotifier.value = null;
      _generate();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await _generate();
      return;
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

        return EditorPage(
          key: ValueKey((widget.profile.id, content != null)),
          profilePreview: true,
          title: title,
          content: content,
          previewError: _errorMessage,
          onPreviewRetry: _failed || content == ''
              ? () {
                  setState(() {
                    _failed = false;
                    _errorMessage = null;
                  });
                  contentNotifier.value = null;
                  _generate();
                }
              : null,
        );
      },
    );
  }
}
