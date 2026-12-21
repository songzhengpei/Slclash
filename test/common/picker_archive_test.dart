import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/picker.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakePicker extends Picker {
  Uint8List? received;
  @override
  Future<String?> saveFile(String fileName, Uint8List bytes) async {
    received = bytes;
    return null;
  }
}

void main() {
  test(
    'a missing or empty archive cannot become a successful export',
    () async {
      final dir = await Directory.systemTemp.createTemp('picker-test-');
      addTearDown(() => dir.delete(recursive: true));
      final archive = File('${dir.path}/backup.zip');
      final picker = _FakePicker();
      Future<String?> save() =>
          picker.saveFileWithPath('backup.zip', archive.path);
      await expectLater(save(), throwsA(isA<FileSystemException>()));
      expect(await archive.exists(), isFalse);
      await archive.create();
      await expectLater(save(), throwsFormatException);
      expect(picker.received, isNull);
      await archive.writeAsBytes([1, 2, 3]);
      expect(await save(), isNull);
      expect(picker.received, [1, 2, 3]);
      expect(await archive.readAsBytes(), [1, 2, 3]);
    },
  );
}
