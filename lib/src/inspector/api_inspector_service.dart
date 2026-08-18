import 'api_call_record.dart';

/// Holds recorded [ApiCallRecord]s during a capture session.
///
/// Record accumulation is guarded by [isRecording] so there is minimal overhead
/// when the inspector is not active.
class ApiInspectorService {
  /// Creates an [ApiInspectorService].
  ///
  /// [maxRecords] caps how many records are kept in memory. Once the cap is
  /// reached, the oldest record is dropped for every new one recorded. Pass a
  /// value `<= 0` to keep every record (unbounded).
  ApiInspectorService({this.maxRecords = 200});

  /// Maximum number of records kept in memory, or `<= 0` for unbounded.
  final int maxRecords;

  bool _isRecording = false;
  int _sessionId = 0;
  final List<ApiCallRecord> _records = [];

  /// Whether a capture session is currently active.
  bool get isRecording => _isRecording;

  /// Active session id, or `null` when not recording.
  int? get activeSessionId => _isRecording ? _sessionId : null;

  /// Immutable view of captured records.
  List<ApiCallRecord> get records => List.unmodifiable(_records);

  /// Starts a new recording session and clears any previously captured records.
  void startRecording() {
    _sessionId++;
    _isRecording = true;
    _records.clear();
  }

  /// Stops the current recording session without clearing records.
  void stopRecording() {
    _isRecording = false;
  }

  /// Clears all captured records.
  void clear() {
    _records.clear();
  }

  /// No-ops instantly if [isRecording] is false.
  ///
  /// If [sessionId] is supplied, records from that session are still accepted
  /// even after [stopRecording] is called. This ensures in-flight requests
  /// started during capture are not dropped.
  ///
  /// When [maxRecords] is reached, the oldest record is evicted first.
  void record(ApiCallRecord record, {int? sessionId}) {
    final shouldRecordByLiveState = _isRecording;
    final shouldRecordBySession = sessionId != null && sessionId == _sessionId;
    if (!shouldRecordByLiveState && !shouldRecordBySession) {
      return;
    }
    _records.add(record);
    if (maxRecords > 0) {
      while (_records.length > maxRecords) {
        _records.removeAt(0);
      }
    }
  }
}
