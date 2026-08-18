import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api_call_record.dart';

/// Detail screen for a single [ApiCallRecord].
///
/// Displays chips for HTTP method, status code, and duration, plus expandable
/// sections for the URL, cURL command, request body, response body, and (if
/// present) the error message and stack trace. App-bar actions allow copying
/// the cURL command and stack trace to the clipboard.
class ApiCallDetailScreen extends StatelessWidget {
  /// Creates an [ApiCallDetailScreen] for [record].
  const ApiCallDetailScreen({super.key, required this.record});

  /// The captured API call to display.
  final ApiCallRecord record;

  static const _bg = Color(0xFF0D1117);
  static const _surface = Color(0xFF161B22);
  static const _card = Color(0xFF21262D);
  static const _codeBlock = Color(0xFF090D12);
  static const _border = Color(0xFF30363D);
  static const _textPrimary = Color(0xFFE6EDF3);
  static const _textSecondary = Color(0xFF8B949E);
  static const _codeText = Color(0xFFCDD9E5);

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

  String _prettyJson(dynamic data) {
    try {
      if (data == null) return '—';
      if (data is String) {
        if (data.trim().isEmpty) return '—';
        try {
          return const JsonEncoder.withIndent('  ').convert(jsonDecode(data));
        } catch (_) {
          return data;
        }
      }
      return const JsonEncoder.withIndent('  ').convert(data);
    } catch (_) {
      return data.toString();
    }
  }

  String _formatHeaders(Map<String, List<String>> headers) {
    if (headers.isEmpty) return '—';
    final keys = headers.keys.toList()..sort();
    return keys.map((key) => '$key: ${headers[key]!.join(', ')}').join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final statusColor = _statusColor(record.statusCode);
    final methodColor = _methodColor(record.method);
    final hasStackTrace = record.stackTrace?.trim().isNotEmpty ?? false;
    final hasErrorMessage = record.errorMessage?.trim().isNotEmpty ?? false;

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
        title: Row(
          children: [
            _methodPill(record.method, methodColor),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                Uri.tryParse(record.url)?.path ?? record.url,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ],
        ),
        actions: [
          if (hasStackTrace)
            IconButton(
              icon: const Icon(Icons.bug_report_outlined, size: 20),
              tooltip: 'Copy stack trace',
              onPressed: () =>
                  _copy(context, record.stackTrace!, 'Stack trace copied'),
            ),
          IconButton(
            icon: const Icon(Icons.terminal, size: 20),
            tooltip: 'Copy cURL',
            onPressed: () => _copy(context, record.curl, 'cURL copied'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          _statsRow(statusColor),
          const SizedBox(height: 16),
          _urlCard(context),
          const SizedBox(height: 10),
          _codeSection(context, 'cURL', Icons.terminal_outlined, record.curl),
          if (hasErrorMessage) ...[
            const SizedBox(height: 10),
            _codeSection(
              context,
              'Error',
              Icons.error_outline,
              record.errorMessage!,
              accent: const Color(0xFFF85149),
              initiallyExpanded: true,
            ),
          ],
          if (hasStackTrace) ...[
            const SizedBox(height: 10),
            _codeSection(
              context,
              'Stack Trace',
              Icons.bug_report_outlined,
              record.stackTrace!,
            ),
          ],
          if (record.requestHeaders.isNotEmpty) ...[
            const SizedBox(height: 10),
            _codeSection(
              context,
              'Request Headers',
              Icons.north_east,
              _formatHeaders(
                record.requestHeaders
                    .map((key, value) => MapEntry(key, <String>[value])),
              ),
            ),
          ],
          if (record.responseHeaders.isNotEmpty) ...[
            const SizedBox(height: 10),
            _codeSection(
              context,
              'Response Headers',
              Icons.south_west,
              _formatHeaders(record.responseHeaders),
            ),
          ],
          const SizedBox(height: 10),
          _codeSection(
            context,
            'Request Body',
            Icons.upload_outlined,
            _prettyJson(record.requestBody),
          ),
          const SizedBox(height: 10),
          _codeSection(
            context,
            'Response Body',
            Icons.download_outlined,
            _prettyJson(record.responseBody),
            initiallyExpanded: true,
          ),
        ],
      ),
    );
  }

  Widget _methodPill(String method, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        method,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _statsRow(Color statusColor) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _chip(
          record.statusCode == 0 ? 'ERR' : '${record.statusCode}',
          statusColor,
          prominent: true,
        ),
        _chip(record.method, _methodColor(record.method)),
        _chip('${record.duration.inMilliseconds} ms', const Color(0xFF388BFD)),
        if (_isError(record.statusCode))
          _chip('ERROR', const Color(0xFFF85149)),
      ],
    );
  }

  Widget _chip(String label, Color color, {bool prominent = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: prominent ? 0.2 : 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          fontFamily: 'monospace',
          letterSpacing: 0.3,
        ),
      ),
    );
  }

  Widget _urlCard(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _border),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.link, size: 13, color: _textSecondary),
              const SizedBox(width: 6),
              const Text(
                'URL',
                style: TextStyle(
                  color: _textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                ),
              ),
              const Spacer(),
              _copyIconButton(context, record.url, 'URL copied'),
            ],
          ),
          const SizedBox(height: 8),
          SelectableText(
            record.url,
            style: const TextStyle(
              color: _codeText,
              fontFamily: 'monospace',
              fontSize: 12,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _codeSection(
    BuildContext context,
    String title,
    IconData icon,
    String content, {
    bool initiallyExpanded = false,
    Color? accent,
  }) {
    final sectionColor = accent ?? _textSecondary;

    return Container(
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: accent != null ? accent.withValues(alpha: 0.35) : _border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        initiallyExpanded: initiallyExpanded,
        backgroundColor: _card,
        collapsedBackgroundColor: _card,
        iconColor: _textSecondary,
        collapsedIconColor: _textSecondary,
        textColor: _textPrimary,
        collapsedTextColor: _textPrimary,
        tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        shape: const RoundedRectangleBorder(),
        collapsedShape: const RoundedRectangleBorder(),
        leading: Icon(icon, size: 16, color: sectionColor),
        title: Text(
          title,
          style: const TextStyle(
            color: _textPrimary,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        children: [
          Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              color: _codeBlock,
              border: Border(top: BorderSide(color: _border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                    child: _copyIconButton(context, content, 'Copied'),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                  child: SelectableText(
                    content,
                    style: const TextStyle(
                      color: _codeText,
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                      height: 1.6,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _copyIconButton(
    BuildContext context,
    String text,
    String message,
  ) {
    return InkWell(
      borderRadius: BorderRadius.circular(4),
      onTap: () => _copy(context, text, message),
      child: const Padding(
        padding: EdgeInsets.all(4),
        child: Icon(Icons.copy_outlined, size: 14, color: _textSecondary),
      ),
    );
  }

  void _copy(BuildContext context, String text, String message) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(color: _textPrimary)),
        backgroundColor: _card,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: const BorderSide(color: _border),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }
}
