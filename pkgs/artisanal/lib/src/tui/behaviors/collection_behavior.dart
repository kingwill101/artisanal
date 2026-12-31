/// Group/separator-aware row projection over [ListSource] items.
///
/// {@category TUI}
library;

import 'list_source.dart';

/// Kind of row emitted by [CollectionBehavior.rows].
///
/// {@category TUI}
enum CollectionRowKind {
  /// Section header for a group of items.
  header,

  /// Non-selectable, non-highlightable separator between content rows.
  separator,

  /// Item row backed by a [ListSource] entry.
  item,
}

/// One drawable row projected by [CollectionBehavior].
///
/// Headers and separators are structural: [item], [key], and [sourceIndex]
/// are `null`, and [enabled] and [isSelectable] are `false`. Item rows carry
/// the item reference, stable key, wrapped-source index, display text, and
/// enabled state from the wrapped [ListSource].
///
/// {@category TUI}
final class CollectionRow<T> {
  const CollectionRow._({
    required this.kind,
    required this.text,
    required this.item,
    required this.key,
    required this.sourceIndex,
    required this.enabled,
  });

  /// Creates a section header row with [text].
  const CollectionRow.header(String text)
    : this._(
        kind: CollectionRowKind.header,
        text: text,
        item: null,
        key: null,
        sourceIndex: null,
        enabled: false,
      );

  /// Creates a separator row with optional [text].
  const CollectionRow.separator({String text = ''})
    : this._(
        kind: CollectionRowKind.separator,
        text: text,
        item: null,
        key: null,
        sourceIndex: null,
        enabled: false,
      );

  /// Creates an item row for [item] at [sourceIndex].
  const CollectionRow.item({
    required T item,
    required Object key,
    required int sourceIndex,
    required String text,
    required bool enabled,
  }) : this._(
         kind: CollectionRowKind.item,
         text: text,
         item: item,
         key: key,
         sourceIndex: sourceIndex,
         enabled: enabled,
       );

  /// Row kind.
  final CollectionRowKind kind;

  /// Display text: header label, item label, or separator text.
  final String text;

  /// Item reference for item rows; `null` for headers and separators.
  final T? item;

  /// Stable key for item rows; `null` for headers and separators.
  final Object? key;

  /// Index into the wrapped [ListSource] for item rows; `null` otherwise.
  final int? sourceIndex;

  /// Whether an item row is enabled in the wrapped source. Always `false` for
  /// headers and separators.
  final bool enabled;

  /// Whether this row is an item row.
  bool get isItem => kind == CollectionRowKind.item;

  /// Whether this row is a section header.
  bool get isHeader => kind == CollectionRowKind.header;

  /// Whether this row is a separator.
  bool get isSeparator => kind == CollectionRowKind.separator;

  /// Whether this row can be highlighted/selected (an enabled item row).
  bool get isSelectable => kind == CollectionRowKind.item && enabled;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CollectionRow<T> &&
          kind == other.kind &&
          text == other.text &&
          item == other.item &&
          key == other.key &&
          sourceIndex == other.sourceIndex &&
          enabled == other.enabled;

  @override
  int get hashCode => Object.hash(kind, text, item, key, sourceIndex, enabled);

  @override
  String toString() =>
      'CollectionRow(${kind.name}, text: "$text", key: $key, '
      'sourceIndex: $sourceIndex, enabled: $enabled)';
}

/// Maps a source item to a group key for [CollectionBehavior].
///
/// Consecutive items with the same group key form a section. Returning `null`
/// means the item has no group key; the header callback may still return a
/// header for `null` if desired.
typedef CollectionGroupOf<T> = Object? Function(int index, T item);

/// Builds the header text for a group key, or `null` to omit the header row.
typedef CollectionHeaderOf = String? Function(Object? group);

/// Reports whether a separator row should follow the item at [index].
typedef CollectionSeparatorAfter<T> = bool Function(int index, T item);

/// Group/separator-aware row projection over a [ListSource].
///
/// The behavior wraps [source] without changing item identity: it implements
/// [ListSource] itself, so the item index space used by
/// [ListNavigationBehavior] and [SelectionBehavior] is exactly the wrapped
/// source's index space. Headers and separators are drawable rows in [rows]
/// but are not part of the [ListSource] projection, so navigation never visits
/// them. Disabled items remain in the projection and are skipped by
/// [ListNavigationBehavior] through [isEnabled].
///
/// Grouping: when [groupOf] is supplied, each contiguous run of items sharing
/// the same group key starts a section. [headerOf] supplies header text (by
/// default `group?.toString()`); returning `null` omits the header row.
/// [separatorBetweenGroups] inserts a separator row between sections, and
/// [separatorAfter] inserts one after any matching item. Separators are only
/// emitted between adjacent content rows (never leading or trailing), and
/// consecutive separators are collapsed to one.
///
/// Mapping between the two index spaces:
/// - item index (== navigation highlight index == wrapped source index) to row
///   index: [rowIndexForItemIndex] / [rowIndexForKey];
/// - row index to item index: [itemIndexForRowIndex] (`null` for structural
///   rows).
///
/// {@category TUI}
final class CollectionBehavior<T> implements ListSource<T> {
  /// Creates a collection projection over [source].
  ///
  /// [headerOf] requires [groupOf]. [separatorText] is carried by generated
  /// separator rows; it defaults to an empty string so hosts can render their
  /// own line style.
  CollectionBehavior({
    required ListSource<T> source,
    CollectionGroupOf<T>? groupOf,
    CollectionHeaderOf? headerOf,
    this.separatorBetweenGroups = false,
    CollectionSeparatorAfter<T>? separatorAfter,
    this.separatorText = '',
  }) : assert(
         headerOf == null || groupOf != null,
         'headerOf requires groupOf',
       ) {
    _source = source;
    _groupOf = groupOf;
    _headerOf = headerOf ?? _defaultHeader;
    _separatorAfter = separatorAfter;
    _rebuild();
  }

  static String? _defaultHeader(Object? group) => group?.toString();

  late ListSource<T> _source;
  late final CollectionGroupOf<T>? _groupOf;
  late final CollectionHeaderOf _headerOf;
  late final CollectionSeparatorAfter<T>? _separatorAfter;

  /// Whether a separator row is inserted between sections.
  final bool separatorBetweenGroups;

  /// Text carried by generated separator rows.
  final String separatorText;

  List<CollectionRow<T>> _rows = <CollectionRow<T>>[];
  List<int> _rowIndexByItem = const <int>[];
  List<int?> _itemIndexByRow = const <int?>[];

  /// Wrapped source projection (the item sequence seen by navigation).
  ListSource<T> get source => _source;

  /// Drawable rows including headers, separators, and items.
  List<CollectionRow<T>> get rows => _rows;

  /// Number of drawable rows.
  int get rowCount => _rows.length;

  /// Number of item rows (same as [length]).
  int get itemCount => _source.length;

  /// Replaces the wrapped source and rebuilds rows.
  void updateSource(ListSource<T> source) {
    _source = source;
    _rebuild();
  }

  /// Drawable row at [rowIndex].
  ///
  /// Throws [RangeError] when [rowIndex] is out of range.
  CollectionRow<T> rowAt(int rowIndex) {
    if (rowIndex < 0 || rowIndex >= _rows.length) {
      throw RangeError.index(rowIndex, _rows, 'rowIndex');
    }
    return _rows[rowIndex];
  }

  /// Drawable row index for the item at [itemIndex], or `-1` when out of
  /// range.
  int rowIndexForItemIndex(int itemIndex) {
    if (itemIndex < 0 || itemIndex >= _rowIndexByItem.length) return -1;
    return _rowIndexByItem[itemIndex];
  }

  /// Item index for the drawable row at [rowIndex], or `null` when the row is
  /// a header/separator or [rowIndex] is out of range.
  int? itemIndexForRowIndex(int rowIndex) {
    if (rowIndex < 0 || rowIndex >= _itemIndexByRow.length) return null;
    return _itemIndexByRow[rowIndex];
  }

  /// Drawable row index for the item with [key], or `-1` when absent.
  int rowIndexForKey(Object? key) {
    final itemIndex = _source.indexOfKey(key);
    if (itemIndex < 0) return -1;
    return rowIndexForItemIndex(itemIndex);
  }

  /// Drawable row for the item with [key], or `null` when absent.
  CollectionRow<T>? rowForKey(Object? key) {
    final rowIndex = rowIndexForKey(key);
    return rowIndex < 0 ? null : _rows[rowIndex];
  }

  @override
  int get length => _source.length;

  @override
  Object keyAt(int index) => _source.keyAt(index);

  @override
  T itemAt(int index) => _source.itemAt(index);

  @override
  String labelAt(int index) => _source.labelAt(index);

  @override
  bool isEnabled(int index) => _source.isEnabled(index);

  @override
  List<String> keywordsAt(int index) => _source.keywordsAt(index);

  @override
  int indexOfKey(Object? key) => _source.indexOfKey(key);

  void _rebuild() {
    final count = _source.length;
    final groupOf = _groupOf;
    final List<Object?>? groups = groupOf == null
        ? null
        : <Object?>[
            for (var i = 0; i < count; i++) groupOf(i, _source.itemAt(i)),
          ];
    final rows = <CollectionRow<T>>[];
    final rowIndexByItem = List<int>.filled(count, -1);
    final itemIndexByRow = <int?>[];
    for (var index = 0; index < count; index++) {
      final group = groups?[index];
      final startsSection =
          groupOf != null &&
          (index == 0 || groups![index] != groups[index - 1]);
      if (startsSection) {
        final header = _headerOf(group);
        if (header != null) {
          rows.add(CollectionRow<T>.header(header));
          itemIndexByRow.add(null);
        }
      }
      final item = _source.itemAt(index);
      rowIndexByItem[index] = rows.length;
      rows.add(
        CollectionRow<T>.item(
          item: item,
          key: _source.keyAt(index),
          sourceIndex: index,
          text: _source.labelAt(index),
          enabled: _source.isEnabled(index),
        ),
      );
      itemIndexByRow.add(index);
      if (index < count - 1) {
        final sectionBoundary =
            groups != null && groups[index + 1] != groups[index];
        final after = _separatorAfter?.call(index, item) ?? false;
        if ((separatorBetweenGroups && sectionBoundary) || after) {
          rows.add(CollectionRow<T>.separator(text: separatorText));
          itemIndexByRow.add(null);
        }
      }
    }
    _rows = List<CollectionRow<T>>.unmodifiable(rows);
    _rowIndexByItem = List<int>.unmodifiable(rowIndexByItem);
    _itemIndexByRow = List<int?>.unmodifiable(itemIndexByRow);
  }
}
