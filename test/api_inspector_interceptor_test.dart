import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:assistive_touch_overlay/api_inspector.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stand-in for a transport-level failure (no HTTP response at all).
class SocketFailure implements Exception {
  const SocketFailure();

  @override
  String toString() => 'SocketFailure: connection refused';
}

/// Adapter that answers every request with a canned [ResponseBody].
class _StubAdapter implements HttpClientAdapter {
  _StubAdapter({
    this.statusCode = 200,
    this.body = const <String, dynamic>{'ok': true},
    this.headers = const <String, List<String>>{},
    this.error,
  });

  final int statusCode;
  final dynamic body;
  final Map<String, List<String>> headers;
  final Object? error;

  RequestOptions? lastRequest;

  /// Completes as soon as a request reaches the adapter.
  final Completer<void> requestReceived = Completer<void>();

  /// When set, the adapter waits for this before answering.
  Completer<void>? gate;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    if (!requestReceived.isCompleted) requestReceived.complete();
    await gate?.future;
    if (error != null) throw error!;
    return ResponseBody.fromString(
      body is String ? body as String : jsonEncode(body),
      statusCode,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: [
          body is String
              ? Headers.textPlainContentType
              : Headers.jsonContentType
        ],
        ...headers,
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Dio _dio(HttpClientAdapter adapter, Interceptor interceptor) {
  final dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'))
    ..httpClientAdapter = adapter
    ..interceptors.add(interceptor);
  return dio;
}

void main() {
  group('ApiInspectorInterceptor', () {
    late ApiInspectorService service;

    setUp(() {
      service = ApiInspectorService();
      service.startRecording();
    });

    test('records a successful call with status and duration', () async {
      final dio = _dio(_StubAdapter(), ApiInspectorInterceptor(service));

      await dio.get<dynamic>('/users');

      final record = service.records.single;
      expect(record.method, 'GET');
      expect(record.url, 'https://api.example.com/users');
      expect(record.statusCode, 200);
      expect(record.duration, greaterThanOrEqualTo(Duration.zero));
      expect(record.curl, contains('https://api.example.com/users'));
      expect(record.errorMessage, isNull);
    });

    test('records an error response with message and stack trace', () async {
      final dio = _dio(
        _StubAdapter(statusCode: 503, body: <String, dynamic>{'e': 'down'}),
        ApiInspectorInterceptor(service),
      );

      await expectLater(
        dio.get<dynamic>('/down'),
        throwsA(isA<DioException>()),
      );

      final record = service.records.single;
      expect(record.statusCode, 503);
      expect(record.responseBody, <String, dynamic>{'e': 'down'});
      expect(record.errorMessage, isNotNull);
      expect(record.stackTrace, isNotNull);
    });

    test('records a transport failure with status 0 and no response headers',
        () async {
      final dio = _dio(
        _StubAdapter(error: const SocketFailure()),
        ApiInspectorInterceptor(service),
      );

      await expectLater(
        dio.get<dynamic>('/timeout'),
        throwsA(isA<DioException>()),
      );

      final record = service.records.single;
      expect(record.statusCode, 0);
      expect(record.responseHeaders, isEmpty);
      expect(record.errorMessage, isNotNull);
    });

    test('captures request and response headers', () async {
      final dio = _dio(
        _StubAdapter(headers: <String, List<String>>{
          'x-request-id': ['abc123'],
        }),
        ApiInspectorInterceptor(service, redactedHeaders: const {}),
      );

      await dio.get<dynamic>(
        '/users',
        options: Options(headers: <String, dynamic>{'X-Client': 'test'}),
      );

      final record = service.records.single;
      expect(record.requestHeaders['X-Client'], 'test');
      expect(record.responseHeaders['x-request-id'], ['abc123']);
    });

    test('redacts sensitive headers by default, in record and cURL', () async {
      final dio = _dio(
        _StubAdapter(headers: <String, List<String>>{
          'set-cookie': ['session=zzz'],
        }),
        ApiInspectorInterceptor(service),
      );

      await dio.get<dynamic>(
        '/users',
        options: Options(
          headers: <String, dynamic>{'Authorization': 'Bearer secret'},
        ),
      );

      final record = service.records.single;
      expect(record.requestHeaders['Authorization'], kRedactedValue);
      expect(record.responseHeaders['set-cookie'], [kRedactedValue]);
      expect(record.curl, isNot(contains('Bearer secret')));
      expect(record.curl, contains(kRedactedValue));
    });

    test('custom redaction set replaces the defaults', () async {
      final dio = _dio(
        _StubAdapter(),
        ApiInspectorInterceptor(service, redactedHeaders: const {'x-api-key'}),
      );

      await dio.get<dynamic>(
        '/users',
        options: Options(headers: <String, dynamic>{
          'X-Api-Key': 'k-123',
          'Authorization': 'Bearer secret',
        }),
      );

      final record = service.records.single;
      expect(record.requestHeaders['X-Api-Key'], kRedactedValue);
      expect(record.requestHeaders['Authorization'], 'Bearer secret');
    });

    test('truncates bodies larger than maxBodyLength', () async {
      final big = 'x' * 500;
      final dio = _dio(
        _StubAdapter(body: big),
        ApiInspectorInterceptor(service, maxBodyLength: 100),
      );

      await dio.post<dynamic>('/upload', data: big);

      final record = service.records.single;
      expect(record.requestBody, isA<String>());
      expect(record.requestBody as String, startsWith('x' * 100));
      expect(record.requestBody as String, contains('truncated, 500 bytes'));
      expect(record.responseBody as String, contains('truncated'));
    });

    test('keeps bodies within maxBodyLength untouched', () async {
      final dio = _dio(
        _StubAdapter(),
        ApiInspectorInterceptor(service, maxBodyLength: 1024),
      );

      await dio.post<dynamic>('/x', data: <String, dynamic>{'a': 1});

      expect(service.records.single.requestBody, <String, dynamic>{'a': 1});
    });

    test('records a call only once even with a duplicate interceptor',
        () async {
      final interceptor = ApiInspectorInterceptor(service);
      final dio = _dio(_StubAdapter(), interceptor)
        ..interceptors.add(ApiInspectorInterceptor(service));

      await dio.get<dynamic>('/users');

      expect(service.records, hasLength(1));
    });

    test('enabled: false is a pass-through', () async {
      final adapter = _StubAdapter();
      final dio =
          _dio(adapter, ApiInspectorInterceptor(service, enabled: false));

      final response = await dio.get<dynamic>('/users');

      expect(response.statusCode, 200);
      expect(service.records, isEmpty);
      expect(adapter.lastRequest, isNotNull);
    });

    test('does not record when the service is idle', () async {
      service.stopRecording();
      final dio = _dio(_StubAdapter(), ApiInspectorInterceptor(service));

      await dio.get<dynamic>('/users');

      expect(service.records, isEmpty);
    });

    test('accepts in-flight calls that finish after recording stopped',
        () async {
      final adapter = _StubAdapter()..gate = Completer<void>();
      final dio = _dio(adapter, ApiInspectorInterceptor(service));

      final pending = dio.get<dynamic>('/users');
      await adapter.requestReceived.future;
      service.stopRecording();
      adapter.gate!.complete();
      await pending;

      expect(service.records, hasLength(1));
    });
  });
}
