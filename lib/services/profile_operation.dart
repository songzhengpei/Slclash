import 'package:intl/intl.dart';

/// Only pass fixed, user-facing errors to safeRun, which logs exceptions
/// and displays them verbatim. Plugin and Core errors can contain source data.
enum ProfileFailure implements Exception {
  qr('无法读取订阅二维码，请重新选择', 'Cannot read this QR code. Select another image.'),
  pick('无法读取文件，请重新选择', 'Cannot read this file. Select it again.'),
  add('添加失败，请检查订阅地址或文件内容', 'Cannot add profile. Check the URL or file.'),
  update(
    '更新失败，请检查网络和订阅地址',
    'Update failed. Check your network and profile URL.',
  ),
  export('导出失败，请检查文件和保存位置', 'Export failed. Check the file and destination.');

  const ProfileFailure(this._zh, this._en);
  final String _zh;
  final String _en;

  @override
  String toString() => Intl.getCurrentLocale().startsWith('zh') ? _zh : _en;

  Future<T> guard<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } catch (_) {
      throw this;
    }
  }
}
