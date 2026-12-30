library;

import 'dart:math' as math;

import 'package:ultraviolet/unicode.dart' as uni;

import '../bubbles/text_layout.dart' as layout;
import '../bubbles/runeutil.dart';
import 'editor_state.dart';
import 'text_document.dart';
import 'text_folding.dart';

/// Supplies virtual (non-document) lines rendered directly below
/// the given logical line, e.g. inline diagnostic details. Virtual
/// lines occupy visual rows (shifting following lines down) but map
/// back to their logical line for cursor/hit-test resolution.
typedef VirtualLinesProvider = List<String> Function(int logicalLine);

final class TextViewLine {
  const TextViewLine({
    required this.visualRow,
    required this.logicalLine,
    required this.charOffset,
    required this.text,
    required this.graphemeCount,
    required this.displayWidth,
    required this.hasCursor,
    this.isVirtual = false,
  });

  final int visualRow;
  final int logicalLine;
  final int charOffset;
  final String text;
  final int graphemeCount;
  final int displayWidth;
  final bool hasCursor;

  /// Whether this is a virtual line injected below [logicalLine]
  /// (see [VirtualLinesProvider]) rather than document text.
  final bool isVirtual;
}

final class TextHitResult {
  const TextHitResult({
    required this.line,
    required this.column,
    required this.visualRow,
  });

  final int line;
  final int column;
  final int visualRow;
}

final class TextViewport {
  const TextViewport({
    required this.startRow,
    required this.endRow,
    required this.totalRows,
    required this.startColumn,
    required this.endColumn,
    required this.totalColumns,
  });

  final int startRow;
  final int endRow;
  final int totalRows;
  final int startColumn;
  final int endColumn;
  final int totalColumns;
}

final class TextVisualCursorPosition {
  const TextVisualCursorPosition({
    required this.visualRow,
    required this.column,
    required this.displayColumn,
    required this.startOffset,
    required this.endOffset,
  });

  final int visualRow;
  final int column;
  final int displayColumn;
  final int startOffset;
  final int endOffset;
}

final class TextView {
  TextView({
    this.width = 0,
    this.height = 0,
    this.softWrap = true,
    this.leadingColumns = 0,
    this.viewportStartRow = 0,
    this.viewportStartColumn = 0,
    this.scrollMargin = 0,
    this.folds,
  });

  int width;
  int height;
  bool softWrap;
  int leadingColumns;
  int viewportStartRow;
  int viewportStartColumn;
  double scrollMargin;

  /// Optional fold projection. Hidden lines are skipped; headers remain.
  FoldState? folds;

  /// Optional virtual lines injected below logical lines (see
  /// [VirtualLinesProvider]). Null/empty means none.
  VirtualLinesProvider? virtualLines;

  List<layout.VisualLine>? _cachedVisualLines;
  DocumentRowIndex? _rowIndex;
  Object? _cachedDocumentIdentity;
  int? _cachedDocumentRevision;
  int? _cachedWidth;
  bool? _cachedSoftWrap;
  FoldState? _cachedFolds;
  int? _cachedFoldRevision;
  int _cachedVisualMaxWidth = 0;

  int effectiveContentWidth() {
    if (width <= 0) {
      return 0;
    }
    return math.max(0, width - leadingColumns);
  }

  int effectiveWrapWidth() {
    if (!softWrap) {
      return 0;
    }
    return effectiveContentWidth();
  }

  List<TextViewLine> buildLines(TextDocument document, EditorState state) {
    final visual = _buildVisualLines(document);

    final result = _buildTextViewLineSlice(document, state, visual, 0, visual.length);

    final provider = virtualLines;
    if (provider == null) return result;
    final expanded = <TextViewLine>[];
    for (var i = 0; i < result.length; i++) {
      final line = result[i];
      expanded.add(line);
      final isLastSegment =
          i == result.length - 1 || result[i + 1].logicalLine != line.logicalLine;
      if (!isLastSegment) continue;
      for (final virtualText in provider(line.logicalLine)) {
        final graphemes = uni.graphemes(virtualText).toList(growable: false);
        expanded.add(
          TextViewLine(
            visualRow: expanded.length,
            logicalLine: line.logicalLine,
            charOffset: 0,
            text: virtualText,
            graphemeCount: graphemes.length,
            displayWidth: graphemes.fold(
              0,
              (sum, g) => sum + runeWidth(uni.firstCodePoint(g)),
            ),
            hasCursor: false,
            isVirtual: true,
          ),
        );
      }
    }
    if (expanded.length == result.length) return result;
    return [
      for (var i = 0; i < expanded.length; i++)
        TextViewLine(
          visualRow: i,
          logicalLine: expanded[i].logicalLine,
          charOffset: expanded[i].charOffset,
          text: expanded[i].text,
          graphemeCount: expanded[i].graphemeCount,
          displayWidth: expanded[i].displayWidth,
          hasCursor: expanded[i].hasCursor,
          isVirtual: expanded[i].isVirtual,
        ),
    ];
  }

  /// Materializes [TextViewLine]s for visual rows `[start, end)`
  /// of the cached visual list. `lineLength` is only consulted
  /// for the cursor line (it scans document segments).
  List<TextViewLine> _buildTextViewLineSlice(
    TextDocument document,
    EditorState state,
    List<layout.VisualLine> visual,
    int start,
    int end,
  ) {
    final result = <TextViewLine>[];
    for (var i = start; i < end; i++) {
      final line = visual[i];
      final onCursorLine = state.line == line.rowIndex;
      final cursorColumn = onCursorLine
          ? state.column.clamp(0, document.lineLength(line.rowIndex))
          : -1;
      final segStart = line.charOffset;
      final segEnd = segStart + line.graphemeCount;
      final hasCursor =
          onCursorLine && cursorColumn >= segStart && cursorColumn <= segEnd;

      result.add(
        TextViewLine(
          visualRow: i,
          logicalLine: line.rowIndex,
          charOffset: line.charOffset,
          text: line.text,
          graphemeCount: line.graphemeCount,
          displayWidth: line.displayWidth,
          hasCursor: hasCursor,
        ),
      );
    }
    return result;
  }

  int _displayColumnInSegment(String text, int column) {
    var displayColumn = 0;
    var index = 0;
    for (final grapheme in uni.graphemes(text)) {
      if (index >= column) break;
      displayColumn += runeWidth(uni.firstCodePoint(grapheme));
      index += 1;
    }
    return displayColumn;
  }

  /// Finds the visual segment containing the resolved cursor in
  /// the cached visual list, mirroring
  /// [_resolveCursorVisualPositionFromLines] segment selection.
  /// Returns (visual row index, segment) or null when empty.
  ({int row, layout.VisualLine line, int columnInSegment})?
  _findCursorSegment(
    TextDocument document,
    EditorState state,
    List<layout.VisualLine> visual, {
    TextPosition? cursor,
  }) {
    if (visual.isEmpty) return null;
    final clampedCursor = document.clampPosition(cursor ?? state.cursor);
    if (visual is layout.LazyVisualLines) {
      // Direct index arithmetic instead of scanning (and
      // materializing) every preceding line.
      final visibleLine = folds?.visibleLineFor(clampedCursor.line);
      final resolved = visibleLine == null || visibleLine == clampedCursor.line
          ? clampedCursor
          : TextPosition(line: visibleLine, column: 0);
      final firstRow = visual.visualIndexForLogical(resolved.line);
      if (firstRow != null && firstRow < visual.length) {
        var row = firstRow;
        var line = visual[row];
        // Soft-wrapped lines span several segments; advance to
        // the segment containing the cursor (a cursor exactly at
        // a segment end belongs to the next segment, matching
        // the generic scan below).
        while (row + 1 < visual.length &&
            resolved.column >= line.charOffset + line.graphemeCount) {
          final next = visual[row + 1];
          if (next.rowIndex != resolved.line) break;
          row++;
          line = next;
        }
        return (
          row: row,
          line: line,
          columnInSegment: (resolved.column - line.charOffset).clamp(
            0,
            line.graphemeCount,
          ),
        );
      }
    }
    final visibleCursorLine = folds?.visibleLineFor(clampedCursor.line);
    final resolved = visibleCursorLine == null || visibleCursorLine == clampedCursor.line
        ? clampedCursor
        : TextPosition(line: visibleCursorLine, column: 0);
    for (var i = 0; i < visual.length; i++) {
      final line = visual[i];
      if (line.rowIndex > resolved.line) break;
      if (resolved.line != line.rowIndex) continue;
      final segStart = line.charOffset;
      final segEnd = segStart + line.graphemeCount;
      if (resolved.column < segStart || resolved.column > segEnd) continue;
      if (resolved.column == segEnd && i + 1 < visual.length) {
        final next = visual[i + 1];
        if (next.rowIndex == line.rowIndex && next.charOffset == segEnd) {
          continue;
        }
      }
      return (
        row: i,
        line: line,
        columnInSegment: (resolved.column - segStart).clamp(
          0,
          line.graphemeCount,
        ),
      );
    }
    var row = visual.lastIndexWhere((line) => line.rowIndex == resolved.line);
    if (row < 0) row = visual.length - 1;
    final line = visual[row];
    final columnInSegment = resolved.line == line.rowIndex
        ? (resolved.column - line.charOffset).clamp(0, line.graphemeCount)
        : line.graphemeCount;
    return (row: row, line: line, columnInSegment: columnInSegment);
  }

  /// Viewport resolution directly from the cached visual list,
  /// without materializing [TextViewLine]s for every row.
  TextViewport _viewportFromVisual(
    TextDocument document,
    EditorState state,
    List<layout.VisualLine> visual, {
    required bool followCursor,
  }) {
    final totalRows = visual.length;
    final totalColumns = _cachedVisualMaxWidth < 0
        ? (1 << 30)
        : _cachedVisualMaxWidth;
    final viewportWidth = effectiveContentWidth();
    final cursor = _findCursorSegment(document, state, visual);
    final cursorRow = cursor?.row ?? 0;
    final cursorColumn = cursor == null
        ? 0
        : _displayColumnInSegment(cursor.line.text, cursor.columnInSegment);
    final verticalMargin = _resolvedScrollMargin(height);
    final horizontalMargin = softWrap
        ? 0
        : _resolvedScrollMargin(viewportWidth);

    final resolvedStartColumn = switch ((softWrap, viewportWidth > 0)) {
      (true, _) || (_, false) => 0,
      _ =>
        followCursor
            ? _resolveViewportStart(
                currentStart: viewportStartColumn,
                cursorOffset: cursorColumn,
                viewportExtent: viewportWidth,
                totalExtent: totalColumns,
                margin: horizontalMargin,
              )
            : viewportStartColumn.clamp(
                0,
                math.max(0, totalColumns - viewportWidth),
              ),
    }.toInt();
    final resolvedEndColumn = switch ((softWrap, viewportWidth > 0)) {
      (true, _) || (_, false) => totalColumns,
      _ => (resolvedStartColumn + viewportWidth).clamp(0, totalColumns),
    };

    final int startRow;
    final int endRow;
    if (height <= 0 || totalRows <= height) {
      startRow = 0;
      endRow = totalRows;
    } else if (followCursor) {
      startRow = _resolveViewportStart(
        currentStart: viewportStartRow,
        cursorOffset: cursorRow,
        viewportExtent: height,
        totalExtent: totalRows,
        margin: verticalMargin,
      );
      endRow = (startRow + height).clamp(0, totalRows);
    } else {
      startRow = viewportStartRow.clamp(0, totalRows - height);
      endRow = (startRow + height).clamp(0, totalRows);
    }

    return TextViewport(
      startRow: startRow,
      endRow: endRow,
      totalRows: totalRows,
      startColumn: resolvedStartColumn,
      endColumn: resolvedEndColumn,
      totalColumns: totalColumns,
    );
  }

  int totalVisualRows(TextDocument document) {
    final visual = _buildVisualLines(document);
    final provider = virtualLines;
    if (provider == null) return visual.length;
    var total = visual.length;
    final seen = <int>{};
    for (final line in visual) {
      if (seen.add(line.rowIndex)) {
        total += provider(line.rowIndex).length;
      }
    }
    return total;
  }

  int maxViewportStartRow(TextDocument document) {
    final totalRows = totalVisualRows(document);
    if (height <= 0 || totalRows <= height) {
      return 0;
    }
    return (totalRows - height).clamp(0, totalRows);
  }

  int totalVisualColumns(TextDocument document, EditorState state) {
    final lines = buildLines(document, state);
    return _totalVisualColumnsFromLines(lines);
  }

  int maxViewportStartColumn(TextDocument document, EditorState state) {
    if (softWrap) {
      return 0;
    }
    final viewportWidth = effectiveContentWidth();
    final totalColumns = totalVisualColumns(document, state);
    if (viewportWidth <= 0 || totalColumns <= viewportWidth) {
      return 0;
    }
    return (totalColumns - viewportWidth).clamp(0, totalColumns);
  }

  void scrollToRow(int row, TextDocument document) {
    viewportStartRow = row.clamp(0, maxViewportStartRow(document));
  }

  void scrollByRows(int delta, TextDocument document) {
    scrollToRow(viewportStartRow + delta, document);
  }

  void pageDown(TextDocument document) {
    final pageSize = height > 0 ? height : 1;
    scrollByRows(pageSize, document);
  }

  void pageUp(TextDocument document) {
    final pageSize = height > 0 ? height : 1;
    scrollByRows(-pageSize, document);
  }

  void scrollToColumn(int column, TextDocument document, EditorState state) {
    viewportStartColumn = column.clamp(
      0,
      maxViewportStartColumn(document, state),
    );
  }

  void scrollByColumns(int delta, TextDocument document, EditorState state) {
    scrollToColumn(viewportStartColumn + delta, document, state);
  }

  bool isCursorVisible(TextDocument document, EditorState state) {
    final cursor = resolveCursorVisualPosition(document, state);
    if (cursor == null) {
      return true;
    }
    final viewport = resolveViewport(document, state);
    final rowVisible =
        cursor.visualRow >= viewport.startRow &&
        cursor.visualRow < viewport.endRow;
    if (!rowVisible) {
      return false;
    }
    if (softWrap || effectiveContentWidth() <= 0) {
      return true;
    }
    return cursor.displayColumn >= viewport.startColumn &&
        cursor.displayColumn < viewport.endColumn;
  }

  int ensureCursorVisible(TextDocument document, EditorState state) {
    final viewport = resolveViewport(document, state);
    viewportStartRow = viewport.startRow;
    viewportStartColumn = viewport.startColumn;
    return viewportStartRow;
  }

  TextViewport resolveViewport(TextDocument document, EditorState state) {
    if (virtualLines == null) {
      return _viewportFromVisual(
        document,
        state,
        _buildVisualLines(document),
        followCursor: true,
      );
    }
    final lines = buildLines(document, state);
    return _resolveViewportFromLines(document, state, lines);
  }

  TextViewport _resolveViewportFromLines(
    TextDocument document,
    EditorState state,
    List<TextViewLine> lines,
  ) {
    final totalRows = lines.length;
    final totalColumns = _totalVisualColumnsFromLines(lines);
    final viewportWidth = effectiveContentWidth();
    final cursor = _resolveCursorVisualPositionFromLines(
      document,
      state,
      lines,
    );
    final cursorRow = cursor?.visualRow ?? 0;
    final cursorColumn = cursor?.displayColumn ?? 0;
    final verticalMargin = _resolvedScrollMargin(height);
    final horizontalMargin = softWrap
        ? 0
        : _resolvedScrollMargin(viewportWidth);

    final resolvedStartColumn = switch ((softWrap, viewportWidth > 0)) {
      (true, _) || (_, false) => 0,
      _ => _resolveViewportStart(
        currentStart: viewportStartColumn,
        cursorOffset: cursorColumn,
        viewportExtent: viewportWidth,
        totalExtent: totalColumns,
        margin: horizontalMargin,
      ),
    };
    final resolvedEndColumn = switch ((softWrap, viewportWidth > 0)) {
      (true, _) || (_, false) => totalColumns,
      _ => (resolvedStartColumn + viewportWidth).clamp(0, totalColumns),
    };

    if (height <= 0 || totalRows <= height) {
      return TextViewport(
        startRow: 0,
        endRow: totalRows,
        totalRows: totalRows,
        startColumn: resolvedStartColumn,
        endColumn: resolvedEndColumn,
        totalColumns: totalColumns,
      );
    }

    final resolvedStart = _resolveViewportStart(
      currentStart: viewportStartRow,
      cursorOffset: cursorRow,
      viewportExtent: height,
      totalExtent: totalRows,
      margin: verticalMargin,
    );

    return TextViewport(
      startRow: resolvedStart,
      endRow: (resolvedStart + height).clamp(0, totalRows),
      totalRows: totalRows,
      startColumn: resolvedStartColumn,
      endColumn: resolvedEndColumn,
      totalColumns: totalColumns,
    );
  }

  List<TextViewLine> buildViewportLines(
    TextDocument document,
    EditorState state,
  ) {
    if (virtualLines == null) {
      final visual = _buildVisualLines(document);
      final viewport = _viewportFromVisual(
        document,
        state,
        visual,
        followCursor: true,
      );
      viewportStartRow = viewport.startRow;
      viewportStartColumn = viewport.startColumn;
      return _buildTextViewLineSlice(
        document,
        state,
        visual,
        viewport.startRow,
        viewport.endRow,
      ).map((line) => _applyViewportColumnWindow(line, viewport)).toList(
        growable: false,
      );
    }
    final lines = buildLines(document, state);
    final viewport = _resolveViewportFromLines(document, state, lines);
    viewportStartRow = viewport.startRow;
    viewportStartColumn = viewport.startColumn;
    return lines
        .sublist(viewport.startRow, viewport.endRow)
        .map((line) => _applyViewportColumnWindow(line, viewport))
        .toList(growable: false);
  }

  List<TextViewLine> buildLinesForCurrentViewport(
    TextDocument document,
    EditorState state,
  ) {
    if (virtualLines == null) {
      final visual = _buildVisualLines(document);
      final viewport = _viewportFromVisual(
        document,
        state,
        visual,
        followCursor: false,
      );
      viewportStartRow = viewport.startRow;
      viewportStartColumn = viewport.startColumn;
      return _buildTextViewLineSlice(
        document,
        state,
        visual,
        viewport.startRow,
        viewport.endRow,
      ).map((line) => _applyViewportColumnWindow(line, viewport)).toList(
        growable: false,
      );
    }
    final lines = buildLines(document, state);
    final viewport = _resolveCurrentViewportFromLines(document, state, lines);
    viewportStartRow = viewport.startRow;
    viewportStartColumn = viewport.startColumn;
    return lines
        .sublist(viewport.startRow, viewport.endRow)
        .map((line) => _applyViewportColumnWindow(line, viewport))
        .toList(growable: false);
  }

  TextVisualCursorPosition? resolveCursorVisualPosition(
    TextDocument document,
    EditorState state, {
    TextPosition? cursor,
  }) {
    if (virtualLines == null) {
      final visual = _buildVisualLines(document);
      final found = _findCursorSegment(document, state, visual, cursor: cursor);
      if (found == null) return null;
      final line = found.line;
      return TextVisualCursorPosition(
        visualRow: found.row,
        column: found.columnInSegment,
        displayColumn: _displayColumnInSegment(
          line.text,
          found.columnInSegment,
        ),
        startOffset: document.offsetForPosition(
          TextPosition(line: line.rowIndex, column: line.charOffset),
        ),
        endOffset: document.offsetForPosition(
          TextPosition(
            line: line.rowIndex,
            column: line.charOffset + line.graphemeCount,
          ),
        ),
      );
    }
    final lines = buildLines(document, state);
    return _resolveCursorVisualPositionFromLines(
      document,
      state,
      lines,
      cursor: cursor,
    );
  }

  TextVisualCursorPosition? _resolveCursorVisualPositionFromLines(
    TextDocument document,
    EditorState state,
    List<TextViewLine> lines, {
    TextPosition? cursor,
  }) {
    if (lines.isEmpty) {
      return null;
    }

    final clampedCursor = document.clampPosition(cursor ?? state.cursor);
    final visibleCursorLine = folds?.visibleLineFor(clampedCursor.line);
    final resolvedCursor =
        visibleCursorLine == null || visibleCursorLine == clampedCursor.line
        ? clampedCursor
        : TextPosition(line: visibleCursorLine, column: 0);
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (resolvedCursor.line != line.logicalLine) {
        continue;
      }

      final segStart = line.charOffset;
      final segEnd = segStart + line.graphemeCount;
      if (resolvedCursor.column < segStart || resolvedCursor.column > segEnd) {
        continue;
      }

      if (resolvedCursor.column == segEnd && i + 1 < lines.length) {
        final next = lines[i + 1];
        if (next.logicalLine == line.logicalLine && next.charOffset == segEnd) {
          continue;
        }
      }

      return _visualCursorPositionForLine(
        document,
        lines,
        i,
        cursorColumn: resolvedCursor.column,
      );
    }

    final fallbackRow = lines.lastIndexWhere(
      (line) => line.logicalLine == resolvedCursor.line,
    );
    final resolvedRow = fallbackRow >= 0 ? fallbackRow : lines.length - 1;
    final fallbackLine = lines[resolvedRow];
    final fallbackColumn = fallbackLine.logicalLine == resolvedCursor.line
        ? resolvedCursor.column.clamp(
            fallbackLine.charOffset,
            fallbackLine.charOffset + fallbackLine.graphemeCount,
          )
        : fallbackLine.charOffset + fallbackLine.graphemeCount;

    return _visualCursorPositionForLine(
      document,
      lines,
      resolvedRow,
      cursorColumn: fallbackColumn,
    );
  }

  int offsetForDisplayColumn(
    TextDocument document,
    EditorState state, {
    required int visualRow,
    required int displayColumn,
  }) {
    final lines = buildLines(document, state);
    if (lines.isEmpty) {
      return 0;
    }

    final line = lines[visualRow.clamp(0, lines.length - 1)];
    final columnInSegment = layout.localCellXToGraphemeIndex(
      line.text,
      displayColumn,
    );

    return document.offsetForPosition(
      TextPosition(
        line: line.logicalLine,
        column: line.charOffset + columnInSegment,
      ),
    );
  }

  int cursorOffsetForVisualLineMove(
    TextDocument document,
    EditorState state, {
    required int lineDelta,
    int desiredDisplayColumn = -1,
    TextPosition? cursor,
  }) {
    final current = resolveCursorVisualPosition(
      document,
      state,
      cursor: cursor,
    );
    if (current == null) {
      return 0;
    }

    final lines = buildLines(document, state);
    if (lines.isEmpty) {
      return 0;
    }

    final targetRow = (current.visualRow + lineDelta).clamp(
      0,
      lines.length - 1,
    );
    final targetDisplayColumn = desiredDisplayColumn >= 0
        ? desiredDisplayColumn
        : current.displayColumn;

    return offsetForDisplayColumn(
      document,
      state,
      visualRow: targetRow,
      displayColumn: targetDisplayColumn,
    );
  }

  int cursorOffsetForVisualLineBoundary(
    TextDocument document,
    EditorState state, {
    required bool end,
    TextPosition? cursor,
  }) {
    final current = resolveCursorVisualPosition(
      document,
      state,
      cursor: cursor,
    );
    if (current == null) {
      return 0;
    }
    return end ? current.endOffset : current.startOffset;
  }

  int? cursorVisualRow(TextDocument document, EditorState state) {
    return resolveCursorVisualPosition(document, state)?.visualRow;
  }

  TextHitResult? hitTestContent(
    TextDocument document,
    EditorState state, {
    required int localX,
    required int visualRow,
  }) {
    final lines = softWrap
        ? buildViewportLines(document, state)
        : buildLinesForCurrentViewport(document, state);
    if (visualRow < 0 || visualRow >= lines.length) {
      return null;
    }

    final line = lines[visualRow];
    final columnInSegment = layout.localCellXToGraphemeIndex(line.text, localX);
    final column = line.charOffset + columnInSegment;
    final clampedColumn = column.clamp(
      0,
      document.lineLength(line.logicalLine),
    );

    return TextHitResult(
      line: line.logicalLine,
      column: clampedColumn,
      visualRow: visualRow,
    );
  }

  TextVisualCursorPosition _visualCursorPositionForLine(
    TextDocument document,
    List<TextViewLine> lines,
    int visualRow, {
    required int cursorColumn,
  }) {
    final line = lines[visualRow];
    final column = (cursorColumn - line.charOffset).clamp(
      0,
      line.graphemeCount,
    );

    var displayColumn = 0;
    var index = 0;
    for (final grapheme in uni.graphemes(line.text)) {
      if (index >= column) {
        break;
      }
      displayColumn += runeWidth(uni.firstCodePoint(grapheme));
      index += 1;
    }

    return TextVisualCursorPosition(
      visualRow: visualRow,
      column: column,
      displayColumn: displayColumn,
      startOffset: document.offsetForPosition(
        TextPosition(line: line.logicalLine, column: line.charOffset),
      ),
      endOffset: document.offsetForPosition(
        TextPosition(
          line: line.logicalLine,
          column: line.charOffset + line.graphemeCount,
        ),
      ),
    );
  }

  TextViewLine _applyViewportColumnWindow(
    TextViewLine line,
    TextViewport viewport,
  ) {
    if (softWrap || effectiveContentWidth() <= 0) {
      return line;
    }

    final clipped = _clipLineToViewport(
      line.text,
      startColumn: viewport.startColumn,
      width: viewport.endColumn - viewport.startColumn,
    );
    return TextViewLine(
      visualRow: line.visualRow,
      logicalLine: line.logicalLine,
      charOffset: line.charOffset + clipped.skippedGraphemes,
      text: clipped.text,
      graphemeCount: clipped.graphemeCount,
      displayWidth: clipped.displayWidth,
      hasCursor: line.hasCursor,
    );
  }

  ({String text, int skippedGraphemes, int graphemeCount, int displayWidth})
  _clipLineToViewport(
    String text, {
    required int startColumn,
    required int width,
  }) {
    if (width <= 0 || text.isEmpty) {
      final graphemes = uni.graphemes(text).toList(growable: false);
      return (
        text: width <= 0 ? '' : text,
        skippedGraphemes: 0,
        graphemeCount: width <= 0 ? 0 : graphemes.length,
        displayWidth: width <= 0 ? 0 : _displayWidth(text),
      );
    }

    final graphemes = uni.graphemes(text).toList(growable: false);
    var skippedGraphemes = 0;
    var skippedColumns = 0;
    while (skippedGraphemes < graphemes.length) {
      final widthDelta = runeWidth(
        uni.firstCodePoint(graphemes[skippedGraphemes]),
      );
      if (skippedColumns + widthDelta > startColumn) {
        break;
      }
      skippedColumns += widthDelta;
      skippedGraphemes += 1;
    }

    var visibleColumns = 0;
    var visibleEnd = skippedGraphemes;
    while (visibleEnd < graphemes.length) {
      final widthDelta = runeWidth(uni.firstCodePoint(graphemes[visibleEnd]));
      if (visibleColumns + widthDelta > width) {
        break;
      }
      visibleColumns += widthDelta;
      visibleEnd += 1;
    }

    final visible = graphemes.sublist(skippedGraphemes, visibleEnd);
    return (
      text: visible.join(),
      skippedGraphemes: skippedGraphemes,
      graphemeCount: visible.length,
      displayWidth: visibleColumns,
    );
  }

  int _displayWidth(String text) {
    var width = 0;
    for (final grapheme in uni.graphemes(text)) {
      width += runeWidth(uni.firstCodePoint(grapheme));
    }
    return width;
  }

  int _totalVisualColumnsFromLines(List<TextViewLine> lines) {
    var width = 0;
    for (final line in lines) {
      width = math.max(width, line.displayWidth);
    }
    return width;
  }

  int _resolvedScrollMargin(int viewportExtent) {
    if (viewportExtent <= 0 || scrollMargin <= 0) {
      return 0;
    }
    final margin = scrollMargin < 1
        ? (viewportExtent * scrollMargin).floor()
        : scrollMargin.floor();
    return margin.clamp(0, math.max(0, viewportExtent - 1));
  }

  int _resolveViewportStart({
    required int currentStart,
    required int cursorOffset,
    required int viewportExtent,
    required int totalExtent,
    required int margin,
  }) {
    if (viewportExtent <= 0 || totalExtent <= viewportExtent) {
      return 0;
    }

    final maxStart = (totalExtent - viewportExtent).clamp(0, totalExtent);
    final clampedStart = currentStart.clamp(0, maxStart);
    final visibleEnd = clampedStart + viewportExtent;
    if (cursorOffset < clampedStart + margin) {
      return (cursorOffset - margin).clamp(0, maxStart);
    }
    if (cursorOffset >= visibleEnd - margin) {
      return (cursorOffset - viewportExtent + margin + 1).clamp(0, maxStart);
    }
    return clampedStart;
  }

  TextViewport _resolveCurrentViewportFromLines(
    TextDocument document,
    EditorState state,
    List<TextViewLine> lines,
  ) {
    final totalRows = lines.length;
    final totalColumns = _totalVisualColumnsFromLines(lines);
    final viewportWidth = effectiveContentWidth();
    final startRow = height <= 0 || totalRows <= height
        ? 0
        : viewportStartRow.clamp(0, totalRows - height);
    final endRow = height <= 0 || totalRows <= height
        ? totalRows
        : (startRow + height).clamp(0, totalRows);
    final startColumn = switch ((softWrap, viewportWidth > 0)) {
      (true, _) || (_, false) => 0,
      _ => viewportStartColumn.clamp(
        0,
        math.max(0, totalColumns - viewportWidth),
      ),
    }.toInt();
    final endColumn = switch ((softWrap, viewportWidth > 0)) {
      (true, _) || (_, false) => totalColumns,
      _ => (startColumn + viewportWidth).clamp(0, totalColumns),
    }.toInt();

    return TextViewport(
      startRow: startRow,
      endRow: endRow,
      totalRows: totalRows,
      startColumn: startColumn,
      endColumn: endColumn,
      totalColumns: totalColumns,
    );
  }

  List<layout.VisualLine> _buildVisualLines(TextDocument document) {
    final foldRevision = folds?.revision;
    final cached = _cachedVisualLines;
    if (cached != null &&
        identical(_cachedDocumentIdentity, document.storageIdentity) &&
        _cachedDocumentRevision == document.revision &&
        _cachedWidth == effectiveWrapWidth() &&
        _cachedSoftWrap == softWrap &&
        identical(_cachedFolds, folds) &&
        _cachedFoldRevision == foldRevision) {
      return cached;
    }

    if (document.lineCount > 50000) {
      // Very large documents: avoid materializing every visual
      // line (substrings + segment objects) on first frame.
      // The lazy list counts rows up front (fold arithmetic when
      // unwrapped, a width-only prefix pass when wrapped) and
      // materializes individual segments on index access.
      final width = effectiveWrapWidth();
      if (_rowIndex?.width != width) {
        _rowIndex = width > 0 ? DocumentRowIndex(width) : null;
      }
      final lazy = layout.LazyVisualLines(
        buildRowIndex: (count) => _rowIndex!.build(document, count),
        lineCount: document.lineCount,
        lineTextAt: document.lineAt,
        lineLengthAt: document.lineLength,
        lineDisplayWidthAt: (line) => _displayWidth(document.lineAt(line)),
        lineGraphemesAt: softWrap ? document.lineGraphemesAt : null,
        wrapWidthCells: width,
        folds: folds,
      );
      _cachedVisualLines = lazy;
      // Deferred: computing the true maximum would walk every
      // line. -1 means "unknown/unbounded" for column clamping
      // until something actually needs the real value.
      _cachedVisualMaxWidth = -1;
      _cachedDocumentIdentity = document.storageIdentity;
      _cachedDocumentRevision = document.revision;
      _cachedWidth = effectiveWrapWidth();
      _cachedSoftWrap = softWrap;
      _cachedFolds = folds;
      _cachedFoldRevision = foldRevision;
      return lazy;
    }
    final visual = layout.buildVisualLinesFromReader(
      lineCount: document.lineCount,
      lineTextAt: document.lineAt,
      lineLengthAt: document.lineLength,
      lineGraphemesAt: softWrap ? document.lineGraphemesAt : null,
      softWrap: softWrap,
      wrapWidthCells: effectiveWrapWidth(),
    );
    final hidden = folds;
    final projected = hidden == null
        ? visual
        : <layout.VisualLine>[
            for (final line in visual)
              if (!hidden.isLineHidden(line.rowIndex)) line,
          ];
    _cachedVisualLines = projected;
    _cachedVisualMaxWidth = projected.fold<int>(
      0,
      (max, line) => math.max(max, line.displayWidth),
    );
    _cachedDocumentIdentity = document.storageIdentity;
    _cachedDocumentRevision = document.revision;
    _cachedWidth = effectiveWrapWidth();
    _cachedSoftWrap = softWrap;
    _cachedFolds = folds;
    _cachedFoldRevision = foldRevision;
    return projected;
  }
}
