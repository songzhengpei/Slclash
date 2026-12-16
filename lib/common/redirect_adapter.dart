import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// Check each GET hop before sending it. Checking Response.realUri would be
/// too late for a redirect that exposes the subscription over plain HTTP.
class RedirectAdapter implements HttpClientAdapter {
  RedirectAdapter(this.transport);

  final HttpClientAdapter transport;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final follow =
        options.followRedirects &&
        options.method == 'GET' &&
        requestStream == null;
    var next = options.copyWith(followRedirects: false);
    final redirects = <RedirectRecord>[];
    while (true) {
      final cancelled = options.cancelToken?.cancelError;
      if (cancelled != null) throw cancelled;
      final response = await transport.fetch(next, requestStream, cancelFuture);
      if (!follow ||
          !const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
        if (redirects.isNotEmpty) response.redirects = redirects;
        return response;
      }

      // Release the intermediate response without buffering its body.
      await response.stream.listen(null).cancel();
      final locations = response.headers[HttpHeaders.locationHeader];
      if (locations == null ||
          locations.length != 1 ||
          locations.single.trim().isEmpty ||
          redirects.length >= options.maxRedirects) {
        throw const HttpException('Invalid redirect or redirect limit reached');
      }
      final from = next.uri;
      final location = Uri.tryParse(locations.single);
      if (location == null) throw const HttpException('Invalid redirect');
      final to = from.resolveUri(location);
      if (to.host.isEmpty ||
          to.userInfo.isNotEmpty ||
          (to.scheme != 'https' &&
              !(from.scheme == 'http' && to.scheme == 'http'))) {
        throw const HttpException('Unsafe redirect');
      }
      redirects.add(RedirectRecord(response.statusCode, 'GET', to));
      next = next.copyWith(
        baseUrl: '',
        path: to.toString(),
        queryParameters: {},
      );
      // A custom header may be a token regardless of its name. Never restore
      // it on a subsequent redirect back to the original host.
      if (from.origin != to.origin) next.headers.clear();
    }
  }

  @override
  void close({bool force = false}) => transport.close(force: force);
}
