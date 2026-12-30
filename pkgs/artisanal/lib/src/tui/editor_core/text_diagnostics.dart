import 'package:ultraviolet/unicode.dart' as uni;

import 'text_decorations.dart';
import 'text_document.dart';

final class TextPatternDiagnosticRule {
  const TextPatternDiagnosticRule({
    required this.pattern,
    required this.severity,
    this.code,
    this.message,
    this.source,
    this.caseSensitive = false,
    this.wholeWord = false,
  });

  final String pattern;
  final TextDiagnosticSeverity severity;
  final String? code;
  final String? message;
  final String? source;
  final bool caseSensitive;
  final bool wholeWord;
}

List<TextPositionDiagnosticRange> textPatternDiagnostics({
  required String text,
  required Iterable<TextPatternDiagnosticRule> rules,
}) {
  return textPatternDiagnosticsForDocument(
    document: TextDocument(text: text),
    rules: rules,
  );
}

List<TextPositionDiagnosticRange> textPatternDiagnosticsForDocument({
  required TextDocument document,
  required Iterable<TextPatternDiagnosticRule> rules,
}) {
  final diagnostics = <TextPositionDiagnosticRange>[];

  // Fast path for ASCII documents/patterns: code unit ==
  // grapheme, so native String search over the whole text
  // seeded matches that are then verified/clamped through the
  // document APIs. The grapheme algorithm below allocates a
  // grapheme list (plus lowercased copies) per rule per line —
  // minutes on multi-MB files — while this path is a few native
  // scans. Non-ASCII input falls back to the exact grapheme
  // algorithm.
  final asciiDiagnostics = _asciiPatternDiagnostics(document, rules);
  if (asciiDiagnostics != null) {
    diagnostics.addAll(asciiDiagnostics);
  } else {
    _graphemePatternDiagnostics(document, rules, diagnostics);
  }

  diagnostics.sort((a, b) {
    final startLineComparison = a.startLine.compareTo(b.startLine);
    if (startLineComparison != 0) {
      return startLineComparison;
    }
    final startColumnComparison = a.startColumn.compareTo(b.startColumn);
    if (startColumnComparison != 0) {
      return startColumnComparison;
    }
    final endLineComparison = a.endLine.compareTo(b.endLine);
    if (endLineComparison != 0) {
      return endLineComparison;
    }
    final endColumnComparison = a.endColumn.compareTo(b.endColumn);
    if (endColumnComparison != 0) {
      return endColumnComparison;
    }
    return b.severity.rank.compareTo(a.severity.rank);
  });

  return List<TextPositionDiagnosticRange>.unmodifiable(diagnostics);
}

/// ASCII-only pattern diagnostics via native string search
/// (see the call site for rationale); null when the document
/// or any pattern is non-ASCII, signalling grapheme fallback.
List<TextPositionDiagnosticRange>? _asciiPatternDiagnostics(
  TextDocument document,
  Iterable<TextPatternDiagnosticRule> rules,
) {
  final ruleList = rules.toList(growable: false);
  for (final rule in ruleList) {
    if (!_isAscii(rule.pattern)) return null;
  }
  final text = document.text;
  if (!_isAscii(text)) return null;

  final diagnostics = <TextPositionDiagnosticRange>[];
  String? lowerText;
  for (final rule in ruleList) {
    if (rule.pattern.isEmpty) continue;
    final haystack = rule.caseSensitive
        ? text
        : (lowerText ??= text.toLowerCase());
    final needle = rule.caseSensitive
        ? rule.pattern
        : rule.pattern.toLowerCase();
    var from = 0;
    while (true) {
      final start = haystack.indexOf(needle, from);
      if (start < 0) break;
      final end = start + needle.length;
      if (rule.wholeWord && !_isWholeWordAscii(text, start, end)) {
        from = start + 1;
        continue;
      }
      final startPosition = document.positionForOffset(start);
      final endPosition = document.positionForOffset(end);
      diagnostics.add(
        TextPositionDiagnosticRange(
          startLine: startPosition.line,
          startColumn: startPosition.column,
          endLine: endPosition.line,
          endColumn: endPosition.column,
          severity: rule.severity,
          code: rule.code,
          message: rule.message,
          source: rule.source,
        ).clamp(document).normalized(),
      );
      from = end;
    }
  }
  return diagnostics;
}

bool _isAscii(String text) {
  for (var i = 0; i < text.length; i++) {
    if (text.codeUnitAt(i) >= 0x80) return false;
  }
  return true;
}

bool _isWholeWordAscii(String text, int start, int end) {
  final before = start > 0 ? text.codeUnitAt(start - 1) : null;
  final after = end < text.length ? text.codeUnitAt(end) : null;
  bool isWord(int? unit) {
    if (unit == null) return false;
    return (unit >= 0x30 && unit <= 0x39) ||
        (unit >= 0x41 && unit <= 0x5a) ||
        (unit >= 0x61 && unit <= 0x7a) ||
        unit == 0x5f;
  }

  return !isWord(before) && !isWord(after);
}

void _graphemePatternDiagnostics(
  TextDocument document,
  Iterable<TextPatternDiagnosticRule> rules,
  List<TextPositionDiagnosticRange> diagnostics,
) {
  for (final rule in rules) {
    final needle = uni.graphemes(rule.pattern).toList(growable: false);
    if (needle.isEmpty) {
      continue;
    }

    final normalizedNeedle = rule.caseSensitive
        ? needle
        : needle.map((token) => token.toLowerCase()).toList(growable: false);

    for (var lineIndex = 0; lineIndex < document.lineCount; lineIndex++) {
      final haystack = document.lineGraphemesAt(lineIndex);
      final normalizedHaystack = rule.caseSensitive
          ? haystack
          : haystack
                .map((token) => token.toLowerCase())
                .toList(growable: false);

      var cursor = 0;
      while (cursor <= normalizedHaystack.length - normalizedNeedle.length) {
        var matched = true;
        for (var index = 0; index < normalizedNeedle.length; index++) {
          if (normalizedHaystack[cursor + index] != normalizedNeedle[index]) {
            matched = false;
            break;
          }
        }
        if (!matched) {
          cursor += 1;
          continue;
        }

        final startColumn = cursor;
        final endColumn = cursor + normalizedNeedle.length;
        if (rule.wholeWord &&
            !_isWholeWordMatch(
              haystack,
              startColumn: startColumn,
              endColumn: endColumn,
            )) {
          cursor += 1;
          continue;
        }

        diagnostics.add(
          TextPositionDiagnosticRange(
            startLine: lineIndex,
            startColumn: startColumn,
            endLine: lineIndex,
            endColumn: endColumn,
            severity: rule.severity,
            code: rule.code,
            message: rule.message,
            source: rule.source,
          ).clamp(document).normalized(),
        );
        cursor = endColumn;
      }
    }
  }
}

bool _isWholeWordMatch(
  List<String> graphemes, {
  required int startColumn,
  required int endColumn,
}) {
  final before = startColumn > 0 ? graphemes[startColumn - 1] : null;
  final after = endColumn < graphemes.length ? graphemes[endColumn] : null;
  return (before == null || !_isWordGrapheme(before)) &&
      (after == null || !_isWordGrapheme(after));
}

bool _isWordGrapheme(String grapheme) {
  if (grapheme.isEmpty) {
    return false;
  }
  final codePoint = uni.firstCodePoint(grapheme);
  final isAsciiDigit = codePoint >= 0x30 && codePoint <= 0x39;
  final isAsciiUpper = codePoint >= 0x41 && codePoint <= 0x5a;
  final isAsciiLower = codePoint >= 0x61 && codePoint <= 0x7a;
  return isAsciiDigit || isAsciiUpper || isAsciiLower || codePoint == 0x5f;
}
