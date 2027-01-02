/// Headless selection state shared by the searchable picker widgets.
///
/// [PickerEngine] owns the source items, query, filtered list and selected
/// index behind `DialogSelect` and `SettingsList`. Each widget supplies the
/// predicates that differ between them (matching, scoring, disabled and
/// identity) and keeps its own chrome, scrolling and activation logic.
/// Keyboard navigation routes through core `ListNavigationBehavior` via
/// [PickerEngine.handleKey].
///
/// This file is internal: it is imported directly by the two widgets and is
/// not exported from the components barrel.
library;

import 'package:artisanal/behaviors.dart';
import 'package:artisanal/runtime.dart' show KeyMsg;
import 'package:artisanal/terminal.dart' as terminal_keys;

import 'widget_behavior_context.dart';

/// Outcome of [PickerEngine.handleKey] for a widget keyboard intercept.
enum PickerKeyOutcome {
  /// Not a navigation or activation key; let it bubble to children (for
  /// example printable text to the search field).
  bubble,

  /// Consumed without a selection move: activation ran, a move was
  /// rejected, or a navigation key arrived with nothing to highlight.
  handled,

  /// Consumed and a selection move was applied, possibly clamped in place;
  /// mirrors a `true` return from the engine steppers.
  moved,
}

final class PickerEngine<T> {
  /// Creates an engine over items classified by the given predicates.
  ///
  /// [preferredIndex] picks the initial selection when there is no preserved
  /// selection and no first-match selection, and is told whether preserving
  /// was requested so a widget can decline its preference in that case.
  /// Return `-1` to fall back to the clamped previous index.
  PickerEngine({
    required this.matchesQuery,
    required this.searchScore,
    required this.isDisabled,
    required this.isSameItem,
    required this.preferredIndex,
    this.onHighlightChanged,
    this.onHighlightCleared,
  });

  final bool Function(T item, String query) matchesQuery;
  final double Function(T item, String query) searchScore;
  final bool Function(T item) isDisabled;
  final bool Function(T left, T right) isSameItem;
  final int Function(List<T> items, {required bool preserveSelection})
  preferredIndex;

  /// Called when the highlighted item changes to a non-null [T].
  void Function(T item)? onHighlightChanged;

  /// Called when filtering removes every result and clears the highlight.
  void Function()? onHighlightCleared;

  // Typeahead stays disabled: the widgets' search TextFields own printable
  // keys, so the behavior must bubble them untouched without a source scan.
  ListNavigationBehavior<T>? _navigation;
  bool _navSkipDisabled = false;
  bool _disposed = false;

  ListNavigationBehavior<T> get _behavior =>
      _navigation ??= ListNavigationBehavior<T>(
        source: _PickerListSource<T>(this),
        wrap: false,
        pageSize: 10,
        typeaheadEnabled: false,
      );

  List<T> _items = <T>[];

  /// Items currently matching [query] under [filterThreshold].
  List<T> filteredItems = <T>[];

  /// Index of the selected item within [filteredItems].
  int selectedIndex = 0;

  /// Current search text.
  String query = '';

  /// Minimum fuzzy score for a match, or null for substring matching.
  double? filterThreshold;

  /// The selected item, or null when [filteredItems] is empty.
  T? get selectedItem =>
      selectedIndex >= 0 && selectedIndex < filteredItems.length
      ? filteredItems[selectedIndex]
      : null;

  /// Replaces the source items. Call [recompute] afterwards to refilter.
  void updateItems(List<T> items) => _items = items;

  /// Rebuilds [filteredItems] from [_items] and [query], then restores the
  /// selection: the preserved item when [preserveSelection] is set, the
  /// first enabled match when [selectFirstMatch] is set, otherwise the
  /// preferred index, falling back to the clamped previous index.
  void recompute({
    required bool preserveSelection,
    bool selectFirstMatch = false,
  }) {
    final previousItems = filteredItems;
    final previousSelection =
        preserveSelection &&
            selectedIndex >= 0 &&
            selectedIndex < previousItems.length
        ? previousItems[selectedIndex]
        : null;

    final nextItems = _filterItems();
    var nextIndex = 0;
    if (nextItems.isNotEmpty) {
      if (previousSelection != null) {
        nextIndex = nextItems.indexWhere(
          (item) => isSameItem(item, previousSelection),
        );
      } else if (selectFirstMatch) {
        final firstEnabledIndex = nextItems.indexWhere(
          (item) => !isDisabled(item),
        );
        nextIndex = firstEnabledIndex < 0 ? 0 : firstEnabledIndex;
      } else {
        nextIndex = preferredIndex(
          nextItems,
          preserveSelection: preserveSelection,
        );
      }
      if (nextIndex < 0) {
        nextIndex = selectFirstMatch
            ? 0
            : selectedIndex.clamp(0, nextItems.length - 1);
      }
    }

    filteredItems = nextItems;
    selectedIndex = nextIndex;
  }

  List<T> _filterItems() {
    if (query.trim().isEmpty) return _items;
    final threshold = filterThreshold;
    if (threshold == null) {
      return _items
          .where((item) => matchesQuery(item, query))
          .toList(growable: false);
    }
    final rankedItems = <({int index, double score, T item})>[];
    for (final (index, item) in _items.indexed) {
      final score = searchScore(item, query);
      if (score >= threshold) {
        rankedItems.add((index: index, score: score, item: item));
      }
    }
    rankedItems.sort((left, right) {
      final scoreOrder = right.score.compareTo(left.score);
      return scoreOrder == 0 ? left.index.compareTo(right.index) : scoreOrder;
    });
    return rankedItems.map((entry) => entry.item).toList(growable: false);
  }

  /// Moves the selection by [delta], clamped to the filtered list.
  ///
  /// When [skipDisabled] is set, disabled items are stepped over and the
  /// move is rejected if every remaining item is disabled. When [wrap] is
  /// set, the selection wraps around either end instead of clamping.
  ///
  /// Returns whether a selection was applied; the index may stay the same
  /// when clamped at an end.
  bool move(int delta, {bool skipDisabled = false, bool wrap = false}) {
    final items = filteredItems;
    if (items.isEmpty) return false;
    if (wrap) {
      var next = (selectedIndex + delta) % items.length;
      if (skipDisabled && delta != 0) {
        var attempts = 0;
        while (attempts < items.length && isDisabled(items[next])) {
          next = (next + delta.sign) % items.length;
          attempts++;
        }
        if (isDisabled(items[next])) return false;
      }
      selectedIndex = next;
      return true;
    }
    var next = (selectedIndex + delta).clamp(0, items.length - 1);
    if (skipDisabled && delta != 0) {
      while (next >= 0 && next < items.length && isDisabled(items[next])) {
        next += delta.sign;
      }
      next = next.clamp(0, items.length - 1);
      if (isDisabled(items[next])) return false;
    }
    selectedIndex = next;
    return true;
  }

  /// Moves the selection by one page (10 rows) in [direction].
  bool page(int direction, {bool skipDisabled = false}) =>
      move(10 * direction, skipDisabled: skipDisabled);

  /// Selects the first row, stepping over disabled rows if requested.
  bool home({bool skipDisabled = false}) =>
      move(-filteredItems.length, skipDisabled: skipDisabled);

  /// Selects the last row, stepping over disabled rows if requested.
  bool end({bool skipDisabled = false}) =>
      move(filteredItems.length, skipDisabled: skipDisabled);

  /// Selects [index] within [filteredItems].
  ///
  /// Returns whether the selection changed.
  bool selectIndex(int index) {
    if (index < 0 || index >= filteredItems.length || index == selectedIndex) {
      return false;
    }
    selectedIndex = index;
    return true;
  }

  /// Whether [left] and [right] denote the same selection.
  bool isSameSelection(T? left, T? right) {
    if (identical(left, right)) return true;
    if (left == null || right == null) return false;
    return isSameItem(left, right);
  }

  /// Fires the highlight callbacks if the current selection differs from
  /// [previous]: the cleared callback when nothing is selected, otherwise
  /// the changed callback with the new item.
  void notifySelectionChanged(T? previous) {
    final current = selectedItem;
    if (isSameSelection(previous, current)) return;
    if (current == null) {
      onHighlightCleared?.call();
    } else {
      onHighlightChanged?.call(current);
    }
  }

  /// Routes one key through the shared navigation behavior: vertical
  /// arrows step by one row, page keys by 10 rows, home/end jump to the
  /// boundary, all clamped with no wrap.
  ///
  /// The engine selection is re-synced into the behavior before dispatch
  /// and read back afterwards, so mouse and search-driven selection stay
  /// authoritative. Activation proposals run [onActivate] with the
  /// selection already synced, keeping the host's activation guard in
  /// charge. Navigation keys stay consumed even when there is nothing
  /// enabled to highlight; all other keys bubble.
  PickerKeyOutcome handleKey(
    KeyMsg msg, {
    required bool skipDisabled,
    void Function()? onActivate,
  }) {
    if (_disposed) return PickerKeyOutcome.bubble;
    _navSkipDisabled = skipDisabled;
    final type = msg.key.type;
    final current = selectedItem;
    // The behavior highlight is always an enabled row, so it cannot park
    // on a disabled selection (reachable via a disabled current or
    // preserved item). Keep the legacy steppers for that state; enter
    // stays a no-op here, as the host activation guard would reject it.
    if (skipDisabled && current != null && isDisabled(current)) {
      final applied = switch (type) {
        terminal_keys.KeyType.up => move(-1, skipDisabled: true),
        terminal_keys.KeyType.down => move(1, skipDisabled: true),
        terminal_keys.KeyType.pageUp => page(-1, skipDisabled: true),
        terminal_keys.KeyType.pageDown => page(1, skipDisabled: true),
        terminal_keys.KeyType.home => home(skipDisabled: true),
        terminal_keys.KeyType.end => end(skipDisabled: true),
        terminal_keys.KeyType.enter => false,
        _ => null,
      };
      if (applied == null) return PickerKeyOutcome.bubble;
      return applied ? PickerKeyOutcome.moved : PickerKeyOutcome.handled;
    }
    if (filteredItems.isEmpty) {
      return _isNavigationKey(type)
          ? PickerKeyOutcome.handled
          : PickerKeyOutcome.bubble;
    }
    final behavior = _behavior;
    behavior.setHighlightIndex(selectedIndex);
    final context = WidgetBehaviorContext(
      ownerId: 'picker-engine',
      isFocused: true,
      onRebuild: () {},
      onRepaint: () {},
    );
    final result = behavior.onKey(msg, context);
    if (result is Bubble) {
      return _isNavigationKey(type)
          ? PickerKeyOutcome.handled
          : PickerKeyOutcome.bubble;
    }
    final handled = result as Handled;
    final highlight = behavior.highlightIndex;
    if (highlight >= 0 && highlight < filteredItems.length) {
      selectedIndex = highlight;
    }
    var activated = false;
    for (final effect in <BehaviorEffect>[
      ...context.effects,
      ...handled.effects,
    ]) {
      if (effect is Emit && effect.message is ListActivatedMsg<T>) {
        activated = true;
      }
    }
    if (activated) onActivate?.call();
    return activated ? PickerKeyOutcome.handled : PickerKeyOutcome.moved;
  }

  bool _isNavigationKey(terminal_keys.KeyType type) => switch (type) {
    terminal_keys.KeyType.up ||
    terminal_keys.KeyType.down ||
    terminal_keys.KeyType.pageUp ||
    terminal_keys.KeyType.pageDown ||
    terminal_keys.KeyType.home ||
    terminal_keys.KeyType.end ||
    terminal_keys.KeyType.enter => true,
    _ => false,
  };

  /// Disposes the shared navigation behavior, if it was created.
  void dispose() {
    _disposed = true;
    _navigation?.dispose();
    _navigation = null;
  }
}

/// Live [ListSource] projection of a [PickerEngine]'s filtered items.
///
/// The behavior reads the current list on every dispatch, so refiltering
/// needs no source replacement; the engine re-syncs the behavior highlight
/// from its own selection per key.
final class _PickerListSource<T> implements ListSource<T> {
  _PickerListSource(this._engine);

  final PickerEngine<T> _engine;

  @override
  int get length => _engine.filteredItems.length;

  @override
  Object keyAt(int index) => index;

  @override
  T itemAt(int index) => _engine.filteredItems[index];

  // Typeahead is disabled, so labels are never scanned; keep them valid.
  @override
  String labelAt(int index) => _engine.filteredItems[index].toString();

  @override
  bool isEnabled(int index) =>
      !_engine._navSkipDisabled ||
      !_engine.isDisabled(_engine.filteredItems[index]);

  @override
  List<String> keywordsAt(int index) => const <String>[];

  @override
  int indexOfKey(Object? key) =>
      key is int && key >= 0 && key < _engine.filteredItems.length ? key : -1;
}
