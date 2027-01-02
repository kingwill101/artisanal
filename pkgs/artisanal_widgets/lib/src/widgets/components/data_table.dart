import 'package:artisanal/layout.dart' show Layout;
import 'package:artisanal/style.dart' show Color, PanelBoxChars, Style;

import '_component_foundation.dart';

/// A simple data table widget that renders tabular data with column headers,
/// row separators, and optional theming.
///
/// Display-only: there are no row-selection, sorting, or per-cell
/// interaction callbacks, and rows are not focusable. Layer gesture or
/// focus handling around the table if interaction is needed.
///
/// ```dart
/// DataTable(
///   columns: ['Name', 'Age', 'City'],
///   rows: [
///     ['Alice', '30', 'NYC'],
///     ['Bob', '25', 'London'],
///   ],
/// )
/// ```
class DataTable extends StatelessWidget {
  DataTable({
    required this.columns,
    required this.rows,
    this.headerStyle,
    this.cellStyle,
    this.borderColor,
    this.borderStyle = DataTableBorderStyle.normal,
    super.key,
  }) : _headerCells = columns
           .map((value) => DataTableCell(value))
           .toList(growable: false),
       _cellRows = rows
           .map(
             (row) => row
                 .map((value) => DataTableCell(value))
                 .toList(growable: false),
           )
           .toList(growable: false);

  /// Creates a table with structured cells supporting spans and alignment.
  DataTable.cells({
    required List<DataTableCell> columns,
    required List<List<DataTableCell>> rows,
    this.headerStyle,
    this.cellStyle,
    this.borderColor,
    this.borderStyle = DataTableBorderStyle.normal,
    super.key,
  }) : columns = columns.map((cell) => cell.value).toList(growable: false),
       rows = rows
           .map((row) => row.map((cell) => cell.value).toList(growable: false))
           .toList(growable: false),
       _headerCells = List<DataTableCell>.unmodifiable(columns),
       _cellRows = rows
           .map((row) => List<DataTableCell>.unmodifiable(row))
           .toList(growable: false);

  /// Column header labels.
  final List<String> columns;

  /// Row data. Each inner list must have the same length as [columns].
  final List<List<String>> rows;

  final List<DataTableCell> _headerCells;
  final List<List<DataTableCell>> _cellRows;

  /// Style for header text. Defaults to bold theme title.
  final Style? headerStyle;

  /// Style for cell text. Defaults to theme body.
  final Style? cellStyle;

  /// Border/separator color. Defaults to theme border.
  final Color? borderColor;

  /// Border drawing style.
  final DataTableBorderStyle borderStyle;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final bColor = borderColor ?? theme.border;
    final hStyle =
        copyStyle(
            headerStyle ?? theme.titleSmall,
            hasDarkBackground: theme.hasDarkBackground,
          )
          ..foreground(theme.onSurface)
          ..bold();
    final cStyle = copyStyle(
      cellStyle ?? theme.bodyMedium,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(theme.onSurface);
    final bStyle = copyStyle(
      Style(),
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(bColor);

    // Calculate column widths. Each cell is measured once per build (the
    // span-expansion pass reuses those measurements), and the result is
    // memoized across builds of the same cell lists.
    final colCount = columns.length;
    var widths = _naturalWidths(colCount);
    // Pristine measurements: each layout pass copies these before
    // fitting, so a constraints-only relayout at a wider size regains
    // the natural widths instead of keeping an earlier shrink.
    final naturalWidths = List<int>.from(widths);

    final chars = _borderChars();
    final hasOuterBorder = chars.topLeft != null;

    // Build a horizontal rule line.
    String buildHRule(String h, String cross, String? left, String? right) {
      final parts = <String>[];
      if (left != null) parts.add('$left$h');
      for (var i = 0; i < colCount; i++) {
        parts.add(h * widths[i]);
        if (i < colCount - 1) {
          parts.add('$h$cross$h');
        }
      }
      if (right != null) parts.add('$h$right');
      return parts.join();
    }

    // Shrink columns proportionally (floor of 1 cell each) when the
    // natural content width exceeds the available constraint, so the
    // table fits narrow panes instead of painting past the edge.
    void fitWidths(int available) {
      if (colCount == 0) return;
      final overhead = (hasOuterBorder ? 4 : 0) + 3 * (colCount - 1);
      final budget = available - overhead;
      if (budget < colCount) return;
      var total = widths.fold<int>(0, (a, b) => a + b);
      if (total <= budget) return;
      for (var i = 0; i < colCount; i++) {
        final scaled = widths[i] * budget ~/ total;
        widths[i] = scaled < 1 ? 1 : scaled;
      }
      total = widths.fold<int>(0, (a, b) => a + b);
      // Remove the full remaining excess in one pass (each column can
      // give up to width-1). The budget >= colCount guard above
      // guarantees the columns can absorb it; a fixed pass limit
      // could stop while still over budget (e.g. one very wide
      // column plus many narrow ones).
      var excess = total - budget;
      for (var idx = 0; idx < colCount && excess > 0; idx++) {
        final reducible = widths[idx] - 1;
        if (reducible <= 0) continue;
        final take = reducible < excess ? reducible : excess;
        widths[idx] -= take;
        excess -= take;
      }
    }

    // Build a content row (header or data).
    Widget buildRow(List<DataTableCell> values, Style textStyle) {
      final cells = <Widget>[];
      if (hasOuterBorder) {
        cells.add(Text('${chars.v} ', style: bStyle));
      }
      var column = 0;
      var cellIndex = 0;
      while (column < colCount) {
        final cell = cellIndex < values.length
            ? values[cellIndex]
            : const DataTableCell('');
        final span = cell.columnSpan.clamp(1, colCount - column);
        final width = _spannedWidth(widths, column, span);
        final value = _align(
          Layout.truncate(cell.value, width),
          width,
          cell.textAlign,
        );
        cells.add(Text(value, style: cell.style ?? textStyle));
        column += span;
        cellIndex++;
        if (column < colCount) {
          cells.add(Text(' ${chars.v} ', style: bStyle));
        }
      }
      if (hasOuterBorder) {
        cells.add(Text(' ${chars.v}', style: bStyle));
      }
      return Row(gap: 0, children: cells);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth.isFinite
            ? constraints.maxWidth.round()
            : 1 << 20;
        widths = List<int>.from(naturalWidths);
        fitWidths(available);
        final children = <Widget>[];

        // Top border (only for styles with outer borders).
        if (hasOuterBorder) {
          children.add(
            Text(
              buildHRule(
                chars.h,
                chars.topCross!,
                chars.topLeft,
                chars.topRight,
              ),
              style: bStyle,
            ),
          );
        }

        // Header row.
        children.add(buildRow(_headerCells, hStyle));

        // Header separator.
        children.add(
          Text(
            buildHRule(
              chars.h,
              chars.cross,
              hasOuterBorder ? chars.leftCross : null,
              hasOuterBorder ? chars.rightCross : null,
            ),
            style: bStyle,
          ),
        );

        // Data rows.
        for (final row in _cellRows) {
          children.add(buildRow(row, cStyle));
        }

        // Bottom border (only for styles with outer borders).
        if (hasOuterBorder) {
          children.add(
            Text(
              buildHRule(
                chars.h,
                chars.bottomCross!,
                chars.bottomLeft,
                chars.bottomRight,
              ),
              style: bStyle,
            ),
          );
        }

        return Column(gap: 0, children: children);
      },
    );
  }

  _TableBorderChars _borderChars() {
    return switch (borderStyle) {
      DataTableBorderStyle.normal => _TableBorderChars(
        h: PanelBoxChars.single.horizontal,
        v: PanelBoxChars.single.vertical,
        cross: PanelBoxChars.single.cross,
      ),
      DataTableBorderStyle.rounded => _TableBorderChars(
        h: PanelBoxChars.rounded.horizontal,
        v: PanelBoxChars.rounded.vertical,
        cross: PanelBoxChars.rounded.cross,
        topLeft: PanelBoxChars.rounded.topLeft,
        topRight: PanelBoxChars.rounded.topRight,
        bottomLeft: PanelBoxChars.rounded.bottomLeft,
        bottomRight: PanelBoxChars.rounded.bottomRight,
        topCross: PanelBoxChars.rounded.topT,
        bottomCross: PanelBoxChars.rounded.bottomT,
        leftCross: PanelBoxChars.rounded.leftT,
        rightCross: PanelBoxChars.rounded.rightT,
      ),
      DataTableBorderStyle.heavy => _TableBorderChars(
        h: PanelBoxChars.heavy.horizontal,
        v: PanelBoxChars.heavy.vertical,
        cross: PanelBoxChars.heavy.cross,
      ),
      DataTableBorderStyle.dashed => _TableBorderChars(
        h: '╌',
        v: '╎',
        cross: PanelBoxChars.single.cross,
      ),
      DataTableBorderStyle.ascii => _TableBorderChars(
        h: PanelBoxChars.ascii.horizontal,
        v: PanelBoxChars.ascii.vertical,
        cross: PanelBoxChars.ascii.cross,
      ),
    };
  }

  // Single-entry memo of the last natural column widths. The ctor builds
  // unmodifiable cell lists, so identical lists always mean identical
  // content; widths depend only on cell text and spans (styles and theme
  // do not affect visible length), so no theme invalidation is needed.
  static List<DataTableCell>? _memoHeaderCells;
  static List<List<DataTableCell>>? _memoCellRows;
  static List<int>? _memoWidths;

  List<int> _naturalWidths(int colCount) {
    final memo = _memoWidths;
    if (memo != null &&
        memo.length == colCount &&
        identical(_memoHeaderCells, _headerCells) &&
        identical(_memoCellRows, _cellRows)) {
      return List<int>.from(memo);
    }
    var widths = List<int>.filled(colCount, 0);
    final headerWidths = _measureCells(_headerCells, widths);
    final rowWidths = <List<int>>[
      for (final row in _cellRows) _measureCells(row, widths),
    ];
    _expandWidthsForSpans(_headerCells, widths, headerWidths);
    for (var i = 0; i < _cellRows.length; i++) {
      _expandWidthsForSpans(_cellRows[i], widths, rowWidths[i]);
    }
    _memoHeaderCells = _headerCells;
    _memoCellRows = _cellRows;
    _memoWidths = List<int>.from(widths);
    return widths;
  }

  /// Measures each cell once and returns the per-cell widths in traversal
  /// order so the span pass does not measure the same text again.
  static List<int> _measureCells(List<DataTableCell> cells, List<int> widths) {
    final cellWidths = <int>[];
    var column = 0;
    for (final cell in cells) {
      if (column >= widths.length) break;
      final cellWidth = Layout.visibleLength(cell.value);
      cellWidths.add(cellWidth);
      if (cell.columnSpan == 1 && cellWidth > widths[column]) {
        widths[column] = cellWidth;
      }
      column += cell.columnSpan;
    }
    return cellWidths;
  }

  static void _expandWidthsForSpans(
    List<DataTableCell> cells,
    List<int> widths,
    List<int> cellWidths,
  ) {
    var column = 0;
    var cellIndex = 0;
    for (final cell in cells) {
      if (column >= widths.length) break;
      final span = cell.columnSpan.clamp(1, widths.length - column);
      final available = _spannedWidth(widths, column, span);
      final cellWidth = cellIndex < cellWidths.length
          ? cellWidths[cellIndex]
          : Layout.visibleLength(cell.value);
      final deficit = cellWidth - available;
      if (deficit > 0) {
        widths[column + span - 1] += deficit;
      }
      column += span;
      cellIndex++;
    }
  }

  static int _spannedWidth(List<int> widths, int start, int span) {
    var width = 0;
    for (var i = 0; i < span; i++) {
      width += widths[start + i];
    }
    // A span consumes the padding and separator columns that would otherwise
    // appear between its covered columns.
    return width + (span - 1) * 3;
  }

  static String _align(String value, int width, TextAlign alignment) {
    // Padding is computed in terminal cells, not code units, so wide
    // characters and truncation resets keep separators aligned.
    final remaining = width - Layout.visibleLength(value);
    if (remaining <= 0) return value;
    return switch (alignment) {
      TextAlign.right => '${' ' * remaining}$value',
      TextAlign.center =>
        '${' ' * (remaining ~/ 2)}$value${' ' * (remaining - remaining ~/ 2)}',
      TextAlign.left || TextAlign.justify => '$value${' ' * remaining}',
    };
  }
}

/// Structured content for a [DataTable.cells] table.
final class DataTableCell {
  /// Creates a table cell.
  const DataTableCell(
    this.value, {
    this.columnSpan = 1,
    this.textAlign = TextAlign.left,
    this.style,
  }) : assert(columnSpan > 0);

  /// Cell text.
  final String value;

  /// Number of logical columns consumed by this cell.
  final int columnSpan;

  /// Horizontal alignment inside the combined cell width.
  final TextAlign textAlign;

  /// Optional style overriding the table's header or body style.
  final Style? style;
}

/// Border style for [DataTable].
enum DataTableBorderStyle { normal, rounded, heavy, dashed, ascii }

/// Internal border character set for [DataTable].
///
/// When [topLeft] is non-null, the table renders a full outer border
/// (top, bottom, left, right edges with corner pieces).
class _TableBorderChars {
  const _TableBorderChars({
    required this.h,
    required this.v,
    required this.cross,
    this.topLeft,
    this.topRight,
    this.bottomLeft,
    this.bottomRight,
    this.topCross,
    this.bottomCross,
    this.leftCross,
    this.rightCross,
  });

  /// Horizontal line character (e.g., '─').
  final String h;

  /// Vertical line character (e.g., '│').
  final String v;

  /// Cross/intersection character (e.g., '┼').
  final String cross;

  /// Top-left corner (e.g., '╭'). Null means no outer border.
  final String? topLeft;

  /// Top-right corner (e.g., '╮').
  final String? topRight;

  /// Bottom-left corner (e.g., '╰').
  final String? bottomLeft;

  /// Bottom-right corner (e.g., '╯').
  final String? bottomRight;

  /// Top edge T-piece (e.g., '┬').
  final String? topCross;

  /// Bottom edge T-piece (e.g., '┴').
  final String? bottomCross;

  /// Left edge T-piece (e.g., '├').
  final String? leftCross;

  /// Right edge T-piece (e.g., '┤').
  final String? rightCross;
}
