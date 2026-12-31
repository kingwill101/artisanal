import 'dart:typed_data';

import 'package:matcher/matcher.dart';
import 'package:ultraviolet/unicode.dart';

import 'pty_screen.dart';

/// Matches a [PtyScreenSnapshot] whose current screen text contains [text].
///
/// Matching is against the emulated current screen, never raw output history
/// or scrollback. Failure descriptions include expected and actual text
/// excerpts, screen size, and a bounded escaped raw-output tail.
Matcher hasText(String text) {
  if (text.isEmpty) {
    throw ArgumentError.value(text, 'text', 'Must not be empty.');
  }
  return _PtyScreenMatcher(
    description: 'a screen containing text "${_escapeForLog(text)}"',
    matchesSnapshot: (snapshot) => snapshot.hasText(text),
    describeSnapshotMismatch: (snapshot) {
      final buffer = StringBuffer()
        ..writeln(
          'did not find "${_escapeForLog(text)}" in current screen text',
        )
        ..writeln('expected text excerpt:')
        ..writeln(_formatExcerpt(text))
        ..writeln('actual screen text excerpt:')
        ..writeln(_formatExcerpt(snapshot.text))
        ..writeln('match coordinates: none')
        ..writeln('changed cell coordinates: none');
      buffer.write(_formatSnapshotFooter(snapshot));
      return buffer.toString();
    },
  );
}

/// Matches a [PtyScreenSnapshot] containing [text], optionally at [row] and
/// [column] (both zero-based, in display cells).
///
/// When [row] or [column] is supplied, the match must start at those
/// coordinates; mismatch output reports the coordinates where the text was
/// actually found.
Matcher findsText(String text, {int? row, int? column}) {
  if (text.isEmpty) {
    throw ArgumentError.value(text, 'text', 'Must not be empty.');
  }
  bool satisfies(PtyTextMatch match) {
    if (row != null && match.row != row) return false;
    if (column != null && match.column != column) return false;
    return true;
  }

  final location = <String>[
    if (row != null) 'row $row',
    if (column != null) 'column $column',
  ].join(', ');
  return _PtyScreenMatcher(
    description: location.isEmpty
        ? 'a screen containing text "${_escapeForLog(text)}"'
        : 'a screen containing text "${_escapeForLog(text)}" at $location',
    matchesSnapshot: (snapshot) => snapshot.findText(text).any(satisfies),
    describeSnapshotMismatch: (snapshot) {
      final matches = snapshot.findText(text);
      final buffer = StringBuffer();
      if (matches.isEmpty) {
        buffer
          ..writeln(
            'did not find "${_escapeForLog(text)}" in current screen text',
          )
          ..writeln('match coordinates: none')
          ..writeln('changed cell coordinates: none');
      } else {
        final actualCoords = matches
            .map((match) => (match.row, match.column))
            .map((coords) => 'row ${coords.$1}, column ${coords.$2}')
            .join('; ');
        buffer.writeln(
          'found "${_escapeForLog(text)}" at $actualCoords, '
          'but expected $location',
        );
        if (row != null) {
          buffer.writeln('expected row: $row; changed row coordinate: $row');
        }
        if (column != null) {
          buffer.writeln(
            'expected column: $column; changed column coordinate: $column',
          );
        }
        buffer.writeln(
          'changed cell coordinates: expected '
          '${column == null ? 'any column' : 'column $column'}, '
          '${row == null ? 'any row' : 'row $row'}',
        );
      }
      buffer
        ..writeln('expected text excerpt:')
        ..writeln(_formatExcerpt(text))
        ..writeln('actual screen text excerpt:')
        ..writeln(_formatExcerpt(snapshot.text));
      buffer.write(_formatSnapshotFooter(snapshot));
      return buffer.toString();
    },
  );
}

/// Matches a [PtyScreenCell] whose fields satisfy every supplied expectation.
///
/// [char], [width], [style], and the individual style fields may each be
/// either an exact expected value (`String`, `int`, [PtyScreenStyle], colors,
/// [PtyUnderlineStyle], `bool`) or a package:test `Matcher`. Unspecified
/// fields are unconstrained, so `hasCell(foreground: basic(1))` also matches
/// cells with additional attributes. Use [hasStyle] to match a
/// [PtyScreenStyle] directly, or [cellAt] to match a cell inside a
/// [PtyScreenSnapshot].
Matcher hasCell({
  Object? char,
  Object? width,
  Object? style,
  Object? foreground,
  Object? background,
  Object? underlineColor,
  Object? underline,
  Object? bold,
  Object? dim,
  Object? italic,
  Object? blink,
  Object? rapidBlink,
  Object? reverse,
  Object? hidden,
  Object? strikethrough,
}) {
  final expectations = _cellExpectations(
    char: char,
    width: width,
    style: style,
    foreground: foreground,
    background: background,
    underlineColor: underlineColor,
    underline: underline,
    bold: bold,
    dim: dim,
    italic: italic,
    blink: blink,
    rapidBlink: rapidBlink,
    reverse: reverse,
    hidden: hidden,
    strikethrough: strikethrough,
  );
  return _PtyCellMatcher(expectations);
}

/// Matches a [PtyScreenStyle] whose fields satisfy every supplied expectation.
///
/// Each parameter accepts an exact value (a [PtyScreenColor] such as
/// [PtyBasicColor]/[PtyIndexedColor]/[PtyRgbColor], a [PtyUnderlineStyle], or
/// a `bool`) or a package:test `Matcher`. Unspecified fields are unconstrained;
/// pass `isNull` to assert that a color field is the default. To match a style
/// on a screen cell, combine with [cellAt] (`style: hasStyle(...)`) or use
/// [hasCell]'s individual style fields.
Matcher hasStyle({
  Object? foreground,
  Object? background,
  Object? underlineColor,
  Object? underline,
  Object? bold,
  Object? dim,
  Object? italic,
  Object? blink,
  Object? rapidBlink,
  Object? reverse,
  Object? hidden,
  Object? strikethrough,
}) {
  final expectations = _styleExpectations(
    foreground: foreground,
    background: background,
    underlineColor: underlineColor,
    underline: underline,
    bold: bold,
    dim: dim,
    italic: italic,
    blink: blink,
    rapidBlink: rapidBlink,
    reverse: reverse,
    hidden: hidden,
    strikethrough: strikethrough,
  );
  return _PtyStyleMatcher(expectations);
}

/// Matches a [PtyScreenSnapshot] whose cell at zero-based `(x, y)` satisfies
/// every supplied expectation.
///
/// [char], [style], and [width] plus the individual style fields
/// (`foreground`, `background`, `underlineColor`, `underline`, and boolean
/// attributes) may each be either an exact expected value or a package:test
/// `Matcher`. At least one expectation should usually be supplied; with none,
/// the matcher only asserts that `(x, y)` is inside the screen.
Matcher cellAt(
  int x,
  int y, {
  Object? char,
  Object? style,
  Object? width,
  Object? foreground,
  Object? background,
  Object? underlineColor,
  Object? underline,
  Object? bold,
  Object? dim,
  Object? italic,
  Object? blink,
  Object? rapidBlink,
  Object? reverse,
  Object? hidden,
  Object? strikethrough,
}) {
  final expectations = _cellExpectations(
    char: char,
    width: width,
    style: style,
    foreground: foreground,
    background: background,
    underlineColor: underlineColor,
    underline: underline,
    bold: bold,
    dim: dim,
    italic: italic,
    blink: blink,
    rapidBlink: rapidBlink,
    reverse: reverse,
    hidden: hidden,
    strikethrough: strikethrough,
  );
  return _PtyScreenMatcher(
    description: _describeCellMatcher(x, y, expectations),
    matchesSnapshot: (snapshot) {
      if (x < 0 || y < 0 || x >= snapshot.columns || y >= snapshot.rows) {
        return false;
      }
      return _cellSatisfies(expectations, snapshot.cellAt(x, y));
    },
    describeSnapshotMismatch: (snapshot) {
      final buffer = StringBuffer()
        ..writeln('cell ($x, $y) did not match')
        ..writeln('changed cell coordinates: ($x, $y)');
      if (x < 0 || y < 0 || x >= snapshot.columns || y >= snapshot.rows) {
        buffer
          ..writeln('cell ($x, $y) is outside screen bounds')
          ..writeln('screen size: ${snapshot.columns}x${snapshot.rows}');
      } else {
        final cell = snapshot.cellAt(x, y);
        buffer
          ..writeln(
            'expected cell ($x, $y): '
            '${_describeExpectations(expectations)}',
          )
          ..writeln(
            'actual cell ($x, $y): '
            'char=${_quote(cell.char)}, width=${cell.width}, '
            'style=${cell.style}',
          );
        _writeMismatchedFields(buffer, _cellMismatchLines(expectations, cell));
      }
      final row = y >= 0 && y < snapshot.lines.length ? snapshot.lines[y] : '';
      buffer
        ..writeln('actual text excerpt${row.isEmpty ? '' : ' (row $y)'}:')
        ..writeln(_formatExcerpt(row.isEmpty ? snapshot.text : row))
        ..writeln('expected text excerpt:')
        ..writeln(_formatExcerpt(_describeExpectations(expectations)));
      buffer.write(_formatSnapshotFooter(snapshot));
      return buffer.toString();
    },
  );
}

/// Matches a [PtyScreenSnapshot] whose visible screen text equals [expected].
///
/// [expected] is normalized the same way as [PtyScreenSnapshot.text]:
/// trailing spaces per line and trailing blank lines are ignored, and CRLF
/// line endings are treated as LF. By default failures show a plain-text
/// unified diff (ANSI-free) followed by changed-cell coordinates, screen size,
/// and the escaped raw-output tail.
///
/// Set [sideBySide] to opt into a width-bounded two-column diff table
/// (`expected` on the left, `actual` on the right) instead of the unified
/// diff. [diffWidth] bounds each table line; it defaults to 80 and must be at
/// least 20. The output remains plain text with control characters escaped and
/// no ANSI styling.
Matcher matchesScreen(
  String expected, {
  bool sideBySide = false,
  int diffWidth = 80,
}) {
  if (diffWidth < 20) {
    throw ArgumentError.value(diffWidth, 'diffWidth', 'Must be at least 20.');
  }
  final normalized = _normalizeExpectedScreen(expected);
  return _PtyScreenMatcher(
    description: 'a screen matching expected text',
    matchesSnapshot: (snapshot) => snapshot.text == normalized,
    describeSnapshotMismatch: (snapshot) {
      final expectedLines = normalized.isEmpty
          ? const <String>[]
          : normalized.split('\n');
      final actualLines = snapshot.lines.toList(growable: false);
      final diff = sideBySide
          ? _sideBySideDiff(expectedLines, actualLines, width: diffWidth)
          : _unifiedDiff(expectedLines, actualLines);
      final changed = _changedCoordinates(snapshot, expectedLines);
      final buffer = StringBuffer()
        ..writeln('screen text did not match expected')
        ..writeln('screen size: ${snapshot.columns}x${snapshot.rows}');
      if (diff.isNotEmpty) {
        buffer.writeln(diff);
      } else {
        buffer.writeln('no line differences');
      }
      if (changed.total == 0) {
        buffer.writeln('changed cells (x, y): none');
      } else {
        final shown = changed.coordinates.take(24).join(', ');
        final suffix = changed.total > 24
            ? ' … (${changed.total - 24} more)'
            : '';
        buffer.writeln('changed cells (x, y): $shown$suffix');
      }
      if (changed.expectedExceedsScreen) {
        buffer.writeln(
          'expected text exceeds screen bounds '
          '(${snapshot.columns}x${snapshot.rows})',
        );
      }
      buffer.write(_formatSnapshotFooter(snapshot));
      return buffer.toString();
    },
  );
}

final class _PtyScreenMatcher extends Matcher {
  const _PtyScreenMatcher({
    required this.description,
    required this.matchesSnapshot,
    required this.describeSnapshotMismatch,
  });

  final String description;
  final bool Function(PtyScreenSnapshot snapshot) matchesSnapshot;
  final String Function(PtyScreenSnapshot snapshot) describeSnapshotMismatch;

  @override
  bool matches(dynamic item, Map matchState) =>
      item is PtyScreenSnapshot && matchesSnapshot(item);

  @override
  Description describe(Description description) =>
      description.add(this.description);

  @override
  Description describeMismatch(
    dynamic item,
    Description mismatchDescription,
    Map matchState,
    bool verbose,
  ) {
    if (item is! PtyScreenSnapshot) {
      return mismatchDescription.add(
        'is not a PtyScreenSnapshot (was ${item.runtimeType})',
      );
    }
    return mismatchDescription.add(describeSnapshotMismatch(item));
  }
}

final class _PtyCellMatcher extends Matcher {
  const _PtyCellMatcher(this.expectations);

  final Map<String, Object> expectations;

  @override
  bool matches(dynamic item, Map matchState) {
    if (item is! PtyScreenCell) return false;
    matchState['cell'] = item;
    return _cellSatisfies(expectations, item);
  }

  @override
  Description describe(Description description) {
    if (expectations.isEmpty) return description.add('any PtyScreenCell');
    return description.add(
      'a cell with ${_describeExpectations(expectations)}',
    );
  }

  @override
  Description describeMismatch(
    dynamic item,
    Description mismatchDescription,
    Map matchState,
    bool verbose,
  ) {
    if (item is! PtyScreenCell) {
      return mismatchDescription.add(
        'is not a PtyScreenCell (was ${item.runtimeType})',
      );
    }
    final buffer = StringBuffer()
      ..writeln('cell did not match')
      ..writeln('expected cell: ${_describeExpectations(expectations)}')
      ..writeln(
        'actual cell: char=${_quote(item.char)}, width=${item.width}, '
        'style=${item.style}',
      );
    _writeMismatchedFields(buffer, _cellMismatchLines(expectations, item));
    return mismatchDescription.add(buffer.toString().trimRight());
  }
}

final class _PtyStyleMatcher extends Matcher {
  const _PtyStyleMatcher(this.expectations);

  final Map<String, Object> expectations;

  @override
  bool matches(dynamic item, Map matchState) {
    if (item is! PtyScreenStyle) return false;
    matchState['style'] = item;
    return expectations.entries.every(
      (entry) =>
          _expectationMatches(entry.value, _styleFieldValue(item, entry.key)),
    );
  }

  @override
  Description describe(Description description) {
    if (expectations.isEmpty) return description.add('any PtyScreenStyle');
    return description.add(
      'a style with ${_describeExpectations(expectations)}',
    );
  }

  @override
  Description describeMismatch(
    dynamic item,
    Description mismatchDescription,
    Map matchState,
    bool verbose,
  ) {
    if (item is! PtyScreenStyle) {
      return mismatchDescription.add(
        'is not a PtyScreenStyle (was ${item.runtimeType})',
      );
    }
    final buffer = StringBuffer()
      ..writeln('style did not match')
      ..writeln('expected style fields: ${_describeExpectations(expectations)}')
      ..writeln('actual style: $item');
    _writeMismatchedFields(buffer, _styleMismatchLines(expectations, item));
    return mismatchDescription.add(buffer.toString().trimRight());
  }
}

Map<String, Object> _cellExpectations({
  Object? char,
  Object? width,
  Object? style,
  Object? foreground,
  Object? background,
  Object? underlineColor,
  Object? underline,
  Object? bold,
  Object? dim,
  Object? italic,
  Object? blink,
  Object? rapidBlink,
  Object? reverse,
  Object? hidden,
  Object? strikethrough,
}) {
  final expectations = <String, Object>{};
  if (char != null) expectations['char'] = char;
  if (width != null) expectations['width'] = width;
  if (style != null) expectations['style'] = style;
  expectations.addAll(
    _styleExpectations(
      foreground: foreground,
      background: background,
      underlineColor: underlineColor,
      underline: underline,
      bold: bold,
      dim: dim,
      italic: italic,
      blink: blink,
      rapidBlink: rapidBlink,
      reverse: reverse,
      hidden: hidden,
      strikethrough: strikethrough,
    ),
  );
  return expectations;
}

Map<String, Object> _styleExpectations({
  Object? foreground,
  Object? background,
  Object? underlineColor,
  Object? underline,
  Object? bold,
  Object? dim,
  Object? italic,
  Object? blink,
  Object? rapidBlink,
  Object? reverse,
  Object? hidden,
  Object? strikethrough,
}) {
  final expectations = <String, Object>{};
  if (foreground != null) expectations['foreground'] = foreground;
  if (background != null) expectations['background'] = background;
  if (underlineColor != null) expectations['underlineColor'] = underlineColor;
  if (underline != null) expectations['underline'] = underline;
  if (bold != null) expectations['bold'] = bold;
  if (dim != null) expectations['dim'] = dim;
  if (italic != null) expectations['italic'] = italic;
  if (blink != null) expectations['blink'] = blink;
  if (rapidBlink != null) expectations['rapidBlink'] = rapidBlink;
  if (reverse != null) expectations['reverse'] = reverse;
  if (hidden != null) expectations['hidden'] = hidden;
  if (strikethrough != null) expectations['strikethrough'] = strikethrough;
  return expectations;
}

bool _cellSatisfies(Map<String, Object> expectations, PtyScreenCell cell) =>
    expectations.entries.every(
      (entry) =>
          _expectationMatches(entry.value, _cellFieldValue(cell, entry.key)),
    );

Object? _cellFieldValue(PtyScreenCell cell, String field) => switch (field) {
  'char' => cell.char,
  'width' => cell.width,
  'style' => cell.style,
  _ => _styleFieldValue(cell.style, field),
};

Object? _styleFieldValue(PtyScreenStyle style, String field) => switch (field) {
  'foreground' => style.foreground,
  'background' => style.background,
  'underlineColor' => style.underlineColor,
  'underline' => style.underline,
  'bold' => style.bold,
  'dim' => style.dim,
  'italic' => style.italic,
  'blink' => style.blink,
  'rapidBlink' => style.rapidBlink,
  'reverse' => style.reverse,
  'hidden' => style.hidden,
  'strikethrough' => style.strikethrough,
  _ => throw StateError('Unknown style field: $field'),
};

List<String> _cellMismatchLines(
  Map<String, Object> expectations,
  PtyScreenCell cell,
) => _mismatchLines(expectations, (field) => _cellFieldValue(cell, field));

List<String> _styleMismatchLines(
  Map<String, Object> expectations,
  PtyScreenStyle style,
) => _mismatchLines(expectations, (field) => _styleFieldValue(style, field));

List<String> _mismatchLines(
  Map<String, Object> expectations,
  Object? Function(String field) actualFor,
) {
  final lines = <String>[];
  for (final entry in expectations.entries) {
    final actual = actualFor(entry.key);
    if (!_expectationMatches(entry.value, actual)) {
      lines.add(
        '${entry.key}: expected ${_describeExpected(entry.value)}, '
        'actual ${_describeActual(actual)}',
      );
    }
  }
  return lines;
}

void _writeMismatchedFields(StringBuffer buffer, List<String> mismatches) {
  if (mismatches.isEmpty) return;
  buffer.writeln('mismatched fields:');
  for (final mismatch in mismatches) {
    buffer.writeln('  $mismatch');
  }
}

String _describeActual(Object? value) {
  if (value == null) return 'null';
  if (value is String) return _quote(value);
  return value.toString();
}

bool _expectationMatches(Object? expected, Object? actual) {
  if (expected is Matcher) {
    return expected.matches(actual, <dynamic, dynamic>{});
  }
  return expected == actual;
}

String _describeCellMatcher(int x, int y, Map<String, Object> expectations) {
  if (expectations.isEmpty) {
    return 'a screen with a cell at ($x, $y)';
  }
  return 'a screen whose cell ($x, $y) has '
      '${_describeExpectations(expectations)}';
}

String _describeExpectations(Map<String, Object> expectations) {
  return expectations.entries
      .map((entry) => '${entry.key}=${_describeExpected(entry.value)}')
      .join(', ');
}

String _describeExpected(Object? value) {
  if (value is Matcher) {
    return StringDescription().addDescriptionOf(value).toString();
  }
  if (value is String) return _quote(value);
  if (value is PtyScreenStyle) return value.toString();
  return value.toString();
}

String _quote(String value) => '"${_escapeForLog(value)}"';

String _formatSnapshotFooter(PtyScreenSnapshot snapshot) {
  final buffer = StringBuffer()
    ..writeln('screen size: ${snapshot.columns}x${snapshot.rows}');
  if (snapshot.diagnostics.isNotEmpty) {
    final diagnostics = snapshot.diagnostics.entries
        .map((entry) => '${entry.key} x${entry.value}')
        .join(', ');
    buffer.writeln('unsupported sequences: $diagnostics');
  }
  buffer
    ..writeln('raw output tail (escaped, last 256 bytes):')
    ..write(_formatRawTail(snapshot.rawOutputTail, maxBytes: 256));
  return buffer.toString();
}

String _formatExcerpt(
  String text, {
  int maxLines = 12,
  int maxLineLength = 100,
}) {
  if (text.isEmpty) return '  | (empty)';
  final lines = text.split('\n');
  final shown = lines.length > maxLines ? lines.sublist(0, maxLines) : lines;
  final output = <String>[];
  for (final source in shown) {
    final line = source.length > maxLineLength
        ? '${source.substring(0, maxLineLength)}…'
        : source;
    output.add('  | ${_escapeForLog(line)}');
  }
  if (lines.length > maxLines) {
    output.add('  | … (${lines.length - maxLines} more lines)');
  }
  return output.join('\n');
}

String _formatRawTail(Uint8List bytes, {int maxBytes = 256}) {
  if (bytes.isEmpty) return '  (empty)';
  final start = bytes.length > maxBytes ? bytes.length - maxBytes : 0;
  final buffer = StringBuffer();
  if (start > 0) buffer.write('…');
  for (var i = start; i < bytes.length; i++) {
    final byte = bytes[i];
    if (byte == 0x1B) {
      buffer.write(r'\x1b');
    } else if (byte == 0x0D) {
      buffer.write(r'\r');
    } else if (byte == 0x0A) {
      buffer.write(r'\n');
    } else if (byte == 0x09) {
      buffer.write(r'\t');
    } else if (byte == 0x5C) {
      buffer.write(r'\\');
    } else if (byte >= 0x20 && byte <= 0x7E) {
      buffer.writeCharCode(byte);
    } else {
      buffer.write('\\x${byte.toRadixString(16).padLeft(2, '0')}');
    }
  }
  return buffer.toString();
}

String _escapeForLog(String text) {
  final buffer = StringBuffer();
  for (final rune in text.runes) {
    if (rune == 0x1B) {
      buffer.write(r'\x1b');
    } else if (rune == 0x0D) {
      buffer.write(r'\r');
    } else if (rune == 0x0A) {
      buffer.write(r'\n');
    } else if (rune == 0x09) {
      buffer.write(r'\t');
    } else if (rune < 0x20 || (rune >= 0x7F && rune < 0xA0)) {
      buffer.write('\\x${rune.toRadixString(16).padLeft(2, '0')}');
    } else {
      buffer.writeCharCode(rune);
    }
  }
  return buffer.toString();
}

String _normalizeExpectedScreen(String expected) {
  final normalizedCrlf = expected.replaceAll('\r\n', '\n');
  final lines = normalizedCrlf.split('\n');
  final cleaned = <String>[];
  for (final line in lines) {
    var end = line.length;
    while (end > 0 && line.codeUnitAt(end - 1) == 0x20) {
      end--;
    }
    cleaned.add(line.substring(0, end));
  }
  while (cleaned.isNotEmpty && cleaned.last.isEmpty) {
    cleaned.removeLast();
  }
  return cleaned.join('\n');
}

({List<String> coordinates, int total, bool expectedExceedsScreen})
_changedCoordinates(PtyScreenSnapshot snapshot, List<String> expectedLines) {
  final coordinates = <String>[];
  var total = 0;
  var exceeds = expectedLines.length > snapshot.rows;
  for (var y = 0; y < snapshot.rows; y++) {
    final expectedLine = y < expectedLines.length ? expectedLines[y] : '';
    final expectedCells = List<String>.filled(snapshot.columns, ' ');
    var x = 0;
    for (final grapheme in graphemes(expectedLine)) {
      final width = stringWidth(grapheme);
      if (width <= 0) continue;
      if (x + width > snapshot.columns) {
        exceeds = true;
      }
      if (x < snapshot.columns) {
        expectedCells[x] = grapheme;
      }
      for (var i = 1; i < width && x + i < snapshot.columns; i++) {
        expectedCells[x + i] = '';
      }
      x += width;
    }
    for (var col = 0; col < snapshot.columns; col++) {
      final actual = snapshot.cellAt(col, y);
      final actualChar = actual.width == 0 ? '' : actual.char;
      if (actualChar != expectedCells[col]) {
        total++;
        if (coordinates.length < 100) {
          coordinates.add('($col, $y)');
        }
      }
    }
  }
  return (
    coordinates: coordinates,
    total: total,
    expectedExceedsScreen: exceeds,
  );
}

String _unifiedDiff(List<String> expected, List<String> actual) {
  final ops = _diffOps(expected, actual);
  final ranges = _changeRanges(ops);
  if (ranges.isEmpty) return '';

  final buffer = StringBuffer()
    ..writeln('--- expected screen')
    ..writeln('+++ actual screen');
  for (final range in ranges) {
    final rangeStart = range[0];
    final rangeEnd = range[1];
    var oldConsumed = 0;
    var newConsumed = 0;
    for (var i = 0; i < rangeStart; i++) {
      final kind = ops[i].kind;
      if (kind != _DiffKind.insert) oldConsumed++;
      if (kind != _DiffKind.delete) newConsumed++;
    }
    var oldCount = 0;
    var newCount = 0;
    for (var i = rangeStart; i < rangeEnd; i++) {
      final kind = ops[i].kind;
      if (kind != _DiffKind.insert) oldCount++;
      if (kind != _DiffKind.delete) newCount++;
    }
    final oldStart = oldCount == 0 ? oldConsumed : oldConsumed + 1;
    final newStart = newCount == 0 ? newConsumed : newConsumed + 1;
    buffer.writeln('@@ -$oldStart,$oldCount +$newStart,$newCount @@');
    for (var i = rangeStart; i < rangeEnd; i++) {
      final op = ops[i];
      switch (op.kind) {
        case _DiffKind.equal:
          buffer.writeln(' ${_escapeForLog(op.expected ?? '')}');
        case _DiffKind.delete:
          buffer.writeln('-${_escapeForLog(op.expected ?? '')}');
        case _DiffKind.insert:
          buffer.writeln('+${_escapeForLog(op.actual ?? '')}');
      }
    }
  }
  return buffer.toString().trimRight();
}

String _sideBySideDiff(
  List<String> expected,
  List<String> actual, {
  required int width,
}) {
  final ops = _diffOps(expected, actual);
  final ranges = _changeRanges(ops);
  if (ranges.isEmpty) return '';
  final columnWidth = (width - 3) ~/ 2;
  final buffer = StringBuffer()
    ..writeln('side-by-side diff:')
    ..writeln(
      '${_fitDiffCell('--- expected screen', columnWidth)} | '
      '${_fitDiffCell('+++ actual screen', columnWidth)}',
    )
    ..writeln('${'-' * columnWidth} | ${'-' * columnWidth}');

  var firstRange = true;
  for (final range in ranges) {
    if (!firstRange) {
      final separator = _fitDiffCell('...', columnWidth);
      buffer.writeln('$separator | ${' ' * columnWidth}');
    }
    firstRange = false;
    for (var i = range[0]; i < range[1]; i++) {
      final op = ops[i];
      final String left;
      final String right;
      switch (op.kind) {
        case _DiffKind.equal:
          left = _fitDiffCell(
            '  ${_escapeForLog(op.expected ?? '')}',
            columnWidth,
          );
          right = _fitDiffCell(
            '  ${_escapeForLog(op.expected ?? '')}',
            columnWidth,
          );
        case _DiffKind.delete:
          left = _fitDiffCell(
            '- ${_escapeForLog(op.expected ?? '')}',
            columnWidth,
          );
          right = ' ' * columnWidth;
        case _DiffKind.insert:
          left = ' ' * columnWidth;
          right = _fitDiffCell(
            '+ ${_escapeForLog(op.actual ?? '')}',
            columnWidth,
          );
      }
      buffer.writeln('$left | $right');
    }
  }
  return buffer.toString().trimRight();
}

String _fitDiffCell(String text, int width) {
  if (text.length <= width) return text.padRight(width);
  if (width <= 1) return text.substring(0, width);
  return '${text.substring(0, width - 1)}…';
}

List<List<int>> _changeRanges(List<_DiffOp> ops) {
  final changeIndices = <int>[
    for (var i = 0; i < ops.length; i++)
      if (ops[i].kind != _DiffKind.equal) i,
  ];
  if (changeIndices.isEmpty) return const <List<int>>[];
  const context = 3;
  final ranges = <List<int>>[];
  var start = changeIndices.first - context;
  if (start < 0) start = 0;
  var end = changeIndices.first + context + 1;
  if (end > ops.length) end = ops.length;
  for (final index in changeIndices.skip(1)) {
    final nextStart = index - context;
    final nextEnd = index + context + 1;
    if (nextStart <= end) {
      if (nextEnd > end) end = nextEnd > ops.length ? ops.length : nextEnd;
    } else {
      ranges.add(<int>[start, end]);
      start = nextStart < 0 ? 0 : nextStart;
      end = nextEnd > ops.length ? ops.length : nextEnd;
    }
  }
  ranges.add(<int>[start, end]);
  return ranges;
}

enum _DiffKind { equal, delete, insert }

final class _DiffOp {
  const _DiffOp(this.kind, {this.expected, this.actual});

  final _DiffKind kind;
  final String? expected;
  final String? actual;
}

List<_DiffOp> _diffOps(List<String> expected, List<String> actual) {
  final expectedCount = expected.length;
  final actualCount = actual.length;
  if (expectedCount * actualCount > 40000) {
    return <_DiffOp>[
      for (final line in expected) _DiffOp(_DiffKind.delete, expected: line),
      for (final line in actual) _DiffOp(_DiffKind.insert, actual: line),
    ];
  }
  final lcs = List<List<int>>.generate(
    expectedCount + 1,
    (_) => List<int>.filled(actualCount + 1, 0),
  );
  for (var i = expectedCount - 1; i >= 0; i--) {
    for (var j = actualCount - 1; j >= 0; j--) {
      if (expected[i] == actual[j]) {
        lcs[i][j] = lcs[i + 1][j + 1] + 1;
      } else {
        lcs[i][j] = lcs[i + 1][j] >= lcs[i][j + 1]
            ? lcs[i + 1][j]
            : lcs[i][j + 1];
      }
    }
  }
  final ops = <_DiffOp>[];
  var i = 0;
  var j = 0;
  while (i < expectedCount && j < actualCount) {
    if (expected[i] == actual[j]) {
      ops.add(_DiffOp(_DiffKind.equal, expected: expected[i]));
      i++;
      j++;
    } else if (lcs[i + 1][j] >= lcs[i][j + 1]) {
      ops.add(_DiffOp(_DiffKind.delete, expected: expected[i]));
      i++;
    } else {
      ops.add(_DiffOp(_DiffKind.insert, actual: actual[j]));
      j++;
    }
  }
  while (i < expectedCount) {
    ops.add(_DiffOp(_DiffKind.delete, expected: expected[i++]));
  }
  while (j < actualCount) {
    ops.add(_DiffOp(_DiffKind.insert, actual: actual[j++]));
  }
  return ops;
}
