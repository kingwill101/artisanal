import 'dart:math' as math;

import 'package:artisanal/style.dart';
import 'package:artisanal/tui.dart';

/// A streaming log explorer demo built on [IncrementalFilter] and
/// [ListNavigationBehavior].
///
/// Run with:
///
/// ```sh
/// dart run example/tui/logs_demo.dart
/// ```
///
/// Startup is instant: a seeded generator lazily emits a 50,000-line backlog in
/// batches on frame ticks and then keeps streaming small batches. Press `/` to
/// filter (plain substrings plus `level:` tokens; grammar in [LogQuery]), use
/// arrows or page keys to move the selection, `enter` to inspect the selected
/// line in an overlay, `space` to pause/resume line ingestion, `f` to toggle
/// follow-at-end, and `q` (or `ctrl+c`) to quit. The mouse wheel moves the
/// selection when mouse reporting is enabled.
Future<void> main() async {
  await runProgram(
    LogDemoModel(),
    options: const ProgramOptions(
      altScreen: true,
      mouseMode: MouseMode.cellMotion,
    ),
  );
}

/// TEA wrapper around the headless [LogModel].
///
/// The model is driven by [FrameTickMsg]s for ingestion and filter scanning,
/// [KeyMsg]s / [MouseMsg]s for interaction, and [WindowSizeMsg]s for layout.
/// Keeping the state in [LogModel] means tests can drive it with deterministic
/// ticks and key messages without starting a terminal loop.
final class LogDemoModel implements Model {
  /// Creates the demo model, optionally wrapping an existing [log].
  LogDemoModel({LogModel? log}) : log = log ?? LogModel();

  /// Headless streaming log model and state.
  final LogModel log;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case FrameTickMsg(:final delta):
        log.advance(delta);
      case final KeyMsg keyMsg:
        if (log.handleKey(keyMsg)) return (this, Cmd.quit());
      case MouseMsg(:final action, :final button):
        if (action == MouseAction.wheel) {
          if (button == MouseButton.wheelUp) {
            log.scrollBy(-3);
          } else if (button == MouseButton.wheelDown) {
            log.scrollBy(3);
          }
        }
      case WindowSizeMsg(:final width, :final height):
        log.updateLayout(width, height);
      case _:
        break;
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: log.fallbackText(),
    windowTitle: 'Artisanal logs demo',
    paint: (frame) => frame.render(LogFrame(log), frame.area),
  );
}

/// Synthetic log severities.
enum LogLevel {
  /// Debug diagnostics.
  debug('DEBUG'),

  /// Normal informational events.
  info('INFO'),

  /// Warnings.
  warn('WARN'),

  /// Errors.
  error('ERROR');

  const LogLevel(this.label);

  /// Uppercase level label without padding.
  final String label;

  /// Fixed five-cell level label used in formatted log lines.
  String get paddedLabel => label.padRight(5);
}

/// One synthetic log record and its preformatted table line.
final class LogEntry {
  /// Creates a log entry.
  const LogEntry({
    required this.id,
    required this.timestampMs,
    required this.timestamp,
    required this.level,
    required this.source,
    required this.message,
    required this.line,
  });

  /// Monotonic synthetic id, also used as the stable selection key.
  final int id;

  /// Milliseconds since the Unix epoch (UTC).
  final int timestampMs;

  /// `HH:MM:SS.mmm` timestamp as shown in the table.
  final String timestamp;

  /// Severity level.
  final LogLevel level;

  /// Source tag such as `worker-01` or `api-gateway`.
  final String source;

  /// Human-readable message including a `#id` reference.
  final String message;

  /// Preformatted line: `TIME LEVEL SOURCE MESSAGE`.
  final String line;

  /// ISO-8601 UTC timestamp used by the detail pane.
  String get isoTimestamp => DateTime.fromMillisecondsSinceEpoch(
    timestampMs,
    isUtc: true,
  ).toIso8601String();
}

// Fixed offsets of the level column inside [LogEntry.line]: the timestamp is
// 12 characters, followed by one space, then a five-character padded level.
const int _levelColumnOffset = 13;
const int _levelColumnLength = 5;
const int _levelFieldEnd = _levelColumnOffset + _levelColumnLength;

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

/// Deterministic seeded generator for synthetic log lines.
final class LogGenerator {
  /// Creates a generator seeded with [seed].
  LogGenerator({int seed = defaultSeed})
    : _random = math.Random(seed),
      _clockMs = _start.millisecondsSinceEpoch;

  /// Default deterministic seed.
  static const int defaultSeed = 1013;

  static final DateTime _start = DateTime.utc(2024, 1, 1, 12);

  static const List<String> _sources = <String>[
    'api-gateway',
    'auth-service',
    'worker-01',
    'worker-02',
    'db-primary',
    'redis-cache',
    'scheduler',
    'billing',
    'search',
    'notifier',
    'ingest',
  ];

  final math.Random _random;
  int _clockMs;
  int _nextId = 1;

  /// Produces the next log entry in sequence.
  LogEntry next() {
    final id = _nextId++;
    _clockMs += 1 + _random.nextInt(420);
    final timestamp = _formatClock(_clockMs);
    final levelRoll = _random.nextInt(100);
    final level = levelRoll < 52
        ? LogLevel.info
        : levelRoll < 74
        ? LogLevel.debug
        : levelRoll < 89
        ? LogLevel.warn
        : LogLevel.error;
    final source = _sources[_random.nextInt(_sources.length)];
    final message = _buildMessage(level, id);
    final line = '$timestamp ${level.paddedLabel} '
        '${source.padRight(14)} $message';
    return LogEntry(
      id: id,
      timestampMs: _clockMs,
      timestamp: timestamp,
      level: level,
      source: source,
      message: message,
      line: line,
    );
  }

  String _buildMessage(LogLevel level, int id) {
    final latency = 5 + _random.nextInt(900);
    final status = const <int>[200, 201, 204, 400, 404, 500, 503][
      _random.nextInt(7)
    ];
    switch (level) {
      case LogLevel.debug:
        return switch (_random.nextInt(4)) {
          0 => 'trace #$id span cache lookup',
          1 => 'query #$id prepared in ${latency}ms',
          2 => 'span #$id started for request',
          _ => 'debug #$id event batch flush',
        };
      case LogLevel.info:
        return switch (_random.nextInt(4)) {
          0 => 'request #$id completed in ${latency}ms',
          1 => 'job #$id finished status=$status',
          2 => 'connection #$id accepted',
          _ => 'cache set key=item-$id',
        };
      case LogLevel.warn:
        return switch (_random.nextInt(4)) {
          0 => 'retry #$id attempt ${1 + _random.nextInt(3)} scheduled',
          1 => 'slow request #$id took ${latency}ms',
          2 => 'queue #$id depth ${1 + _random.nextInt(500)}',
          _ => 'certificate #$id expires soon',
        };
      case LogLevel.error:
        return switch (_random.nextInt(4)) {
          0 => 'request #$id failed status=$status',
          1 => 'job #$id timed out after ${1 + _random.nextInt(30)}s',
          2 => 'connection #$id refused',
          _ => 'worker #$id panicked',
        };
    }
  }
}

/// Small parser for the demo filter query language.
///
/// ```
/// query := token*
/// token := 'level:' level-prefix | plain-text
/// ```
///
/// Tokens are whitespace-separated and combined with AND. A `level:` token
/// matches the entry level, accepting any prefix of `debug`, `info`, `warn`,
/// or `error` (`level:err` matches errors); an unknown level prefix matches
/// nothing and an empty value matches every level. Every other token is a
/// case-insensitive substring check against the full formatted line.
///
/// Typing a level selector character by character must not break
/// [IncrementalFilter] extension reuse: a token that is still a prefix of the
/// `level:` keyword (`l`, `le`, `lev`, `leve`, `level`, or `level:`) acts as an
/// empty level selector (match every level). This makes the predicate
/// prefix-monotone for every query extension.
final class LogQuery {
  LogQuery._(this.plainTokens, this.levelPrefixes);

  /// Parses [query] according to the documented grammar.
  factory LogQuery.parse(String query) {
    final plainTokens = <String>[];
    final levelPrefixes = <String>[];
    for (final raw in query.toLowerCase().trim().split(RegExp(r'\s+'))) {
      if (raw.isEmpty) continue;
      if (_keywordPrefixes.contains(raw)) continue;
      if (raw.startsWith('level:')) {
        levelPrefixes.add(raw.substring('level:'.length));
      } else {
        plainTokens.add(raw);
      }
    }
    return LogQuery._(plainTokens, levelPrefixes);
  }

  static const Set<String> _keywordPrefixes = <String>{
    'l',
    'le',
    'lev',
    'leve',
    'level',
    'level:',
  };

  /// Case-insensitive substring tokens ANDed together.
  final List<String> plainTokens;

  /// Level prefixes ANDed together; empty prefix matches any level.
  final List<String> levelPrefixes;

  /// Whether the query has no effective constraints (matches every row).
  bool get isEmpty => plainTokens.isEmpty && levelPrefixes.isEmpty;

  /// Evaluates this parsed query against [entry].
  bool matches(LogEntry entry) {
    for (final prefix in levelPrefixes) {
      if (!entry.level.label.toLowerCase().startsWith(prefix)) return false;
    }
    final lowerLine = entry.line.toLowerCase();
    for (final token in plainTokens) {
      if (!lowerLine.contains(token)) return false;
    }
    return true;
  }
}

String _levelTextFromLine(String line) {
  if (line.length >= _levelFieldEnd) {
    return line
        .substring(_levelColumnOffset, _levelFieldEnd)
        .trim()
        .toLowerCase();
  }
  final parts = line.trim().split(RegExp(r'\s+'));
  return parts.length > 1 ? parts[1].toLowerCase() : '';
}

/// Prefix-monotone [FilterMatcher] implementing [LogQuery] over formatted lines.
final class LogQueryMatcher {
  String? _query;
  LogQuery? _parsed;

  /// Matches [query] against [text] and returns label highlight ranges.
  ///
  /// Non-empty ranges signal a match to [IncrementalFilter]. Level-only matches
  /// highlight the level column; plain tokens highlight every occurrence.
  List<TextHighlightRange> match(String query, String text) {
    if (query.isEmpty) return const <TextHighlightRange>[];
    if (query != _query) {
      _query = query;
      _parsed = LogQuery.parse(query);
    }
    final parsed = _parsed!;
    final ranges = <TextHighlightRange>[];
    if (parsed.levelPrefixes.isNotEmpty) {
      final level = _levelTextFromLine(text);
      for (final prefix in parsed.levelPrefixes) {
        if (!level.startsWith(prefix)) return const <TextHighlightRange>[];
      }
      final levelRange = _levelRange(text);
      if (levelRange != null) ranges.add(levelRange);
    }
    if (parsed.plainTokens.isNotEmpty) {
      final lowerText = text.toLowerCase();
      for (final token in parsed.plainTokens) {
        if (!lowerText.contains(token)) return const <TextHighlightRange>[];
      }
      for (final token in parsed.plainTokens) {
        var from = 0;
        while (from <= lowerText.length - token.length) {
          final at = lowerText.indexOf(token, from);
          if (at < 0) break;
          final end = at + token.length;
          final clampedEnd = end > text.length ? text.length : end;
          if (at < clampedEnd) {
            ranges.add(
              TextHighlightRange(startOffset: at, endOffset: clampedEnd),
            );
          }
          from = end;
        }
      }
    } else if (parsed.levelPrefixes.isEmpty) {
      // Whitespace-only or in-progress `level:` keyword query matches all rows;
      // still report a range on the level column to mark the match.
      final levelRange = _levelRange(text);
      if (levelRange != null) ranges.add(levelRange);
    }
    if (ranges.isEmpty) {
      if (text.isEmpty) return const <TextHighlightRange>[];
      ranges.add(const TextHighlightRange(startOffset: 0, endOffset: 1));
    }
    ranges.sort((a, b) => a.startOffset.compareTo(b.startOffset));
    return ranges;
  }

  TextHighlightRange? _levelRange(String text) {
    if (text.length >= _levelFieldEnd) {
      final raw = text.substring(_levelColumnOffset, _levelFieldEnd);
      final trimmed = raw.trimRight();
      if (trimmed.isNotEmpty) {
        return TextHighlightRange(
          startOffset: _levelColumnOffset,
          endOffset: _levelColumnOffset + trimmed.length,
        );
      }
    }
    final match = RegExp(r'\S+').firstMatch(text);
    if (match == null) return null;
    return TextHighlightRange(startOffset: match.start, endOffset: match.end);
  }
}

/// Live projection of the filter's visible rows as a [ListSource].
final class LogListSource implements ListSource<LogEntry> {
  /// Creates a source backed by [model].
  LogListSource(this._model);

  final LogModel _model;

  @override
  int get length => _model.visibleCount;

  @override
  Object keyAt(int index) => _model.visibleEntryAt(index).id;

  @override
  LogEntry itemAt(int index) => _model.visibleEntryAt(index);

  @override
  String labelAt(int index) => _model.visibleEntryAt(index).line;

  @override
  bool isEnabled(int index) => true;

  @override
  List<String> keywordsAt(int index) => const <String>[];

  @override
  int indexOfKey(Object? key) {
    if (key is! int) return -1;
    return _model.indexOfVisibleId(key);
  }
}

/// Minimal behavior host context for the TEA model.
///
/// Mirrors the package-internal `ModelBehaviorContext`; this demo only needs
/// focus=true and rebuild/paint no-ops for [ListNavigationBehavior].
final class _LogBehaviorContext implements BehaviorContext {
  @override
  String get ownerId => 'logs-demo';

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
      throw UnsupportedError('logs demo has no pointer capture');

  @override
  void releasePointer() =>
      throw UnsupportedError('logs demo has no pointer capture');

  @override
  LayerHost? get layerHost => null;

  @override
  void pushLayer(Object layer) =>
      throw UnsupportedError('logs demo has no behavior layers');

  @override
  void popLayer(Object layer) =>
      throw UnsupportedError('logs demo has no behavior layers');

  @override
  String? get currentFocus =>
      throw UnsupportedError('logs demo has no focus registry');

  @override
  bool requestFocus(String focusId) =>
      throw UnsupportedError('logs demo has no focus registry');

  @override
  bool restoreFocus(String? focusId) =>
      throw UnsupportedError('logs demo has no focus registry');

  @override
  void emit(Msg message) {}

  @override
  void run(Cmd command) {}
}

/// Headless streaming log state: ingestion, budgeted filtering, navigation,
/// follow/detach scrolling, pause, and detail selection.
///
/// The TEA wrapper [LogDemoModel] and tests both drive this class; nothing here
/// touches a terminal, timer, or wall clock. [advance] consumes one injected
/// tick: it may generate one lazy batch, accumulates streaming time, spends one
/// [IncrementalFilter] budget step, and keeps selection/scroll coherent.
final class LogModel {
  /// Creates an instant-start model; the backlog is generated on [advance].
  LogModel({
    int seed = LogGenerator.defaultSeed,
    this.backlogTarget = defaultBacklogSize,
    this.backlogBatchSize = defaultBacklogBatchSize,
    this.streamBatchSize = defaultStreamBatchSize,
    this.streamInterval = defaultStreamInterval,
    this.filterBudgetPerTick = defaultFilterBudgetPerTick,
    int viewportRows = defaultViewportRows,
    bool paused = false,
    bool follow = true,
  }) : assert(backlogTarget >= 0),
       assert(backlogBatchSize > 0),
       assert(streamBatchSize > 0),
       assert(streamInterval > Duration.zero),
       assert(filterBudgetPerTick > 0),
       assert(viewportRows > 0),
       _generator = LogGenerator(seed: seed),
       _viewportRows = viewportRows {
    _paused = paused;
    _follow = follow;
    _filter = IncrementalFilter<LogEntry>(
      labelOf: (entry, _) => entry.line,
      matcher: _matcher.match,
    );
    _source = LogListSource(this);
    _navigation = ListNavigationBehavior<LogEntry>(
      source: _source,
      pageSize: viewportRows,
    );
  }

  /// Default initial synthetic backlog size.
  static const int defaultBacklogSize = 50000;

  /// Lines generated per tick until the backlog reaches [backlogTarget].
  static const int defaultBacklogBatchSize = 1000;

  /// Lines generated per streaming batch after the backlog completes.
  static const int defaultStreamBatchSize = 8;

  /// Interval between streaming batches once the backlog is complete.
  static const Duration defaultStreamInterval = Duration(milliseconds: 250);

  /// Maximum filter work units evaluated per tick.
  static const int defaultFilterBudgetPerTick = 1500;

  /// Default number of table rows when no layout is known yet.
  static const int defaultViewportRows = 12;

  /// Number of initial backlog lines to generate in total.
  final int backlogTarget;

  /// Maximum backlog lines generated per [advance] call.
  final int backlogBatchSize;

  /// Lines generated per streaming batch after the backlog completes.
  final int streamBatchSize;

  /// Simulated time between streaming batches.
  final Duration streamInterval;

  /// Filter work units allowed per [advance] call.
  final int filterBudgetPerTick;

  final LogGenerator _generator;
  final LogQueryMatcher _matcher = LogQueryMatcher();
  final _LogBehaviorContext _context = _LogBehaviorContext();
  final List<LogEntry> _entries = <LogEntry>[];
  final Map<int, int> _visibleIndexById = <int, int>{};

  late final IncrementalFilter<LogEntry> _filter;
  late final LogListSource _source;
  late final ListNavigationBehavior<LogEntry> _navigation;

  String _query = '';
  int _queryVersion = 0;
  bool _filterEditing = false;
  String _queryBeforeEdit = '';
  bool _detailOpen = false;

  bool _paused = false;
  bool _follow = true;
  int _viewportRows;
  int _scrollTop = 0;
  int _lastVisibleCount = 0;
  Duration _streamElapsed = Duration.zero;
  int _backlogGenerated = 0;

  int _visibleCacheVersion = -1;
  int _visibleCacheCount = 0;

  /// Current raw filter query.
  String get query => _query;

  /// Whether the filter input is currently editing the query.
  bool get filterEditing => _filterEditing;

  /// Number of entries generated so far (backlog plus streamed).
  int get totalEntries => _entries.length;

  /// Initial backlog lines generated so far.
  int get backlogGenerated => _backlogGenerated;

  /// Whether the initial backlog has been generated.
  bool get backlogComplete => _backlogGenerated >= backlogTarget;

  /// Whether ingestion is paused (filter scanning still advances).
  bool get paused => _paused;

  /// Whether new visible rows keep selection pinned to the end.
  bool get follow => _follow;

  /// Whether the expanded detail overlay is open.
  bool get detailOpen => _detailOpen;

  /// Number of rows visible in the table viewport.
  int get viewportRows => _viewportRows;

  /// First visible row index in the filtered list.
  int get scrollTop => _scrollTop;

  /// Number of rows matching the current query (scanned so far).
  int get visibleCount => _filter.count;

  /// Items whose filter decision is finalized for the current query.
  int get scanned => _filter.scanned;

  /// Total items fed to the filter (equals [totalEntries]).
  int get filterTotal => _filter.itemCount;

  /// Whether the current query has been applied to every fed item.
  bool get filterDone => _filter.done;

  /// Cumulative filter work units evaluated since construction.
  int get filterWorkUnits => _filter.workUnits;

  /// Highlighted row index in the filtered/visible list, or `-1`.
  int get selectedVisibleIndex => _navigation.highlightIndex;

  /// Highlighted log entry, or `null` when no row is visible.
  LogEntry? get selectedEntry => _navigation.highlightedItem;

  /// Entry at original generation index [index].
  LogEntry entryAt(int index) => _entries[index];

  /// Entry at visible (filtered) row [index].
  LogEntry visibleEntryAt(int index) => _entries[_filter.at(index)];

  /// Finds the visible row index for a log [id], or `-1`.
  int indexOfVisibleId(int id) {
    if (_filter.query.isEmpty) {
      // Entries are never removed and ids are assigned sequentially from 1, so
      // the unfiltered visible index is O(1).
      if (id > 0 && id <= _entries.length && _entries[id - 1].id == id) {
        return id - 1;
      }
      return -1;
    }
    final count = _filter.count;
    if (_visibleCacheVersion != _queryVersion ||
        count < _visibleCacheCount) {
      _visibleIndexById.clear();
      _visibleCacheVersion = _queryVersion;
      _visibleCacheCount = 0;
    }
    while (_visibleCacheCount < count) {
      final visibleIndex = _visibleCacheCount;
      final entryIndex = _filter.at(visibleIndex);
      _visibleIndexById[_entries[entryIndex].id] = visibleIndex;
      _visibleCacheCount++;
    }
    return _visibleIndexById[id] ?? -1;
  }

  /// Advances ingestion and filter work by one deterministic tick.
  ///
  /// While not paused, either generates one backlog batch (until
  /// [backlogComplete]) or accumulates [delta] toward streaming batches. Then
  /// spends at most [filterBudgetPerTick] filter work units. Filter scanning
  /// continues while paused so a paused view can settle pending results.
  void advance(Duration delta) {
    final elapsed = delta.isNegative ? Duration.zero : delta;
    if (!_paused) {
      if (_backlogGenerated < backlogTarget) {
        final remaining = backlogTarget - _backlogGenerated;
        final count = math.min(backlogBatchSize, remaining);
        _appendGenerated(count);
        _backlogGenerated += count;
      } else if (elapsed > Duration.zero) {
        _streamElapsed += elapsed;
        while (_streamElapsed >= streamInterval) {
          _streamElapsed -= streamInterval;
          _appendGenerated(streamBatchSize);
        }
      }
    }
    if (!_filter.done) {
      _filter.step(filterBudgetPerTick);
    }
    _syncVisibleSelection();
  }

  /// Replaces the filter query; scanning is left to subsequent [advance] ticks.
  void setQuery(String query) {
    if (query == _query) return;
    _query = query;
    _queryVersion++;
    _filter.setQuery(query);
    _lastVisibleCount = _filter.count;
    _navigation.updateSource(_source);
    if (_follow && _lastVisibleCount > 0) {
      _navigation.setHighlightIndex(_lastVisibleCount - 1);
    }
    _revealSelection();
  }

  /// Updates the table viewport height and page size.
  void setViewportRows(int rows) {
    if (rows < 1) rows = 1;
    if (rows == _viewportRows) return;
    _viewportRows = rows;
    _navigation.updateOptions(pageSize: rows);
    _revealSelection();
  }

  /// Syncs viewport rows from a terminal size using the demo's frame layout.
  void updateLayout(int width, int height) {
    setViewportRows(logTableRows(width, height));
  }

  /// Starts editing the filter query, remembering it for cancellation.
  void beginFilterEdit() {
    _filterEditing = true;
    _queryBeforeEdit = _query;
    _detailOpen = false;
  }

  /// Commits the edited query and leaves filter edit mode.
  void commitFilterEdit() {
    _filterEditing = false;
  }

  /// Leaves filter edit mode and restores the query active before editing.
  void cancelFilterEdit() {
    _filterEditing = false;
    setQuery(_queryBeforeEdit);
  }

  /// Toggles ingestion pause/resume.
  void togglePause() => setPaused(!_paused);

  /// Sets whether ingestion is paused; pausing resets pending stream time.
  void setPaused(bool value) {
    if (value == _paused) return;
    _paused = value;
    if (_paused) _streamElapsed = Duration.zero;
  }

  /// Toggles follow-at-end; enabling it jumps to the last visible row.
  void toggleFollow() {
    _follow = !_follow;
    if (_follow && visibleCount > 0) {
      _navigation.setHighlightIndex(visibleCount - 1);
    }
    _revealSelection();
  }

  /// Toggles the expanded detail overlay.
  void toggleDetail() {
    _detailOpen = !_detailOpen;
  }

  /// Moves selection by [deltaRows] (wheel up negative, wheel down positive).
  void scrollBy(int deltaRows) {
    final count = visibleCount;
    if (deltaRows == 0 || count == 0) return;
    final current = selectedVisibleIndex < 0 ? 0 : selectedVisibleIndex;
    final target = (current + deltaRows).clamp(0, count - 1).toInt();
    _navigation.setHighlightIndex(target);
    _follow = target >= count - 1;
    _revealSelection();
  }

  /// Handles one key event and returns `true` when the app should quit.
  bool handleKey(KeyMsg msg) {
    final key = msg.key;
    if (key.isRelease) return false;
    if (_isCtrlC(key)) return true;
    if (_filterEditing) {
      _handleFilterEditingKey(key);
      return false;
    }
    if (_isPlainRune(key, 0x2f)) {
      beginFilterEdit();
      return false;
    }
    if (_isSpaceKey(key)) {
      togglePause();
      return false;
    }
    if (_isPlainRune(key, 0x66)) {
      toggleFollow();
      return false;
    }
    if (_isPlainRune(key, 0x71)) return true;
    if (key.type == KeyType.escape) {
      if (_detailOpen) _detailOpen = false;
      return false;
    }
    if (key.type == KeyType.enter) {
      toggleDetail();
      return false;
    }
    if (_isPlainRune(key, 0x6b)) {
      final result = _navigation.moveUp(_context);
      if (result is Handled) _afterNavigation(KeyType.up);
      return false;
    }
    if (_isPlainRune(key, 0x6a)) {
      final result = _navigation.moveDown(_context);
      if (result is Handled) _afterNavigation(KeyType.down);
      return false;
    }
    switch (key.type) {
      case KeyType.up:
      case KeyType.down:
      case KeyType.pageUp:
      case KeyType.pageDown:
      case KeyType.home:
      case KeyType.end:
        _dispatchNavigation(msg);
      default:
        break;
    }
    return false;
  }

  /// Plain-text fallback for non-frame renderers.
  String fallbackText() {
    final entry = selectedEntry;
    return 'LOG STREAM\n'
        'visible $visibleCount / $totalEntries   '
        'scan $scanned / $filterTotal\n'
        'filter: ${_query.isEmpty ? '(none)' : _query}\n'
        '${entry?.line ?? 'No log selected'}\n'
        '/: filter   arrows: select   enter: detail   '
        'space: pause   f: follow   q: quit';
  }

  void _appendGenerated(int count) {
    if (count <= 0) return;
    final batch = List<LogEntry>.generate(
      count,
      (_) => _generator.next(),
      growable: false,
    );
    _entries.addAll(batch);
    _filter.addAll(batch);
  }

  void _syncVisibleSelection() {
    final count = _filter.count;
    if (count != _lastVisibleCount) {
      _lastVisibleCount = count;
      _navigation.updateSource(_source);
    }
    if (_follow && count > 0) {
      _navigation.setHighlightIndex(count - 1);
    }
    _revealSelection();
  }

  void _revealSelection() {
    final count = visibleCount;
    if (count <= 0) {
      _scrollTop = 0;
      return;
    }
    final maxTop = math.max(0, count - _viewportRows);
    if (_follow) {
      _scrollTop = maxTop;
      return;
    }
    var top = _scrollTop;
    if (top > maxTop) top = maxTop;
    final selected = selectedVisibleIndex;
    if (selected >= 0) {
      if (selected < top) top = selected;
      if (selected >= top + _viewportRows) top = selected - _viewportRows + 1;
    }
    _scrollTop = top.clamp(0, maxTop).toInt();
  }

  void _dispatchNavigation(KeyMsg msg) {
    final result = _navigation.onKey(msg, _context);
    if (result is Handled) _afterNavigation(msg.key.type);
  }

  void _afterNavigation(KeyType type) {
    switch (type) {
      case KeyType.up:
      case KeyType.pageUp:
      case KeyType.home:
        _follow = false;
      case KeyType.down:
      case KeyType.pageDown:
        final last = visibleCount - 1;
        _follow = last >= 0 && selectedVisibleIndex == last;
      case KeyType.end:
        _follow = true;
      default:
        break;
    }
    _revealSelection();
  }

  void _handleFilterEditingKey(Key key) {
    if (key.type == KeyType.escape) {
      cancelFilterEdit();
      return;
    }
    if (key.type == KeyType.enter) {
      commitFilterEdit();
      return;
    }
    if (key.type == KeyType.backspace) {
      _deleteLastQueryRune();
      return;
    }
    if (key.ctrl && key.runes.length == 1 && key.runes.first == 0x75) {
      setQuery('');
      return;
    }
    if (key.ctrl || key.alt || key.meta || key.hyper || key.superKey) return;
    if (key.type == KeyType.space) {
      setQuery('$_query ');
      return;
    }
    if (key.type == KeyType.runes && key.runes.isNotEmpty) {
      final printable = key.runes.every((rune) => rune >= 0x20 && rune != 0x7f);
      if (printable) {
        setQuery('$_query${String.fromCharCodes(key.runes)}');
      }
    }
  }

  void _deleteLastQueryRune() {
    if (_query.isEmpty) return;
    final runes = _query.runes.toList()..removeLast();
    setQuery(String.fromCharCodes(runes));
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

  bool _isSpaceKey(Key key) =>
      !key.ctrl &&
      !key.alt &&
      !key.meta &&
      !key.hyper &&
      !key.superKey &&
      (key.type == KeyType.space ||
          (key.type == KeyType.runes &&
              key.runes.length == 1 &&
              key.runes.first == 0x20));
}

const int _wideLayoutWidth = 76;

/// Number of log rows visible in the demo's table for a terminal size.
///
/// The frame layout reserves header, filter, status, and footer rows (4), and
/// each bordered panel spends 2 rows on its border plus 1 row on the table
/// column header.
int logTableRows(int width, int height) {
  final mainHeight = height - 4;
  if (mainHeight <= 0) return 1;
  if (width >= _wideLayoutWidth) return math.max(1, mainHeight - 3);
  final split = FrameLayout.vertical(
    FrameArea(0, 0, width, mainHeight),
    const [FramePercentage(60), FrameFill()],
    gap: 1,
  );
  return math.max(1, split.first.height - 3);
}

/// Frame renderer for [LogModel].
///
/// Keeps the table/detail split responsive and reads model state only. Painting
/// forwards the current frame size to [LogModel.updateLayout] like a behavior
/// host forwarding layout metrics.
final class LogFrame implements FrameRenderable {
  /// Creates a frame renderer for [model].
  const LogFrame(this.model);

  /// Model being rendered.
  final LogModel model;

  @override
  void render(Frame frame, FrameArea area) {
    if (area.width <= 0 || area.height <= 0) return;
    model.updateLayout(area.width, area.height);
    final sections = FrameLayout.vertical(area, const [
      FrameLength(1),
      FrameLength(1),
      FrameLength(1),
      FrameFill(),
      FrameLength(1),
    ]);
    frame.write(_header(sections[0]), target: sections[0], wrap: false);
    frame.write(_filterRow(sections[1]), target: sections[1], wrap: false);
    frame.write(_statusRow(sections[2]), target: sections[2], wrap: false);
    _paintMain(frame, sections[3]);
    frame.write(_footer(sections[4]), target: sections[4], wrap: false);
    if (model.detailOpen) _paintDetailOverlay(frame, area);
  }

  String _header(FrameArea area) {
    final title =
        ' LOG STREAM   backlog ${model.backlogGenerated}/${model.backlogTarget}'
        '   lines ${model.totalEntries}';
    return Style().foreground(Colors.cyan).bold().render(
      _fit(title, area.width),
    );
  }

  String _filterRow(FrameArea area) {
    final editing = model.filterEditing;
    final query = model.query;
    final text = editing
        ? '/ $query▌'
        : '/ filter: ${query.isEmpty ? '(none)' : query}   (press / to edit)';
    final style = editing
        ? Style().foreground(Colors.white).bold()
        : Style().foreground(Colors.gray);
    return style.render(_fit(text, area.width));
  }

  String _statusRow(FrameArea area) {
    final scanState = model.filterDone ? '' : '…';
    final text =
        ' visible ${model.visibleCount}/${model.totalEntries}   '
        'scan ${model.scanned}/${model.filterTotal}$scanState   '
        '[${model.paused ? 'PAUSED' : 'LIVE'}] '
        '[${model.follow ? 'FOLLOW' : 'DETACHED'}]';
    return Style().foreground(Colors.gray).render(
      _fit(text, area.width),
    );
  }

  String _footer(FrameArea area) {
    final text = model.filterEditing
        ? ' type to filter (level:error supported)   enter: apply   '
              'esc: cancel   ctrl+u: clear'
        : ' /: filter   ↑/↓: select   enter: detail   space: pause   '
              'f: follow   q: quit';
    return Style().foreground(Colors.gray).render(
      _fit(text, area.width),
    );
  }

  void _paintMain(Frame frame, FrameArea area) {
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
    _paintTable(frame, tableArea);
    _paintDetail(frame, detailArea, model.selectedEntry);
  }

  void _paintTable(Frame frame, FrameArea area) {
    if (area.width < 2 || area.height < 2) return;
    final innerWidth = area.width - 2;
    final innerHeight = area.height - 2;
    final rows = <String>[
      Style().foreground(Colors.gray).render(
        _fit(
          '  ${'TIME'.padRight(12)} ${'LEVEL'.padRight(5)} '
          '${'SOURCE'.padRight(14)} MESSAGE',
          innerWidth,
        ),
      ),
    ];
    final logRows = math.max(0, innerHeight - 1);
    final count = model.visibleCount;
    for (var row = 0; row < logRows; row++) {
      final visibleIndex = model.scrollTop + row;
      if (visibleIndex >= count) {
        rows.add('');
        continue;
      }
      rows.add(_tableRow(visibleIndex, innerWidth));
    }
    frame.write(_panel(rows, area), target: area, wrap: false);
  }

  String _tableRow(int visibleIndex, int innerWidth) {
    final entry = model.visibleEntryAt(visibleIndex);
    final selected = visibleIndex == model.selectedVisibleIndex;
    final marker = selected ? '›' : ' ';
    final raw = '$marker ${entry.line}';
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
    return Style().foreground(_levelColor(entry.level)).render(text);
  }

  void _paintDetail(Frame frame, FrameArea area, LogEntry? entry) {
    if (area.width < 2 || area.height < 2) return;
    final rows = <String>[
      Style().foreground(Colors.yellow).bold().render('DETAIL'),
    ];
    _appendDetail(rows, entry, area.width - 2);
    frame.write(_panel(rows, area), target: area, wrap: false);
  }

  void _appendDetail(List<String> rows, LogEntry? entry, int width) {
    if (entry == null) {
      rows.add(Style().foreground(Colors.gray).render('No log selected'));
      return;
    }
    rows.add('');
    rows.add('id: ${entry.id}');
    rows.add('time: ${entry.isoTimestamp}');
    rows.add('level: ${entry.level.label}');
    rows.add('source: ${entry.source}');
    rows.add('');
    rows.add(Style().foreground(Colors.gray).render('message'));
    rows.addAll(_wrapText(entry.message, width));
    rows.add('');
    rows.add(Style().foreground(Colors.gray).render('full line'));
    rows.addAll(_wrapText(entry.line, width));
  }

  void _paintDetailOverlay(Frame frame, FrameArea area) {
    final width = math.min(78, area.width - 4);
    final height = math.min(16, area.height - 2);
    if (width < 8 || height < 4) return;
    final box = FrameArea(
      area.x + (area.width - width) ~/ 2,
      area.y + (area.height - height) ~/ 2,
      width,
      height,
    );
    final rows = <String>[
      Style().foreground(Colors.yellow).bold().render('LOG ENTRY'),
    ];
    _appendDetail(rows, model.selectedEntry, width - 2);
    rows.add('');
    rows.add(Style().foreground(Colors.gray).render('enter/esc: close'));
    frame.write(_panel(rows, box), target: box, wrap: false);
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

Color _levelColor(LogLevel level) => switch (level) {
  LogLevel.debug => Colors.blue,
  LogLevel.info => Colors.green,
  LogLevel.warn => Colors.yellow,
  LogLevel.error => Colors.red,
};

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
