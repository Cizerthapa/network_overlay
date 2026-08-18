import 'package:assistive_touch_overlay/api_inspector.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

ApiCallRecord _record({int statusCode = 200}) => ApiCallRecord(
      id: '${DateTime.now().microsecondsSinceEpoch}',
      method: 'GET',
      url: 'https://example.com',
      curl: 'curl',
      statusCode: statusCode,
      timestamp: DateTime(2026, 1, 1),
      duration: Duration.zero,
    );

void main() {
  group('ApiInspectorController', () {
    test('starts idle', () {
      final controller = ApiInspectorController();
      addTearDown(controller.dispose);

      expect(controller.stateListenable.value, isA<ApiInspectorIdle>());
      expect(controller.isRecording, isFalse);
      expect(controller.isContinuous, isFalse);
    });

    test('toggleCapture moves Idle -> Recording', () {
      fakeAsync((async) {
        final controller = ApiInspectorController(recordingDurationSeconds: 5);
        addTearDown(controller.dispose);

        controller.toggleCapture();

        final state = controller.stateListenable.value;
        expect(state, isA<ApiInspectorRecording>());
        expect((state as ApiInspectorRecording).secondsLeft, 5);
        expect(state.isContinuous, isFalse);
        expect(controller.isRecording, isTrue);

        controller.reset();
        async.flushTimers();
      });
    });

    test('counts down and auto-stops at zero', () {
      fakeAsync((async) {
        final controller = ApiInspectorController(recordingDurationSeconds: 3);
        addTearDown(controller.dispose);

        controller.toggleCapture();

        async.elapse(const Duration(seconds: 1));
        expect(
          (controller.stateListenable.value as ApiInspectorRecording)
              .secondsLeft,
          2,
        );

        async.elapse(const Duration(seconds: 2));
        expect(controller.stateListenable.value, isA<ApiInspectorDone>());
        expect(controller.isRecording, isFalse);

        async.flushTimers();
      });
    });

    test('manual stop moves Recording -> Done with captured records', () {
      fakeAsync((async) {
        final service = ApiInspectorService();
        final controller = ApiInspectorController(
          service: service,
          recordingDurationSeconds: 30,
        );
        addTearDown(controller.dispose);

        controller.toggleCapture();
        service.record(_record());
        service.record(_record(statusCode: 500));
        controller.toggleCapture();

        final state = controller.stateListenable.value as ApiInspectorDone;
        expect(state.records, hasLength(2));
        expect(state.errorCount, 1);

        async.flushTimers();
      });
    });

    test('counts status 0 and >= 400 as errors while recording', () {
      fakeAsync((async) {
        final service = ApiInspectorService();
        final controller = ApiInspectorController(
          service: service,
          recordingDurationSeconds: 30,
        );
        addTearDown(controller.dispose);

        controller.toggleCapture();
        service.record(_record());
        service.record(_record(statusCode: 0));
        service.record(_record(statusCode: 404));
        async.elapse(const Duration(seconds: 1));

        final state = controller.stateListenable.value as ApiInspectorRecording;
        expect(state.count, 3);
        expect(state.errorCount, 2);

        controller.reset();
        async.flushTimers();
      });
    });

    test('continuous mode never auto-stops and tracks elapsed time', () {
      fakeAsync((async) {
        final controller = ApiInspectorController(recordingDurationSeconds: 0);
        addTearDown(controller.dispose);

        expect(controller.isContinuous, isTrue);

        controller.toggleCapture();
        async.elapse(const Duration(seconds: 7));

        final state = controller.stateListenable.value as ApiInspectorRecording;
        expect(state.isContinuous, isTrue);
        expect(state.secondsLeft, 0);
        expect(state.elapsedSeconds, 7);

        async.elapse(const Duration(minutes: 5));
        expect(controller.stateListenable.value, isA<ApiInspectorRecording>());

        controller.toggleCapture();
        expect(controller.stateListenable.value, isA<ApiInspectorDone>());

        async.flushTimers();
      });
    });

    test('reset() returns to Idle and cancels the timer', () {
      fakeAsync((async) {
        final controller = ApiInspectorController(recordingDurationSeconds: 5);
        addTearDown(controller.dispose);

        controller.toggleCapture();
        controller.reset();

        expect(controller.stateListenable.value, isA<ApiInspectorIdle>());
        expect(controller.isRecording, isFalse);

        async.elapse(const Duration(seconds: 30));
        expect(controller.stateListenable.value, isA<ApiInspectorIdle>());
      });
    });

    test('overlay visibility toggles', () {
      final controller = ApiInspectorController();
      addTearDown(controller.dispose);

      expect(controller.overlayVisibleListenable.value, isFalse);
      controller.toggleOverlayVisible();
      expect(controller.overlayVisibleListenable.value, isTrue);
      controller.setOverlayVisible(false);
      expect(controller.overlayVisibleListenable.value, isFalse);
    });
  });
}
