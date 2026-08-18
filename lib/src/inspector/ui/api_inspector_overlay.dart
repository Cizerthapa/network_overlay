import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../assistive_touch_overlay.dart';
import '../api_call_record.dart';
import '../api_inspector_controller.dart';
import 'api_calls_list_screen.dart';

/// Drop-in overlay that shows/hides based on [ApiInspectorController].
///
/// Usage (recommended):
/// ```dart
/// final controller = ApiInspectorController();
///
/// MaterialApp(
///   builder: (context, child) {
///     return Stack(
///       children: [
///         if (child != null) child,
///         ApiInspectorOverlay(controller: controller),
///       ],
///     );
///   },
/// )
/// ```
class ApiInspectorOverlay extends StatefulWidget {
  /// Creates an [ApiInspectorOverlay].
  const ApiInspectorOverlay({
    super.key,
    required this.controller,
    this.bubbleSize = 60.0,
    this.edgePadding = -20.0,
    this.showSecondsInLabel = true,
    this.showRequestCountInLabel = true,
    this.showDoneErrorCountInLabel = true,
    this.showRecordingBadge = true,
    this.showRecordingErrorCountInBadge = true,
    this.badgeDiameter = 16.0,
    this.enabled,
  });

  /// The controller that drives overlay visibility and state.
  final ApiInspectorController controller;

  /// Diameter of the floating bubble in logical pixels.
  final double bubbleSize;

  /// Edge padding passed to the underlying [AssistiveTouchOverlay].
  final double edgePadding;

  /// When true, the remaining-seconds countdown is shown inside the bubble
  /// while recording.
  final bool showSecondsInLabel;

  /// When true, the captured request count is shown inside the bubble while
  /// recording.
  final bool showRequestCountInLabel;

  /// When true, the error count is shown inside the bubble after recording
  /// finishes.
  final bool showDoneErrorCountInLabel;

  /// Shows a small badge while recording (top-right of the bubble).
  final bool showRecordingBadge;

  /// When recording, show error count inside the badge if > 0.
  final bool showRecordingErrorCountInBadge;

  /// Diameter of the recording badge in logical pixels.
  final double badgeDiameter;

  /// Forces the overlay on or off. Defaults to `!kReleaseMode`, so the bubble
  /// never renders in production builds. Pass `true` alongside
  /// `ApiInspectorInterceptor(enabled: true)` for release QA builds.
  final bool? enabled;

  @override
  State<ApiInspectorOverlay> createState() => _ApiInspectorOverlayState();
}

class _ApiInspectorOverlayState extends State<ApiInspectorOverlay> {
  ApiInspectorState? _prevState;

  @override
  void initState() {
    super.initState();
    _prevState = widget.controller.stateListenable.value;
    widget.controller.stateListenable.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    widget.controller.stateListenable.removeListener(_onStateChanged);
    super.dispose();
  }

  void _onStateChanged() {
    final prev = _prevState;
    final curr = widget.controller.stateListenable.value;
    _prevState = curr;
    if (prev is ApiInspectorRecording && curr is ApiInspectorDone) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final nav = widget.controller.navigatorKey?.currentState ??
            Navigator.of(context, rootNavigator: true);
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) => ApiCallsListScreen(
              controller: widget.controller,
              records: curr.records,
            ),
          ),
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!(widget.enabled ?? !kReleaseMode)) return const SizedBox.shrink();

    return ValueListenableBuilder<bool>(
      valueListenable: widget.controller.overlayVisibleListenable,
      builder: (context, visible, _) {
        if (!visible) return const SizedBox.shrink();

        return ValueListenableBuilder<ApiInspectorState>(
          valueListenable: widget.controller.stateListenable,
          builder: (context, state, __) {
            final isRecording = state is ApiInspectorRecording;
            final isDone = state is ApiInspectorDone;

            final errorCount = switch (state) {
              final ApiInspectorRecording r => r.errorCount,
              final ApiInspectorDone d => d.errorCount,
              _ => 0,
            };

            final List<ApiCallRecord> doneRecords =
                state is ApiInspectorDone ? state.records : const [];
            final bool hasFatal = isDone &&
                doneRecords
                    .any((r) => r.statusCode == 0 || r.statusCode >= 500);

            final Color bg = isRecording
                ? Colors.red.shade600
                : isDone
                    ? (errorCount > 0
                        ? (hasFatal
                            ? Colors.red.shade600
                            : Colors.orange.shade700)
                        : Colors.green.shade600)
                    : const Color(0xFF2C3E50);

            final Widget bubbleChild = switch (state) {
              ApiInspectorIdle() => const Icon(
                  Icons.wifi_tethering,
                  color: Colors.white,
                  size: 24,
                ),
              ApiInspectorRecording(
                :final secondsLeft,
                :final count,
                :final isContinuous,
                :final elapsedSeconds,
              ) =>
                _recordingChild(
                  secondsLeft,
                  count,
                  isContinuous: isContinuous,
                  elapsedSeconds: elapsedSeconds,
                ),
              ApiInspectorDone(:final records, :final errorCount) =>
                _doneChild(records.length, errorCount),
            };

            return AssistiveTouchOverlay(
              bubbleSize: widget.bubbleSize,
              edgePadding: widget.edgePadding,
              initialPosition: widget.controller.initialPosition,
              isPulsing: isRecording,
              onTap: () => widget.controller.onBubbleTap(context),
              builder: (context, pulseAnimation) {
                final bubbleCore = _Bubble(
                  size: widget.bubbleSize,
                  bg: bg,
                  child: bubbleChild,
                );

                Widget bubble = bubbleCore;
                if (widget.showRecordingBadge && isRecording) {
                  bubble = Stack(
                    clipBehavior: Clip.none,
                    children: [
                      bubbleCore,
                      Positioned(
                        right: -2,
                        top: -2,
                        child: _RecordingBadge(
                          diameter: widget.badgeDiameter,
                          errorCount: errorCount,
                          showErrorCount: widget.showRecordingErrorCountInBadge,
                          isFatal: hasFatal,
                        ),
                      ),
                    ],
                  );
                }

                if (isRecording) {
                  bubble =
                      ScaleTransition(scale: pulseAnimation, child: bubble);
                }
                return bubble;
              },
            );
          },
        );
      },
    );
  }

  Widget _recordingChild(
    int secondsLeft,
    int count, {
    required bool isContinuous,
    required int elapsedSeconds,
  }) {
    final hasSec = widget.showSecondsInLabel;
    final hasCount = widget.showRequestCountInLabel;

    if (!hasSec && !hasCount) {
      return const Text(
        'REC',
        style: TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.5,
        ),
      );
    }

    return Semantics(
      label: isContinuous
          ? 'Recording continuously, tap to stop'
          : 'Recording, $secondsLeft seconds left',
      button: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasSec)
            Text(
              isContinuous ? _elapsedLabel(elapsedSeconds) : '${secondsLeft}s',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w800,
                height: 1.1,
              ),
            ),
          if (isContinuous && !hasCount)
            Text(
              'tap to stop',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.72),
                fontSize: 8,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
          if (hasCount)
            Text(
              '$count req',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.72),
                fontSize: 9,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
        ],
      ),
    );
  }

  /// Formats elapsed seconds as `m:ss` for the continuous-mode label.
  String _elapsedLabel(int elapsedSeconds) {
    final minutes = elapsedSeconds ~/ 60;
    final seconds = (elapsedSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  Widget _doneChild(int total, int errorCount) {
    final showErrors = widget.showDoneErrorCountInLabel && errorCount > 0;

    if (showErrors) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$errorCount err',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              height: 1.1,
            ),
          ),
          Text(
            '/ $total',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.65),
              fontSize: 9,
              fontWeight: FontWeight.w600,
              height: 1.3,
            ),
          ),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.check_circle_outline, color: Colors.white, size: 18),
        Text(
          '$total',
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.85),
            fontSize: 10,
            fontWeight: FontWeight.w700,
            height: 1.2,
          ),
        ),
      ],
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.size, required this.bg, required this.child});

  final double size;
  final Color bg;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final lighter = Color.lerp(bg, Colors.white, 0.15)!;
    final darker = Color.lerp(bg, Colors.black, 0.35)!;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [lighter, darker],
        ),
        boxShadow: [
          BoxShadow(
            color: bg.withValues(alpha: 0.6),
            blurRadius: 20,
            spreadRadius: 0,
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.4),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.22),
          width: 1.5,
        ),
      ),
      child: Center(child: child),
    );
  }
}

class _RecordingBadge extends StatelessWidget {
  const _RecordingBadge({
    required this.diameter,
    required this.errorCount,
    required this.showErrorCount,
    required this.isFatal,
  });

  final double diameter;
  final int errorCount;
  final bool showErrorCount;
  final bool isFatal;

  @override
  Widget build(BuildContext context) {
    final shouldShowCount = showErrorCount && errorCount > 0;
    final bg = shouldShowCount
        ? (isFatal ? Colors.red.shade700 : Colors.orange.shade800)
        : Colors.red.shade700;

    return Container(
      width: diameter,
      height: diameter,
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: bg.withValues(alpha: 0.5),
            blurRadius: 6,
            spreadRadius: 0,
          ),
        ],
      ),
      alignment: Alignment.center,
      child: shouldShowCount
          ? Text(
              errorCount > 99 ? '99+' : '$errorCount',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 9,
                fontWeight: FontWeight.w800,
                height: 1.0,
              ),
              textAlign: TextAlign.center,
            )
          : const SizedBox.shrink(),
    );
  }
}
