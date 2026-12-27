part of 'config_dialogs.dart';

class ConfigYamlDialog extends StatelessWidget {
  const ConfigYamlDialog({super.key, required this.yaml});
  final String yaml;

  @override
  Widget build(BuildContext context) => CommonDialog(
    title: settingsText(context, '生效 YAML', 'Effective YAML'),
    wide: true,
    actions: configDialogActions(
      context,
      confirm: settingsText(context, '关闭', 'Close'),
    ),
    child: SelectableText(
      yaml,
      style: context.typography.yamlBlock.copyWith(
        color: SurgeTheme.of(context).textPrimary,
      ),
    ),
  );
}
