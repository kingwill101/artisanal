/// Keyboard list navigation and typeahead as a headless behavior.
///
/// {@category TUI}
library;

import '../key.dart';
import '../msg.dart';
import 'behavior.dart';
import 'list_source.dart';

/// Proposal emitted by [ListNavigationBehavior] when the highlighted item is
/// activated.
///
/// The behavior only proposes activation; the host commits selection/value
/// changes and decides whether activation becomes a command or callback.
final class ListActivatedMsg<T> extends Msg {
  /// Creates an activation proposal.
  const ListActivatedMsg({
    required this.index,
    required this.key,
    required this.item,
  });

  /// Index in the navigated source.
  final int index;

  /// Stable key of the activated item.
  final Object key;

  /// Activated item.
  final T item;

  @override
  String toString() =>
      'ListActivatedMsg(index: $index, key: $key, item: $item)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ListActivatedMsg<T> &&
          index == other.index &&
          key == other.key &&
          item == other.item;

  @override
  int get hashCode => Object.hash(index, key, item);
}

/// Orientation for one-step navigation keys in [ListNavigationBehavior].
///
/// {@category TUI}
enum ListNavigationAxis {
  /// Up/down (and page up/down) move the highlight (list behavior).
  vertical,

  /// Left/right move the highlight (tabs, segmented controls, toolbars).
  horizontal,
}

/// List navigation, disabled skipping, highlight tracking, and typeahead.
///
/// The behavior owns interaction mechanics only: the highlight index/key,
/// typeahead buffer, and timeout. Data and committed selection stay with the
/// host. Activation is proposed through [ListActivatedMsg] effects; the host
/// decides how to apply them.
///
/// Keys handled by [onKey]:
/// - vertical mode (default): `up`/`down` move by one enabled row; wraps with
///   [wrap]. `pageUp`/`pageDown` move by the effective page size, clamped.
///   When [typeaheadEnabled] is `true` (the default), unmodified printable
///   text runs typeahead over labels and keywords; when it is `false`
///   printable keys bubble untouched without reading the source.
/// - horizontal mode: `left`/`right` move by one enabled item; wraps with
///   [wrap]. Printable keys and vertical arrows bubble so hosts can use
///   space/typeahead themselves. Horizontal mode never runs typeahead, so
///   [typeaheadEnabled] has no effect there.
/// - both modes: `home`/`end` jump to the first/last enabled item; `enter`
///   proposes activation of the highlighted item.
///
/// Navigation keys are handled whenever the source has at least one enabled
/// item, even at a boundary that cannot move further; with no enabled items or
/// when unfocused they bubble. Typeahead keys are handled only when they match
/// an item, only in vertical mode, and only when [typeaheadEnabled] is `true`.
/// A typeahead key scans the source linearly from the highlight (calling
/// [ListSource.isEnabled], [ListSource.labelAt], and [ListSource.keywordsAt]
/// per candidate), so lazy or very large sources that handle printable input
/// themselves should disable [typeaheadEnabled]. Timeouts advance exclusively
/// through [tick] / [onFrame] (never a wall-clock global), so behavior is
/// deterministic in tests.
///
/// {@category TUI}
final class ListNavigationBehavior<T>
    implements KeyHandling, LayoutAware, FrameAware, DisposableBehavior {
  /// Creates a list navigation behavior over [source].
  ListNavigationBehavior({
    required ListSource<T> source,
    ListNavigationAxis axis = ListNavigationAxis.vertical,
    bool wrap = false,
    int pageSize = defaultPageSize,
    Duration typeaheadTimeout = defaultTypeaheadTimeout,
    bool typeaheadEnabled = true,
  }) : assert(pageSize > 0),
       assert(!typeaheadTimeout.isNegative) {
    _source = source;
    _axis = axis;
    _wrap = wrap;
    _pageSize = pageSize;
    _typeaheadTimeout = typeaheadTimeout;
    _typeaheadEnabled = typeaheadEnabled;
    _syncHighlight();
  }

  /// Default number of rows moved by page navigation when no layout hint is
  /// supplied.
  static const int defaultPageSize = 10;

  /// Default time a typed prefix stays active without another key.
  static const Duration defaultTypeaheadTimeout = Duration(milliseconds: 500);

  late ListSource<T> _source;
  ListNavigationAxis _axis = ListNavigationAxis.vertical;
  bool _wrap = false;
  int _pageSize = defaultPageSize;
  int? _layoutPageSize;
  Duration _typeaheadTimeout = defaultTypeaheadTimeout;
  bool _typeaheadEnabled = true;
  int _highlightIndex = -1;
  Object? _highlightKey;
  String _typeaheadBuffer = '';
  Duration _typeaheadAge = Duration.zero;
  bool _disposed = false;

  /// Current source projection.
  ListSource<T> get source => _source;

  /// Axis used for one-step navigation keys.
  ListNavigationAxis get axis => _axis;

  /// Whether one-step navigation wraps past the ends.
  bool get wrap => _wrap;

  /// Configured page size used when the host provides no layout hint.
  int get pageSize => _pageSize;

  /// Current typeahead timeout.
  Duration get typeaheadTimeout => _typeaheadTimeout;

  /// Whether unmodified printable keys run typeahead over the source.
  ///
  /// Defaults to `true`. When `false`, printable keys bubble untouched from
  /// [onKey] with no source scan and no typeahead timeout state; disabling
  /// also clears any active prefix. Horizontal mode never runs typeahead, so
  /// this option has no effect there.
  bool get typeaheadEnabled => _typeaheadEnabled;

  /// Highlighted source index, or `-1` when the source has no enabled row.
  int get highlightIndex => _highlightIndex;

  /// Stable key of the highlighted row, or `null` when none is highlighted.
  Object? get highlightKey => _highlightKey;

  /// Highlighted item, or `null` when none is highlighted.
  T? get highlightedItem {
    if (_highlightIndex < 0 || _highlightIndex >= _source.length) return null;
    return _source.itemAt(_highlightIndex);
  }

  /// Current typeahead prefix (empty when inactive or disabled).
  String get typeaheadQuery => _typeaheadBuffer;

  /// Whether this behavior has been disposed.
  bool get isDisposed => _disposed;

  /// Replaces the source projection, retaining highlight by stable key when
  /// the key still exists and is enabled.
  void updateSource(ListSource<T> source) {
    if (_disposed) return;
    _source = source;
    _typeaheadBuffer = '';
    _typeaheadAge = Duration.zero;
    _syncHighlight();
  }

  /// Rebinds options after host state changes.
  ///
  /// Disabling [typeaheadEnabled] clears any active typeahead prefix and
  /// timeout state. Re-enabling restores normal typeahead scanning.
  void updateOptions({
    ListNavigationAxis? axis,
    bool? wrap,
    int? pageSize,
    Duration? typeaheadTimeout,
    bool? typeaheadEnabled,
  }) {
    if (_disposed) return;
    if (axis != null) _axis = axis;
    if (wrap != null) _wrap = wrap;
    if (pageSize != null) {
      if (pageSize <= 0) {
        throw ArgumentError.value(pageSize, 'pageSize', 'must be positive');
      }
      _pageSize = pageSize;
    }
    if (typeaheadTimeout != null) {
      if (typeaheadTimeout.isNegative) {
        throw ArgumentError.value(
          typeaheadTimeout,
          'typeaheadTimeout',
          'must not be negative',
        );
      }
      _typeaheadTimeout = typeaheadTimeout;
      if (_typeaheadBuffer.isNotEmpty && _typeaheadAge >= _typeaheadTimeout) {
        _typeaheadBuffer = '';
        _typeaheadAge = Duration.zero;
      }
    }
    if (typeaheadEnabled != null) {
      _typeaheadEnabled = typeaheadEnabled;
      if (!typeaheadEnabled) _resetTypeahead();
    }
  }

  /// Advances the typeahead timer by [delta] using injected time.
  void tick(Duration delta) {
    if (_disposed || !_typeaheadEnabled || _typeaheadBuffer.isEmpty) return;
    if (delta <= Duration.zero) return;
    _typeaheadAge += delta;
    if (_typeaheadAge >= _typeaheadTimeout) {
      _typeaheadBuffer = '';
      _typeaheadAge = Duration.zero;
    }
  }

  /// Sets the highlight to [index], snapping to a nearby enabled row and
  /// clamping into range. Returns whether the highlight changed.
  bool setHighlightIndex(int index) {
    if (_disposed) return false;
    final count = _source.length;
    if (count == 0) return false;
    var target = index.clamp(0, count - 1);
    if (!_source.isEnabled(target)) {
      final found = _scanEnabledFrom(target, 1) ?? _scanEnabledFrom(target, -1);
      if (found == null) return false;
      target = found;
    }
    final changed = _setHighlight(target);
    if (changed) _resetTypeahead();
    return changed;
  }

  /// Sets the highlight to the enabled row with [key]. Returns whether the
  /// highlight changed.
  bool setHighlightKey(Object? key) {
    if (_disposed || key == null) return false;
    final index = _source.indexOfKey(key);
    if (index < 0 || !_source.isEnabled(index)) return false;
    final changed = _setHighlight(index);
    if (changed) _resetTypeahead();
    return changed;
  }

  @override
  DispatchResult onKey(KeyMsg msg, BehaviorContext context) {
    if (_disposed || !context.isFocused) return const Bubble();
    final key = msg.key;
    if (_axis == ListNavigationAxis.horizontal) {
      switch (key.type) {
        case KeyType.left:
          return moveLeft(context);
        case KeyType.right:
          return moveRight(context);
        case KeyType.home:
          return moveHome(context);
        case KeyType.end:
          return moveEnd(context);
        case KeyType.enter:
          return activate(context);
        default:
          return const Bubble();
      }
    }
    switch (key.type) {
      case KeyType.up:
        return moveUp(context);
      case KeyType.down:
        return moveDown(context);
      case KeyType.pageUp:
        return movePageUp(context);
      case KeyType.pageDown:
        return movePageDown(context);
      case KeyType.home:
        return moveHome(context);
      case KeyType.end:
        return moveEnd(context);
      case KeyType.enter:
        return activate(context);
      default:
        break;
    }
    if (!_typeaheadEnabled) return const Bubble();
    final text = _typeaheadText(key);
    if (text == null) return const Bubble();
    return _handleTypeahead(text, context);
  }

  /// Moves the highlight one enabled row upward.
  DispatchResult moveUp(BehaviorContext context) => _moveBy(context, -1);

  /// Moves the highlight one enabled row downward.
  DispatchResult moveDown(BehaviorContext context) => _moveBy(context, 1);

  /// Moves the highlight to the previous enabled item (left in horizontal
  /// mode; equivalent to [moveUp]).
  DispatchResult moveLeft(BehaviorContext context) => _moveBy(context, -1);

  /// Moves the highlight to the next enabled item (right in horizontal mode;
  /// equivalent to [moveDown]).
  DispatchResult moveRight(BehaviorContext context) => _moveBy(context, 1);

  /// Moves the highlight up by one page, clamping at the ends.
  DispatchResult movePageUp(BehaviorContext context) => _movePage(context, -1);

  /// Moves the highlight down by one page, clamping at the ends.
  DispatchResult movePageDown(BehaviorContext context) => _movePage(context, 1);

  /// Moves the highlight to the first enabled row.
  DispatchResult moveHome(BehaviorContext context) =>
      _moveToBoundary(context, first: true);

  /// Moves the highlight to the last enabled row.
  DispatchResult moveEnd(BehaviorContext context) =>
      _moveToBoundary(context, first: false);

  /// Proposes activation of the highlighted item via an [Emit] effect.
  DispatchResult activate(BehaviorContext context) {
    if (_disposed || !context.isFocused) return const Bubble();
    final synced = _syncHighlight();
    if (_highlightIndex < 0) {
      if (synced) context.requestRebuild();
      return const Bubble();
    }
    final key = _highlightKey ?? _source.keyAt(_highlightIndex);
    final item = _source.itemAt(_highlightIndex);
    final index = _highlightIndex;
    _resetTypeahead();
    if (synced) context.requestRebuild();
    return Handled(
      effects: <BehaviorEffect>[
        Emit(ListActivatedMsg<T>(index: index, key: key, item: item)),
      ],
    );
  }

  @override
  void onLayout(BehaviorLayout layout, BehaviorContext context) {
    if (_disposed) return;
    final page = layout.pageSize;
    _layoutPageSize = (page != null && page > 0) ? page : null;
  }

  @override
  void onFrame(Duration delta, BehaviorContext context) {
    tick(delta);
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _typeaheadBuffer = '';
    _typeaheadAge = Duration.zero;
    _layoutPageSize = null;
  }

  DispatchResult _moveBy(BehaviorContext context, int direction) {
    if (_disposed || !context.isFocused) return const Bubble();
    final synced = _syncHighlight();
    if (_highlightIndex < 0) {
      if (synced) context.requestRebuild();
      return const Bubble();
    }
    _resetTypeahead();
    final next = _nextEnabledFrom(_highlightIndex, direction);
    var changed = synced;
    if (next != null) changed = _setHighlight(next) || changed;
    if (changed) context.requestRebuild();
    return const Handled();
  }

  DispatchResult _movePage(BehaviorContext context, int direction) {
    if (_disposed || !context.isFocused) return const Bubble();
    final synced = _syncHighlight();
    if (_highlightIndex < 0) {
      if (synced) context.requestRebuild();
      return const Bubble();
    }
    final pageSize = _effectivePageSize(context);
    final count = _source.length;
    final raw = (_highlightIndex + direction * pageSize).clamp(0, count - 1);
    int? next;
    if (_source.isEnabled(raw)) {
      next = raw;
    } else {
      next =
          _scanEnabledFrom(raw, direction) ?? _scanEnabledFrom(raw, -direction);
    }
    _resetTypeahead();
    var changed = synced;
    if (next != null) changed = _setHighlight(next) || changed;
    if (changed) context.requestRebuild();
    return const Handled();
  }

  DispatchResult _moveToBoundary(
    BehaviorContext context, {
    required bool first,
  }) {
    if (_disposed || !context.isFocused) return const Bubble();
    final synced = _syncHighlight();
    if (_highlightIndex < 0) {
      if (synced) context.requestRebuild();
      return const Bubble();
    }
    _resetTypeahead();
    final next = first
        ? _scanEnabledFrom(0, 1)
        : _scanEnabledFrom(_source.length - 1, -1);
    var changed = synced;
    if (next != null) changed = _setHighlight(next) || changed;
    if (changed) context.requestRebuild();
    return const Handled();
  }

  DispatchResult _handleTypeahead(String text, BehaviorContext context) {
    final synced = _syncHighlight();
    if (_highlightIndex < 0) {
      _resetTypeahead();
      if (synced) context.requestRebuild();
      return const Bubble();
    }
    final query = '$_typeaheadBuffer$text'.toLowerCase();
    final match = _findTypeaheadMatch(query);
    if (match == null) {
      _resetTypeahead();
      if (synced) context.requestRebuild();
      return const Bubble();
    }
    _typeaheadBuffer += text;
    _typeaheadAge = Duration.zero;
    final moved = _setHighlight(match);
    if (synced || moved) context.requestRebuild();
    return const Handled();
  }

  int? _findTypeaheadMatch(String query) {
    final count = _source.length;
    if (count == 0 || query.isEmpty) return null;
    final start = _highlightIndex < 0 ? 0 : _highlightIndex;
    for (var offset = 0; offset < count; offset++) {
      final index = (start + offset) % count;
      if (!_source.isEnabled(index)) continue;
      if (_matchesTypeahead(index, query)) return index;
    }
    return null;
  }

  bool _matchesTypeahead(int index, String query) {
    if (_source.labelAt(index).toLowerCase().startsWith(query)) return true;
    for (final keyword in _source.keywordsAt(index)) {
      if (keyword.toLowerCase().startsWith(query)) return true;
    }
    return false;
  }

  String? _typeaheadText(Key key) {
    if (key.ctrl || key.alt || key.meta || key.hyper || key.superKey) {
      return null;
    }
    final String text;
    if (key.type == KeyType.space) {
      text = ' ';
    } else if (key.type == KeyType.runes && key.runes.isNotEmpty) {
      text = String.fromCharCodes(key.runes);
    } else {
      return null;
    }
    for (final rune in text.runes) {
      if (rune < 0x20 || rune == 0x7f) return null;
    }
    return text;
  }

  int _effectivePageSize(BehaviorContext context) {
    final contextPage = context.layout?.pageSize;
    if (contextPage != null && contextPage > 0) return contextPage;
    final layoutPage = _layoutPageSize;
    if (layoutPage != null && layoutPage > 0) return layoutPage;
    return _pageSize;
  }

  int? _nextEnabledFrom(int from, int direction) {
    final count = _source.length;
    if (count == 0) return null;
    var index = from;
    for (var step = 0; step < count; step++) {
      index += direction;
      if (index < 0 || index >= count) {
        if (!_wrap) return null;
        index = (index + count) % count;
      }
      if (_source.isEnabled(index)) return index;
    }
    return null;
  }

  int? _scanEnabledFrom(int start, int direction) {
    final count = _source.length;
    for (var index = start; index >= 0 && index < count; index += direction) {
      if (_source.isEnabled(index)) return index;
    }
    return null;
  }

  bool _syncHighlight() {
    final count = _source.length;
    if (count == 0) {
      final changed = _highlightIndex != -1 || _highlightKey != null;
      _highlightIndex = -1;
      _highlightKey = null;
      return changed;
    }
    int? target;
    final previousKey = _highlightKey;
    if (previousKey != null) {
      final keyIndex = _source.indexOfKey(previousKey);
      if (keyIndex >= 0) target = keyIndex;
    }
    target ??= _highlightIndex < 0 ? 0 : _highlightIndex.clamp(0, count - 1);
    if (!_source.isEnabled(target)) {
      target = _scanEnabledFrom(target, 1) ?? _scanEnabledFrom(target, -1);
    }
    if (target == null) {
      final changed = _highlightIndex != -1 || _highlightKey != null;
      _highlightIndex = -1;
      _highlightKey = null;
      return changed;
    }
    return _setHighlight(target);
  }

  bool _setHighlight(int index) {
    final key = _source.keyAt(index);
    final changed = _highlightIndex != index || _highlightKey != key;
    _highlightIndex = index;
    _highlightKey = key;
    return changed;
  }

  void _resetTypeahead() {
    _typeaheadBuffer = '';
    _typeaheadAge = Duration.zero;
  }
}
