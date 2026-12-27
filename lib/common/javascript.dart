import 'dart:convert';
import 'dart:ffi' as ffi;

import 'package:flutter_js/flutter_js.dart';

Future<Map<String, dynamic>> handleEvaluate(
  String scriptContent,
  Map<String, dynamic> config,
) async {
  if (config['proxy-providers'] == null) {
    config['proxy-providers'] = {};
  }
  final configJs = json.encode(config);
  final runtime = getJavascriptRuntime();
  try {
    final res = await runtime.evaluateAsync('''
      $scriptContent
      main($configJs)
    ''');
    if (res.isError) {
      throw FormatException('Script evaluation failed: ${res.stringResult}');
    }
    return parseScriptEvalResult(
      res.rawResult is ffi.Pointer
          ? runtime.convertValue<dynamic>(res)
          : res.rawResult,
    );
  } finally {
    runtime.dispose();
  }
}

Map<String, dynamic> parseScriptEvalResult(dynamic rawResult) {
  if (rawResult is! Map) {
    throw FormatException(
      'Script main() must return a config Map, got ${rawResult.runtimeType}',
    );
  }
  return Map<String, dynamic>.from(rawResult);
}
