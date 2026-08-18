import 'package:assistive_touch_overlay/api_inspector.dart';
import 'package:flutter_test/flutter_test.dart';

ApiCallRecord _record(String id) => ApiCallRecord(
      id: id,
      method: 'GET',
      url: 'https://example.com/$id',
      curl: 'curl',
      statusCode: 200,
      timestamp: DateTime(2026, 1, 1),
      duration: Duration.zero,
    );

void main() {
  group('ApiInspectorService', () {
    test('ignores records while idle', () {
      final service = ApiInspectorService();

      service.record(_record('1'));

      expect(service.records, isEmpty);
      expect(service.isRecording, isFalse);
      expect(service.activeSessionId, isNull);
    });

    test('records while recording and exposes a session id', () {
      final service = ApiInspectorService();

      service.startRecording();
      expect(service.isRecording, isTrue);
      expect(service.activeSessionId, isNotNull);

      service.record(_record('1'));
      expect(service.records, hasLength(1));
    });

    test('startRecording clears previous records and bumps the session', () {
      final service = ApiInspectorService();

      service.startRecording();
      final firstSession = service.activeSessionId;
      service.record(_record('1'));
      service.stopRecording();

      service.startRecording();
      expect(service.records, isEmpty);
      expect(service.activeSessionId, isNot(firstSession));
    });

    test('accepts late in-flight records from the stopped session', () {
      final service = ApiInspectorService();

      service.startRecording();
      final sessionId = service.activeSessionId;
      service.stopRecording();

      service.record(_record('late'), sessionId: sessionId);

      expect(service.records.single.id, 'late');
    });

    test('rejects records from a stale session', () {
      final service = ApiInspectorService();

      service.startRecording();
      final staleSession = service.activeSessionId;
      service.stopRecording();
      service.startRecording();
      service.stopRecording();

      service.record(_record('stale'), sessionId: staleSession);

      expect(service.records, isEmpty);
    });

    test('clear() removes all records', () {
      final service = ApiInspectorService();

      service.startRecording();
      service.record(_record('1'));
      service.clear();

      expect(service.records, isEmpty);
    });

    test('evicts the oldest record once maxRecords is reached', () {
      final service = ApiInspectorService(maxRecords: 3);

      service.startRecording();
      for (var i = 1; i <= 5; i++) {
        service.record(_record('$i'));
      }

      expect(service.records.map((r) => r.id).toList(), ['3', '4', '5']);
    });

    test('maxRecords <= 0 keeps every record', () {
      final service = ApiInspectorService(maxRecords: 0);

      service.startRecording();
      for (var i = 0; i < 50; i++) {
        service.record(_record('$i'));
      }

      expect(service.records, hasLength(50));
    });

    test('records view is unmodifiable', () {
      final service = ApiInspectorService();
      service.startRecording();
      service.record(_record('1'));

      expect(() => service.records.add(_record('2')), throwsUnsupportedError);
    });
  });
}
