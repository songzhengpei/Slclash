part of 'config_dialogs.dart';

class ConfigYamlDialog extends StatelessWidget {
  const ConfigYamlDialog({super.key, required this.yaml});
  final String yaml;

  @override
  Widget build(BuildContext context) => CommonDialog(
    title: '生效 YAML',
    wide: true,
    actions: configDialogActions(context, confirm: '关闭'),
    child: SelectableText(
      yaml,
      style: context.typography.yamlBlock.copyWith(
        color: SurgeTheme.of(context).textPrimary,
      ),
    ),
  );
}
