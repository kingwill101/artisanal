/// Headless selection state shared by the searchable picker widgets.
///
/// [PickerEngine] owns the source items, query, filtered list and selected
/// index behind `DialogSelect` and `SettingsList`. Each widget supplies the
/// predicates that differ between them (matching, scoring, disabled and
/// identity) and keeps its own chrome, scrolling and activation logic.
///
/// This file is internal: it is imported directly by the two widgets and is
/// not exported from the components barrel.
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
}
