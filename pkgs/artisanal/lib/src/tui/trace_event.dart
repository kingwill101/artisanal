import 'dart:convert';

/// Trace categories for filtering and grouping trace output.
enum TraceTag {
  input,
  queue,
  dispatch,
  rebuild,
  layout,
  paint,
  render,
  flush,
  focus,
  scroll,
  metrics,
  cmd,
  general,
}

/// Structured trace event names emitted by [TuiTrace.event].
final class TraceEventType {
  const TraceEventType._();

  static const String inputBatch = 'input.batch';
  static const String windowSize = 'window.size';
}

/// A structured event decoded from one trace log line.
final class TraceEventRecord {
  const TraceEventRecord({
    required this.timestampUs,
    required this.tag,
    required this.type,
    required this.fields,
  });

  final int timestampUs;
  final TraceTag tag;
  final String type;
  final Map<String, Object?> fields;
}

/// Structured trace format shared by native writers and all readers.
abstract final class TraceEventCodec {
  static const marker = '@event ';
  static const version = 1;
  static final tags = {for (final tag in TraceTag.values) tag.name: tag};

  static TraceEventRecord? parseEventLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return null;
    final markerIndex = trimmed.indexOf(marker);
    if (markerIndex == -1) return null;
    final prefix = trimmed.substring(0, markerIndex).trimRight();
    // Accept an unprefixed event or the tracer's elapsed-time prefix. Do not
    // scan arbitrary log messages for an embedded marker: message content is
    // untrusted and must not be able to forge replayable trace events.
    if (prefix.isNotEmpty &&
        !RegExp(r'^\[\+\d+us\](?: \[[a-zA-Z]+\])?$').hasMatch(prefix)) {
      return null;
    }
    final json = trimmed.substring(markerIndex + marker.length);
    try {
      final decoded = jsonDecode(json);
      if (decoded is! Map) return null;
      final data = Map<String, Object?>.from(decoded);
      final version = data['v'];
      if (version is! int || version != TraceEventCodec.version) return null;
      final ts = data['ts'] ?? _parseTimestampUs(prefix);
      if (ts is! int) return null;
      final tagName = data['tag'] ?? _parseTagName(prefix);
      if (tagName is! String) return null;
      final tag = tags[tagName];
      if (tag == null) return null;
      final type = data['type'];
      if (type is! String) return null;
      final explicitFields = data['fields'];
      final fields = explicitFields is Map
          ? Map<String, Object?>.from(explicitFields)
          : <String, Object?>{
              for (final entry in data.entries)
                if (entry.key != 'v' &&
                    entry.key != 'ts' &&
                    entry.key != 'tag' &&
                    entry.key != 'type')
                  entry.key: entry.value,
            };
      return TraceEventRecord(
        timestampUs: ts,
        tag: tag,
        type: type,
        fields: fields,
      );
    } catch (_) {
      return null;
    }
  }

  static int? _parseTimestampUs(String prefix) {
    final match = RegExp(r'\[\+(\d+)us\]').firstMatch(prefix);
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  static String? _parseTagName(String prefix) {
    final matches = RegExp(r'\[([^\]]+)\]').allMatches(prefix).toList();
    if (matches.isEmpty) return null;
    return matches.last.group(1);
  }
}
