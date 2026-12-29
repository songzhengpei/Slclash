import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;

import 'package:flutter_js/flutter_js.dart';

const defaultScriptTimeout = Duration(seconds: 8);

class ScriptEvaluationException implements Exception {
  const ScriptEvaluationException(this.message);

  final String message;

  @override
  String toString() => message;
}

Future<Map<String, dynamic>> handleEvaluate(
  String scriptContent,
  Map<String, dynamic> config, {
  Duration timeout = defaultScriptTimeout,
}) async {
  if (config['proxy-providers'] == null) {
    config['proxy-providers'] = {};
  }
  final configJs = json.encode(config);
  final runtime = getJavascriptRuntime();
  try {
    final res = await runtime
        .evaluateAsync('''
      $scriptContent
      main($configJs)
    ''')
        .timeout(
          timeout,
          onTimeout: () => throw TimeoutException(
            'Script evaluation timed out after ${timeout.inSeconds}s',
            timeout,
          ),
        );
    if (res.isError) {
      throw ScriptEvaluationException(
        'Script evaluation failed: ${res.stringResult}',
      );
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

String? formatScriptError(Object error) {
  if (error is ScriptEvaluationException) return error.message;
  if (error is TimeoutException) {
    return error.message ?? 'Script evaluation timed out';
  }
  if (error is FormatException && error.message.startsWith('Script ')) {
    return error.message;
  }
  return null;
}
