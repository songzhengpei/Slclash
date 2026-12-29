import 'dart:async';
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

  Request({ExitLookupPlan? lookupPlan})
    : _lookupPlan = lookupPlan ?? ExitLookupPlan() {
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

  bool get supportsUpdates =>
      globalState.packageInfo.packageName == packageName &&
      const {'stable', 'beta'}.contains(const String.fromEnvironment('APP_ENV'));

  late final updates = AndroidUpdates(
    stable: const String.fromEnvironment('APP_ENV') == 'stable',
    installedCode: int.tryParse(globalState.packageInfo.buildNumber),
  );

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

  final ExitLookupPlan _lookupPlan;

  // Each source can fail independently. Settle the round before cancelling
  // the remaining requests so their replies cannot change its outcome.
  Future<Result<IpInfo?>> checkIp({CancelToken? cancelToken}) async {
    final operation = BetaDiagnostics.begin(DiagnosticOperation.ip);
    final token = cancelToken ?? CancelToken();
    final watch = Stopwatch()..start();
    final round = Completer<Result<IpInfo?>>();
    var failures = 0;
    var timeouts = 0;
    var inFlight = 0;
    var activeInFlight = 0;
    var coolingFallbackTriggered = false;

    final plan = _lookupPlan.plan();
    final activeQueue = List<int>.of(plan.active);
    final coolingQueue = List<int>.of(plan.cooling);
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

    late void Function(int index, {required bool isActive}) dispatch;

    bool dispatchActive() {
      if (activeQueue.isEmpty) return false;
      dispatch(activeQueue.removeAt(0), isActive: true);
      return true;
    }

    bool dispatchCooling() {
      if (coolingQueue.isEmpty) return false;
      dispatch(coolingQueue.removeAt(0), isActive: false);
      return true;
    }

    void dispatchCoolingFallback() {
      if (coolingFallbackTriggered ||
          round.isCompleted ||
          token.isCancelled ||
          first != null) {
        return;
      }
      coolingFallbackTriggered = true;
      while (dispatchCooling()) {}
    }

    Future<void> query(
      int index,
      MapEntry<String, IpInfo Function(Map<String, dynamic>)> source, {
      required bool isActive,
    }) async {
      var settled = false;
      void settle() {
        if (settled) return;
        settled = true;
        inFlight--;
        if (isActive) activeInFlight--;
      }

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
        settle();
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
        final event = failures == 0
            ? DiagnosticEvent.ipSuccess
            : DiagnosticEvent.ipPartial;
        if (winner.ip != value.ip ||
            winner.countryCode.trim().toUpperCase() !=
                value.countryCode.trim().toUpperCase()) {
          if (inFlight == 0) finish(event, Result.success(first));
          return;
        }
        first = winner.copyWith(
          city: winner.city ?? value.city,
          organization: winner.organization ?? value.organization,
          asn: winner.asn ?? value.asn,
          timeZoneLabel: winner.timeZoneLabel ?? value.timeZoneLabel,
        );
        if ((first!.organization != null &&
                first!.city != null &&
                first!.timeZoneLabel != null) ||
            inFlight == 0) {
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
        settle();
        final reason = _sourceFailure(error);
        _lookupPlan.failed(
          index,
          rateLimited: reason == DiagnosticEvent.ipSourceRateLimit,
        );
        // An observed failure during metadata collection still affects
        // scheduling. It cannot change the winner or the lookup diagnostics.
        if (first != null) {
          if (inFlight == 0) {
            finish(
              failures == 0
                  ? DiagnosticEvent.ipSuccess
                  : DiagnosticEvent.ipPartial,
              Result.success(first),
            );
          }
          return;
        }
        if (reason == DiagnosticEvent.ipSourceTimeout) timeouts++;
        failures++;
        operation.recordSource(index);
        operation.record(reason);
        if (!dispatchActive() && activeQueue.isEmpty && activeInFlight == 0) {
          dispatchCoolingFallback();
        }
        if (inFlight == 0 && activeQueue.isEmpty && coolingQueue.isEmpty) {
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
      dispatch = (index, {required bool isActive}) {
        inFlight++;
        if (isActive) activeInFlight++;
        unawaited(
          query(
            index,
            _ipInfoSources.entries.elementAt(index),
            isActive: isActive,
          ),
        );
      };
      for (var i = 0; i < 2; i++) {
        if (!dispatchActive()) dispatchCooling();
      }
      fallback = Timer(const Duration(milliseconds: 300), () {
        if (round.isCompleted || token.isCancelled || first != null) return;
        while (dispatchActive()) {}
        if (activeQueue.isEmpty && activeInFlight == 0) {
          dispatchCoolingFallback();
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
}

final request = Request();
