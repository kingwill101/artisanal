/// Incremental, budgeted filtering over an append-only item collection.
///
/// {@category TUI}
library;

import '../editor_core/text_highlighting.dart' show TextHighlightRange;
import 'behavior.dart';
import 'list_source.dart';

/// Matches [query] against [text] and returns highlight ranges for the match.
///
/// Returning an empty list means the text does not match. Ranges use UTF-16
/// code-unit offsets into [text] with an exclusive end, matching Dart string
/// indexing and the character indices used by `ListModel` highlighting.
///
/// When [IncrementalFilter.reuseOnExtension] is enabled (the default), a
/// matcher must be prefix-monotone: if `next` extends `query` and `next`
/// matches [text], `query` must also match [text]. The default
/// [substringFilterMatcher] satisfies this contract.
typedef FilterMatcher = List<TextHighlightRange> Function(
  String query,
  String text,
);

/// Builds a substring [FilterMatcher] with an optional case policy.
///
/// Returns every non-overlapping occurrence left-to-right. Case folding uses
/// `toLowerCase`, matching the case-insensitive matching convention already
/// used by list filtering, search, and typeahead in this package;
/// [caseSensitive] defaults to `false`, like `findTextQueryHighlights`.
///
/// Empty queries return no ranges; [IncrementalFilter] handles empty queries
/// as match-all without calling the matcher.
FilterMatcher substringFilterMatcher({bool caseSensitive = false}) {
  String? cachedQuery;
  String? cachedNeedle;
  String normalize(String value) => caseSensitive ? value : value.toLowerCase();

  return (String query, String text) {
    if (query.isEmpty) return const <TextHighlightRange>[];
    if (cachedQuery != query) {
      cachedQuery = query;
      cachedNeedle = normalize(query);
    }
    final needle = cachedNeedle!;
    if (needle.isEmpty) return const <TextHighlightRange>[];
    final haystack = normalize(text);
    final ranges = <TextHighlightRange>[];
    var searchFrom = 0;
    while (searchFrom <= haystack.length - needle.length) {
      final at = haystack.indexOf(needle, searchFrom);
      if (at < 0) break;
      final end = at + needle.length;
      // Guard against length-changing case folds; offsets stay inside text.
      final clampedEnd = end > text.length ? text.length : end;
      if (at < clampedEnd) {
        ranges.add(TextHighlightRange(startOffset: at, endOffset: clampedEnd));
      }
      searchFrom = end;
    }
    return ranges;
  };
}

/// Pull-based, budgeted filtering over items fed in append-only batches.
///
/// The filter owns the incremental engine only: append batches with [addAll],
/// set the query with [setQuery], and advance scanning deterministically with
/// [step]. Matching semantics come from a minimal [FilterMatcher] function;
/// the default is a case-insensitive substring matcher over labels and
/// keywords projected with `ListSource` vocabulary (`labelOf`/`keywordsOf`,
/// defaulting to `toString()` and no keywords like `ListSourceAdapter`).
///
/// ## Budget semantics
///
/// One work unit is one item evaluated against the current query (the matcher
/// runs on the label, then each keyword until one matches). [step] consumes at
/// most `budget` work units, never consults wall-clock time, and returns the
/// number of units actually spent. [scanned] advances by exactly that return
/// value; [workUnits] accumulates it across queries.
///
/// ## Query extension reuse
///
/// When the new query extends the previous one (the previous query is a
/// non-empty proper prefix), only previously matched candidates are retested
/// plus items that were never scanned. Items already eliminated cannot match
/// the extended query under a prefix-monotone matcher, so they are reused as
/// non-matches. A previous empty query is matched-all with no eliminated
/// candidates, so extending it starts a regular scan. Non-extension edits
/// reset the scan from item zero.
///
/// ## Frame adapter
///
/// As a [FrameAware] behavior, [onFrame] converts the injected frame delta into
/// a deterministic item budget from [itemsPerSecond] (integer microsecond
/// accounting, no wall clock) and calls [step]. Hosts that dispatch frames can
/// simply forward frames; hosts without frames call [step] directly.
///
/// {@category TUI}
final class IncrementalFilter<T> implements FrameAware, DisposableBehavior {
  /// Creates an incremental filter over appended items.
  ///
  /// [labelOf] and [keywordsOf] use the same vocabulary as `ListSource`; when
  /// omitted, labels default to `item.toString()` and items have no keywords.
  /// [matcher] replaces the default substring matcher; [caseSensitive]
  /// configures only the default matcher. [reuseOnExtension] may be disabled
  /// for custom matchers that are not prefix-monotone. [itemsPerSecond] sets
  /// the [onFrame] scan rate and must be positive.
  IncrementalFilter({
    ListSourceLabelOf<T>? labelOf,
    ListSourceKeywordsOf<T>? keywordsOf,
    FilterMatcher? matcher,
    bool caseSensitive = false,
    this.reuseOnExtension = true,
    int itemsPerSecond = defaultItemsPerSecond,
  }) : assert(itemsPerSecond > 0),
       _labelOf = labelOf ?? ((item, index) => item.toString()),
       _keywordsOf = keywordsOf,
       _matcher =
           matcher ?? substringFilterMatcher(caseSensitive: caseSensitive),
       _itemsPerSecond = itemsPerSecond {
    if (keywordsOf != null) _keywords = <List<String>>[];
  }

  /// Default frame-driven scan rate: 2000 items per second.
  static const int defaultItemsPerSecond = 2000;

  final ListSourceLabelOf<T> _labelOf;
  final ListSourceKeywordsOf<T>? _keywordsOf;
  final FilterMatcher _matcher;
  final int _itemsPerSecond;

  /// Whether prefix query extensions reuse previous match candidates.
  final bool reuseOnExtension;

  // Append-only snapshot of fed items. Original index is the append position.
  final List<String> _labels = <String>[];
  List<List<String>>? _keywords;

  String _query = '';

  // Visible matches for the current query, ascending by original index. At
  // every point this is a prefix of the final match list: work is always
  // evaluated in ascending original-index order.
  final List<int> _matchIndices = <int>[];
  final List<List<TextHighlightRange>> _matchRanges =
      <List<TextHighlightRange>>[];

  // Work below _scanCursor that still needs evaluation under the current
  // query, in ascending order. Remaining unfinalized work is this queue
  // followed by the contiguous suffix [_scanCursor, itemCount).
  final List<int> _queue = <int>[];
  int _queuePos = 0;
  int _scanCursor = 0;

  int _workUnits = 0;
  int _frameCreditMicros = 0;
  bool _disposed = false;

  /// Current query; empty means match-all with no highlight ranges.
  String get query => _query;

  /// Number of items fed with [addAll].
  int get itemCount => _labels.length;

  /// Number of visible matches for the current query.
  int get count => _query.isEmpty ? _labels.length : _matchIndices.length;

  /// Number of items whose match decision for the current query is finalized.
  ///
  /// On a query extension, previously eliminated items stay finalized while
  /// previous matches become pending again, so this can decrease across
  /// [setQuery]. [scanned] equals [itemCount] exactly when [done] is true.
  int get scanned => _query.isEmpty
      ? _labels.length
      : _scanCursor - (_queue.length - _queuePos);

  /// Whether the current query has been applied to every fed item.
  bool get done => _query.isEmpty
      ? true
      : _queuePos >= _queue.length && _scanCursor >= _labels.length;

  /// Total item evaluations performed by [step] since construction.
  int get workUnits => _workUnits;

  /// Frame-driven scan rate used by [onFrame].
  int get itemsPerSecond => _itemsPerSecond;

  /// Whether the filter has been disposed.
  bool get isDisposed => _disposed;

  /// Appends [items] as a new batch, assigning sequential original indices.
  ///
  /// Labels and keywords are captured at append time. Appending never runs the
  /// matcher; items become visible as [step] scans them, except for an empty
  /// query where all items match immediately and require no scan work.
  void addAll(Iterable<T> items) {
    if (_disposed) return;
    var index = _labels.length;
    final keywordsOf = _keywordsOf;
    final keywords = _keywords;
    for (final item in items) {
      _labels.add(_labelOf(item, index));
      if (keywordsOf != null) {
        final value = keywordsOf(item, index);
        keywords!.add(
          value.isEmpty ? const <String>[] : List<String>.of(value),
        );
      }
      index++;
    }
    if (_query.isEmpty) _scanCursor = _labels.length;
  }

  /// Sets the active query, resetting only when extension reuse is not valid.
  void setQuery(String query) {
    if (_disposed || query == _query) return;
    final previous = _query;
    _query = query;
    _frameCreditMicros = 0;
    if (query.isEmpty) {
      _resetScan();
      _scanCursor = _labels.length;
      return;
    }
    final extendsPrevious =
        reuseOnExtension &&
        previous.isNotEmpty &&
        query.length > previous.length &&
        query.startsWith(previous);
    if (!extendsPrevious) {
      _resetScan();
      return;
    }
    // Extension reuse: under a prefix-monotone matcher, items eliminated under
    // `previous` cannot match `query`, so only previous matches (among scanned
    // items) plus still-unfinalized work need testing. Current matches are
    // evaluated before the remaining queue, preserving ascending order.
    final previousMatches = List<int>.of(_matchIndices);
    final pending = _queuePos < _queue.length
        ? _queue.sublist(_queuePos)
        : const <int>[];
    _matchIndices.clear();
    _matchRanges.clear();
    _queue
      ..clear()
      ..addAll(previousMatches)
      ..addAll(pending);
    _queuePos = 0;
    // _scanCursor is unchanged: eliminated items below it stay finalized and
    // the unscanned suffix above it remains pending.
  }

  /// Advances the scan by at most [budget] work units and returns units spent.
  ///
  /// Deterministic: no wall-clock time is consulted. A non-positive budget
  /// or a disposed/done filter returns zero.
  int step(int budget) {
    if (_disposed || budget <= 0) return 0;
    var consumed = 0;
    while (consumed < budget) {
      if (_queuePos < _queue.length) {
        final index = _queue[_queuePos++];
        _evaluate(index);
        consumed++;
        continue;
      }
      if (_scanCursor < _labels.length) {
        final index = _scanCursor++;
        _evaluate(index);
        consumed++;
        continue;
      }
      break;
    }
    if (_queue.isNotEmpty && _queuePos >= _queue.length) {
      _queue.clear();
      _queuePos = 0;
    }
    _workUnits += consumed;
    return consumed;
  }

  /// Original source index of the visible match at [index], in ascending order.
  int at(int index) {
    if (_query.isEmpty) {
      if (index < 0 || index >= _labels.length) {
        throw RangeError.index(index, _labels, 'index');
      }
      return index;
    }
    return _matchIndices[index];
  }

  /// Highlight ranges for the visible match at [index].
  ///
  /// Ranges are UTF-16 code-unit offsets into the matched item's label. Items
  /// matched only through a keyword are included in the results but expose no
  /// label ranges (an empty list). Empty queries also return empty ranges.
  List<TextHighlightRange> findMatch(int index) {
    if (_query.isEmpty) {
      if (index < 0 || index >= _labels.length) {
        throw RangeError.index(index, _labels, 'index');
      }
      return const <TextHighlightRange>[];
    }
    return _matchRanges[index];
  }

  /// Advances scanning from the elapsed frame [delta] at [itemsPerSecond].
  ///
  /// Budget accounting uses integer microseconds: `delta * rate` accumulates
  /// in micro-item units, whole items become the [step] budget, and fractional
  /// credit carries to the next frame. Requests a rebuild only when work ran.
  @override
  void onFrame(Duration delta, BehaviorContext context) {
    if (_disposed || delta <= Duration.zero || done) return;
    _frameCreditMicros += delta.inMicroseconds * _itemsPerSecond;
    const microsPerSecond = Duration.microsecondsPerSecond;
    final budget = _frameCreditMicros ~/ microsPerSecond;
    if (budget <= 0) return;
    _frameCreditMicros -= budget * microsPerSecond;
    final worked = step(budget);
    if (done) _frameCreditMicros = 0;
    if (worked > 0) context.requestRebuild();
  }

  @override
  void dispose() {
    if (_disposed) return;
    // Local scan state is kept readable for callers; all operations become
    // inert. The frame credit is transient and cleared.
    _disposed = true;
    _frameCreditMicros = 0;
  }

  void _resetScan() {
    _matchIndices.clear();
    _matchRanges.clear();
    _queue.clear();
    _queuePos = 0;
    _scanCursor = 0;
  }

  void _evaluate(int index) {
    final labelRanges = _matcher(_query, _labels[index]);
    if (labelRanges.isNotEmpty) {
      _recordMatch(index, labelRanges);
      return;
    }
    final keywords = _keywords?[index];
    if (keywords != null) {
      for (final keyword in keywords) {
        if (_matcher(_query, keyword).isNotEmpty) {
          // A keyword matched: include the row, but label highlight ranges
          // do not apply to keyword text.
          _recordMatch(index, const <TextHighlightRange>[]);
          return;
        }
      }
    }
  }

  void _recordMatch(int index, List<TextHighlightRange> ranges) {
    assert(_matchIndices.isEmpty || _matchIndices.last < index);
    _matchIndices.add(index);
    _matchRanges.add(
      ranges.isEmpty
          ? const <TextHighlightRange>[]
          : List<TextHighlightRange>.unmodifiable(ranges),
    );
  }
}
