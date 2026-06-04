import 'package:flutter/material.dart';

import '../api_call_record.dart';
import '../api_inspector_controller.dart';
import 'api_call_detail_screen.dart';

/// Screen that displays a list of captured [ApiCallRecord]s.
///
/// Tapping a row opens [ApiCallDetailScreen]. The app-bar provides a "Clear"
/// action that resets the controller and pops this route.
class ApiCallsListScreen extends StatelessWidget {
  /// Creates an [ApiCallsListScreen].
  const ApiCallsListScreen({
    super.key,
    required this.controller,
    required this.records,
  });

  /// The controller used to reset capture state.
  final ApiInspectorController controller;

  /// The records to display.
  final List<ApiCallRecord> records;

  static const _bg = Color(0xFF0D1117);
  static const _surface = Color(0xFF161B22);
  static const _card = Color(0xFF21262D);
  static const _border = Color(0xFF30363D);
  static const _textPrimary = Color(0xFFE6EDF3);
  static const _textSecondary = Color(0xFF8B949E);
  static const _textMuted = Color(0xFF484F58);

  bool _isError(int code) => code == 0 || code >= 400;

  Color _statusColor(int code) {
    if (code == 0 || code >= 500) return const Color(0xFFF85149);
    if (code >= 400) return const Color(0xFFD29922);
    if (code >= 300) return const Color(0xFF388BFD);
    if (code >= 200) return const Color(0xFF3FB950);
    return _textSecondary;
  }

  Color _methodColor(String method) => switch (method.toUpperCase()) {
        'GET' => const Color(0xFF388BFD),
        'POST' => const Color(0xFF3FB950),
        'PUT' => const Color(0xFFD29922),
        'DELETE' => const Color(0xFFF85149),
        'PATCH' => const Color(0xFFDB61A2),
        _ => _textSecondary,
      };

  @override
  Widget build(BuildContext context) {
    final errorCount = records.where((r) => _isError(r.statusCode)).length;
    final successCount = records.length - errorCount;

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _surface,
        foregroundColor: _textPrimary,
        elevation: 0,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: _border),
        ),
        title: const Text(
          'Network Inspector',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: _textPrimary,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(
              Icons.delete_outline,
              size: 20,
              color: Color(0xFFF85149),
            ),
            tooltip: 'Clear & close',
            onPressed: () {
              controller.reset();
              Navigator.of(context).pop();
            },
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: records.isEmpty
          ? _emptyState()
          : Column(
              children: [
                _statsBar(records.length, errorCount, successCount),
                Expanded(child: _list(context)),
              ],
            ),
    );
  }

  Widget _emptyState() {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.wifi_tethering_off, size: 52, color: _textMuted),
          SizedBox(height: 16),
          Text(
            'No requests captured',
            style: TextStyle(
              color: _textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: 6),
          Text(
            'Tap the bubble to start recording',
            style: TextStyle(color: _textSecondary, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _statsBar(int total, int errors, int success) {
    return Container(
      color: _surface,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          _chip('$total TOTAL', _textSecondary),
          const SizedBox(width: 8),
          _chip('$success OK', Color(0xFF3FB950)),
          if (errors > 0) ...[
            const SizedBox(width: 8),
            _chip('$errors ERR', Color(0xFFF85149)),
          ],
        ],
      ),
    );
  }

  Widget _chip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _list(BuildContext context) {
    return ListView.separated(
      padding: EdgeInsets.zero,
      itemCount: records.length,
      separatorBuilder: (_, __) => Container(height: 1, color: _border),
      itemBuilder: (context, index) {
        final r = records[index];
        final mc = _methodColor(r.method);
        final sc = _statusColor(r.statusCode);
        final uri = Uri.tryParse(r.url) ?? Uri();

        return Material(
          color: _card,
          child: InkWell(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ApiCallDetailScreen(record: r),
              ),
            ),
            splashColor: Colors.white.withValues(alpha: 0.04),
            highlightColor: Colors.white.withValues(alpha: 0.02),
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              child: Row(
                children: [
                  Container(
                    width: 52,
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    decoration: BoxDecoration(
                      color: mc.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: mc.withValues(alpha: 0.3)),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      r.method,
                      style: TextStyle(
                        color: mc,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          uri.path.isEmpty ? '/' : uri.path,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: _textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            fontFamily: 'monospace',
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          uri.host,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: _textMuted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: sc.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          r.statusCode == 0 ? 'ERR' : '${r.statusCode}',
                          style: TextStyle(
                            color: sc,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${r.duration.inMilliseconds}ms',
                        style: const TextStyle(
                          color: _textSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 6),
                  const Icon(
                    Icons.chevron_right,
                    size: 16,
                    color: _textMuted,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
