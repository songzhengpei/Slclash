// Run from the repo root with dart run tool/runtime_consumers/surfaces.dart.
// This locates review candidates. It cannot tell whether an action is reachable
// on Android, enabled by the build, or covered by an automated test.
import 'dart:io';

// ignore: depend_on_referenced_packages
import 'package:analyzer/dart/analysis/utilities.dart';
// ignore: depend_on_referenced_packages
import 'package:analyzer/dart/ast/ast.dart';
// ignore: depend_on_referenced_packages
import 'package:analyzer/dart/ast/visitor.dart';

const _kind = {
  'dialog': {
    'showCommonDialog',
    'showDialog',
    'showMessage',
    'showGeneralDialog',
    'showModal',
    'showMenu',
    'showDatePicker',
    'showTimePicker',
    'showAllUpdatingMessagesDialog',
    'showChangelog',
    'showDisclaimer',
    'confirmUpdateCheckRetry',
  },
  'sheet': {
    'showSheet',
    'showModalBottomSheet',
    'showModalSideSheet',
    'showSubscriptionSelectorSheet',
    'showHeroGroupSelectorSheet',
    'showHeroNodeSelectorSheet',
    'showAutoUpdateSheet',
    'showAddWebDAV',
    'showBackupInfo',
    'showManagement',
    'showTypeOptions',
    'showIconEdit',
  },
  'page': {
    'push',
    'pushNamed',
    'pushReplacement',
    'pushAndRemoveUntil',
    'pushNamedAndRemoveUntil',
    'showExtend',
    'openContainer',
    'showFields',
    'openSourceEditor',
  },
  'external': {
    'openUrl',
    'launchUrl',
    'openFile',
    'openAppSettings',
    'openUsageAccessSettings',
    'requestNotificationsPermission',
    'requestAdmin',
    'pickFiles',
    'saveFile',
    'saveFileWithPath',
    'pickImage',
    'installApk',
    'share',
    'shareXFiles',
    'setData',
    'getData',
  },
  'notice': {
    'showNotifier',
    'showSnackBar',
    'showPageFeedback',
    'safeRun',
    'loadingRun',
    'showFailure',
    'showRestoreOutcome',
  },
};

class _Calls extends RecursiveAstVisitor<void> {
  _Calls(this.file, this.line, this.output);
  final String file;
  final int Function(int) line;
  final StringBuffer output;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final call = node.methodName.name;
    for (final group in _kind.entries) {
      if (!group.value.contains(call)) continue;
      final target = node.realTarget?.toSource() ?? '';
      if (call.startsWith('push') &&
          !target.toLowerCase().contains('navigator')) {
        break;
      }
      if (call == 'openUrl' && target != 'globalState') break;
      if ((call == 'setData' || call == 'getData') && target != 'Clipboard') {
        break;
      }

      final parent =
          node.thisOrAncestorOfType<MethodDeclaration>()?.name.lexeme ??
          node.thisOrAncestorOfType<FunctionDeclaration>()?.name.lexeme ??
          node
              .thisOrAncestorOfType<FieldDeclaration>()
              ?.fields
              .variables
              .first
              .name
              .lexeme ??
          '—';
      output.writeln(
        [
          file,
          line(node.methodName.offset),
          parent,
          group.key,
          call,
        ].join('\t'),
      );
      break;
    }
    super.visitMethodInvocation(node);
  }
}

void main(List<String> args) {
  final paths =
      Directory('lib')
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()
          .map((e) => e.path.replaceAll('\\', '/'))
          .where(
            (p) =>
                p.endsWith('.dart') &&
                !p.endsWith('.g.dart') &&
                !p.endsWith('.freezed.dart') &&
                !p.contains('/generated/') &&
                !p.contains('/l10n/'),
          )
          .toList()
        ..sort();
  final buffer = StringBuffer('source\tline\tenclosing\tkind\tcall\n');
  for (final p in paths) {
    final parsed = parseString(content: File(p).readAsStringSync(), path: p);
    parsed.unit.accept(
      _Calls(p, (i) => parsed.lineInfo.getLocation(i).lineNumber, buffer),
    );
  }
  final file = File('docs/runtime-audit/after-7350/surfaces.tsv');
  final result = buffer.toString();
  if (args.contains('--check')) {
    if (!file.existsSync() ||
        file.readAsStringSync().replaceAll('\r\n', '\n') != result) {
      throw StateError(
        'Review the changed Android surface candidates. Regenerate with dart run tool/runtime_consumers/surfaces.dart.',
      );
    }
  } else {
    file.writeAsStringSync(result);
  }
  stdout.writeln(
    '${paths.length} source files, ${result.split('\n').length - 2} review candidates',
  );
}
