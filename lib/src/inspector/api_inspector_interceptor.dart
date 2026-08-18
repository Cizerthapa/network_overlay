import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'api_call_record.dart';
import 'api_inspector_service.dart';
import 'util/curl_generator.dart';

/// Default header names whose values are redacted before being stored.
const Set<String> kDefaultRedactedHeaders = <String>{
  'authorization',
  'cookie',
  'set-cookie',
};

/// Dio interceptor that records requests/responses/errors into an
/// [ApiInspectorService].
///
/// Acts as a transparent pass-through in release mode by default so it adds
/// zero overhead to production builds. Pair this with
/// [ApiInspectorOverlay] + [ApiInspectorController] to get a tap-driven
/// capture UI.
class ApiInspectorInterceptor extends Interceptor {
  /// Creates an [ApiInspectorInterceptor] backed by [inspector].
  ///
  /// [enabled] forces the interceptor on or off. When omitted it defaults to
  /// `!kReleaseMode` — i.e. active in debug/profile builds only. Pass
  /// `enabled: true` to keep the inspector working in a release QA build.
  ///
  /// [maxBodyLength] caps how much of a request/response body is retained: a
  /// body whose stringified form is longer is stored as a truncated string
  /// with a `… (truncated, N bytes total)` marker.
  ///
  /// [redactedHeaders] are matched case-insensitively; their values are
  /// replaced with [kRedactedValue] in stored headers and in the generated
  /// cURL. Pass an empty set to disable redaction.
  ApiInspectorInterceptor(
    this._inspector, {
    bool? enabled,
    this.maxBodyLength = 100 * 1024,
    this.redactedHeaders = kDefaultRedactedHeaders,
  }) : enabled = enabled ?? !kReleaseMode;

  static const String _kStopwatchKey = '_inspectorStopwatch';
  static const String _kSessionIdKey = '_inspectorSessionId';
  static const String _kRecordedKey = '_inspectorRecorded';

  final ApiInspectorService _inspector;

  /// Whether this interceptor records traffic at all. When `false` every hook
  /// is a plain pass-through.
  final bool enabled;

  /// Maximum stringified body length kept per record, or `<= 0` for unbounded.
  final int maxBodyLength;

  /// Header names (case-insensitive) whose values are redacted when stored.
  final Set<String> redactedHeaders;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (!enabled) {
      return super.onRequest(options, handler);
    }
    options.extra[_kStopwatchKey] = Stopwatch()..start();
    options.extra[_kSessionIdKey] = _inspector.activeSessionId;
    super.onRequest(options, handler);
  }

  @override
  void onResponse(
      Response<dynamic> response, ResponseInterceptorHandler handler) {
    if (enabled) {
      _recordResponse(response);
    }
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    if (enabled) {
      _recordError(err);
    }
    handler.next(err);
  }

  void _recordResponse(Response<dynamic> response) {
    final options = response.requestOptions;
    if (options.extra[_kRecordedKey] == true) return;

    final stopwatch = options.extra[_kStopwatchKey] as Stopwatch?;
    final int? sessionId = options.extra[_kSessionIdKey] as int?;
    if (stopwatch == null) return;
    stopwatch.stop();

    final now = DateTime.now();
    _inspector.record(
      ApiCallRecord(
        id: '${now.microsecondsSinceEpoch}',
        method: options.method,
        url: options.uri.toString(),
        curl: generateCurl(options, redactedHeaders: redactedHeaders),
        statusCode: response.statusCode ?? 0,
        timestamp: now,
        duration: stopwatch.elapsed,
        requestBody: _boundBody(options.data),
        responseBody: _boundBody(response.data),
        requestHeaders: _requestHeaders(options),
        responseHeaders: _responseHeaders(response.headers),
      ),
      sessionId: sessionId,
    );

    options.extra[_kRecordedKey] = true;
  }

  void _recordError(DioException err) {
    final options = err.requestOptions;
    if (options.extra[_kRecordedKey] == true) return;

    final stopwatch = options.extra[_kStopwatchKey] as Stopwatch?;
    final int? sessionId = options.extra[_kSessionIdKey] as int?;
    if (stopwatch == null) return;
    stopwatch.stop();

    final now = DateTime.now();
    _inspector.record(
      ApiCallRecord(
        id: '${now.microsecondsSinceEpoch}',
        method: options.method,
        url: options.uri.toString(),
        curl: generateCurl(options, redactedHeaders: redactedHeaders),
        statusCode: err.response?.statusCode ?? 0,
        timestamp: now,
        duration: stopwatch.elapsed,
        requestBody: _boundBody(options.data),
        responseBody: _boundBody(err.response?.data ??
            (err.message != null
                ? <String, dynamic>{'message': err.message}
                : null)),
        requestHeaders: _requestHeaders(options),
        responseHeaders: _responseHeaders(err.response?.headers),
        errorMessage: err.error?.toString() ?? err.message,
        stackTrace: err.stackTrace.toString(),
      ),
      sessionId: sessionId,
    );

    options.extra[_kRecordedKey] = true;
  }

  Map<String, String> _requestHeaders(RequestOptions options) {
    final result = <String, String>{};
    options.headers.forEach((key, value) {
      if (value == null) return;
      result[key] = _isRedacted(key) ? kRedactedValue : '$value';
    });
    return result;
  }

  Map<String, List<String>> _responseHeaders(Headers? headers) {
    if (headers == null) return const <String, List<String>>{};
    final result = <String, List<String>>{};
    headers.forEach((key, values) {
      result[key] = _isRedacted(key)
          ? List<String>.filled(values.length, kRedactedValue)
          : List<String>.from(values);
    });
    return result;
  }

  bool _isRedacted(String header) {
    final lower = header.toLowerCase();
    return redactedHeaders.any((h) => h.toLowerCase() == lower);
  }

  /// Returns [data] unchanged when it fits within [maxBodyLength], otherwise a
  /// truncated string marker so large payloads are not pinned in memory.
  dynamic _boundBody(dynamic data) {
    if (data == null || maxBodyLength <= 0) return data;
    if (data is FormData) return data;

    final String text;
    if (data is String) {
      text = data;
    } else {
      try {
        text = jsonEncode(data);
      } catch (_) {
        return data;
      }
    }
    if (text.length <= maxBodyLength) return data;
    return '${text.substring(0, maxBodyLength)}'
        '… (truncated, ${text.length} bytes total)';
  }
}
