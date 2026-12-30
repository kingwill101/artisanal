/// Shared text layout helpers for Bubbles components.
///
/// This module centralizes logic for:
/// - soft-wrapping grapheme-cluster lines into visual segments
/// - mapping terminal cell X positions into grapheme indices
///
/// It is intentionally UI-agnostic: prompts, gutters, and borders are handled
/// by the calling component.
// ignore_for_file: prefer_initializing_formals
library;

import 'dart:collection';
import 'dart:typed_data';

import 'package:ultraviolet/unicode.dart' as uni;

import '../editor_core/text_folding.dart' show FoldState;
import 'runeutil.dart';

/// A visual segment of an underlying content line.
final class VisualLine {
  const VisualLine({
    required this.rowIndex,
    required this.charOffset,
    required this.text,
    required this.graphemeCount,
    required this.displayWidth,
  });

  /// Index of the underlying (unwrapped) line.
  final int rowIndex;

  /// Grapheme offset into the underlying line where this segment begins.
  final int charOffset;

  /// Segment text (no prompt/gutter prefixes).
  final String text;

  /// Grapheme count in [text].
  final int graphemeCount;

  /// Terminal-cell width calculated while laying out [text].
  final int displayWidth;

  bool get isContinuation => charOffset > 0;
}

/// Returns visual lines for the given content.
///
/// [lines] MUST be grapheme-cluster tokenized (`List<List<String>>`).
List<VisualLine> buildVisualLines(
  List<List<String>> lines, {
  required bool softWrap,
  required int wrapWidthCells,
}) {
  return buildVisualLinesFromReader(
    lineCount: lines.length,
    lineTextAt: (index) => lines[index].join(),
    lineLengthAt: (index) => lines[index].length,
    lineGraphemesAt: (index) => lines[index],
    softWrap: softWrap,
    wrapWidthCells: wrapWidthCells,
  );
}

List<VisualLine> buildVisualLinesFromReader({
  required int lineCount,
  required String Function(int index) lineTextAt,
  required int Function(int index) lineLengthAt,
  List<String> Function(int index)? lineGraphemesAt,
  required bool softWrap,
  required int wrapWidthCells,
}) {
  final out = <VisualLine>[];

  for (var rowIndex = 0; rowIndex < lineCount; rowIndex++) {
    if (!softWrap || wrapWidthCells <= 0) {
      final text = lineTextAt(rowIndex);
      out.add(
        VisualLine(
          rowIndex: rowIndex,
          charOffset: 0,
          text: text,
          graphemeCount: lineLengthAt(rowIndex),
          displayWidth: _displayWidth(text),
        ),
      );
      continue;
    }

    final line = lineGraphemesAt!(rowIndex);
    var start = 0;
    while (start < line.length) {
      var width = 0;
      var end = start;
      while (end < line.length) {
        final w = runeWidth(uni.firstCodePoint(line[end]));
        if (width + w > wrapWidthCells) break;
        width += w;
        end += 1;
      }

      // Avoid infinite loop if the wrap width is too small.
      if (end == start) end = start + 1;

      final segment = line.sublist(start, end).join();
      out.add(
        VisualLine(
          rowIndex: rowIndex,
          charOffset: start,
          text: segment,
          graphemeCount: end - start,
          displayWidth: width,
        ),
      );

      start = end;
    }

    if (line.isEmpty) {
      out.add(
        VisualLine(
          rowIndex: rowIndex,
          charOffset: 0,
          text: '',
          graphemeCount: 0,
          displayWidth: 0,
        ),
      );
    }
  }

  return out;
}

/// A lazily materialized [VisualLine] list for very large
/// documents: construction never allocates per-line segment
/// objects or substrings. Without soft wrapping the visible-row
/// count comes from fold-range arithmetic alone (O(collapsed
/// ranges)); with soft wrapping it is one width-only counting
/// pass into an integer prefix array (graphemes are segmented
/// only for lines that actually exceed the wrap width).
/// Individual segments materialize on index access. This keeps
/// opening/scrolling multi-MB files from allocating millions of
/// segment objects up front. The maximum display width is
/// computed only when first read via [maxWidth] (full-line width;
/// an upper bound on segment width under wrapping).
final class LazyVisualLines extends ListBase<VisualLine> {
  LazyVisualLines({
    required int lineCount,
    required String Function(int index) lineTextAt,
    required int Function(int index) lineLengthAt,
    required int Function(int index) lineDisplayWidthAt,
    List<String> Function(int index)? lineGraphemesAt,
    required int wrapWidthCells,
    required FoldState? folds,
    List<int> Function(int Function(int) count)? buildRowIndex,
  }) : _lineCount = lineCount,
       _lineTextAt = lineTextAt,
       _lineLengthAt = lineLengthAt,
       _lineDisplayWidthAt = lineDisplayWidthAt,
       _lineGraphemesAt = lineGraphemesAt,
       _wrapWidthCells = wrapWidthCells {
    final collapsed = <({int startLine, int endLine})>[
      if (folds != null)
        for (final range in folds.ranges)
          if (folds.isCollapsedAt(range.startLine))
            (startLine: range.startLine, endLine: range.endLine),
    ]..sort((a, b) => a.startLine.compareTo(b.startLine));
    _collapsed = collapsed;
    if (wrapWidthCells <= 0) {
      var hidden = 0;
      for (final range in collapsed) {
        hidden += range.endLine - range.startLine;
      }
      _length = lineCount - hidden;
      return;
    }
    if (collapsed.isEmpty && buildRowIndex != null) {
      final rows = buildRowIndex(_segmentCount);
      _prefix = rows;
      _length = rows.last;
      return;
    }
    // Soft wrap: prefix[line] = visual rows before `line`.
    // Hidden lines contribute 0 rows (their prefix equals the
    // next visible line's prefix). Range pointer walks the
    // collapsed list once: O(lines + ranges + wrapped lines).
    final prefix = Int32List(lineCount + 1);
    var total = 0;
    var rangeIndex = 0;
    for (var line = 0; line < lineCount; line++) {
      prefix[line] = total;
      while (rangeIndex < collapsed.length &&
          line > collapsed[rangeIndex].endLine) {
        rangeIndex++;
      }
      final range = rangeIndex < collapsed.length
          ? collapsed[rangeIndex]
          : null;
      if (range != null && line > range.startLine && line <= range.endLine) {
        continue;
      }
      total += _segmentCount(line);
    }
    prefix[lineCount] = total;
    _prefix = prefix;
    _length = total;
  }

  final int _lineCount;
  final String Function(int) _lineTextAt;
  final int Function(int) _lineLengthAt;
  final int Function(int) _lineDisplayWidthAt;
  final List<String> Function(int)? _lineGraphemesAt;
  final int _wrapWidthCells;
  late final List<({int startLine, int endLine})> _collapsed;
  late final int _length;
  List<int>? _prefix;
  int? _maxWidth;
  final Map<int, VisualLine> _materialized = {};

  /// Visual segments of [line] under the wrap algorithm of
  /// [buildVisualLinesFromReader], counted from grapheme widths
  /// only (no substrings).
  int _segmentCount(int line) {
    final graphemeCount = _lineLengthAt(line);
    if (graphemeCount == 0) return 1;
    // runeWidth is at most 2 per grapheme, so lines whose double
    // grapheme count fits the wrap width never wrap — skip the
    // substring + width measurement for the (dominant) short
    // lines of a huge document.
    if (graphemeCount * 2 <= _wrapWidthCells) return 1;
    if (_lineDisplayWidthAt(line) <= _wrapWidthCells) return 1;
    final graphemes = _graphemesOf(line);
    var segments = 0;
    var start = 0;
    while (start < graphemes.length) {
      var width = 0;
      var end = start;
      while (end < graphemes.length) {
        final w = runeWidth(uni.firstCodePoint(graphemes[end]));
        if (width + w > _wrapWidthCells) break;
        width += w;
        end += 1;
      }
      if (end == start) end = start + 1;
      segments++;
      start = end;
    }
    return segments == 0 ? 1 : segments;
  }

  List<String> _graphemesOf(int line) {
    final provided = _lineGraphemesAt;
    if (provided != null) return provided(line);
    return uni.graphemes(_lineTextAt(line)).toList(growable: false);
  }

  /// Maximum display width over all visible lines, computed on
  /// first read (one width pass over visible lines).
  int get maxWidth {
    var result = _maxWidth;
    if (result != null) return result;
    var max = 0;
    for (var line = 0; line < _lineCount; line++) {
      if (_isHidden(line)) continue;
      final w = _lineDisplayWidthAt(line);
      if (w > max) max = w;
    }
    _maxWidth = max;
    return max;
  }

  bool _isHidden(int line) {
    for (final range in _collapsed) {
      if (line <= range.startLine) return false;
      if (line <= range.endLine) return true;
    }
    return false;
  }

  /// Visual index of the first segment of [logical], or null
  /// when the line is hidden inside a collapsed fold.
  int? visualIndexForLogical(int logical) {
    final prefix = _prefix;
    if (prefix != null) {
      if (_isHidden(logical)) return null;
      return prefix[logical];
    }
    var hidden = 0;
    for (final range in _collapsed) {
      if (logical <= range.startLine) break;
      if (logical <= range.endLine) return null;
      hidden += range.endLine - range.startLine;
    }
    return logical - hidden;
  }

  /// Maps a visual index to its logical line. Without wrapping
  /// this walks the collapsed ranges (headers are visible;
  /// hidden lines are `(startLine, endLine]`); with wrapping it
  /// binary-searches the prefix array for the largest line whose
  /// row offset is <= [visual].
  int _logicalForVisual(int visual) {
    final prefix = _prefix;
    if (prefix != null) {
      var lo = 0;
      var hi = _lineCount;
      while (lo < hi) {
        final mid = (lo + hi + 1) ~/ 2;
        if (prefix[mid] <= visual) {
          lo = mid;
        } else {
          hi = mid - 1;
        }
      }
      return lo;
    }
    var logical = visual;
    for (final range in _collapsed) {
      if (range.startLine >= logical) break;
      logical += range.endLine - range.startLine;
    }
    return logical;
  }

  @override
  int get length => _length;

  @override
  set length(int newLength) => throw UnsupportedError('LazyVisualLines');

  @override
  VisualLine operator [](int index) {
    RangeError.checkValidIndex(index, this);
    final cached = _materialized[index];
    if (cached != null) return cached;
    final logical = _logicalForVisual(index);
    final prefix = _prefix;
    final VisualLine line;
    if (prefix == null || _wrapWidthCells <= 0) {
      final text = _lineTextAt(logical);
      line = VisualLine(
        rowIndex: logical,
        charOffset: 0,
        text: text,
        graphemeCount: _lineLengthAt(logical),
        displayWidth: _lineDisplayWidthAt(logical),
      );
    } else {
      // Re-run the wrap algorithm for this one line and pick the
      // requested segment (mirrors buildVisualLinesFromReader).
      final segment = index - prefix[logical];
      final graphemes = _graphemesOf(logical);
      if (graphemes.isEmpty) {
        line = VisualLine(
          rowIndex: logical,
          charOffset: 0,
          text: '',
          graphemeCount: 0,
          displayWidth: 0,
        );
      } else {
        var start = 0;
        var current = 0;
        var width = 0;
        var end = start;
        while (true) {
          width = 0;
          end = start;
          while (end < graphemes.length) {
            final w = runeWidth(uni.firstCodePoint(graphemes[end]));
            if (width + w > _wrapWidthCells) break;
            width += w;
            end += 1;
          }
          if (end == start) end = start + 1;
          if (current == segment) break;
          current++;
          start = end;
        }
        line = VisualLine(
          rowIndex: logical,
          charOffset: start,
          text: graphemes.sublist(start, end).join(),
          graphemeCount: end - start,
          displayWidth: width,
        );
      }
    }
    _materialized[index] = line;
    return line;
  }

  @override
  void operator []=(int index, VisualLine value) =>
      throw UnsupportedError('LazyVisualLines');
}

int _displayWidth(String text) {
  // Fast path: printable ASCII has width 1 per code unit and is
  // its own grapheme segmentation. Most source lines qualify;
  // anything else falls through to full grapheme measurement.
  var width = 0;
  var asciiOnly = true;
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    if (unit < 0x20 || unit >= 0x7f) {
      asciiOnly = false;
      break;
    }
    width++;
  }
  if (asciiOnly) return width;
  width = 0;
  for (final grapheme in uni.graphemes(text)) {
    width += runeWidth(uni.firstCodePoint(grapheme));
  }
  return width;
}

/// Maps a local X position (cells within a visual segment) to a grapheme index.
///
/// Returns a value in `[0, graphemeCount]` where `graphemeCount` means “past end”.
int localCellXToGraphemeIndex(String segmentText, int localXCells) {
  if (localXCells <= 0) return 0;

  var cell = 0;
  var idx = 0;
  for (final g in uni.graphemes(segmentText)) {
    final w = runeWidth(uni.firstCodePoint(g));
    if (cell + w > localXCells) break;
    cell += w;
    idx += 1;
  }
  return idx;
}
