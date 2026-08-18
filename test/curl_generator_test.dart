import 'package:assistive_touch_overlay/api_inspector.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

RequestOptions _options({
  String method = 'GET',
  String path = 'https://api.example.com/users',
  Map<String, dynamic>? headers,
  dynamic data,
}) {
  return RequestOptions(
    path: path,
    method: method,
    headers: headers ?? <String, dynamic>{},
    data: data,
  );
}

void main() {
  group('generateCurl', () {
    test('includes the uppercased method and quoted url', () {
      final curl = generateCurl(_options(method: 'post'));

      expect(curl, startsWith("curl -X 'POST'"));
      expect(curl, endsWith("'https://api.example.com/users'"));
    });

    test('renders headers as -H pairs and skips null values', () {
      final curl = generateCurl(_options(headers: <String, dynamic>{
        'Accept': 'application/json',
        'X-Empty': null,
      }));

      expect(curl, contains("-H 'Accept: application/json'"));
      expect(curl, isNot(contains('X-Empty')));
    });

    test('encodes a map body as json', () {
      final curl = generateCurl(
        _options(method: 'POST', data: <String, dynamic>{'name': 'ada'}),
      );

      expect(curl, contains(r'--data ' '\'{"name":"ada"}\''));
    });

    test('passes a string body through unchanged', () {
      final curl = generateCurl(_options(method: 'POST', data: 'raw-body'));

      expect(curl, contains("--data 'raw-body'"));
    });

    test('escapes single quotes POSIX-style', () {
      final curl = generateCurl(_options(method: 'POST', data: "it's"));

      expect(curl, contains(r"--data 'it'\''s'"));
    });

    test('summarises FormData fields and file keys', () {
      final form = FormData.fromMap(<String, dynamic>{
        'name': 'ada',
        'avatar': MultipartFile.fromString('bytes', filename: 'a.png'),
      });

      final curl = generateCurl(_options(method: 'POST', data: form));

      expect(curl, contains('"fields"'));
      expect(curl, contains('ada'));
      expect(curl, contains('avatar'));
    });

    test('omits an empty body', () {
      final curl = generateCurl(_options(method: 'POST', data: ''));

      expect(curl, isNot(contains('--data')));
    });

    test('redacts configured headers case-insensitively', () {
      final curl = generateCurl(
        _options(headers: <String, dynamic>{
          'Authorization': 'Bearer secret-token',
          'Accept': 'application/json',
        }),
        redactedHeaders: const {'authorization'},
      );

      expect(curl, contains("-H 'Authorization: $kRedactedValue'"));
      expect(curl, isNot(contains('secret-token')));
      expect(curl, contains("-H 'Accept: application/json'"));
    });

    test('redacts nothing by default', () {
      final curl = generateCurl(
        _options(headers: <String, dynamic>{'Authorization': 'Bearer abc'}),
      );

      expect(curl, contains('Bearer abc'));
    });
  });
}
