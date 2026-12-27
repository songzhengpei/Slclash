import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';

import 'profile_form.dart';
import 'url_import_decoration.dart';

class EditProfileView extends StatefulWidget {
  final Profile profile;
  final BuildContext context;

  const EditProfileView({
    super.key,
    required this.context,
    required this.profile,
  });

  @override
  State<EditProfileView> createState() => _EditProfileViewState();
}

class _EditProfileViewState extends State<EditProfileView> {
  late final TextEditingController _labelController;
  late final TextEditingController _urlController;
  late final TextEditingController _autoUpdateDurationController;
  late bool _autoUpdate;
  String? _rawText;
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final _fileInfoNotifier = ValueNotifier<FileInfo?>(null);
  Uint8List? _fileData;

  @override
  void initState() {
    super.initState();
    _labelController = TextEditingController(text: widget.profile.label);
    _urlController = TextEditingController(text: widget.profile.url);
    _autoUpdate = widget.profile.autoUpdate;
    _autoUpdateDurationController = TextEditingController(
      text: widget.profile.autoUpdateDuration.inMinutes.toString(),
    );
    _updateFileInfo();
  }

  Future<void> _updateFileInfo() async {
    final file = await widget.profile.file;
    if (!await file.exists()) {
      return;
    }
    final lastModified = await file.lastModified();
    final size = await file.length();
    if (!mounted) {
      return;
    }
    _fileInfoNotifier.value = FileInfo(size: size, lastModified: lastModified);
  }

  Future<void> _handleConfirm() async {
    if (!_formKey.currentState!.validate()) return;
    var profile = widget.profile.copyWith(
      url: _urlController.text.trim(),
      label: _labelController.text.trim(),
      autoUpdate: _autoUpdate,
      autoUpdateDuration: profileUpdateDuration(
        enabled: _autoUpdate && widget.profile.type == ProfileType.url,
        minutes: _autoUpdateDurationController.text,
        fallback: widget.profile.autoUpdateDuration,
      ),
    );
    final profilesAction = globalState.container.read(
      profilesActionProvider.notifier,
    );
    final hasUpdate = widget.profile.url != profile.url;
    if (_fileData != null) {
      if (profile.type == ProfileType.url && _autoUpdate) {
        final appLocalizations = context.appLocalizations;
        final res = await globalState.showMessage(
          title: appLocalizations.tip,
          message: TextSpan(text: appLocalizations.profileHasUpdate),
        );
        if (res == true) {
          profile = profile.copyWith(autoUpdate: false);
        }
      }
      final outcome = await globalState.safeRun(
        () => profilesAction.replaceProfileSource(profile, _fileData!),
        silence: false,
      );
      if (outcome == null) return;
    } else if (!hasUpdate) {
      profilesAction.putProfile(profile);
    } else {
      profilesAction.putProfile(profile.copyWith(url: widget.profile.url));
      globalState.safeRun(() async {
        await Future.delayed(commonDuration);
        if (hasUpdate) {
          await profilesAction.updateProfile(profile, publishInput: true);
        }
      });
    }
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  void _setAutoUpdate(bool value) {
    if (_autoUpdate == value) return;
    setState(() {
      _autoUpdate = value;
    });
  }

  Future<void> _handleSaveEdit(BuildContext context, String data) async {
    final message = await globalState.safeRun<String>(() async {
      final message = await coreController.validateConfigWithData(data);
      return message;
    }, silence: false);
    if (message == null) {
      return;
    }
    if (message.isNotEmpty) {
      globalState.showMessage(
        title: currentAppLocalizations.tip,
        message: TextSpan(text: message),
      );
      return;
    }
    if (context.mounted) {
      Navigator.of(context).pop(data);
    }
  }

  Future<void> _editProfileFile() async {
    if (_rawText == null) {
      final loaded = await globalState.safeRun<String>(() async {
        final fileData = _fileData;
        if (fileData != null) {
          return utf8.decode(fileData);
        }
        final profilePath = await appPath.getProfilePath(
          widget.profile.id.toString(),
        );
        final file = File(profilePath);
        if (!await file.exists()) {
          return '';
        }
        return file.readAsString();
      }, silence: false);
      if (loaded == null) return;
      _rawText = loaded;
    }
    if (!mounted) return;
    final title = widget.profile.label.takeFirstValid([
      widget.profile.id.toString(),
    ]);
    final currentText = _rawText ?? '';
    final editorPage = EditorPage(
      title: title,
      content: currentText,
      onSave: (context, _, content) {
        _handleSaveEdit(context, content);
      },
      onPop: (context, _, content) async {
        if (content == currentText) {
          return true;
        }
        final res = await globalState.showMessage(
          title: title,
          message: TextSpan(text: context.appLocalizations.hasCacheChange),
        );
        if (res == true && context.mounted) {
          _handleSaveEdit(context, content);
        } else {
          return true;
        }
        return false;
      },
    );
    final data = await BaseNavigator.push<String>(context, editorPage);
    if (data == null) {
      return;
    }
    _rawText = data;
    _fileData = Uint8List.fromList(utf8.encode(data));
    _fileInfoNotifier.value = FileInfo(
      size: _fileData?.length ?? 0,
      lastModified: DateTime.now(),
    );
  }

  Future<void> _uploadProfileFile() async {
    final decoded = await globalState.safeRun<String?>(() async {
      final platformFile = await picker.pickerFile();
      final bytes = platformFile?.bytes;
      if (bytes == null) return null;
      final text = utf8.decode(bytes);
      _fileData = bytes;
      _rawText = text;
      return text;
    }, silence: false);
    if (decoded == null || !mounted) {
      return;
    }
    _fileInfoNotifier.value = FileInfo(
      size: _fileData?.length ?? 0,
      lastModified: DateTime.now(),
    );
  }

  Future<void> _handleBack() async {
    final appLocalizations = context.appLocalizations;
    final res = await globalState.showMessage(
      title: appLocalizations.tip,
      message: TextSpan(text: appLocalizations.fileIsUpdate),
    );
    if (res == true) {
      _handleConfirm();
    } else {
      if (mounted) {
        Navigator.of(context).pop();
      }
    }
  }

  @override
  void dispose() {
    _labelController.dispose();
    _urlController.dispose();
    _fileInfoNotifier.dispose();
    _autoUpdateDurationController.dispose();
    super.dispose();
    globalState.container.read(setupActionProvider.notifier).autoApplyProfile();
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final fileActions = ValueListenableBuilder<FileInfo?>(
      valueListenable: _fileInfoNotifier,
      builder: (_, fileInfo, _) {
        return FadeThroughBox(
          alignment: Alignment.centerLeft,
          child: fileInfo == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 18),
                  child: _ProfileEditFileActions(
                    description: fileInfo.getDesc(context),
                    onEdit: _editProfileFile,
                    onUpload: _uploadProfileFile,
                  ),
                ),
        );
      },
    );
    return CommonPopScope(
      onPop: (context) {
        if (_fileData == null) {
          return true;
        }
        _handleBack();
        return false;
      },
      child: AdaptiveSheetScaffold(
        materialPreview: true,
        title: appLocalizations.edit,
        backAction: () {
          if (_fileData == null) {
            Navigator.of(context).pop();
            return;
          }
          _handleBack();
        },
        appBarActions: [
          SlAppBarIconAction(
            icon: SurgeIcons.confirm,
            tooltip: appLocalizations.confirm,
            onPressed: _handleConfirm,
          ),
        ],
        body: Form(
          key: _formKey,
          child: ProfileFormFields(
            label: _labelController,
            url: widget.profile.type == ProfileType.url ? _urlController : null,
            minutes: _autoUpdateDurationController,
            autoUpdate: _autoUpdate,
            onUpdateChanged: _setAutoUpdate,
            fileActions: fileActions,
          ),
        ),
      ),
    );
  }
}

class _ProfileEditFileActions extends StatelessWidget {
  const _ProfileEditFileActions({
    required this.description,
    required this.onEdit,
    required this.onUpload,
  });

  final String description;
  final VoidCallback onEdit;
  final VoidCallback onUpload;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final appLocalizations = context.appLocalizations;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
          child: Text(
            description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: (context.typography.supporting).copyWith(
              color: surge.textSecondary,
            ),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: _ProfileEditActionButton(
                icon: SurgeIcons.edit,
                label: appLocalizations.edit,
                onPressed: onEdit,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _ProfileEditActionButton(
                icon: SurgeIcons.upload,
                label: appLocalizations.upload,
                onPressed: onUpload,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ProfileEditActionButton extends StatelessWidget {
  const _ProfileEditActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final input = urlImportDecoration(context);
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: SlIcon(icon, size: 16),
      label: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        foregroundColor: surge.textPrimary,
        backgroundColor: input.fillColor,
        side: input.enabledBorder?.borderSide,
        textStyle: context.typography.controlLabel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(surge.radii.smallCard),
        ),
      ),
    );
  }
}
