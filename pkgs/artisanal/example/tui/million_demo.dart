import 'dart:math' as math;

import 'package:artisanal/style.dart';
import 'package:artisanal/tui.dart';

/// A one-million-row explorer whose rows are generated on demand by index.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/million_demo.dart
/// ```
///
/// Nothing is materialized: [MillionListSource] computes row fields from a
/// deterministic formula over `(seed, index)` and counts each generated row.
/// [ListNavigationBehavior] handles arrows, paging, home, and end directly on
/// the lazy source, while [MillionFrame] formats only the visible window per
/// frame. Press `g`, type a 1-based row number, and press `enter` to jump
/// anywhere in the million rows (out-of-range values clamp; non-numeric input
/// reports an error and stays in the input). `q` (or `ctrl+c`) quits and the
/// mouse wheel moves the selection when mouse reporting is enabled.
Future<void> main() async {
  await runProgram(
    MillionDemoModel(),
    options: const ProgramOptions(
      altScreen: true,
      mouseMode: MouseMode.cellMotion,
    ),
  );
}

/// TEA wrapper around the headless [MillionModel].
///
/// The model is driven by [KeyMsg]s, [MouseMsg]s, and [WindowSizeMsg]s. Keeping
/// state in [MillionModel] means tests can drive navigation, goto, and window
/// generation deterministically without starting a terminal loop.
final class MillionDemoModel implements Model {
  /// Creates the demo model, optionally wrapping an existing [MillionModel].
  MillionDemoModel({MillionModel? model}) : model = model ?? MillionModel();

  /// Headless million-row model and state.
  final MillionModel model;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case final KeyMsg keyMsg:
        if (model.handleKey(keyMsg)) return (this, Cmd.quit());
      case MouseMsg(:final action, :final button):
        if (action == MouseAction.wheel) {
          if (button == MouseButton.wheelUp) {
            model.scrollBy(-3);
          } else if (button == MouseButton.wheelDown) {
            model.scrollBy(3);
          }
        }
      case WindowSizeMsg(:final width, :final height):
        model.updateLayout(width, height);
      case _:
        break;
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: model.fallbackText(),
    windowTitle: 'Artisanal million row demo',
    paint: (frame) => frame.render(MillionFrame(model), frame.area),
  );
}

/// Category bucket names assigned to generated rows.
const List<String> millionCategories = <String>[
  'ingest',
  'billing',
  'search',
  'render',
  'cache',
  'queue',
  'storage',
  'network',
  'sensor',
  'ledger',
  'auth',
  'notify',
];

const int _mask32 = 0xffffffff;
const int _baseEpochMs = 1704067200000; // 2024-01-01T00:00:00Z

int _mul32(int a, int b) {
  final aLow = a & 0xffff;
  final aHigh = (a >>> 16) & 0xffff;
  final bLow = b & 0xffff;
  final bHigh = (b >>> 16) & 0xffff;
  final low = aLow * bLow;
  final cross = aLow * bHigh + aHigh * bLow;
  return (low + ((cross & 0xffff) << 16)) & _mask32;
}

int _mix32(int seed, int index) {
  var x = ((seed & _mask32) + _mul32(index & _mask32, 0x9e3779b1)) & _mask32;
  x = _mul32(x ^ (x >>> 16), 0x85ebca6b);
  x = _mul32(x ^ (x >>> 13), 0xc2b2ae35);
  return (x ^ (x >>> 16)) & _mask32;
}

String _hex32(int value) => (value & _mask32).toRadixString(16).padLeft(8, '0');

final List<String> _twoDigits = List<String>.generate(
  60,
  (value) => value.toString().padLeft(2, '0'),
);
final List<String> _threeDigits = List<String>.generate(
  1000,
  (value) => value.toString().padLeft(3, '0'),
);

String _formatClock(int epochMs) {
  final dayMs = ((epochMs % 86400000) + 86400000) % 86400000;
  final hours = dayMs ~/ 3600000;
  final minutes = (dayMs % 3600000) ~/ 60000;
  final seconds = (dayMs % 60000) ~/ 1000;
  final millis = dayMs % 1000;
  return '${_twoDigits[hours]}:${_twoDigits[minutes]}:'
      '${_twoDigits[seconds]}.${_threeDigits[millis]}';
}

/// One generated row; every field is derived from `(seed, index)`.
final class MillionRow {
  const MillionRow({
    required this.id,
    required this.index,
    required this.categoryBucket,
    required this.category,
    required this.timestampMs,
    required this.clock,
    required this.checksum,
    required this.line,
  });

  /// Computes the row at 0-based [index] deterministically from [seed].
  factory MillionRow.at(int index, {required int seed}) {
    final h = _mix32(seed, index);
    final h2 = _mix32(seed ^ 0x9e3779b9, index + 0x7f4a7c15);
    final bucket = h % millionCategories.length;
    final category = millionCategories[bucket];
    final timestampMs = _baseEpochMs + index * 250 + (h % 250);
    final clock = _formatClock(timestampMs);
    final checksum = '${_hex32(h)}${_hex32(h2)}';
    final id = index + 1;
    final line =
        '${id.toString().padLeft(7)}  '
        '${category.padRight(8)}  '
        '$clock  '
        '$checksum';
    return MillionRow(
      id: id,
      index: index,
      categoryBucket: bucket,
      category: category,
      timestampMs: timestampMs,
      clock: clock,
      checksum: checksum,
      line: line,
    );
  }

  /// 1-based row number, also used as the stable list key.
  final int id;

  /// 0-based source index.
  final int index;

  /// Category bucket index in `[0, millionCategories.length)`.
  final int categoryBucket;

  /// Category bucket label.
  final String category;

  /// Synthetic timestamp in milliseconds since the Unix epoch (UTC).
  final int timestampMs;

  /// `HH:MM:SS.mmm` clock text for [timestampMs].
  final String clock;

  /// Deterministic 16-hex-character checksum text.
  final String checksum;

  /// Preformatted table line: `ID CATEGORY TIME CHECKSUM`.
  final String line;

  /// ISO-8601 UTC timestamp used by the detail pane.
  String get isoTimestamp => DateTime.fromMillisecondsSinceEpoch(
    timestampMs,
    isUtc: true,
  ).toIso8601String();
}

/// Lazy [ListSource] of [count] rows that generates each item from its index.
///
/// [itemAt] runs the deterministic formula and increments [generated]. Keys,
/// `isEnabled`, and `indexOfKey` are O(1) and never generate row content, so
/// navigation over the full million-row space costs no generations until a
/// window is actually painted. [labelAt] (used by typeahead) does generate the
/// row because it returns the formatted line.
final class MillionListSource implements ListSource<MillionRow> {
  /// Creates a source of [count] rows seeded with [seed].
  MillionListSource({this.seed = defaultSeed, this.count = defaultCount})
    : assert(count > 0);

  /// Default deterministic seed.
  static const int defaultSeed = 202601;

  /// Default number of generated rows (one million).
  static const int defaultCount = 1000000;

  /// Seed mixed into every row formula.
  final int seed;

  /// Total rows exposed by this source.
  final int count;

  int _generated = 0;

  /// Number of rows generated through [itemAt] / [labelAt] so far.
  int get generated => _generated;

  /// Resets [generated] to zero (useful for per-phase measurements).
  void resetGenerationCounter() {
    _generated = 0;
  }

  @override
  int get length => count;

  @override
  Object keyAt(int index) {
    _checkIndex(index);
    return index + 1;
  }

  @override
  MillionRow itemAt(int index) {
    _checkIndex(index);
    _generated++;
    return MillionRow.at(index, seed: seed);
  }

  @override
  String labelAt(int index) {
    _checkIndex(index);
    _generated++;
    return MillionRow.at(index, seed: seed).line;
  }

  @override
  bool isEnabled(int index) {
    _checkIndex(index);
    return true;
  }

  @override
  List<String> keywordsAt(int index) {
    _checkIndex(index);
    return const <String>[];
  }

  @override
  int indexOfKey(Object? key) {
    if (key is! int || key < 1 || key > count) return -1;
    return key - 1;
  }

  void _checkIndex(int index) {
    if (index < 0 || index >= count) {
      throw RangeError.range(index, 0, count - 1, 'index');
    }
  }
}

/// Parses a goto row number from [input].
///
/// Accepts a trimmed signed decimal integer and saturates very long digit
/// strings far above any list size. Returns `null` for empty or non-numeric
/// input so callers can show error feedback.
int? parseGotoRow(String input) {
  final text = input.trim();
  if (text.isEmpty) return null;
  final match = _gotoPattern.firstMatch(text);
  if (match == null) return null;
  final negative = match.group(1) == '-';
  final digits = match.group(2)!;
  const cap = 1000000000000000;
  var value = 0;
  for (final unit in digits.codeUnits) {
    if (value > (cap - 9) ~/ 10) {
      value = cap;
      break;
    }
    value = value * 10 + (unit - 0x30);
  }
  return negative ? -value : value;
}

final RegExp _gotoPattern = RegExp(r'^([+-]?)(\d+)$');

/// Minimal behavior host context for the TEA model.
///
/// Mirrors the package-internal `ModelBehaviorContext`; this demo only needs
/// focused dispatch and rebuild/paint no-ops for [ListNavigationBehavior].
final class _MillionBehaviorContext implements BehaviorContext {
  @override
  String get ownerId => 'million-demo';

  @override
  bool get isFocused => true;

  @override
  BehaviorLayout? get layout => null;

  @override
  void requestRebuild() {}

  @override
  void requestRepaint() {}

  @override
  void capturePointer() =>
      throw UnsupportedError('million demo has no pointer capture');

  @override
  void releasePointer() =>
      throw UnsupportedError('million demo has no pointer capture');

  @override
  LayerHost? get layerHost => null;

  @override
  void pushLayer(Object layer) =>
      throw UnsupportedError('million demo has no behavior layers');

  @override
  void popLayer(Object layer) =>
      throw UnsupportedError('million demo has no behavior layers');

  @override
  String? get currentFocus =>
      throw UnsupportedError('million demo has no focus registry');

  @override
  bool requestFocus(String focusId) =>
      throw UnsupportedError('million demo has no focus registry');

  @override
  bool restoreFocus(String? focusId) =>
      throw UnsupportedError('million demo has no focus registry');

  @override
  void emit(Msg message) {}

  @override
  void run(Cmd command) {}
}

/// The rows generated for one visible window plus its accounting.
final class MillionWindow {
  const MillionWindow({
    required this.scrollTop,
    required this.viewportRows,
    required this.totalRows,
    required this.selectedIndex,
    required this.rows,
    required this.selectedRow,
    required this.generatedThisFrame,
  });

  /// 0-based index of the first row in [rows].
  final int scrollTop;

  /// Configured window capacity in rows.
  final int viewportRows;

  /// Total rows in the lazy source.
  final int totalRows;

  /// Highlighted source index, or `-1` when empty.
  final int selectedIndex;

  /// Rows generated for the visible window, in source order.
  final List<MillionRow> rows;

  /// Generated row for [selectedIndex] (reused from [rows] when visible).
  final MillionRow? selectedRow;

  /// Rows generated while building this window.
  final int generatedThisFrame;
}

/// Headless million-row state: lazy source, navigation, goto input, and
/// windowed generation.
///
/// The TEA wrapper [MillionDemoModel] and tests both drive this class; nothing
/// here touches a terminal, timer, or wall clock. Navigation mutates only the
/// highlight and scroll offset, while [buildWindow] is the single place that
/// materializes row content for a frame.
final class MillionModel {
  /// Creates a model over a lazy source of [count] formula-generated rows.
  MillionModel({
    int seed = MillionListSource.defaultSeed,
    int count = MillionListSource.defaultCount,
    int viewportRows = defaultViewportRows,
    bool wrap = false,
  }) : assert(count > 0),
       assert(viewportRows > 0),
       source = MillionListSource(seed: seed, count: count),
       _viewportRows = viewportRows {
    _navigation = ListNavigationBehavior<MillionRow>(
      source: source,
      pageSize: viewportRows,
      wrap: wrap,
    );
  }

  /// Default visible window size before a layout is known.
  static const int defaultViewportRows = 12;

  /// Lazy formula-backed source; [MillionListSource.generated] counts rows.
  final MillionListSource source;

  final _MillionBehaviorContext _context = _MillionBehaviorContext();
  late final ListNavigationBehavior<MillionRow> _navigation;

  bool _gotoEditing = false;
  String _gotoText = '';
  String? _gotoError;
  String? _gotoNotice;

  int _viewportRows;
  int _scrollTop = 0;
  int _lastFrameGenerated = 0;

  /// Deterministic seed for the row formula.
  int get seed => source.seed;

  /// Total rows in the lazy source.
  int get totalRows => source.length;

  /// Configured visible window capacity.
  int get viewportRows => _viewportRows;

  /// 0-based index of the first visible row.
  int get scrollTop => _scrollTop;

  /// Highlighted 0-based source index, or `-1` when the source is empty.
  int get selectedIndex => _navigation.highlightIndex;

  /// Whether one-step navigation wraps past the ends.
  bool get wrap => _navigation.wrap;

  /// Rows generated while building the most recent window.
  int get lastFrameGenerated => _lastFrameGenerated;

  /// Whether the goto row input is active.
  bool get gotoEditing => _gotoEditing;

  /// Current goto input text.
  String get gotoText => _gotoText;

  /// Error feedback for invalid goto input, or `null`.
  String? get gotoError => _gotoError;

  /// Feedback message from the last successful goto, or `null`.
  String? get gotoNotice => _gotoNotice;

  /// Generates and returns the visible window for the current state.
  ///
  /// This is the only method that materializes row content for rendering: it
  /// calls [MillionListSource.itemAt] once per visible row, reuses the visible
  /// selected row for the detail pane, and records [lastFrameGenerated] as the
  /// delta in [MillionListSource.generated].
  MillionWindow buildWindow() {
    final before = source.generated;
    final total = source.length;
    var top = _scrollTop;
    final maxTop = math.max(0, total - _viewportRows);
    if (top > maxTop) top = maxTop;
    if (top < 0) top = 0;
    _scrollTop = top;
    final windowCount = math.min(_viewportRows, total - top);
    final selected = selectedIndex;
    final rows = <MillionRow>[];
    MillionRow? selectedRow;
    for (var offset = 0; offset < windowCount; offset++) {
      final index = top + offset;
      final row = source.itemAt(index);
      rows.add(row);
      if (index == selected) selectedRow = row;
    }
    if (selected >= 0 && selected < total && selectedRow == null) {
      selectedRow = source.itemAt(selected);
    }
    final generated = source.generated - before;
    _lastFrameGenerated = generated;
    return MillionWindow(
      scrollTop: top,
      viewportRows: _viewportRows,
      totalRows: total,
      selectedIndex: selected,
      rows: List<MillionRow>.unmodifiable(rows),
      selectedRow: selectedRow,
      generatedThisFrame: generated,
    );
  }

  /// Updates the window height and navigation page size.
  void setViewportRows(int rows) {
    if (rows < 1) rows = 1;
    if (rows == _viewportRows) return;
    _viewportRows = rows;
    _navigation.updateOptions(pageSize: rows);
    _revealSelection();
  }

  /// Syncs visible rows from a terminal size using the demo's frame layout.
  void updateLayout(int width, int height) {
    setViewportRows(millionTableRows(width, height));
  }

  /// Starts goto row input, clearing previous text and feedback.
  void beginGoto() {
    _gotoEditing = true;
    _gotoText = '';
    _gotoError = null;
    _gotoNotice = null;
  }

  /// Cancels goto input without moving the selection.
  void cancelGoto() {
    _gotoEditing = false;
    _gotoText = '';
    _gotoError = null;
  }

  /// Validates and applies the current goto input; returns whether it jumped.
  ///
  /// Valid row numbers are 1-based and clamp to `[1, totalRows]`. Garbage or
  /// empty input sets [gotoError] and keeps editing active.
  bool submitGoto() {
    if (!_gotoEditing) return false;
    final trimmed = _gotoText.trim();
    final parsed = parseGotoRow(_gotoText);
    if (parsed == null) {
      _gotoError = trimmed.isEmpty
          ? 'row number required'
          : 'not a row number: "$trimmed"';
      _gotoNotice = null;
      return false;
    }
    final total = source.length;
    final clamped = parsed < 1 ? 1 : (parsed > total ? total : parsed);
    _navigation.setHighlightIndex(clamped - 1);
    _revealSelection();
    _gotoEditing = false;
    _gotoText = '';
    _gotoError = null;
    _gotoNotice = clamped == parsed
        ? 'row $clamped'
        : 'row $parsed clamped to $clamped';
    return true;
  }

  /// Moves the selection by [deltaRows] (wheel up negative, wheel down
  /// positive), clamping at the ends.
  void scrollBy(int deltaRows) {
    final total = source.length;
    if (deltaRows == 0 || total <= 0) return;
    final current = selectedIndex < 0 ? 0 : selectedIndex;
    final target = (current + deltaRows).clamp(0, total - 1).toInt();
    _navigation.setHighlightIndex(target);
    _revealSelection();
  }

  /// Handles one key event and returns `true` when the app should quit.
  bool handleKey(KeyMsg msg) {
    final key = msg.key;
    if (key.isRelease) return false;
    if (_isCtrlC(key)) return true;
    if (_gotoEditing) {
      _handleGotoEditingKey(key);
      return false;
    }
    if (_isPlainRune(key, 0x67)) {
      beginGoto();
      return false;
    }
    if (_isPlainRune(key, 0x71)) return true;
    if (_isPlainRune(key, 0x6a)) {
      if (_navigation.moveDown(_context) is Handled) _revealSelection();
      return false;
    }
    if (_isPlainRune(key, 0x6b)) {
      if (_navigation.moveUp(_context) is Handled) _revealSelection();
      return false;
    }
    switch (key.type) {
      case KeyType.up:
      case KeyType.down:
      case KeyType.pageUp:
      case KeyType.pageDown:
      case KeyType.home:
      case KeyType.end:
        if (_navigation.onKey(msg, _context) is Handled) _revealSelection();
      default:
        break;
    }
    return false;
  }

  /// Plain-text fallback for non-frame renderers without generating rows.
  String fallbackText() {
    final selected = selectedIndex;
    final visible = math.min(_viewportRows, source.length);
    return 'MILLION ROWS\n'
        'row ${selected < 0 ? 0 : selected + 1}/${source.length}   '
        'window $visible/$_viewportRows\n'
        'g: goto   arrows: select   q: quit';
  }

  void _revealSelection() {
    final total = source.length;
    if (total <= 0) {
      _scrollTop = 0;
      return;
    }
    final maxTop = math.max(0, total - _viewportRows);
    var top = _scrollTop;
    if (top > maxTop) top = maxTop;
    final selected = selectedIndex;
    if (selected >= 0) {
      if (selected < top) top = selected;
      if (selected >= top + _viewportRows) top = selected - _viewportRows + 1;
    }
    _scrollTop = top.clamp(0, maxTop).toInt();
  }

  void _handleGotoEditingKey(Key key) {
    switch (key.type) {
      case KeyType.escape:
        cancelGoto();
        return;
      case KeyType.enter:
        submitGoto();
        return;
      case KeyType.backspace:
        _deleteLastGotoRune();
        return;
      default:
        break;
    }
    if (key.ctrl && key.runes.length == 1 && key.runes.first == 0x75) {
      _setGotoText('');
      return;
    }
    if (key.ctrl || key.alt || key.meta || key.hyper || key.superKey) return;
    if (key.type == KeyType.space) {
      _appendGotoText(' ');
      return;
    }
    if (key.type == KeyType.runes && key.runes.isNotEmpty) {
      final printable = key.runes.every((rune) => rune >= 0x20 && rune != 0x7f);
      if (printable) {
        _appendGotoText(String.fromCharCodes(key.runes));
      }
    }
  }

  void _appendGotoText(String text) {
    _gotoError = null;
    _gotoText += text;
  }

  void _setGotoText(String value) {
    _gotoError = null;
    _gotoText = value;
  }

  void _deleteLastGotoRune() {
    if (_gotoText.isEmpty) return;
    final runes = _gotoText.runes.toList()..removeLast();
    _gotoText = String.fromCharCodes(runes);
    _gotoError = null;
  }

  bool _isCtrlC(Key key) =>
      key.ctrl && key.runes.length == 1 && key.runes.first == 0x63;

  bool _isPlainRune(Key key, int rune) =>
      !key.ctrl &&
      !key.alt &&
      !key.meta &&
      !key.hyper &&
      !key.superKey &&
      key.runes.length == 1 &&
      key.runes.first == rune;
}

const int _wideLayoutWidth = 76;

/// Number of rows visible in the demo's table for a terminal size.
///
/// The frame layout reserves header, goto, status, and footer rows (4). Each
/// bordered panel spends 2 rows on its border plus 1 row on the table header.
int millionTableRows(int width, int height) {
  final mainHeight = height - 4;
  if (mainHeight <= 0) return 1;
  if (width >= _wideLayoutWidth) return math.max(1, mainHeight - 3);
  final split = FrameLayout.vertical(FrameArea(0, 0, width, mainHeight), const [
    FramePercentage(60),
    FrameFill(),
  ], gap: 1);
  return math.max(1, split.first.height - 3);
}

/// Frame renderer for [MillionModel].
///
/// Reads the model once per pass through [MillionModel.buildWindow] and paints
/// only that generated window; table and detail share the same rows so a frame
/// never generates content twice.
final class MillionFrame implements FrameRenderable {
  /// Creates a frame renderer for [model].
  const MillionFrame(this.model);

  /// Model being rendered.
  final MillionModel model;

  @override
  void render(Frame frame, FrameArea area) {
    if (area.width <= 0 || area.height <= 0) return;
    model.updateLayout(area.width, area.height);
    final window = model.buildWindow();
    final sections = FrameLayout.vertical(area, const [
      FrameLength(1),
      FrameLength(1),
      FrameLength(1),
      FrameFill(),
      FrameLength(1),
    ]);
    frame.write(_header(window, sections[0]), target: sections[0], wrap: false);
    frame.write(
      _gotoRow(window, sections[1]),
      target: sections[1],
      wrap: false,
    );
    frame.write(
      _statusRow(window, sections[2]),
      target: sections[2],
      wrap: false,
    );
    _paintMain(frame, sections[3], window);
    frame.write(_footer(sections[4]), target: sections[4], wrap: false);
  }

  String _header(MillionWindow window, FrameArea area) {
    final title =
        ' MILLION ROWS   ${_formatCount(window.totalRows)} rows generated on demand'
        '   seed ${model.seed}';
    return Style()
        .foreground(Colors.cyan)
        .bold()
        .render(_fit(title, area.width));
  }

  String _gotoRow(MillionWindow window, FrameArea area) {
    if (area.width <= 0) return '';
    final String text;
    final Style style;
    if (model.gotoEditing) {
      final error = model.gotoError;
      text = error == null
          ? ' goto row: ${model.gotoText}▌'
          : ' goto row: ${model.gotoText}▌   $error';
      style = error == null
          ? Style().foreground(Colors.white).bold()
          : Style().foreground(Colors.red).bold();
    } else if (model.gotoNotice != null) {
      text = ' goto: ${model.gotoNotice}   (press g to jump again)';
      style = Style().foreground(Colors.green);
    } else {
      text =
          ' goto: press g to jump to a row (1-${_formatCount(window.totalRows)})';
      style = Style().foreground(Colors.gray);
    }
    return style.render(_fit(text, area.width));
  }

  String _statusRow(MillionWindow window, FrameArea area) {
    final selected = window.selectedIndex;
    final position = selected < 0 ? 0 : selected + 1;
    final text =
        ' row ${_formatCount(position)}/${_formatCount(window.totalRows)}   '
        'window ${window.rows.length}/${window.viewportRows}   '
        'generated ${window.generatedThisFrame}';
    return Style().foreground(Colors.gray).render(_fit(text, area.width));
  }

  String _footer(FrameArea area) {
    final text = model.gotoEditing
        ? ' type a row number   enter: jump   esc: cancel   backspace: delete'
        : ' g: goto   ↑/↓: select   PgUp/PgDn: page   home/end: first/last   q: quit';
    return Style().foreground(Colors.gray).render(_fit(text, area.width));
  }

  void _paintMain(Frame frame, FrameArea area, MillionWindow window) {
    if (area.width <= 0 || area.height <= 0) return;
    final FrameArea tableArea;
    final FrameArea detailArea;
    if (area.width >= _wideLayoutWidth) {
      final parts = FrameLayout.horizontal(area, const [
        FramePercentage(58),
        FrameFill(),
      ], gap: 1);
      tableArea = parts[0];
      detailArea = parts[1];
    } else {
      final parts = FrameLayout.vertical(area, const [
        FramePercentage(60),
        FrameFill(),
      ], gap: 1);
      tableArea = parts[0];
      detailArea = parts[1];
    }
    _paintTable(frame, tableArea, window);
    _paintDetail(frame, detailArea, window);
  }

  void _paintTable(Frame frame, FrameArea area, MillionWindow window) {
    if (area.width < 2 || area.height < 2) return;
    final innerWidth = area.width - 2;
    final innerHeight = area.height - 2;
    final header =
        '  ${'ID'.padLeft(7)}  ${'CATEGORY'.padRight(8)}  '
        '${'TIME'.padLeft(12)}  CHECKSUM';
    final rows = <String>[
      Style().foreground(Colors.gray).render(_fit(header, innerWidth)),
    ];
    final tableRows = math.max(0, innerHeight - 1);
    for (var row = 0; row < tableRows; row++) {
      if (row >= window.rows.length) {
        rows.add('');
        continue;
      }
      final visibleIndex = window.scrollTop + row;
      final data = window.rows[row];
      rows.add(
        _tableRow(
          data,
          selected: visibleIndex == window.selectedIndex,
          innerWidth: innerWidth,
        ),
      );
    }
    frame.write(_panel(rows, area), target: area, wrap: false);
  }

  String _tableRow(
    MillionRow row, {
    required bool selected,
    required int innerWidth,
  }) {
    final marker = selected ? '›' : ' ';
    final raw = '$marker ${row.line}';
    final text = raw.length > innerWidth
        ? raw.substring(0, innerWidth)
        : raw.padRight(innerWidth);
    if (selected) {
      return Style()
          .foreground(Colors.black)
          .background(Colors.cyan)
          .bold()
          .render(text);
    }
    return Style().foreground(_categoryColor(row.categoryBucket)).render(text);
  }

  void _paintDetail(Frame frame, FrameArea area, MillionWindow window) {
    if (area.width < 2 || area.height < 2) return;
    final rows = <String>[
      Style().foreground(Colors.yellow).bold().render('DETAIL'),
    ];
    final data = window.selectedRow;
    final width = area.width - 2;
    if (data == null) {
      rows.add(Style().foreground(Colors.gray).render('No row selected'));
    } else {
      rows.add('');
      rows.add('id: ${data.id}');
      rows.add('index: ${data.index}');
      rows.add('category: ${data.category} (bucket ${data.categoryBucket})');
      rows.add('time: ${data.isoTimestamp}');
      rows.add('time ms: ${data.timestampMs}');
      rows.add('checksum: ${data.checksum}');
      rows.add('');
      rows.add(Style().foreground(Colors.gray).render('line'));
      rows.addAll(_wrapText(data.line, width));
    }
    frame.write(_panel(rows, area), target: area, wrap: false);
  }

  String _panel(List<String> sourceRows, FrameArea area) {
    if (area.width < 2 || area.height < 2) return '';
    final innerWidth = area.width - 2;
    final innerHeight = area.height - 2;
    final rows = sourceRows
        .take(innerHeight)
        .map((row) => Style().maxWidth(innerWidth).render(row))
        .toList();
    while (rows.length < innerHeight) {
      rows.add('');
    }
    return Style()
        .border(Border.rounded)
        .borderForeground(Colors.gray)
        .width(innerWidth)
        .render(rows.join('\n'));
  }
}

Color _categoryColor(int bucket) => switch (bucket % 6) {
  0 => Colors.cyan,
  1 => Colors.green,
  2 => Colors.yellow,
  3 => Colors.blue,
  4 => Colors.magenta,
  _ => Colors.gray,
};

String _formatCount(int value) {
  final negative = value < 0;
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return negative ? '-${buffer.toString()}' : buffer.toString();
}

String _fit(String text, int width) {
  if (width <= 0) return '';
  final clipped = Style().maxWidth(width).render(text);
  final visible = Style.visibleLength(clipped);
  return visible >= width ? clipped : '$clipped${' ' * (width - visible)}';
}

List<String> _wrapText(String text, int width) {
  if (width <= 0) return const <String>[];
  final lines = <String>[];
  for (final paragraph in text.split('\n')) {
    if (paragraph.isEmpty) {
      lines.add('');
      continue;
    }
    var remaining = paragraph;
    while (remaining.length > width) {
      var cut = remaining.lastIndexOf(' ', width);
      if (cut <= 0) cut = width;
      lines.add(remaining.substring(0, cut));
      remaining = remaining.substring(cut).trimLeft();
    }
    lines.add(remaining);
  }
  return lines;
}
