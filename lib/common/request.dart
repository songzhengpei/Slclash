import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/redirect_adapter.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';

class Request {
  late final Dio dio;
  late final Dio _clashDio;
  String? userAgent;

  Request() {
    dio = Dio(BaseOptions(headers: {'User-Agent': browserUa}))
      ..httpClientAdapter = RedirectAdapter(IOHttpClientAdapter());
    _clashDio = Dio()
      ..httpClientAdapter = RedirectAdapter(
        IOHttpClientAdapter(
          createHttpClient: () =>
              HttpClient()..findProxy = FlClashHttpOverrides.handleFindProxy,
        ),
      );
  }

  Future<Response<T>> _download<T>(
    String url,
    ResponseType type, {
    Map<String, String> headers = const {},
    bool image = false,
  }) async {
    try {
      return await (image ? dio : _clashDio).get<T>(
        url,
        options: Options(
          responseType: type,
          headers: {
            if (!image)
              HttpHeaders.userAgentHeader: userAgent ?? globalState.ua,
            ...headers,
          },
        ),
      );
    } catch (e) {
      // The original exception may include the full URI or a response body.
      // Keep those out of both this log and the caller's failure reporting.
      commonPrint.log(
        'network-download:error ${_failureSummary(e)}',
        logLevel: LogLevel.warning,
      );
      throw currentAppLocalizations.networkException;
    }
  }

  String _failureSummary(Object error) => error is DioException
      ? 'type=${error.type.name} status=${error.response?.statusCode ?? '-'}'
      : 'type=${error.runtimeType}';

  Future<Response<Uint8List>> getFileResponseForUrl(String url) =>
      _download<Uint8List>(url, ResponseType.bytes);

  Future<Response<Uint8List>> getFileResponseForUrlWithHeaders(
    String url,
    Map<String, String> headers,
  ) => _download<Uint8List>(url, ResponseType.bytes, headers: headers);

  Future<Response<String>> getTextResponseForUrl(String url) =>
      _download<String>(url, ResponseType.plain);

  Future<MemoryImage?> getImage(String url) async {
    if (url.isEmpty) return null;
    final response = await _download<Uint8List>(
      url,
      ResponseType.bytes,
      image: true,
    );
    final data = response.data;
    if (data == null) return null;
    return MemoryImage(data);
  }

  late final updates = AndroidUpdates(stable: !globalState.isPre);

  Future<UpdateCheck> checkForUpdate() async {
    final result = await updates.check(globalState.packageInfo.version);
    commonPrint.log(
      'update-check:${result.status.name}',
      logLevel: result.status == UpdateStatus.failed
          ? LogLevel.warning
          : LogLevel.info,
    );
    return result;
  }

  final Map<String, IpInfo Function(Map<String, dynamic>)> _ipInfoSources = {
    'https://ipwho.is': IpInfo.fromIpWhoIsJson,
    'https://api.myip.com': IpInfo.fromMyIpJson,
    'https://ipapi.co/json': IpInfo.fromIpApiCoJson,
    'https://ident.me/json': IpInfo.fromIdentMeJson,
    'https://api.ip.sb/geoip': IpInfo.fromIpSbJson,
    'https://ipinfo.io/json': IpInfo.fromIpInfoIoJson,
  };

  Future<Result<IpInfo?>> checkIp({CancelToken? cancelToken}) async {
    var failureCount = 0;
    final token = cancelToken ?? CancelToken();
    final futures = _ipInfoSources.entries.map((source) async {
      final Completer<Result<IpInfo?>> completer = Completer();
      void handleFailRes() {
        if (!completer.isCompleted && failureCount == _ipInfoSources.length) {
          completer.complete(Result.success(null));
        }
      }

      final future = dio
          .get<Map<String, dynamic>>(
            source.key,
            cancelToken: token,
            options: Options(responseType: ResponseType.json),
          )
          .timeout(const Duration(seconds: 10));
      future
          .then((res) {
            if (res.statusCode == HttpStatus.ok && res.data != null) {
              completer.complete(Result.success(source.value(res.data!)));
              return;
            }
            commonPrint.log('checkIp data empty', logLevel: LogLevel.info);
            failureCount++;
            handleFailRes();
          })
          .catchError((e) {
            failureCount++;
            if (e is DioException && e.type == DioExceptionType.cancel) {
              completer.complete(Result.error('cancelled'));
              return;
            }
            commonPrint.log(
              'checkIp error ${_failureSummary(e)}',
              logLevel: LogLevel.warning,
            );
            handleFailRes();
          });
      return completer.future;
    });
    final res = await Future.any(futures);
    token.cancel();
    return res;
  }

  Future<bool> pingHelper() async {
    if (kDebugMode) return true;
    try {
      final response = await dio
          .get(
            'http://$localhost:$helperPort/ping',
            options: Options(responseType: ResponseType.plain),
          )
          .timeout(const Duration(milliseconds: 2000));
      if (response.statusCode != HttpStatus.ok) {
        return false;
      }
      return (response.data as String) == globalState.coreSHA256;
    } catch (_) {
      return false;
    }
  }

  Future<bool> startCoreByHelper(String arg) async {
    try {
      final response = await dio
          .post(
            'http://$localhost:$helperPort/start',
            data: json.encode({'path': appPath.corePath, 'arg': arg}),
            options: Options(responseType: ResponseType.plain),
          )
          .timeout(const Duration(milliseconds: 2000));
      if (response.statusCode != HttpStatus.ok) {
        return false;
      }
      final data = response.data as String;
      return data.isEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<bool> stopCoreByHelper() async {
    try {
      final response = await dio
          .post(
            'http://$localhost:$helperPort/stop',
            options: Options(responseType: ResponseType.plain),
          )
          .timeout(const Duration(milliseconds: 2000));
      if (response.statusCode != HttpStatus.ok) {
        return false;
      }
      final data = response.data as String;
      return data.isEmpty;
    } catch (_) {
      return false;
    }
  }
}

final request = Request();
