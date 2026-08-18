import 'dart:async';

import 'package:flutter/material.dart';

import 'api_call_record.dart';
import 'api_inspector_service.dart';
import 'ui/api_calls_list_screen.dart';

/// Base type for API inspector UI state.
sealed class ApiInspectorState {
  const ApiInspectorState();
}

/// Inspector is idle (not recording and no completed results).
class ApiInspectorIdle extends ApiInspectorState {
  /// Creates an [ApiInspectorIdle] state.
  const ApiInspectorIdle();
}

/// Inspector is currently recording calls.
///
/// Recording either runs for a limited time window (countdown, see
/// [secondsLeft]) or continuously until stopped (see [isContinuous]).
class ApiInspectorRecording extends ApiInspectorState {
  /// Creates an [ApiInspectorRecording] state.
  const ApiInspectorRecording({
    required this.secondsLeft,
    required this.count,
    required this.errorCount,
    this.isContinuous = false,
    this.elapsedSeconds = 0,
  });

  /// Seconds remaining in the current capture window. Always `0` when
  /// [isContinuous] is true.
  final int secondsLeft;

  /// Whether this session records until stopped manually (no countdown).
  final bool isContinuous;

  /// Seconds elapsed since the session started.
  final int elapsedSeconds;

  /// Number of calls captured so far in this session.
  final int count;

  /// Number of error responses (status 0 or >= 400) captured so far.
  final int errorCount;
}

/// Inspector has finished recording and has captured [records].
class ApiInspectorDone extends ApiInspectorState {
  /// Creates an [ApiInspectorDone] state with the given [records].
  const ApiInspectorDone(this.records, {required this.errorCount});

  /// All calls captured during the completed session.
  final List<ApiCallRecord> records;

  /// Number of error responses (status 0 or >= 400) in [records].
  final int errorCount;
}

/// Coordinates the API inspector capture window and navigation to the UI.
///
/// This controller is UI-framework-friendly (ValueNotifiers) and intentionally
/// light on dependencies. Pair it with:
/// - [ApiInspectorService] as the in-memory store
/// - [ApiInspectorInterceptor] to collect Dio traffic
/// - [ApiInspectorOverlay] to render the floating bubble
///
/// When [ApiInspectorOverlay] is placed inside [MaterialApp]'s `builder`
/// (the recommended pattern), its context sits above the Navigator and cannot
/// be used for navigation. Pass the same [navigatorKey] you give to
/// [MaterialApp] so the controller can reach the Navigator directly:
///
/// ```dart
/// final _navigatorKey = GlobalKey<NavigatorState>();
/// final controller = ApiInspectorController(navigatorKey: _navigatorKey);
///
/// MaterialApp(
///   navigatorKey: _navigatorKey,
///   builder: (context, child) => Stack(children: [
///     if (child != null) child,
///     ApiInspectorOverlay(controller: controller),
///   ]),
/// )
/// ```
class ApiInspectorController {
  /// Creates an [ApiInspectorController].
  ///
  /// [service] defaults to a new [ApiInspectorService] when omitted.
  ///
  /// Provide [navigatorKey] (the same key passed to [MaterialApp]) when the
  /// overlay is placed inside [MaterialApp]'s `builder` — that context is
  /// above the Navigator and cannot push routes on its own.
  ///
  /// [recordingDurationSeconds] controls the capture window. A positive value
  /// runs a countdown and auto-stops at zero; `0` or a negative value enables
  /// continuous mode, where recording runs until the bubble is tapped again.
  ApiInspectorController({
    ApiInspectorService? service,
    this.navigatorKey,
    this.recordingDurationSeconds = 20,
    this.tickInterval = const Duration(seconds: 1),
    bool overlayVisible = false,
    this.initialPosition = const Offset(-20, 200),
  })  : _service = service ?? ApiInspectorService(),
        overlayVisibleListenable = ValueNotifier<bool>(overlayVisible),
        stateListenable =
            ValueNotifier<ApiInspectorState>(const ApiInspectorIdle());

  final ApiInspectorService _service;

  /// Optional navigator key, required when [ApiInspectorOverlay] is placed
  /// inside [MaterialApp]'s `builder` (whose context is above the Navigator).
  /// Pass the same key to [MaterialApp.navigatorKey].
  final GlobalKey<NavigatorState>? navigatorKey;

  /// How many seconds a capture session lasts before auto-stopping.
  ///
  /// Set to `0` (or a negative value) for **continuous mode**: there is no
  /// countdown and recording only ends on [toggleCapture] (bubble tap) or
  /// [reset].
  final int recordingDurationSeconds;

  /// Whether capture sessions run until stopped manually instead of
  /// auto-stopping after [recordingDurationSeconds].
  bool get isContinuous => recordingDurationSeconds <= 0;

  /// How often the recording state is updated with elapsed time / call counts.
  final Duration tickInterval;

  /// Initial position of the floating overlay bubble.
  final Offset initialPosition;

  /// Notifies listeners when overlay visibility changes.
  final ValueNotifier<bool> overlayVisibleListenable;

  /// Notifies listeners when the inspector state transitions.
  final ValueNotifier<ApiInspectorState> stateListenable;

  Timer? _timer;
  int _secondsLeft = 0;
  int _remainingMs = 0;
  int _elapsedMs = 0;

  /// Whether a capture session is currently active.
  bool get isRecording => _service.isRecording;

  /// Immutable snapshot of all captured records.
  List<ApiCallRecord> get records => _service.records;

  /// Disposes the controller and cancels internal timers.
  void dispose() {
    _timer?.cancel();
    overlayVisibleListenable.dispose();
    stateListenable.dispose();
  }

  /// Controls whether the overlay bubble is visible.
  void setOverlayVisible(bool value) {
    overlayVisibleListenable.value = value;
  }

  /// Toggles overlay bubble visibility.
  void toggleOverlayVisible() {
    overlayVisibleListenable.value = !overlayVisibleListenable.value;
  }

  /// Starts a capture when idle/done, and stops a capture when recording.
  void toggleCapture() {
    final state = stateListenable.value;
    if (state is ApiInspectorIdle || state is ApiInspectorDone) {
      _startRecording();
    } else if (state is ApiInspectorRecording) {
      _stopRecording();
    }
  }

  /// Stops capture (if any) and returns to idle.
  void reset() {
    _timer?.cancel();
    _service.stopRecording();
    stateListenable.value = const ApiInspectorIdle();
  }

  /// Recommended handler for bubble tap.
  ///
  /// - If capture is done, opens the calls list screen.
  /// - Otherwise, toggles capture. Auto-navigation on Recording→Done is
  ///   handled by [ApiInspectorOverlay]'s state listener (covers both
  ///   manual stop and timer-based auto-stop).
  void onBubbleTap(BuildContext context) {
    final state = stateListenable.value;
    if (state is ApiInspectorDone) {
      _openCallsScreen(context, state.records);
      return;
    }
    toggleCapture();
  }

  void _startRecording() {
    _service.startRecording();
    _elapsedMs = 0;
    _remainingMs = isContinuous ? 0 : recordingDurationSeconds * 1000;
    _secondsLeft = isContinuous ? 0 : recordingDurationSeconds;
    _emitRecording();

    _timer?.cancel();
    _timer = Timer.periodic(tickInterval, (_) {
      final tickMs =
          tickInterval.inMilliseconds <= 0 ? 1 : tickInterval.inMilliseconds;
      _elapsedMs += tickMs;

      if (isContinuous) {
        // No countdown: ticks only refresh elapsed time and call counts.
        _emitRecording();
        return;
      }

      _remainingMs -= tickMs;
      if (_remainingMs < 0) {
        _remainingMs = 0;
      }
      _secondsLeft = (_remainingMs / 1000).ceil();
      if (_secondsLeft <= 0) {
        _stopRecording();
      } else {
        _emitRecording();
      }
    });
  }

  void _stopRecording() {
    _timer?.cancel();
    _service.stopRecording();
    stateListenable.value = ApiInspectorDone(
      _service.records,
      errorCount: _countErrors(_service.records),
    );
  }

  void _emitRecording() {
    final records = _service.records;
    stateListenable.value = ApiInspectorRecording(
      secondsLeft: _secondsLeft,
      count: records.length,
      errorCount: _countErrors(records),
      isContinuous: isContinuous,
      elapsedSeconds: _elapsedMs ~/ 1000,
    );
  }

  int _countErrors(List<ApiCallRecord> records) {
    return records
        .where((r) => r.statusCode == 0 || r.statusCode >= 400)
        .length;
  }

  void _openCallsScreen(BuildContext context, List<ApiCallRecord> records) {
    final nav = navigatorKey?.currentState ??
        Navigator.of(context, rootNavigator: true);
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => ApiCallsListScreen(controller: this, records: records),
      ),
    );
  }
}
