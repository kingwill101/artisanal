/// Single/multiple selection state and proposals over a [ListSource].
///
/// {@category TUI}
library;

import '../key.dart';
import '../msg.dart';
import 'behavior.dart';
import 'list_source.dart';

/// Selection cardinality for [SelectionBehavior].
///
/// {@category TUI}
enum SelectionMode {
  /// At most one item is selected; selecting a new item replaces it.
  single,

  /// Multiple items may be selected.
  multiple,
}

/// Returns the index of the currently active item for key-driven toggles.
///
/// Hosts normally wire this to `ListNavigationBehavior.highlightIndex` so
/// Space toggles the highlighted item without duplicating cursor state.
typedef SelectionActiveIndex = int Function();

/// Proposal emitted when [SelectionBehavior] computes a changed selection.
///
/// [keys] holds stable source keys in source order; keys that are not
/// currently present in the source follow in selection insertion order.
/// [items] holds the item references for keys present in the current source,
/// in source order.
///
/// {@category TUI}
final class SelectionChangedMsg<T> extends Msg {
  /// Creates a selection proposal.
  const SelectionChangedMsg({required this.keys, required this.items});

  /// Selected stable keys.
  final List<Object> keys;

  /// Selected items present in the current source, in source order.
  final List<T> items;

  @override
  String toString() => 'SelectionChangedMsg(keys: $keys, items: $items)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SelectionChangedMsg<T> &&
          _listEquals(keys, other.keys) &&
          _listEquals(items, other.items);

  @override
  int get hashCode => Object.hash(_listHash(keys), _listHash(items));
}

bool _listEquals<E>(List<E> a, List<E> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

int _listHash<E>(List<E> list) => Object.hashAll(list);

/// Single/multiple selection state with toggle, range, and constraint
/// mechanics.
///
/// The behavior owns selection mechanics only: which stable keys are selected,
/// the range anchor, mode/cardinality constraints, and proposal delivery. In
/// uncontrolled mode ([controlled] false) operations update the local
/// selection immediately; in controlled mode the host owns the committed
/// selection and syncs it through [setSelectedKeys] after applying a
/// proposal. Proposals are reported through [onSelectionChanged] and, for
/// key-driven changes, as `Emit(SelectionChangedMsg)` effects on the returned
/// [Handled] result. Both channels carry the same complete replacement
/// proposal.
///
/// Selected keys preserve source order when read through [selectedKeys];
/// keys not currently present in the source are retained after present keys in
/// insertion order so selections can survive filtered/replaced sources. User
/// operations only add enabled items, and range extension skips disabled
/// items. [SelectionMode.single] enforces a limit of one selected key;
/// [maxSelected] caps multiple selection (additions beyond the cap are
/// refused; [selectAll] stops at the cap).
///
/// As a [KeyHandling] behavior, Space toggles the active item resolved by
/// [activeIndex] and Shift+Space extends the range from [anchorKey] to the
/// active item. Other keys bubble so hosts keep their own keymap policy. The
/// behavior is inert after [dispose].
///
/// {@category TUI}
final class SelectionBehavior<T> implements KeyHandling, DisposableBehavior {
  /// Creates a selection behavior over [source].
  ///
  /// [maxSelected] must be positive when supplied and applies only to
  /// [SelectionMode.multiple] (single mode always allows at most one key).
  /// [initialSelectedKeys] seeds the selection; [setSelectedKeys] is the host
  /// sync point in controlled mode. [activeIndex] resolves the item toggled
  /// by Space/Shift+Space.
  SelectionBehavior({
    required ListSource<T> source,
    this.mode = SelectionMode.single,
    this.maxSelected,
    Iterable<Object?> initialSelectedKeys = const <Object?>[],
    this.controlled = false,
    this.activeIndex,
    this.onSelectionChanged,
  }) : assert(maxSelected == null || maxSelected > 0) {
    _source = source;
    _selected.addAll(_normalizeKeys(initialSelectedKeys));
    _anchorKey = _selected.isEmpty ? null : _orderedKeys().first;
  }

  /// Selection cardinality.
  final SelectionMode mode;

  /// Optional maximum number of selected keys in [SelectionMode.multiple].
  final int? maxSelected;

  /// Whether the host owns the committed selection.
  ///
  /// When `true`, operations compute and report proposals without mutating
  /// [selectedKeys]; the host applies them and calls [setSelectedKeys].
  final bool controlled;

  /// Resolves the active item index for key-driven toggles.
  final SelectionActiveIndex? activeIndex;

  /// Called with every changed selection proposal.
  final void Function(SelectionChangedMsg<T>)? onSelectionChanged;

  late ListSource<T> _source;
  final Set<Object> _selected = <Object>{};
  Object? _anchorKey;
  bool _disposed = false;

  /// Wrapped source projection.
  ListSource<T> get source => _source;

  /// Selected keys in source order, followed by selected keys absent from the
  /// source in insertion order.
  List<Object> get selectedKeys => List<Object>.unmodifiable(_orderedKeys());

  /// Selected items present in the current source, in source order.
  List<T> get selectedItems {
    final keys = _orderedKeys().toSet();
    final items = <T>[];
    final emitted = <Object>{};
    for (var index = 0; index < _source.length; index++) {
      final key = _source.keyAt(index);
      if (keys.contains(key) && emitted.add(key)) {
        items.add(_source.itemAt(index));
      }
    }
    return List<T>.unmodifiable(items);
  }

  /// Number of selected keys.
  int get selectedCount => _selected.length;

  /// Anchor key used as the origin for range extension, or `null`.
  Object? get anchorKey => _anchorKey;

  /// Source index of [anchorKey], or `-1` when there is no anchor in the
  /// current source.
  int get anchorIndex {
    final key = _anchorKey;
    if (key == null) return -1;
    return _source.indexOfKey(key);
  }

  /// Whether this behavior has been disposed.
  bool get isDisposed => _disposed;

  /// Whether the item with [key] is selected.
  bool isSelectedKey(Object? key) => key != null && _selected.contains(key);

  /// Whether the item at [index] is selected.
  bool isSelectedIndex(int index) {
    if (index < 0 || index >= _source.length) return false;
    return _selected.contains(_source.keyAt(index));
  }

  /// Replaces the wrapped source. Selected keys are retained; ordering and
  /// presence resolve against the new source.
  void updateSource(ListSource<T> source) {
    if (_disposed) return;
    _source = source;
  }

  /// Replaces the committed selection with [keys], enforcing mode and
  /// [maxSelected] constraints.
  ///
  /// This is the host sync point for controlled mode. It does not invoke
  /// [onSelectionChanged]. The range anchor is behavior-owned mechanics and is
  /// left unchanged except that a null anchor is seeded from the first
  /// selected key. Returns whether the selection changed.
  bool setSelectedKeys(Iterable<Object?> keys) {
    if (_disposed) return false;
    final previous = _orderedKeys();
    final normalized = _normalizeKeys(keys);
    final changed = !_listEquals(previous, normalized);
    _selected
      ..clear()
      ..addAll(normalized);
    if (_anchorKey == null && normalized.isNotEmpty) {
      _anchorKey = normalized.first;
    }
    return changed;
  }

  /// Toggles selection of the item at [index].
  ///
  /// Disabled/out-of-range items and additions beyond the cardinality limit
  /// return `false` without a proposal. In single mode toggling a new item
  /// replaces the selection; toggling the selected item clears it. In multiple
  /// mode toggling adds/removes the key. The toggled key becomes the range
  /// anchor.
  bool toggleIndex(int index) => _toggle(index) != null;

  /// Toggles selection of the item with [key].
  bool toggleKey(Object? key) {
    if (_disposed || key == null) return false;
    final index = _source.indexOfKey(key);
    if (index < 0) return false;
    return toggleIndex(index);
  }

  /// Selects the item at [index].
  ///
  /// In single mode this replaces the selection; in multiple mode it adds the
  /// key (no-op when already selected or at capacity). The item becomes the
  /// range anchor.
  bool selectIndex(int index) => _select(index) != null;

  /// Selects the item with [key].
  bool selectKey(Object? key) {
    if (_disposed || key == null) return false;
    final index = _source.indexOfKey(key);
    if (index < 0) return false;
    return selectIndex(index);
  }

  /// Deselects the item at [index].
  ///
  /// The item becomes the range anchor when the selection changes.
  bool deselectIndex(int index) => _deselect(index) != null;

  /// Deselects the item with [key].
  bool deselectKey(Object? key) {
    if (_disposed || key == null) return false;
    final index = _source.indexOfKey(key);
    if (index < 0) return false;
    return deselectIndex(index);
  }

  /// Extends selection from the anchor to [index].
  ///
  /// The range is inclusive, skips disabled items, and includes only enabled
  /// items. With [additive] false (the default) the selection is replaced by
  /// the range; with [additive] true existing keys are kept and the range is
  /// added up to the cardinality limit. Without a current anchor, [index]
  /// becomes the anchor and is selected. In single mode this selects only
  /// [index] because the mode allows one key.
  bool extendToIndex(int index, {bool additive = false}) =>
      _extend(index, additive: additive) != null;

  /// Extends selection from the anchor to the item with [key].
  bool extendToKey(Object? key, {bool additive = false}) {
    if (_disposed || key == null) return false;
    final index = _source.indexOfKey(key);
    if (index < 0) return false;
    return extendToIndex(index, additive: additive);
  }

  /// Selects every enabled item in multiple mode, stopping at [maxSelected].
  ///
  /// No-op returning `false` in single mode.
  bool selectAll() => _selectAll() != null;

  /// Clears the selection and anchor.
  bool clear() => _clear() != null;

  @override
  DispatchResult onKey(KeyMsg msg, BehaviorContext context) {
    if (_disposed || !context.isFocused) return const Bubble();
    final key = msg.key;
    if (key.isRelease) return const Bubble();
    if (!_isSpace(key)) return const Bubble();
    final resolver = activeIndex;
    final index = resolver == null ? -1 : resolver();
    if (index < 0 || index >= _source.length) return const Bubble();
    final proposal = key.shift
        ? _extend(index, additive: false)
        : _toggle(index);
    if (proposal == null) {
      // Own Space while an active item exists so a refused change (disabled
      // item or cardinality cap) does not leak to outer handlers.
      return const Handled();
    }
    context.requestRebuild();
    return Handled(effects: <BehaviorEffect>[Emit(proposal)]);
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _anchorKey = null;
  }

  bool _isSpace(Key key) {
    if (key.ctrl || key.alt || key.meta || key.hyper || key.superKey) {
      return false;
    }
    if (key.type == KeyType.space) return true;
    return key.type == KeyType.runes &&
        key.runes.length == 1 &&
        key.runes.first == 0x20;
  }

  int? get _limit => mode == SelectionMode.single ? 1 : maxSelected;

  List<Object> _orderedKeys() {
    final present = <Object>[];
    final seen = <Object>{};
    for (var index = 0; index < _source.length; index++) {
      final key = _source.keyAt(index);
      if (_selected.contains(key) && seen.add(key)) present.add(key);
    }
    final absent = <Object>[];
    for (final key in _selected) {
      if (seen.add(key)) absent.add(key);
    }
    return <Object>[...present, ...absent];
  }

  List<Object> _normalizeKeys(Iterable<Object?> keys) {
    final input = <Object>{};
    for (final key in keys) {
      if (key != null) input.add(key);
    }
    final ordered = <Object>[];
    final seen = <Object>{};
    for (var index = 0; index < _source.length; index++) {
      final key = _source.keyAt(index);
      if (input.contains(key) && seen.add(key)) ordered.add(key);
    }
    for (final key in input) {
      if (seen.add(key)) ordered.add(key);
    }
    final limit = _limit;
    if (limit != null && ordered.length > limit) {
      return ordered.sublist(0, limit);
    }
    return ordered;
  }

  SelectionChangedMsg<T>? _commitProposal(Iterable<Object> proposedKeys) {
    final normalized = _normalizeKeys(proposedKeys);
    final previous = _orderedKeys();
    if (_listEquals(previous, normalized)) return null;
    if (!controlled) {
      _selected
        ..clear()
        ..addAll(normalized);
    }
    final message = _buildMessage(normalized);
    onSelectionChanged?.call(message);
    return message;
  }

  SelectionChangedMsg<T> _buildMessage(List<Object> orderedKeys) {
    final keys = orderedKeys.toSet();
    final items = <T>[];
    final emitted = <Object>{};
    for (var index = 0; index < _source.length; index++) {
      final key = _source.keyAt(index);
      if (keys.contains(key) && emitted.add(key)) {
        items.add(_source.itemAt(index));
      }
    }
    return SelectionChangedMsg<T>(
      keys: List<Object>.unmodifiable(orderedKeys),
      items: List<T>.unmodifiable(items),
    );
  }

  SelectionChangedMsg<T>? _toggle(int index) {
    if (_disposed) return null;
    if (index < 0 || index >= _source.length) return null;
    if (!_source.isEnabled(index)) return null;
    final key = _source.keyAt(index);
    final current = _orderedKeys();
    final List<Object> next;
    if (mode == SelectionMode.single) {
      next = _selected.contains(key) ? const <Object>[] : <Object>[key];
    } else if (_selected.contains(key)) {
      next = <Object>[
        for (final selected in current)
          if (selected != key) selected,
      ];
    } else {
      final limit = _limit;
      if (limit != null && current.length >= limit) return null;
      next = <Object>[...current, key];
    }
    _anchorKey = key;
    return _commitProposal(next);
  }

  SelectionChangedMsg<T>? _select(int index) {
    if (_disposed) return null;
    if (index < 0 || index >= _source.length) return null;
    if (!_source.isEnabled(index)) return null;
    final key = _source.keyAt(index);
    _anchorKey = key;
    if (mode == SelectionMode.single) {
      return _commitProposal(<Object>[key]);
    }
    if (_selected.contains(key)) return null;
    final current = _orderedKeys();
    final limit = _limit;
    if (limit != null && current.length >= limit) return null;
    return _commitProposal(<Object>[...current, key]);
  }

  SelectionChangedMsg<T>? _deselect(int index) {
    if (_disposed) return null;
    if (index < 0 || index >= _source.length) return null;
    final key = _source.keyAt(index);
    if (!_selected.contains(key)) return null;
    _anchorKey = key;
    return _commitProposal(<Object>[
      for (final selected in _orderedKeys())
        if (selected != key) selected,
    ]);
  }

  SelectionChangedMsg<T>? _extend(int index, {required bool additive}) {
    if (_disposed) return null;
    if (index < 0 || index >= _source.length) return null;
    if (!_source.isEnabled(index)) return null;
    final targetKey = _source.keyAt(index);
    final anchorKey = _anchorKey;
    final anchorIndex = anchorKey == null ? -1 : _source.indexOfKey(anchorKey);
    if (anchorIndex < 0) _anchorKey = targetKey;
    if (mode == SelectionMode.single) {
      return _commitProposal(<Object>[targetKey]);
    }
    final start = anchorIndex < 0 ? index : anchorIndex;
    final from = start < index ? start : index;
    final to = start < index ? index : start;
    final range = <Object>[];
    for (var i = from; i <= to; i++) {
      if (_source.isEnabled(i)) range.add(_source.keyAt(i));
    }
    if (!additive) return _commitProposal(range);
    final next = <Object>[..._orderedKeys()];
    final limit = _limit;
    for (final key in range) {
      if (next.contains(key)) continue;
      if (limit != null && next.length >= limit) break;
      next.add(key);
    }
    return _commitProposal(next);
  }

  SelectionChangedMsg<T>? _selectAll() {
    if (_disposed) return null;
    if (mode == SelectionMode.single) return null;
    final next = <Object>[];
    final limit = _limit;
    for (var index = 0; index < _source.length; index++) {
      if (!_source.isEnabled(index)) continue;
      if (limit != null && next.length >= limit) break;
      next.add(_source.keyAt(index));
    }
    final anchor = _anchorKey;
    if (anchor == null || _source.indexOfKey(anchor) < 0) {
      _anchorKey = next.isEmpty ? null : next.first;
    }
    return _commitProposal(next);
  }

  SelectionChangedMsg<T>? _clear() {
    if (_disposed) return null;
    _anchorKey = null;
    if (_selected.isEmpty) return null;
    return _commitProposal(const <Object>[]);
  }
}
