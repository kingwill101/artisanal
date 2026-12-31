import '../behaviors/behaviors.dart';
import '../behaviors/model_behavior_context.dart';
import '../cmd.dart';
import '../component.dart';
import '../msg.dart';

import 'package:artisanal/style.dart';

import 'key_binding.dart';
import 'paginator.dart';

// ListSource keys are non-null; a nullable item value still needs a stable
// key so a null entry can be tracked like any other item.
const Object _nullSelectKey = Object();

/// Message sent when an item is selected.
class SelectionMadeMsg<T> extends Msg {
  const SelectionMadeMsg(this.item, this.index);

  /// The selected item.
  final T item;

  /// The index of the selected item.
  final int index;

  @override
  String toString() => 'SelectionMadeMsg($item, index: $index)';
}

/// Message sent when selection is cancelled.
class SelectionCancelledMsg extends Msg {
  const SelectionCancelledMsg();

  @override
  String toString() => 'SelectionCancelledMsg()';
}

/// Key bindings for the select component.
class SelectKeyMap extends KeyMap {
  SelectKeyMap({
    KeyBinding? up,
    KeyBinding? down,
    KeyBinding? home,
    KeyBinding? end,
    KeyBinding? pageUp,
    KeyBinding? pageDown,
    KeyBinding? select,
    KeyBinding? cancel,
  }) : up =
           up ??
           KeyBinding(
             keys: ['up', 'k'],
             help: Help(key: '${Arrows.up}/k', desc: 'up'),
           ),
       down =
           down ??
           KeyBinding(
             keys: ['down', 'j'],
             help: Help(key: '${Arrows.down}/j', desc: 'down'),
           ),
       home =
           home ??
           KeyBinding(
             keys: ['home', 'g'],
             help: Help(key: 'home', desc: 'first'),
           ),
       end =
           end ??
           KeyBinding(
             keys: ['end', 'G'],
             help: Help(key: 'end', desc: 'last'),
           ),
       pageUp =
           pageUp ??
           KeyBinding(
             keys: ['pgup', 'ctrl+u'],
             help: Help(key: 'pgup', desc: 'page up'),
           ),
       pageDown =
           pageDown ??
           KeyBinding(
             keys: ['pgdown', 'ctrl+d'],
             help: Help(key: 'pgdn', desc: 'page down'),
           ),
       select =
           select ??
           KeyBinding(
             keys: ['enter'],
             help: Help(key: KeyboardChars.enter, desc: 'select'),
           ),
       cancel =
           cancel ??
           KeyBinding(
             keys: ['esc', 'q'],
             help: Help(key: 'esc', desc: 'cancel'),
           ) {
    shortHelp = [this.up, this.down, this.select, this.cancel];
    fullHelp = [
      [this.up, this.down, this.home, this.end],
      [this.pageUp, this.pageDown, this.select, this.cancel],
    ];
  }

  /// Move cursor up.
  final KeyBinding up;

  /// Move cursor down.
  final KeyBinding down;

  /// Jump to first item.
  final KeyBinding home;

  /// Jump to last item.
  final KeyBinding end;

  /// Page up.
  final KeyBinding pageUp;

  /// Page down.
  final KeyBinding pageDown;

  /// Confirm selection.
  final KeyBinding select;

  /// Cancel selection.
  final KeyBinding cancel;
}

/// Styles for the select component.
class SelectStyles {
  SelectStyles({
    Style? title,
    Style? item,
    Style? selectedItem,
    Style? cursor,
    Style? dimmed,
    String? cursorPrefix,
    String? itemPrefix,
  }) : title = title ?? Style().bold(),
       item = item ?? Style(),
       selectedItem = selectedItem ?? Style().foreground(AnsiColor(14)),
       cursor = cursor ?? Style().foreground(AnsiColor(14)),
       dimmed = dimmed ?? Style().foreground(AnsiColor(8)),
       cursorPrefix = cursorPrefix ?? '❯ ',
       itemPrefix = itemPrefix ?? '  ';

  /// Style for the title/prompt.
  final Style title;

  /// Style for unselected items.
  final Style item;

  /// Style for the currently highlighted item.
  final Style selectedItem;

  /// Style for the cursor indicator.
  final Style cursor;

  /// Style for dimmed elements.
  final Style dimmed;

  /// Prefix shown before the selected item.
  final String cursorPrefix;

  /// Prefix shown before non-selected items.
  final String itemPrefix;

  /// Creates default styles.
  factory SelectStyles.defaults() => SelectStyles();
}

/// A single-select component following the Model architecture.
///
/// Displays a list of items and allows the user to select one.
///
/// ## Example
///
/// ```dart
/// final select = SelectModel<String>(
///   title: 'Choose a color:',
///   items: ['Red', 'Green', 'Blue'],
/// );
///
/// // In your update function:
/// switch (msg) {
///   case SelectionMadeMsg<String>(:final item):
///     print('Selected: $item');
///     return (this, Cmd.quit());
///   case SelectionCancelledMsg():
///     return (this, Cmd.quit());
/// }
/// ```
class SelectModel<T> extends ViewComponent {
  /// Creates a new select model.
  SelectModel({
    required List<T> items,
    this.title = 'Select an option:',
    this.showTitle = true,
    this.showHelp = true,
    this.showPagination = true,
    this._height = 10,
    this._width = 0,
    int initialIndex = 0,
    this.display,
    SelectKeyMap? keyMap,
    SelectStyles? styles,
    this.controlled = false,
    this.onChanged,
  }) : _items = items,
       keyMap = keyMap ?? SelectKeyMap(),
       styles = styles ?? SelectStyles.defaults() {
    // The behavior owns highlight mechanics; this model keeps items, the
    // cursor projection, pagination, and the existing selection messages.
    _navigation = ListNavigationBehavior<T>(
      source: _createNavigationSource(items),
    );
    _navigationItems = List<T>.of(items);
    if (items.isNotEmpty) {
      _navigation.setHighlightIndex(initialIndex);
    }
    _paginator = PaginatorModel(
      type: PaginationType.dots,
      activeDot: PaginationDots.active,
      inactiveDot: PaginationDots.inactive,
    );
    _updatePagination();
  }

  /// The title/prompt displayed above the list.
  final String title;

  /// Whether to show the title.
  final bool showTitle;

  /// Whether to show help text.
  final bool showHelp;

  /// Whether to show pagination.
  final bool showPagination;

  /// Key bindings.
  final SelectKeyMap keyMap;

  /// Styles.
  final SelectStyles styles;

  /// Custom display function for items.
  final String Function(T)? display;

  /// Whether the host owns the committed cursor/selection.
  ///
  /// When `true`, user navigation computes a proposed index and reports it
  /// through [onChanged] without moving the cursor; the host commits by calling
  /// [setCursor]. When `false` (default), navigation moves the cursor
  /// immediately and reports it through [onChanged]. The constructor
  /// `initialIndex` is an uncontrolled seed and never locks later navigation.
  final bool controlled;

  /// Called with the proposed cursor index after user navigation.
  ///
  /// Return a [Cmd] to run with the update. Not called for programmatic
  /// [setCursor]. Activation still reports [SelectionMadeMsg] on Enter.
  Cmd? Function(int index)? onChanged;

  // Internal state
  List<T> _items;
  late PaginatorModel _paginator;
  late final ListNavigationBehavior<T> _navigation;
  List<T>? _navigationItems;
  final int _height;
  int _width;

  /// Row width budget in cells; 0 means unbounded.
  int get width => _width;

  /// Sets the row width budget; title/items/help ellipsize to fit.
  void setWidth(int w) {
    _width = w < 0 ? 0 : w;
  }

  String _fit(String plain, int prefixCells) {
    if (_width <= 0) return plain;
    final budget = _width - prefixCells;
    if (budget <= 0) return '';
    return Layout.truncate(plain, budget);
  }

  /// Gets the items.
  List<T> get items => List.unmodifiable(_items);

  /// Replaces the items while preserving the highlighted item when possible.
  ///
  /// Like [ListModel.setItems], the behavior tracks the highlight by stable
  /// item key, so reordering the same items does not move the cursor to a
  /// different entry.
  void setItems(List<T> items) {
    _items = items;
    _syncNavigationSource();
    _updatePagination();
  }

  /// Moves the cursor to [index] programmatically.
  ///
  /// This is the host sync point for controlled mode: it clamps into range,
  /// updates pagination, and does not invoke [onChanged].
  void setCursor(int index) {
    if (_items.isEmpty) return;
    _syncNavigationSource();
    _navigation.setHighlightIndex(index);
    _updatePagination();
  }

  /// Gets the current cursor position.
  int get cursor {
    if (_items.isEmpty) return 0;
    final highlight = _navigation.highlightIndex;
    if (highlight < 0) return 0;
    return highlight.clamp(0, _items.length - 1);
  }

  /// Gets the currently highlighted item.
  T? get selectedItem {
    if (_items.isEmpty) return null;
    final index = cursor;
    if (index >= _items.length) return null;
    return _items[index];
  }

  /// Gets the visible height for items.
  int get _visibleHeight {
    var h = _height;
    if (showTitle) h -= 1;
    if (showHelp) h -= 1;
    if (showPagination && _paginator.totalPages > 1) h -= 1;
    return h.clamp(1, _items.length);
  }

  /// Gets display text for an item.
  String _displayItem(T item) {
    return display?.call(item) ?? item.toString();
  }

  ListSource<T> _createNavigationSource(List<T> items) {
    return ListSourceAdapter<T>(
      items,
      // Item equality is the stable identity so highlight survives reorder;
      // duplicate equal items share a key, matching ListModel's projection.
      keyOf: (item, index) => item is Object ? item : _nullSelectKey,
      labelOf: (item, index) => _displayItem(item),
      keywordsOf: (item, index) => const <String>[],
      // SelectModel has no disabled-item concept, so every item is enabled.
      isEnabledOf: (item, index) => true,
    );
  }

  bool _sameItems(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  void _syncNavigationSource() {
    final current = List<T>.of(_items);
    final previous = _navigationItems;
    if (previous != null && _sameItems(previous, current)) return;
    _navigationItems = current;
    _navigation.updateSource(_createNavigationSource(current));
  }

  ModelBehaviorContext _createBehaviorContext() {
    return ModelBehaviorContext(
      ownerId: 'SelectModel',
      layout: BehaviorLayout(
        width: _width < 0 ? 0 : _width,
        height: _height < 0 ? 0 : _height,
        // Page keys move by the visible row count, matching the previous
        // implementation; empty lists have no highlight so 1 is unused.
        pageSize: _items.isEmpty ? 1 : _visibleHeight,
      ),
    );
  }

  void _runNavigation(
    DispatchResult Function(BehaviorContext) action, {
    List<Cmd>? cmds,
  }) {
    _syncNavigationSource();
    final previousIndex = _navigation.highlightIndex;
    final previousKey = _navigation.highlightKey;
    final context = _createBehaviorContext();
    final result = action(context);
    if (result is Handled) {
      if (cmds != null && context.repaintRequested) {
        cmds.add(Cmd.repaint());
      }
      for (final effect in <BehaviorEffect>[
        ...context.effects,
        ...result.effects,
      ]) {
        switch (effect) {
          case Emit(:final message):
            if (cmds == null) continue;
            if (message is ListActivatedMsg<T>) {
              // The behavior only proposes activation; the host keeps its
              // existing SelectionMadeMsg contract.
              cmds.add(
                Cmd.message(SelectionMadeMsg<T>(message.item, message.index)),
              );
            } else {
              cmds.add(Cmd.message(message));
            }
          case Run(:final command):
            cmds?.add(command);
        }
      }
    }
    _commitCursorChange(previousIndex, previousKey, cmds);
    _updatePagination();
  }

  void _commitCursorChange(
    int previousIndex,
    Object? previousKey,
    List<Cmd>? cmds,
  ) {
    final proposedIndex = _navigation.highlightIndex;
    if (proposedIndex == previousIndex &&
        _navigation.highlightKey == previousKey) {
      return;
    }
    if (controlled) {
      if (previousKey != null) {
        _navigation.setHighlightKey(previousKey);
      } else if (previousIndex >= 0) {
        _navigation.setHighlightIndex(previousIndex);
      }
    }
    final cmd = onChanged?.call(proposedIndex);
    if (cmd != null) cmds?.add(cmd);
  }

  void _updatePagination() {
    if (_items.isEmpty) return;
    final pageSize = _visibleHeight;
    final page = cursor ~/ pageSize;
    final totalPages = (_items.length / pageSize).ceil();
    _paginator = PaginatorModel(
      page: page,
      perPage: pageSize,
      totalPages: totalPages,
      type: PaginationType.dots,
      activeDot: PaginationDots.active,
      inactiveDot: PaginationDots.inactive,
    );
  }

  @override
  Cmd? init() => null;

  @override
  (SelectModel<T>, Cmd?) update(Msg msg) {
    if (msg is KeyMsg) {
      final key = msg.key;

      // Check for Ctrl+C
      if (key.ctrl && key.runes.isNotEmpty && key.runes.first == 0x63) {
        return (this, Cmd.message(const SelectionCancelledMsg()));
      }

      if (keyMatches(key, [keyMap.cancel])) {
        return (this, Cmd.message(const SelectionCancelledMsg()));
      }

      final cmds = <Cmd>[];
      if (keyMatches(key, [keyMap.select])) {
        _runNavigation((context) => _navigation.activate(context), cmds: cmds);
      } else if (keyMatches(key, [keyMap.up])) {
        _runNavigation((context) => _navigation.moveUp(context));
      } else if (keyMatches(key, [keyMap.down])) {
        _runNavigation((context) => _navigation.moveDown(context));
      } else if (keyMatches(key, [keyMap.home])) {
        _runNavigation((context) => _navigation.moveHome(context));
      } else if (keyMatches(key, [keyMap.end])) {
        _runNavigation((context) => _navigation.moveEnd(context));
      } else if (keyMatches(key, [keyMap.pageUp])) {
        _runNavigation((context) => _navigation.movePageUp(context));
      } else if (keyMatches(key, [keyMap.pageDown])) {
        _runNavigation((context) => _navigation.movePageDown(context));
      }
      if (cmds.isNotEmpty) {
        return (this, cmds.length == 1 ? cmds.first : Cmd.batch(cmds));
      }
    }

    return (this, null);
  }

  @override
  String view() {
    if (_items.isEmpty) {
      final buffer = StringBuffer();
      if (showTitle) {
        buffer.writeln(styles.title.render(_fit(title, 0)));
      }
      buffer.writeln(styles.dimmed.render('  No items'));
      return buffer.toString();
    }

    final buffer = StringBuffer();

    // Title
    if (showTitle) {
      buffer.writeln(styles.title.render(_fit(title, 0)));
    }

    // Calculate visible range
    final pageSize = _visibleHeight;
    final current = cursor;
    final startIndex = (current ~/ pageSize) * pageSize;
    final endIndex = (startIndex + pageSize).clamp(0, _items.length);

    // Render items
    for (var i = startIndex; i < endIndex; i++) {
      final item = _items[i];
      final isSelected = i == current;
      final displayText = _displayItem(item);

      if (isSelected) {
        buffer.writeln(
          '${styles.cursor.render(styles.cursorPrefix)}${styles.selectedItem.render(_fit(displayText, Layout.visibleLength(styles.cursorPrefix)))}',
        );
      } else {
        buffer.writeln(
          '${styles.itemPrefix}${styles.item.render(_fit(displayText, Layout.visibleLength(styles.itemPrefix)))}',
        );
      }
    }

    // Pagination
    if (showPagination && _paginator.totalPages > 1) {
      buffer.writeln(styles.dimmed.render(_fit(_paginator.view(), 0)));
    }

    // Help
    if (showHelp) {
      final helpItems = keyMap.shortHelp;
      final helpText = helpItems
          .where((b) => b.help.hasContent)
          .map((b) => '${b.help.key} ${b.help.desc}')
          .join('  ');
      buffer.writeln(styles.dimmed.render(_fit(helpText, 0)));
    }

    return buffer.toString();
  }
}

/// Message sent when multiple items are selected.
class MultiSelectionMadeMsg<T> extends Msg {
  const MultiSelectionMadeMsg(this.items, this.indices);

  /// The selected items.
  final List<T> items;

  /// The indices of the selected items.
  final List<int> indices;

  @override
  String toString() => 'MultiSelectionMadeMsg($items, indices: $indices)';
}

/// Key bindings for the multi-select component.
class MultiSelectKeyMap extends KeyMap {
  MultiSelectKeyMap({
    KeyBinding? up,
    KeyBinding? down,
    KeyBinding? home,
    KeyBinding? end,
    KeyBinding? pageUp,
    KeyBinding? pageDown,
    KeyBinding? toggle,
    KeyBinding? toggleAll,
    KeyBinding? confirm,
    KeyBinding? cancel,
  }) : up =
           up ??
           KeyBinding(
             keys: ['up', 'k'],
             help: Help(key: '${Arrows.up}/k', desc: 'up'),
           ),
       down =
           down ??
           KeyBinding(
             keys: ['down', 'j'],
             help: Help(key: '${Arrows.down}/j', desc: 'down'),
           ),
       home =
           home ??
           KeyBinding(
             keys: ['home', 'g'],
             help: Help(key: 'home', desc: 'first'),
           ),
       end =
           end ??
           KeyBinding(
             keys: ['end', 'G'],
             help: Help(key: 'end', desc: 'last'),
           ),
       pageUp =
           pageUp ??
           KeyBinding(
             keys: ['pgup', 'ctrl+u'],
             help: Help(key: 'pgup', desc: 'page up'),
           ),
       pageDown =
           pageDown ??
           KeyBinding(
             keys: ['pgdown', 'ctrl+d'],
             help: Help(key: 'pgdn', desc: 'page down'),
           ),
       toggle =
           toggle ??
           KeyBinding(
             keys: [' ', 'x'],
             help: Help(key: 'space', desc: 'toggle'),
           ),
       toggleAll =
           toggleAll ??
           KeyBinding(
             keys: ['a'],
             help: Help(key: 'a', desc: 'toggle all'),
           ),
       confirm =
           confirm ??
           KeyBinding(
             keys: ['enter'],
             help: Help(key: KeyboardChars.enter, desc: 'confirm'),
           ),
       cancel =
           cancel ??
           KeyBinding(
             keys: ['esc', 'q'],
             help: Help(key: 'esc', desc: 'cancel'),
           ) {
    shortHelp = [this.up, this.down, this.toggle, this.confirm, this.cancel];
    fullHelp = [
      [this.up, this.down, this.home, this.end],
      [this.toggle, this.toggleAll, this.confirm, this.cancel],
    ];
  }

  /// Move cursor up.
  final KeyBinding up;

  /// Move cursor down.
  final KeyBinding down;

  /// Jump to first item.
  final KeyBinding home;

  /// Jump to last item.
  final KeyBinding end;

  /// Page up.
  final KeyBinding pageUp;

  /// Page down.
  final KeyBinding pageDown;

  /// Toggle current item selection.
  final KeyBinding toggle;

  /// Toggle all items.
  final KeyBinding toggleAll;

  /// Confirm selection.
  final KeyBinding confirm;

  /// Cancel selection.
  final KeyBinding cancel;
}

/// Styles for the multi-select component.
class MultiSelectStyles {
  MultiSelectStyles({
    Style? title,
    Style? item,
    Style? highlightedItem,
    Style? selectedIcon,
    Style? unselectedIcon,
    Style? dimmed,
    String? cursorPrefix,
    String? selectedIconChar,
    String? unselectedIconChar,
  }) : title = title ?? Style().bold(),
       item = item ?? Style(),
       highlightedItem = highlightedItem ?? Style().foreground(AnsiColor(14)),
       selectedIcon = selectedIcon ?? Style().foreground(AnsiColor(10)),
       unselectedIcon = unselectedIcon ?? Style().foreground(AnsiColor(8)),
       dimmed = dimmed ?? Style().foreground(AnsiColor(8)),
       cursorPrefix = cursorPrefix ?? '❯',
       selectedIconChar = selectedIconChar ?? PaginationDots.active,
       unselectedIconChar = unselectedIconChar ?? PaginationDots.inactive;

  /// Style for the title/prompt.
  final Style title;

  /// Style for unselected items.
  final Style item;

  /// Style for the currently highlighted item.
  final Style highlightedItem;

  /// Style for selected item icon.
  final Style selectedIcon;

  /// Style for unselected item icon.
  final Style unselectedIcon;

  /// Style for dimmed elements.
  final Style dimmed;

  /// Prefix shown before the highlighted item.
  final String cursorPrefix;

  /// Character for selected items.
  final String selectedIconChar;

  /// Character for unselected items.
  final String unselectedIconChar;

  /// Creates default styles.
  factory MultiSelectStyles.defaults() => MultiSelectStyles();
}

/// A multi-select component following the Model architecture.
///
/// Displays a list of items and allows the user to select multiple.
///
/// ## Example
///
/// ```dart
/// final multiSelect = MultiSelectModel<String>(
///   title: 'Choose colors:',
///   items: ['Red', 'Green', 'Blue'],
/// );
///
/// // In your update function:
/// switch (msg) {
///   case MultiSelectionMadeMsg<String>(:final items):
///     print('Selected: $items');
///     return (this, Cmd.quit());
/// }
/// ```
class MultiSelectModel<T> extends ViewComponent {
  /// Creates a new multi-select model.
  MultiSelectModel({
    required List<T> items,
    this.title = 'Select options:',
    this.hint = '(Space to toggle, Enter to confirm)',
    this.showTitle = true,
    this.showHint = true,
    this.showHelp = true,
    this.showPagination = true,
    this._height = 10,
    this._width = 0,
    int initialIndex = 0,
    Set<int>? initialSelected,
    this.display,
    MultiSelectKeyMap? keyMap,
    MultiSelectStyles? styles,
    this.controlled = false,
    this.onChanged,
  }) : _items = items,
       _selected = initialSelected ?? {},
       keyMap = keyMap ?? MultiSelectKeyMap(),
       styles = styles ?? MultiSelectStyles.defaults() {
    // Highlight mechanics stay in the behavior; the model owns the checked
    // index set and its confirm/cancel messages.
    _navigation = ListNavigationBehavior<T>(
      source: _createNavigationSource(items),
    );
    _navigationItems = List<T>.of(items);
    if (items.isNotEmpty) {
      _navigation.setHighlightIndex(initialIndex);
    }
    _paginator = PaginatorModel(
      type: PaginationType.dots,
      activeDot: PaginationDots.active,
      inactiveDot: PaginationDots.inactive,
    );
    _updatePagination();
  }

  /// The title/prompt displayed above the list.
  final String title;

  /// Hint text displayed below title.
  final String hint;

  /// Whether to show the title.
  final bool showTitle;

  /// Whether to show the hint.
  final bool showHint;

  /// Whether to show help text.
  final bool showHelp;

  /// Whether to show pagination.
  final bool showPagination;

  /// Key bindings.
  final MultiSelectKeyMap keyMap;

  /// Styles.
  final MultiSelectStyles styles;

  /// Custom display function for items.
  final String Function(T)? display;

  /// Whether the host owns the committed selected index set.
  ///
  /// When `true`, Space/toggle-all compute a proposed set and report it through
  /// [onChanged] without mutating [selectedIndices]; the host commits by calling
  /// [setSelectedIndices]. When `false` (default), toggles update the internal
  /// selection immediately and report the new set through [onChanged].
  /// `initialSelected` is an uncontrolled seed and never locks later toggles.
  final bool controlled;

  /// Called with the proposed selected indices after Space or toggle-all.
  ///
  /// Indices are provided as an unmodifiable set in source order. Return a
  /// [Cmd] to run with the update. Not called for programmatic
  /// [setSelectedIndices]. Confirmation still reports [MultiSelectionMadeMsg].
  Cmd? Function(Set<int> indices)? onChanged;

  // Internal state
  final List<T> _items;
  late PaginatorModel _paginator;
  late final ListNavigationBehavior<T> _navigation;
  List<T>? _navigationItems;
  final int _height;
  int _width;
  final Set<int> _selected;

  /// Row width budget in cells; 0 means unbounded.
  int get width => _width;

  /// Sets the row width budget; title/items/help ellipsize to fit.
  void setWidth(int w) {
    _width = w < 0 ? 0 : w;
  }

  String _fit(String plain, int prefixCells) {
    if (_width <= 0) return plain;
    final budget = _width - prefixCells;
    if (budget <= 0) return '';
    return Layout.truncate(plain, budget);
  }

  /// Gets the items.
  List<T> get items => List.unmodifiable(_items);

  /// Gets the current cursor position.
  int get cursor {
    if (_items.isEmpty) return 0;
    final highlight = _navigation.highlightIndex;
    if (highlight < 0) return 0;
    return highlight.clamp(0, _items.length - 1);
  }

  /// Gets the selected indices.
  Set<int> get selectedIndices => Set.unmodifiable(_selected);

  /// Replaces the committed selection with [indices] programmatically.
  ///
  /// Out-of-range indices are ignored and duplicates collapse. This is the host
  /// sync point for controlled mode: it does not invoke [onChanged]. Returns
  /// whether the selection changed.
  bool setSelectedIndices(Iterable<int> indices) {
    final normalized = <int>{
      for (final index in indices)
        if (index >= 0 && index < _items.length) index,
    };
    final changed =
        normalized.length != _selected.length ||
        !_selected.containsAll(normalized);
    _selected
      ..clear()
      ..addAll(normalized);
    return changed;
  }

  /// Moves the cursor to [index] programmatically.
  ///
  /// Clamps into range and does not invoke [onChanged].
  void setCursor(int index) {
    if (_items.isEmpty) return;
    _syncNavigationSource();
    _navigation.setHighlightIndex(index);
    _updatePagination();
  }

  /// Gets the selected items.
  List<T> get selectedItems {
    final indices = _selected.toList()..sort();
    return indices.map((i) => _items[i]).toList();
  }

  /// Gets the visible height for items.
  int get _visibleHeight {
    var h = _height;
    if (showTitle) h -= 1;
    if (showHint) h -= 1;
    if (showHelp) h -= 1;
    if (showPagination && _paginator.totalPages > 1) h -= 1;
    return h.clamp(1, _items.length);
  }

  /// Gets display text for an item.
  String _displayItem(T item) {
    return display?.call(item) ?? item.toString();
  }

  ListSource<T> _createNavigationSource(List<T> items) {
    return ListSourceAdapter<T>(
      items,
      // Item equality is the stable identity so the cursor follows the
      // highlighted item if the source list is replaced with the same items.
      keyOf: (item, index) => item is Object ? item : _nullSelectKey,
      labelOf: (item, index) => _displayItem(item),
      keywordsOf: (item, index) => const <String>[],
      // MultiSelectModel has no disabled-item concept.
      isEnabledOf: (item, index) => true,
    );
  }

  bool _sameItems(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  void _syncNavigationSource() {
    final current = List<T>.of(_items);
    final previous = _navigationItems;
    if (previous != null && _sameItems(previous, current)) return;
    _navigationItems = current;
    _navigation.updateSource(_createNavigationSource(current));
  }

  ModelBehaviorContext _createBehaviorContext() {
    return ModelBehaviorContext(
      ownerId: 'MultiSelectModel',
      layout: BehaviorLayout(
        width: _width < 0 ? 0 : _width,
        height: _height < 0 ? 0 : _height,
        // Page keys move by the visible row count, matching the old helper;
        // an empty list has no highlight, so 1 is a safe placeholder.
        pageSize: _items.isEmpty ? 1 : _visibleHeight,
      ),
    );
  }

  void _runNavigation(DispatchResult Function(BehaviorContext) action) {
    _syncNavigationSource();
    action(_createBehaviorContext());
    _updatePagination();
  }

  /// Toggle selection of current item.
  Cmd? _toggleSelection() {
    if (_items.isEmpty) return null;
    final index = cursor;
    final next = Set<int>.of(_selected);
    if (next.contains(index)) {
      next.remove(index);
    } else {
      next.add(index);
    }
    return _proposeSelection(next);
  }

  /// Toggle all items.
  Cmd? _toggleAll() {
    final next = _selected.length == _items.length
        ? <int>{}
        : <int>{for (var i = 0; i < _items.length; i++) i};
    return _proposeSelection(next);
  }

  Cmd? _proposeSelection(Set<int> proposed) {
    final unchanged =
        proposed.length == _selected.length && _selected.containsAll(proposed);
    if (unchanged) return null;
    if (!controlled) {
      _selected
        ..clear()
        ..addAll(proposed);
    }
    final sorted = proposed.toList()..sort();
    return onChanged?.call(Set<int>.unmodifiable(sorted));
  }

  void _updatePagination() {
    if (_items.isEmpty) return;
    final pageSize = _visibleHeight;
    final page = cursor ~/ pageSize;
    final totalPages = (_items.length / pageSize).ceil();
    _paginator = PaginatorModel(
      page: page,
      perPage: pageSize,
      totalPages: totalPages,
      type: PaginationType.dots,
      activeDot: PaginationDots.active,
      inactiveDot: PaginationDots.inactive,
    );
  }

  @override
  Cmd? init() => null;

  @override
  (MultiSelectModel<T>, Cmd?) update(Msg msg) {
    if (msg is KeyMsg) {
      final key = msg.key;

      // Check for Ctrl+C
      if (key.ctrl && key.runes.isNotEmpty && key.runes.first == 0x63) {
        return (this, Cmd.message(const SelectionCancelledMsg()));
      }

      if (keyMatches(key, [keyMap.cancel])) {
        return (this, Cmd.message(const SelectionCancelledMsg()));
      }

      if (keyMatches(key, [keyMap.confirm])) {
        final selectedItems = _selected.toList()..sort();
        final result = selectedItems.map((i) => _items[i]).toList();
        return (
          this,
          Cmd.message(MultiSelectionMadeMsg<T>(result, selectedItems)),
        );
      }

      Cmd? selectionCmd;
      if (keyMatches(key, [keyMap.toggle])) {
        selectionCmd = _toggleSelection();
      } else if (keyMatches(key, [keyMap.toggleAll])) {
        selectionCmd = _toggleAll();
      } else if (keyMatches(key, [keyMap.up])) {
        _runNavigation((context) => _navigation.moveUp(context));
      } else if (keyMatches(key, [keyMap.down])) {
        _runNavigation((context) => _navigation.moveDown(context));
      } else if (keyMatches(key, [keyMap.home])) {
        _runNavigation((context) => _navigation.moveHome(context));
      } else if (keyMatches(key, [keyMap.end])) {
        _runNavigation((context) => _navigation.moveEnd(context));
      } else if (keyMatches(key, [keyMap.pageUp])) {
        _runNavigation((context) => _navigation.movePageUp(context));
      } else if (keyMatches(key, [keyMap.pageDown])) {
        _runNavigation((context) => _navigation.movePageDown(context));
      }
      if (selectionCmd != null) return (this, selectionCmd);
    }

    return (this, null);
  }

  @override
  String view() {
    if (_items.isEmpty) {
      final buffer = StringBuffer();
      if (showTitle) {
        buffer.writeln(styles.title.render(_fit(title, 0)));
      }
      buffer.writeln(styles.dimmed.render('  No items'));
      return buffer.toString();
    }

    final buffer = StringBuffer();

    // Title
    if (showTitle) {
      buffer.writeln(styles.title.render(_fit(title, 0)));
    }

    // Hint
    if (showHint && hint.isNotEmpty) {
      buffer.writeln(styles.dimmed.render('  ${_fit(hint, 2)}'));
    }

    // Calculate visible range
    final pageSize = _visibleHeight;
    final current = cursor;
    final startIndex = (current ~/ pageSize) * pageSize;
    final endIndex = (startIndex + pageSize).clamp(0, _items.length);

    // Render items
    for (var i = startIndex; i < endIndex; i++) {
      final item = _items[i];
      final isHighlighted = i == current;
      final isSelected = _selected.contains(i);
      final displayText = _displayItem(item);

      final icon = isSelected
          ? styles.selectedIcon.render(styles.selectedIconChar)
          : styles.unselectedIcon.render(styles.unselectedIconChar);

      final prefix = isHighlighted ? styles.cursorPrefix : ' ';
      final itemStyle = isHighlighted ? styles.highlightedItem : styles.item;

      final prefixCells = Layout.visibleLength(
        '  $prefix ${isSelected ? styles.selectedIconChar : styles.unselectedIconChar} ',
      );
      buffer.writeln(
        '  $prefix $icon ${itemStyle.render(_fit(displayText, prefixCells))}',
      );
    }

    // Pagination
    if (showPagination && _paginator.totalPages > 1) {
      buffer.writeln(styles.dimmed.render(_fit(_paginator.view(), 0)));
    }

    // Help
    if (showHelp) {
      final helpItems = keyMap.shortHelp;
      final helpText = helpItems
          .where((b) => b.help.hasContent)
          .map((b) => '${b.help.key} ${b.help.desc}')
          .join('  ');
      buffer.writeln(styles.dimmed.render(_fit(helpText, 0)));
    }

    return buffer.toString();
  }
}
