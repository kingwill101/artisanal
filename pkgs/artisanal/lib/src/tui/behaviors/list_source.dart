/// Read-only projections of list data for behaviors.
///
/// {@category TUI}
library;

/// Read-only view of an ordered list as seen by list behaviors.
///
/// Keys are stable identities used to retain highlight across reorders and
/// source replacements. Labels and keywords are used for typeahead.
abstract interface class ListSource<T> {
  /// Number of items currently in the source.
  int get length;

  /// Stable key for the item at [index].
  Object keyAt(int index);

  /// Item at [index].
  T itemAt(int index);

  /// Display label for the item at [index].
  String labelAt(int index);

  /// Whether the item at [index] can be highlighted/activated.
  bool isEnabled(int index);

  /// Extra typeahead keywords for the item at [index].
  List<String> keywordsAt(int index);

  /// Index of the item with [key], or `-1` when absent.
  int indexOfKey(Object? key);
}

/// Builds a stable key for [item] at [index].
typedef ListSourceKeyOf<T> = Object Function(T item, int index);

/// Builds a display label for [item] at [index].
typedef ListSourceLabelOf<T> = String Function(T item, int index);

/// Builds typeahead keywords for [item] at [index].
typedef ListSourceKeywordsOf<T> = List<String> Function(T item, int index);

/// Reports whether [item] at [index] is enabled.
typedef ListSourceEnabledOf<T> = bool Function(T item, int index);

/// Adapter that projects a plain `List<T>` as a [ListSource].
///
/// Defaults use the row index as the key, `toString()` as the label, no
/// keywords, and every row enabled. Pass [keyOf] to keep stable identity
/// across reorders and [labelOf]/[keywordsOf]/[isEnabledOf] to customize the
/// projection.
///
/// ```dart
/// final source = ListSourceAdapter<Todo>(
///   todos,
///   keyOf: (todo, _) => todo.id,
///   labelOf: (todo, _) => todo.title,
///   keywordsOf: (todo, _) => todo.tags,
///   isEnabledOf: (todo, _) => !todo.archived,
/// );
/// ```
class ListSourceAdapter<T> implements ListSource<T> {
  /// Creates a projection over [items].
  ListSourceAdapter(
    this._items, {
    ListSourceKeyOf<T>? keyOf,
    ListSourceLabelOf<T>? labelOf,
    ListSourceKeywordsOf<T>? keywordsOf,
    ListSourceEnabledOf<T>? isEnabledOf,
  }) : _keyOf = keyOf ?? ((item, index) => index),
       _labelOf = labelOf ?? ((item, index) => item.toString()),
       _keywordsOf = keywordsOf ?? ((item, index) => const <String>[]),
       _isEnabledOf = isEnabledOf ?? ((item, index) => true);

  final List<T> _items;
  final ListSourceKeyOf<T> _keyOf;
  final ListSourceLabelOf<T> _labelOf;
  final ListSourceKeywordsOf<T> _keywordsOf;
  final ListSourceEnabledOf<T> _isEnabledOf;

  @override
  int get length => _items.length;

  @override
  Object keyAt(int index) {
    _checkIndex(index);
    return _keyOf(_items[index], index);
  }

  @override
  T itemAt(int index) {
    _checkIndex(index);
    return _items[index];
  }

  @override
  String labelAt(int index) {
    _checkIndex(index);
    return _labelOf(_items[index], index);
  }

  @override
  bool isEnabled(int index) {
    _checkIndex(index);
    return _isEnabledOf(_items[index], index);
  }

  @override
  List<String> keywordsAt(int index) {
    _checkIndex(index);
    return _keywordsOf(_items[index], index);
  }

  @override
  int indexOfKey(Object? key) {
    for (var index = 0; index < _items.length; index++) {
      if (_keyOf(_items[index], index) == key) return index;
    }
    return -1;
  }

  void _checkIndex(int index) {
    if (index < 0 || index >= _items.length) {
      throw RangeError.index(index, _items, 'index');
    }
  }
}
