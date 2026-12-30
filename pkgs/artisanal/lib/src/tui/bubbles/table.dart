/// Table component for TUI applications.
///
/// This provides an interactive table with row selection, scrolling,
/// and keyboard navigation.
///
/// Based on the Bubble Tea table component.
library;

import 'package:artisanal/style.dart';

import '../behaviors/model_behavior_context.dart';
import '../tui.dart';
import 'runeutil.dart';
import 'viewport.dart';
import 'help.dart';

/// Table column definition.
class Column {
  /// Creates a column.
  Column({required this.title, required this.width});

  /// Column header title.
  final String title;

  /// Column width in characters.
  final int width;
}

/// Table row (list of cell values).
typedef Row = List<String>;

/// Key map for table navigation.
class TableKeyMap extends KeyMap {
  /// Creates a table key map with default bindings.
  TableKeyMap({
    KeyBinding? lineUp,
    KeyBinding? lineDown,
    KeyBinding? pageUp,
    KeyBinding? pageDown,
    KeyBinding? halfPageUp,
    KeyBinding? halfPageDown,
    KeyBinding? gotoTop,
    KeyBinding? gotoBottom,
  }) : lineUp =
           lineUp ??
           KeyBinding(
             keys: ['up', 'k'],
             help: Help(key: '${Arrows.up}/k', desc: 'up'),
           ),
       lineDown =
           lineDown ??
           KeyBinding(
             keys: ['down', 'j'],
             help: Help(key: '${Arrows.down}/j', desc: 'down'),
           ),
       pageUp =
           pageUp ??
           KeyBinding(
             keys: ['b', 'pgup'],
             help: Help(key: 'b/pgup', desc: 'page up'),
           ),
       pageDown =
           pageDown ??
           KeyBinding(
             keys: ['f', 'pgdown', ' '],
             help: Help(key: 'f/pgdn', desc: 'page down'),
           ),
       halfPageUp =
           halfPageUp ??
           KeyBinding(
             keys: ['u', 'ctrl+u'],
             help: Help(key: 'u', desc: '½ page up'),
           ),
       halfPageDown =
           halfPageDown ??
           KeyBinding(
             keys: ['d', 'ctrl+d'],
             help: Help(key: 'd', desc: '½ page down'),
           ),
       gotoTop =
           gotoTop ??
           KeyBinding(
             keys: ['home', 'g'],
             help: Help(key: 'g/home', desc: 'go to start'),
           ),
       gotoBottom =
           gotoBottom ??
           KeyBinding(
             keys: ['end', 'G'],
             help: Help(key: 'G/end', desc: 'go to end'),
           ) {
    shortHelp = [this.lineUp, this.lineDown];
    fullHelp = [
      [this.lineUp, this.lineDown],
      [this.gotoTop, this.gotoBottom],
      [this.pageUp, this.pageDown],
      [this.halfPageUp, this.halfPageDown],
    ];
  }

  /// Move selection up one row.
  final KeyBinding lineUp;

  /// Move selection down one row.
  final KeyBinding lineDown;

  /// Move selection up one page.
  final KeyBinding pageUp;

  /// Move selection down one page.
  final KeyBinding pageDown;

  /// Move selection up half a page.
  final KeyBinding halfPageUp;

  /// Move selection down half a page.
  final KeyBinding halfPageDown;

  /// Move selection to first row.
  final KeyBinding gotoTop;

  /// Move selection to last row.
  final KeyBinding gotoBottom;
}

/// Styles for table rendering.
class TableStyles {
  /// Creates table styles.
  TableStyles({Style? header, Style? cell, Style? selected})
    : header = header ?? Style().bold().padding(0, 1),
      cell = cell ?? Style().padding(0, 1),
      selected = selected ?? Style().bold().foreground(AnsiColor(212));

  /// Style for header cells.
  final Style header;

  /// Style for regular cells.
  final Style cell;

  /// Style for selected row.
  final Style selected;

  /// Creates default styles.
  factory TableStyles.defaults() => TableStyles();
}

/// Table model for interactive tables.
///
/// Features:
/// - Row selection with keyboard navigation
/// - Page up/down scrolling
/// - Configurable columns and styles
/// - Viewport scrolling for large tables
///
/// Example:
/// ```dart
/// final table = TableModel(
///   columns: [
///     Column(title: 'ID', width: 5),
///     Column(title: 'Name', width: 20),
///     Column(title: 'Status', width: 10),
///   ],
///   rows: [
///     ['1', 'Alice', 'Active'],
///     ['2', 'Bob', 'Inactive'],
///   ],
/// );
/// ```
class TableModel extends ViewComponent {
  /// Creates a new table model.
  TableModel({
    List<Column>? columns,
    List<Row>? rows,
    int? height,
    int? width,
    this._focused = false,
    TableKeyMap? keyMap,
    TableStyles? styles,
    HelpModel? help,
  }) : _columns = columns ?? [],
       _rows = rows ?? [],
       keyMap = keyMap ?? TableKeyMap(),
       styles = styles ?? TableStyles.defaults(),
       help = help ?? HelpModel() {
    // Highlight/cursor mechanics live in the behavior; scrolling and viewport
    // rendering remain table-owned as before.
    _navigation = ListNavigationBehavior<Row>(
      source: _createNavigationSource(_rows),
    );
    _navigationItems = List<Row>.of(_rows);
    _viewport = ViewportModel(width: 0, height: 20);
    if (height != null) setHeight(height);
    if (width != null) setWidth(width);
    updateViewport();
  }

  /// Key bindings.
  TableKeyMap keyMap;

  /// Help model.
  HelpModel help;

  /// Table styles.
  TableStyles styles;
  void setStyles(TableStyles s) {
    styles = s;
    updateViewport();
  }

  List<Column> _columns;
  List<Row> _rows;
  late final ListNavigationBehavior<Row> _navigation;
  List<Row>? _navigationItems;
  bool _focused;
  late ViewportModel _viewport;
  int _start = 0;
  int _end = 0;

  /// Gets the columns.
  List<Column> get columns => _columns;

  /// Sets the columns.
  set columns(List<Column> value) {
    _columns = value;
    updateViewport();
  }

  /// Sets the columns (parity with bubbles).
  void setColumns(List<Column> c) {
    columns = c;
  }

  /// Gets the rows.
  List<Row> get rows => _rows;

  /// Sets the rows.
  set rows(List<Row> value) {
    _rows = value;
    // updateSource preserves the highlighted row by stable key when it is
    // still present and clamps the index otherwise, matching the old guard.
    _syncNavigationSource();
    updateViewport();
  }

  /// Sets the rows (parity with bubbles).
  void setRows(List<Row> r) {
    rows = r;
  }

  /// Gets the cursor position.
  int get cursor {
    if (_rows.isEmpty) return 0;
    final highlight = _navigation.highlightIndex;
    if (highlight < 0) return 0;
    return highlight.clamp(0, _rows.length - 1);
  }

  /// Sets the cursor position.
  set cursor(int value) {
    _syncNavigationSource();
    _navigation.setHighlightIndex(value);
    updateViewport();
  }

  /// Sets the cursor position (parity with bubbles).
  void setCursor(int n) {
    cursor = n;
  }

  /// Returns the current cursor position (parity with bubbles).
  int getCursor() => cursor;

  /// Returns the rows (parity with bubbles).
  List<Row> getRows() => _rows;

  /// Returns the columns (parity with bubbles).
  List<Column> getColumns() => _columns;

  /// Whether the table is focused.
  bool get focused => _focused;

  /// Gets the viewport height.
  int get height => _viewport.height ?? 0;

  /// Gets the viewport width.
  int get width => _viewport.width;

  /// Gets the selected row, or null if none.
  Row? get selectedRow {
    if (_rows.isEmpty) return null;
    final index = cursor;
    if (index < 0 || index >= _rows.length) return null;
    return _rows[index];
  }

  /// Focus the table.
  void focus() {
    _focused = true;
    updateViewport();
  }

  /// Blur the table.
  void blur() {
    _focused = false;
    updateViewport();
  }

  /// Set the width of the table.
  void setWidth(int w) {
    _viewport = _viewport.copyWith(width: w);
    updateViewport();
  }

  /// Set the height of the table.
  void setHeight(int h) {
    final headerHeight = _headersView().split('\n').length;
    _viewport = _viewport.copyWith(height: h - headerHeight);
    updateViewport();
  }

  /// Move selection up by n rows.
  void moveUp(int n) {
    _moveHighlight(n, up: true);
    final current = cursor;
    final delta = n.abs();
    if (_start == 0) {
      _viewport = _viewport.copyWith(
        yOffset: _viewport.yOffset.clamp(0, current),
      );
    } else if (_start < (_viewport.height ?? 0)) {
      _viewport = _viewport.copyWith(
        yOffset: (_viewport.yOffset + delta)
            .clamp(0, current)
            .clamp(0, _viewport.height ?? 0),
      );
    } else if (_viewport.yOffset >= 1) {
      _viewport = _viewport.copyWith(
        yOffset: (_viewport.yOffset + delta).clamp(1, _viewport.height ?? 0),
      );
    }
    updateViewport();
  }

  /// Move selection down by n rows.
  void moveDown(int n) {
    _moveHighlight(n, up: false);
    final current = cursor;
    final delta = n.abs();
    updateViewport();

    if (_end == _rows.length && _viewport.yOffset > 0) {
      _viewport = _viewport.copyWith(
        yOffset: (_viewport.yOffset - delta).clamp(1, _viewport.height ?? 0),
      );
    } else if (current > (_end - _start) ~/ 2 && _viewport.yOffset > 0) {
      _viewport = _viewport.copyWith(
        yOffset: (_viewport.yOffset - delta).clamp(1, current),
      );
    } else if (_viewport.yOffset > 1) {
      // Keep current offset
    } else if (current > (_viewport.yOffset + (_viewport.height ?? 0) - 1)) {
      _viewport = _viewport.copyWith(
        yOffset: (_viewport.yOffset + 1).clamp(0, 1),
      );
    }
  }

  /// Move selection to first row.
  void gotoTop() {
    moveUp(cursor);
  }

  /// Move selection to last row.
  void gotoBottom() {
    moveDown(_rows.length);
  }

  void _moveHighlight(int n, {required bool up}) {
    _syncNavigationSource();
    final context = _createBehaviorContext();
    final steps = n.abs();
    final moveUpward = n.isNegative ? !up : up;
    for (var i = 0; i < steps; i++) {
      final before = _navigation.highlightIndex;
      final result = moveUpward
          ? _navigation.moveUp(context)
          : _navigation.moveDown(context);
      if (result is! Handled || _navigation.highlightIndex == before) break;
    }
  }

  ListSource<Row> _createNavigationSource(List<Row> rows) {
    return ListSourceAdapter<Row>(
      rows,
      // Row lists have identity equality; keeping the row object as the key
      // preserves the cursor when the same rows are reordered.
      keyOf: (row, index) => row,
      labelOf: (row, index) => row.join(' '),
      keywordsOf: (row, index) => const <String>[],
      // TableModel has no disabled-row concept.
      isEnabledOf: (row, index) => true,
    );
  }

  bool _sameRows(List<Row> a, List<Row> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  void _syncNavigationSource() {
    final current = List<Row>.of(_rows);
    final previous = _navigationItems;
    if (previous != null && _sameRows(previous, current)) return;
    _navigationItems = current;
    _navigation.updateSource(_createNavigationSource(current));
  }

  ModelBehaviorContext _createBehaviorContext() {
    return ModelBehaviorContext(ownerId: 'TableModel');
  }

  /// Load rows from a string value.
  ///
  /// Uses newlines to separate rows and [separator] to separate fields.
  void fromValues(String value, String separator) {
    final newRows = <Row>[];
    for (final line in value.split('\n')) {
      final row = line.split(separator);
      newRows.add(row);
    }
    rows = newRows;
  }

  /// Update the viewport content.
  void updateViewport() {
    _syncNavigationSource();
    final renderedRows = <String>[];
    final current = cursor;

    if (current >= 0) {
      _start = (current - (_viewport.height ?? 0)).clamp(0, current);
    } else {
      _start = 0;
    }
    _end = (current + (_viewport.height ?? 0)).clamp(current, _rows.length);

    for (var i = _start; i < _end; i++) {
      renderedRows.add(_renderRow(i));
    }

    _viewport = _viewport.setContent(renderedRows.join('\n'));
  }

  String _headersView() {
    final cells = <String>[];
    for (final col in _columns) {
      if (col.width <= 0) continue;

      final content = truncate(col.title, col.width, EllipsisChars.horizontal);
      final padded = Layout.pad(content, col.width);
      cells.add(styles.header.render(padded));
    }
    return Layout.joinHorizontal(VerticalAlign.top, cells);
  }

  String _renderRow(int r) {
    final cells = <String>[];
    for (var i = 0; i < _columns.length && i < _rows[r].length; i++) {
      final col = _columns[i];
      if (col.width <= 0) continue;

      final value = _rows[r][i];
      final content = truncate(value, col.width, EllipsisChars.horizontal);
      final padded = Layout.pad(content, col.width);
      cells.add(styles.cell.render(padded));
    }

    final row = Layout.joinHorizontal(VerticalAlign.top, cells);

    if (r == cursor) {
      return styles.selected.render(row);
    }

    return row;
  }

  @override
  Cmd? init() => null;

  @override
  (TableModel, Cmd?) update(Msg msg) {
    // Focus gating stays host-owned; behavior programmatic methods always get
    // a focused context so public moveUp/moveDown still work when blurred.
    if (!_focused) {
      return (this, null);
    }

    if (msg is KeyMsg) {
      if (keyMatches(msg.key, [keyMap.lineUp])) {
        moveUp(1);
      } else if (keyMatches(msg.key, [keyMap.lineDown])) {
        moveDown(1);
      } else if (keyMatches(msg.key, [keyMap.pageUp])) {
        moveUp(_viewport.height ?? 0);
      } else if (keyMatches(msg.key, [keyMap.pageDown])) {
        moveDown(_viewport.height ?? 0);
      } else if (keyMatches(msg.key, [keyMap.halfPageUp])) {
        moveUp((_viewport.height ?? 0) ~/ 2);
      } else if (keyMatches(msg.key, [keyMap.halfPageDown])) {
        moveDown((_viewport.height ?? 0) ~/ 2);
      } else if (keyMatches(msg.key, [keyMap.gotoTop])) {
        gotoTop();
      } else if (keyMatches(msg.key, [keyMap.gotoBottom])) {
        gotoBottom();
      }
    }

    return (this, null);
  }

  @override
  String view() {
    final header = _headersView();
    // The viewport clips rows to the table width; clip the header
    // the same way so columns+padding cannot paint past it.
    final clipped = width > 0 && Layout.visibleLength(header) > width
        ? Layout.truncate(header, width)
        : header;
    return '$clipped\n${_viewport.view()}';
  }

  /// Returns the help view for the keymap.
  String helpView() {
    return help.view(keyMap);
  }
}
