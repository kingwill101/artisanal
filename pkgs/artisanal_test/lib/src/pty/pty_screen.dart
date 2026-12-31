import 'dart:convert';
import 'dart:typed_data';

import 'package:ultraviolet/unicode.dart';

part 'pty_screen_driver.dart';

/// A color captured in a [PtyScreenCell].
///
/// Colors mirror ANSI SGR semantics: basic 16-color entries carry an index
/// plus a bright flag, indexed colors carry an 8-bit palette index, and RGB
/// colors carry 24-bit channel values. All variants are immutable values.
sealed class PtyScreenColor {
  const PtyScreenColor();
}

/// One of the sixteen basic ANSI colors (`SGR 30-37`, `40-47`, `90-97`,
/// `100-107`).
final class PtyBasicColor extends PtyScreenColor {
  /// Creates a basic ANSI color.
  const PtyBasicColor(this.index, {this.bright = false})
    : assert(index >= 0 && index <= 7);

  /// Palette index in the range `0..7`.
  final int index;

  /// Whether the bright range (`90-97` / `100-107`) was selected.
  final bool bright;

  @override
  bool operator ==(Object other) =>
      other is PtyBasicColor && other.index == index && other.bright == bright;

  @override
  int get hashCode => Object.hash(PtyBasicColor, index, bright);

  @override
  String toString() => bright ? 'basic($index, bright)' : 'basic($index)';
}

/// An indexed 256-color palette entry (`SGR 38;5;n` / `48;5;n` / `58;5;n`).
final class PtyIndexedColor extends PtyScreenColor {
  /// Creates an indexed palette color.
  const PtyIndexedColor(this.index) : assert(index >= 0 && index <= 255);

  /// Palette index in the range `0..255`.
  final int index;

  @override
  bool operator ==(Object other) =>
      other is PtyIndexedColor && other.index == index;

  @override
  int get hashCode => Object.hash(PtyIndexedColor, index);

  @override
  String toString() => 'indexed($index)';
}

/// A 24-bit true-color value (`SGR 38;2;r;g;b`, `48;2;r;g;b`, `58:2::r:g:b`).
final class PtyRgbColor extends PtyScreenColor {
  /// Creates an RGB color.
  const PtyRgbColor(this.r, this.g, this.b)
    : assert(r >= 0 && r <= 255 && g >= 0 && g <= 255 && b >= 0 && b <= 255);

  /// Red channel in the range `0..255`.
  final int r;

  /// Green channel in the range `0..255`.
  final int g;

  /// Blue channel in the range `0..255`.
  final int b;

  @override
  bool operator ==(Object other) =>
      other is PtyRgbColor && other.r == r && other.g == g && other.b == b;

  @override
  int get hashCode => Object.hash(PtyRgbColor, r, g, b);

  @override
  String toString() => 'rgb($r, $g, $b)';
}

/// Underline decoration captured from `SGR 4` / `SGR 4:x`.
enum PtyUnderlineStyle { none, single, double, curly, dotted, dashed }

/// Immutable presentation attributes of a [PtyScreenCell].
///
/// This captures the SGR subset the Artisanal renderer emits: foreground,
/// background and underline colors (basic, 256-indexed, or RGB), underline
/// style, and the usual boolean text attributes.
final class PtyScreenStyle {
  /// Creates a style. Unspecified fields are off or default.
  const PtyScreenStyle({
    this.foreground,
    this.background,
    this.underlineColor,
    this.underline = PtyUnderlineStyle.none,
    this.bold = false,
    this.dim = false,
    this.italic = false,
    this.blink = false,
    this.rapidBlink = false,
    this.reverse = false,
    this.hidden = false,
    this.strikethrough = false,
  });

  /// The default terminal style.
  static const PtyScreenStyle none = PtyScreenStyle();

  /// Default foreground color, or `null` when the terminal default applies.
  final PtyScreenColor? foreground;

  /// Default background color, or `null` when the terminal default applies.
  final PtyScreenColor? background;

  /// Underline color, or `null` when the foreground color is used.
  final PtyScreenColor? underlineColor;

  /// Underline decoration style.
  final PtyUnderlineStyle underline;

  /// Bold intensity (`SGR 1`).
  final bool bold;

  /// Dim/faint intensity (`SGR 2`).
  final bool dim;

  /// Italic (`SGR 3`).
  final bool italic;

  /// Slow blink (`SGR 5`).
  final bool blink;

  /// Rapid blink (`SGR 6`).
  final bool rapidBlink;

  /// Reverse video (`SGR 7`).
  final bool reverse;

  /// Concealed text (`SGR 8`).
  final bool hidden;

  /// Strikethrough (`SGR 9`).
  final bool strikethrough;

  /// Whether no attribute or color is set.
  bool get isDefault => this == none;

  @override
  bool operator ==(Object other) =>
      other is PtyScreenStyle &&
      other.foreground == foreground &&
      other.background == background &&
      other.underlineColor == underlineColor &&
      other.underline == underline &&
      other.bold == bold &&
      other.dim == dim &&
      other.italic == italic &&
      other.blink == blink &&
      other.rapidBlink == rapidBlink &&
      other.reverse == reverse &&
      other.hidden == hidden &&
      other.strikethrough == strikethrough;

  @override
  int get hashCode => Object.hash(
    foreground,
    background,
    underlineColor,
    underline,
    bold,
    dim,
    italic,
    blink,
    rapidBlink,
    reverse,
    hidden,
    strikethrough,
  );

  @override
  String toString() {
    if (isDefault) return 'PtyScreenStyle()';
    final parts = <String>[];
    if (foreground != null) parts.add('fg=$foreground');
    if (background != null) parts.add('bg=$background');
    if (underlineColor != null) parts.add('ul=$underlineColor');
    if (underline != PtyUnderlineStyle.none) {
      parts.add('underline=${underline.name}');
    }
    if (bold) parts.add('bold');
    if (dim) parts.add('dim');
    if (italic) parts.add('italic');
    if (blink) parts.add('blink');
    if (rapidBlink) parts.add('rapidBlink');
    if (reverse) parts.add('reverse');
    if (hidden) parts.add('hidden');
    if (strikethrough) parts.add('strikethrough');
    return 'PtyScreenStyle(${parts.join(', ')})';
  }
}

/// Immutable content of one terminal cell.
final class PtyScreenCell {
  /// Creates a cell.
  const PtyScreenCell({
    required this.char,
    required this.width,
    this.style = PtyScreenStyle.none,
  });

  /// A default blank cell: one space, width 1, default style.
  static const PtyScreenCell blank = PtyScreenCell(char: ' ', width: 1);

  /// The grapheme stored in this cell.
  ///
  /// Wide characters occupy a lead cell with `width == 2` and a trailing
  /// continuation cell with an empty [char] and `width == 0`.
  final String char;

  /// Display width in terminal columns: `1` for normal cells, `2` for the
  /// leading cell of a wide character, and `0` for its continuation cell.
  final int width;

  /// Style captured when the cell was written.
  final PtyScreenStyle style;

  /// Whether this cell is the trailing half of a wide character.
  bool get isContinuation => width == 0;

  @override
  bool operator ==(Object other) =>
      other is PtyScreenCell &&
      other.char == char &&
      other.width == width &&
      other.style == style;

  @override
  int get hashCode => Object.hash(char, width, style);

  @override
  String toString() =>
      'PtyScreenCell(char: "$char", width: $width, style: $style)';
}

/// A location where [PtyScreenSnapshot.findText] found text on screen.
final class PtyTextMatch {
  /// Creates a text match. Coordinates are zero-based; [endRow] and
  /// [endColumn] are exclusive.
  const PtyTextMatch({
    required this.row,
    required this.column,
    required this.endRow,
    required this.endColumn,
    required this.text,
  });

  /// Zero-based row of the first character.
  final int row;

  /// Zero-based display column of the first character.
  final int column;

  /// Zero-based row immediately after the last character.
  final int endRow;

  /// Zero-based display column immediately after the last character.
  final int endColumn;

  /// The matched text as supplied to `findText`.
  final String text;

  @override
  bool operator ==(Object other) =>
      other is PtyTextMatch &&
      other.row == row &&
      other.column == column &&
      other.endRow == endRow &&
      other.endColumn == endColumn &&
      other.text == text;

  @override
  int get hashCode => Object.hash(row, column, endRow, endColumn, text);

  @override
  String toString() =>
      'PtyTextMatch("$text" at row $row, column $column '
      'to row $endRow, column $endColumn)';
}

/// Result of [PtySession.waitForScreenText]: the current screen and the
/// first match of the requested text on it.
final class PtyScreenMatch {
  /// Creates a screen match result.
  const PtyScreenMatch({required this.match, required this.screen});

  /// First occurrence of the requested text on the matched screen.
  final PtyTextMatch match;

  /// Immutable screen snapshot taken when the match was observed.
  final PtyScreenSnapshot screen;

  /// Zero-based row of the match.
  int get row => match.row;

  /// Zero-based display column of the match.
  int get column => match.column;

  /// Zero-based row immediately after the match.
  int get endRow => match.endRow;

  /// Zero-based display column immediately after the match.
  int get endColumn => match.endColumn;

  /// Matched text.
  String get text => match.text;
}

/// Result of [PtySession.waitForCell]: the matched cell, its zero-based
/// coordinates, and the immutable screen snapshot taken at match time.
final class PtyCellMatch {
  /// Creates a cell match result.
  const PtyCellMatch({
    required this.x,
    required this.y,
    required this.cell,
    required this.screen,
  });

  /// Zero-based display column of the matched cell.
  final int x;

  /// Zero-based display row of the matched cell.
  final int y;

  /// The immutable cell at `(x, y)` when it matched.
  final PtyScreenCell cell;

  /// Immutable screen snapshot taken when the cell matched.
  final PtyScreenSnapshot screen;
}

/// Immutable, detached snapshot of the emulated terminal screen.
///
/// A snapshot is a synchronous view of all output consumed so far. Later
/// output, erases, resizes, or alternate-screen switches never mutate an
/// existing snapshot, and mutating caller-held buffers never changes one.
///
/// [text] contains each row with trailing blank cells omitted, joined by
/// `\n`, with trailing blank rows omitted. [cellAt] exposes every grid cell,
/// including blank cells, wide-character continuation cells, and styles.
///
/// Two snapshots compare equal when their dimensions and every cell (content,
/// width, and style) match; diagnostics and raw-output tails are excluded from
/// equality.
final class PtyScreenSnapshot {
  PtyScreenSnapshot._({
    required this.columns,
    required this.rows,
    required List<PtyScreenCell> cells,
    required Map<String, int> diagnostics,
    required List<int> rawOutputTail,
  }) : _cells = List<PtyScreenCell>.unmodifiable(cells),
       diagnostics = Map<String, int>.unmodifiable(diagnostics),
       rawOutputTail = Uint8List.fromList(rawOutputTail).asUnmodifiableView() {
    if (columns <= 0 || rows <= 0) {
      throw ArgumentError('Screen dimensions must be positive.');
    }
    if (_cells.length != columns * rows) {
      throw ArgumentError(
        'Expected ${columns * rows} cells for ${columns}x$rows screen, '
        'got ${_cells.length}.',
      );
    }
    final rawLines = <String>[];
    for (var y = 0; y < rows; y++) {
      final buffer = StringBuffer();
      for (var x = 0; x < columns; x++) {
        final cell = _cells[y * columns + x];
        if (cell.width == 0) continue;
        buffer.write(cell.char);
      }
      var line = buffer.toString();
      var end = line.length;
      while (end > 0 && line.codeUnitAt(end - 1) == 0x20) {
        end--;
      }
      rawLines.add(line.substring(0, end));
    }
    var visibleRows = rawLines.length;
    while (visibleRows > 0 && rawLines[visibleRows - 1].isEmpty) {
      visibleRows--;
    }
    _lines = List<String>.unmodifiable(rawLines.take(visibleRows));
    _text = _lines.join('\n');
  }

  /// Terminal width in character cells.
  final int columns;

  /// Terminal height in character cells.
  final int rows;

  /// Unsupported or malformed sequence descriptions observed while applying
  /// output, mapped to occurrence counts.
  ///
  /// Unsupported sequences are never rendered as text. Known sequences the
  /// driver recognizes but does not model (for example mouse tracking modes
  /// or OSC window-title updates) are ignored without a diagnostic.
  final Map<String, int> diagnostics;

  /// Bounded tail of the raw output bytes consumed so far, in arrival order.
  ///
  /// Diagnostics and matcher failures escape these bytes before displaying
  /// them so terminal control sequences never reach CI logs unescaped.
  final Uint8List rawOutputTail;

  final List<PtyScreenCell> _cells;
  late final List<String> _lines;
  late final String _text;

  /// Plain-text rows with trailing blank cells and trailing blank rows
  /// omitted. Rows are separated by `\n`.
  String get text => _text;

  /// Plain-text rows included in [text].
  List<String> get lines => _lines;

  /// Returns the immutable cell at zero-based column [x], row [y].
  ///
  /// For a wide character, the lead cell has `width == 2` and the following
  /// continuation cell has `width == 0` and an empty [PtyScreenCell.char].
  PtyScreenCell cellAt(int x, int y) {
    if (x < 0 || x >= columns) {
      throw RangeError.range(x, 0, columns - 1, 'x');
    }
    if (y < 0 || y >= rows) {
      throw RangeError.range(y, 0, rows - 1, 'y');
    }
    return _cells[y * columns + x];
  }

  /// Finds all non-overlapping occurrences of [text] in [this.text].
  ///
  /// Coordinates are zero-based display cells; wide characters advance the
  /// column by their cell width. Multi-line searches are supported when
  /// [text] contains `\n`. Returns an unmodifiable list in reading order.
  /// Throws [ArgumentError] when [text] is empty.
  List<PtyTextMatch> findText(String text) {
    if (text.isEmpty) {
      throw ArgumentError.value(text, 'text', 'Must not be empty.');
    }
    final matches = <PtyTextMatch>[];
    var searchFrom = 0;
    while (true) {
      final index = _text.indexOf(text, searchFrom);
      if (index < 0) break;
      final start = _positionAt(index);
      final end = _positionAt(index + text.length);
      matches.add(
        PtyTextMatch(
          row: start.row,
          column: start.column,
          endRow: end.row,
          endColumn: end.column,
          text: text,
        ),
      );
      searchFrom = index + text.length;
    }
    return List<PtyTextMatch>.unmodifiable(matches);
  }

  /// Whether [text] occurs anywhere in [this.text].
  bool hasText(String text) => findText(text).isNotEmpty;

  ({int row, int column}) _positionAt(int offset) {
    var lineStart = 0;
    for (var y = 0; y < _lines.length; y++) {
      final line = _lines[y];
      final lineEnd = lineStart + line.length;
      if (offset <= lineEnd) {
        return (
          row: y,
          column: stringWidth(line.substring(0, offset - lineStart)),
        );
      }
      lineStart = lineEnd + 1;
    }
    if (_lines.isEmpty) return (row: 0, column: 0);
    final last = _lines.length - 1;
    return (row: last, column: stringWidth(_lines[last]));
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! PtyScreenSnapshot ||
        other.columns != columns ||
        other.rows != rows) {
      return false;
    }
    for (var i = 0; i < _cells.length; i++) {
      if (other._cells[i] != _cells[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(columns, rows, Object.hashAll(_cells));

  @override
  String toString() =>
      'PtyScreenSnapshot(${columns}x$rows, ${text.length} chars)';
}
