import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/exit_lookup_plan.dart';
import 'package:fl_clash/common/redirect_adapter.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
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

  final _lookupPlan = ExitLookupPlan();

  // Each source can fail independently. Settle the round before cancelling
  // the remaining requests so their replies cannot change its outcome.
  Future<Result<IpInfo?>> checkIp({CancelToken? cancelToken}) async {
    final operation = BetaDiagnostics.begin(DiagnosticOperation.ip);
    final token = cancelToken ?? CancelToken();
    final watch = Stopwatch()..start();
    final round = Completer<Result<IpInfo?>>();
    var failures = 0;
    var timeouts = 0;

    final remaining = _lookupPlan.order();
    late void Function() dispatchNext;
    IpInfo? first;
    int? winnerIndex;
    Timer? metadataWindow;
    Timer? fallback;

    void finish(DiagnosticEvent event, Result<IpInfo?> result) {
      if (round.isCompleted) return;
      metadataWindow?.cancel();
      fallback?.cancel();
      if (result.data != null && winnerIndex != null) {
        operation.record(
          DiagnosticEvent.values[DiagnosticEvent.ipWinner1.index + winnerIndex!],
        );
      }
      round.complete(result);
      operation.finish(event, durationMs: watch.elapsedMilliseconds);
    }

    void cancel() =>
        finish(DiagnosticEvent.ipCancelled, Result.error('cancelled'));

    Future<void> query(
      int index,
      MapEntry<String, IpInfo Function(Map<String, dynamic>)> source,
    ) async {
      try {
        final res = await dio
            .get<Map<String, dynamic>>(
              source.key,
              cancelToken: token,
              options: Options(responseType: ResponseType.json),
            )
            .timeout(const Duration(seconds: 10));
        if (round.isCompleted) return;
        if (token.isCancelled) return cancel();
        if (res.statusCode != HttpStatus.ok || res.data == null) {
          throw const FormatException('Invalid lookup response');
        }
        final value = source.value(res.data!);
        _lookupPlan.succeeded(index);
        winnerIndex ??= index;
        fallback?.cancel();
        // Keep the first address and country. A few endpoints only return
        // those fields. Give already-dispatched queries a bounded chance to
        // supply a network name for that very same address.
        final winner = first ??= value;
        if (winner.ip != value.ip ||
            winner.countryCode.trim().toUpperCase() !=
                value.countryCode.trim().toUpperCase()) {
          return;
        }
        first = winner.copyWith(
          city: winner.city ?? value.city,
          organization: winner.organization ?? value.organization,
          asn: winner.asn ?? value.asn,
          timeZoneLabel: winner.timeZoneLabel ?? value.timeZoneLabel,
        );
        final event = failures == 0
            ? DiagnosticEvent.ipSuccess
            : DiagnosticEvent.ipPartial;
        if ((first!.organization != null && first!.city != null &&
                first!.timeZoneLabel != null) ||
            failures == _ipInfoSources.length - 1) {
          finish(event, Result.success(first));
        } else {
          metadataWindow ??= Timer(const Duration(milliseconds: 160), () {
            finish(event, Result.success(first));
          });
        }
      } catch (error) {
        if (round.isCompleted) return;
        if (token.isCancelled ||
            (error is DioException && error.type == DioExceptionType.cancel)) {
          return cancel();
        }
        final reason = _sourceFailure(error);
        _lookupPlan.failed(
          index,
          rateLimited: reason == DiagnosticEvent.ipSourceRateLimit,
        );
        // An observed failure during metadata collection still affects
        // scheduling. It cannot change the winner or the lookup diagnostics.
        if (first != null) return;
        if (reason == DiagnosticEvent.ipSourceTimeout) timeouts++;
        failures++;
        operation.recordSource(index);
        operation.record(reason);
        if (remaining.isNotEmpty) dispatchNext();
        if (failures == _ipInfoSources.length) {
          finish(
            timeouts == failures
                ? DiagnosticEvent.ipTimeout
                : DiagnosticEvent.ipFailed,
            Result.success(null),
          );
        }
      }
    }

    if (token.isCancelled) {
      cancel();
    } else {
      unawaited(token.whenCancel.then((_) => cancel()));
      dispatchNext = () {
        final index = remaining.removeAt(0);
        unawaited(query(index, _ipInfoSources.entries.elementAt(index)));
      };
      dispatchNext();
      dispatchNext();
      fallback = Timer(const Duration(milliseconds: 300), () {
        if (round.isCompleted || token.isCancelled || first != null) return;
        while (remaining.isNotEmpty) {
          dispatchNext();
        }
      });
    }
    final result = await round.future;
    token.cancel();
    return result;
  }

  DiagnosticEvent _sourceFailure(Object error) {
    final type = error is DioException ? error.type : null;
    final cause = error is DioException ? error.error : error;
    if (cause is TimeoutException ||
        type == DioExceptionType.connectionTimeout ||
        type == DioExceptionType.receiveTimeout ||
        type == DioExceptionType.sendTimeout) {
      return DiagnosticEvent.ipSourceTimeout;
    }
    if (type == DioExceptionType.badResponse) {
      return error is DioException && error.response?.statusCode == 429
          ? DiagnosticEvent.ipSourceRateLimit
          : DiagnosticEvent.ipSourceHttp;
    }
    if (cause is TlsException || type == DioExceptionType.badCertificate) {
      return DiagnosticEvent.ipSourceTls;
    }
    if (cause is FormatException) {
      return DiagnosticEvent.ipSourceInvalid;
    }
    if (cause is IOException || type == DioExceptionType.connectionError) {
      return DiagnosticEvent.ipSourceNetwork;
    }
    return DiagnosticEvent.ipSourceUnknown;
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
