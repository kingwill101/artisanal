/// List component for TUI applications.
///
/// This provides an interactive list with selection, filtering,
/// pagination, and keyboard navigation.
///
/// Based on the Bubble Tea list component.
library;

import 'dart:math' as math;

import 'package:artisanal/style.dart';

import '../tui.dart';
import 'paginator.dart';
import 'textinput.dart';
import 'help.dart';

/// Item interface for list items.
abstract class ListItem {
  /// Value used for filtering.
  String filterValue();
}

/// Simple string item implementation.
class StringItem implements ListItem {
  /// Creates a string item.
  StringItem(this.value);

  /// The string value.
  final String value;

  @override
  String filterValue() => value;

  @override
  String toString() => value;
}

/// Item delegate for rendering list items.
abstract class ItemDelegate {
  /// Render the item at the given index.
  String render(ListModel model, int index, ListItem item);

  /// Height of each list item in lines.
  int get height;

  /// Spacing between items in lines.
  int get spacing;

  /// Handle update messages for items.
  Cmd? update(Msg msg, ListModel model);
}

/// Default item delegate with simple rendering.
class DefaultItemDelegate implements ItemDelegate {
  /// Creates a default item delegate.
  DefaultItemDelegate({
    Style? normalStyle,
    Style? selectedStyle,
    Style? matchedStyle,
  }) : normalStyle = normalStyle ?? Style(),
       selectedStyle =
           selectedStyle ?? Style().bold().foreground(AnsiColor(212)),
       matchedStyle = matchedStyle ?? Style().underline();

  /// Style for normal items.
  final Style normalStyle;

  /// Style for selected item.
  final Style selectedStyle;

  /// Style for matched characters in filtered items.
  final Style matchedStyle;

  @override
  int get height => 1;

  @override
  int get spacing => 0;

  @override
  String render(ListModel model, int index, ListItem item) {
    final selected = model.index == index;
    final value = item.filterValue();
    final matches = model.matchesForItem(index);

    // Truncate to the available row width (minus the '> '/'  '
    // prefix) instead of painting past the list width.
    final avail = model.width - 2;
    final plain = avail < 1
        ? ''
        : Layout.stripAnsi(Layout.truncate(value, avail));
    // Match indices refer to source characters; a generated
    // ellipsis suffix is not a source character and must never
    // be highlighted.
    final wasTruncated = avail >= 1 && Layout.visibleLength(value) > avail;
    final sourceLength =
        wasTruncated && plain.endsWith(EllipsisChars.horizontal)
        ? plain.length - 1
        : plain.length;

    String styledValue;
    if (matches != null && matches.isNotEmpty) {
      // Highlight matched characters
      final buffer = StringBuffer();
      for (var i = 0; i < plain.length; i++) {
        if (i < sourceLength && matches.contains(i)) {
          buffer.write(matchedStyle.render(plain[i]));
        } else {
          buffer.write(plain[i]);
        }
      }
      styledValue = buffer.toString();
    } else {
      styledValue = plain;
    }

    if (selected) {
      return selectedStyle.render('> $styledValue');
    }
    return normalStyle.render('  $styledValue');
  }

  @override
  Cmd? update(Msg msg, ListModel model) => null;
}

/// Filter state for the list.
enum FilterState {
  /// No filter applied.
  unfiltered,

  /// User is actively typing a filter.
  filtering,

  /// A filter has been applied.
  filterApplied,
}

/// Filtered item with match information.
class FilteredItem {
  /// Creates a filtered item.
  FilteredItem({
    required this.index,
    required this.item,
    this.matches = const [],
  });

  /// Index in the original unfiltered list.
  final int index;

  /// The matched item.
  final ListItem item;

  /// Rune indices of matched characters.
  final List<int> matches;
}

/// Rank from filtering.
class Rank {
  /// Creates a rank.
  Rank({required this.index, this.matchedIndexes = const []});

  /// Index in the original list.
  final int index;

  /// Indices of matched characters.
  final List<int> matchedIndexes;
}

/// Filter function type.
typedef FilterFunc = List<Rank> Function(String term, List<String> targets);

/// Default fuzzy filter implementation.
List<Rank> defaultFilter(String term, List<String> targets) {
  if (term.isEmpty) {
    return List.generate(targets.length, (i) => Rank(index: i));
  }

  final results = <Rank>[];
  final termLower = term.toLowerCase();

  for (var i = 0; i < targets.length; i++) {
    final target = targets[i].toLowerCase();
    final matches = <int>[];
    var termIdx = 0;

    for (var j = 0; j < target.length && termIdx < termLower.length; j++) {
      if (target[j] == termLower[termIdx]) {
        matches.add(j);
        termIdx++;
      }
    }

    if (termIdx == termLower.length) {
      results.add(Rank(index: i, matchedIndexes: matches));
    }
  }

  // Sort by number of matches and position
  results.sort((a, b) {
    final aScore = _scoreRank(a, targets[a.index]);
    final bScore = _scoreRank(b, targets[b.index]);
    return aScore.compareTo(bScore);
  });

  return results;
}

int _scoreRank(Rank rank, String target) {
  if (rank.matchedIndexes.isEmpty) return target.length;
  // Lower score is better - prefer matches at the start
  var score = 0;
  for (final idx in rank.matchedIndexes) {
    score += idx;
  }
  return score;
}

/// Key map for list navigation.
class ListKeyMap extends KeyMap {
  /// Creates a list key map with default bindings.
  ListKeyMap({
    KeyBinding? cursorUp,
    KeyBinding? cursorDown,
    KeyBinding? nextPage,
    KeyBinding? prevPage,
    KeyBinding? goToStart,
    KeyBinding? goToEnd,
    KeyBinding? filter,
    KeyBinding? clearFilter,
    KeyBinding? acceptWhileFiltering,
    KeyBinding? cancelWhileFiltering,
    KeyBinding? quit,
    KeyBinding? forceQuit,
    KeyBinding? showFullHelp,
    KeyBinding? closeFullHelp,
  }) : cursorUp =
           cursorUp ??
           KeyBinding(
             keys: ['up', 'k'],
             help: Help(key: '${Arrows.up}/k', desc: 'up'),
           ),
       cursorDown =
           cursorDown ??
           KeyBinding(
             keys: ['down', 'j'],
             help: Help(key: '${Arrows.down}/j', desc: 'down'),
           ),
       nextPage =
           nextPage ??
           KeyBinding(
             keys: ['right', 'l', 'pgdown'],
             help: Help(key: '${Arrows.right}/l', desc: 'next page'),
           ),
       prevPage =
           prevPage ??
           KeyBinding(
             keys: ['left', 'h', 'pgup'],
             help: Help(key: '${Arrows.left}/h', desc: 'prev page'),
           ),
       goToStart =
           goToStart ??
           KeyBinding(
             keys: ['home', 'g'],
             help: Help(key: 'g', desc: 'go to start'),
           ),
       goToEnd =
           goToEnd ??
           KeyBinding(
             keys: ['end', 'G'],
             help: Help(key: 'G', desc: 'go to end'),
           ),
       filter =
           filter ??
           KeyBinding(
             keys: ['/'],
             help: Help(key: '/', desc: 'filter'),
           ),
       clearFilter =
           clearFilter ??
           KeyBinding(
             keys: ['esc'],
             help: Help(key: 'esc', desc: 'clear filter'),
           ),
       acceptWhileFiltering =
           acceptWhileFiltering ??
           KeyBinding(
             keys: ['enter'],
             help: Help(key: 'enter', desc: 'apply filter'),
           ),
       cancelWhileFiltering =
           cancelWhileFiltering ??
           KeyBinding(
             keys: ['esc'],
             help: Help(key: 'esc', desc: 'cancel'),
           ),
       quit =
           quit ??
           KeyBinding(
             keys: ['q'],
             help: Help(key: 'q', desc: 'quit'),
           ),
       forceQuit = forceQuit ?? KeyBinding(keys: ['ctrl+c']),
       showFullHelp =
           showFullHelp ??
           KeyBinding(
             keys: ['?'],
             help: Help(key: '?', desc: 'more'),
           ),
       closeFullHelp =
           closeFullHelp ??
           KeyBinding(
             keys: ['?'],
             help: Help(key: '?', desc: 'less'),
           ) {
    shortHelp = [this.cursorUp, this.cursorDown, this.filter, this.quit];
    fullHelp = [
      [this.cursorUp, this.cursorDown],
      [this.nextPage, this.prevPage],
      [this.goToStart, this.goToEnd],
      [this.filter, this.clearFilter],
      [this.quit, this.forceQuit],
    ];
  }

  /// Move cursor up.
  final KeyBinding cursorUp;

  /// Move cursor down.
  final KeyBinding cursorDown;

  /// Go to next page.
  final KeyBinding nextPage;

  /// Go to previous page.
  final KeyBinding prevPage;

  /// Go to start.
  final KeyBinding goToStart;

  /// Go to end.
  final KeyBinding goToEnd;

  /// Start filtering.
  final KeyBinding filter;

  /// Clear current filter.
  final KeyBinding clearFilter;

  /// Accept filter while filtering.
  final KeyBinding acceptWhileFiltering;

  /// Cancel filtering.
  final KeyBinding cancelWhileFiltering;

  /// Quit the list.
  final KeyBinding quit;

  /// Force quit the list.
  final KeyBinding forceQuit;

  /// Show full help.
  final KeyBinding showFullHelp;

  /// Close full help.
  final KeyBinding closeFullHelp;
}

/// Styles for list rendering.
class ListStyles {
  /// Creates list styles.
  ListStyles({
    Style? title,
    Style? titleBar,
    Style? filterPrompt,
    Style? filterCursor,
    Style? statusBar,
    Style? statusEmpty,
    Style? statusBarActiveFilter,
    Style? statusBarFilterCount,
    Style? noItems,
    Style? paginationStyle,
    Style? helpStyle,
    this.activePaginationDot,
    this.inactivePaginationDot,
    Style? arabicPagination,
    Style? spinner,
    Style? dividerDot,
  }) : title = title ?? Style(),
       titleBar = titleBar ?? Style(),
       filterPrompt = filterPrompt ?? Style(),
       filterCursor = filterCursor ?? Style(),
       statusBar = statusBar ?? Style(),
       statusEmpty = statusEmpty ?? Style(),
       statusBarActiveFilter = statusBarActiveFilter ?? Style(),
       statusBarFilterCount = statusBarFilterCount ?? Style(),
       noItems = noItems ?? Style(),
       paginationStyle = paginationStyle ?? Style(),
       helpStyle = helpStyle ?? Style(),
       arabicPagination = arabicPagination ?? Style(),
       spinner = spinner ?? Style(),
       dividerDot = dividerDot ?? Style();

  /// Title style.
  final Style title;

  /// Title bar style.
  final Style titleBar;

  /// Filter prompt style.
  final Style filterPrompt;

  /// Filter cursor style.
  final Style filterCursor;

  /// Status bar style.
  final Style statusBar;

  /// Empty status style.
  final Style statusEmpty;

  /// Active filter status style.
  final Style statusBarActiveFilter;

  /// Filter count status style.
  final Style statusBarFilterCount;

  /// No items message style.
  final Style noItems;

  /// Pagination style.
  final Style paginationStyle;

  /// Help style.
  final Style helpStyle;

  /// Active pagination dot.
  final String? activePaginationDot;

  /// Inactive pagination dot.
  final String? inactivePaginationDot;

  /// Arabic pagination style.
  final Style arabicPagination;

  /// Spinner style.
  final Style spinner;

  /// Divider dot style.
  final Style dividerDot;

  /// Creates default styles.
  factory ListStyles.defaults() => ListStyles(
    title: Style().bold(),
    titleBar: Style().background(AnsiColor(62)), // Purple background
    filterPrompt: Style().foreground(AnsiColor(241)), // Gray
    filterCursor: Style().foreground(AnsiColor(62)), // Purple
    statusBar: Style().foreground(AnsiColor(241)), // Gray
    statusEmpty: Style().foreground(AnsiColor(240)), // Dark gray
    statusBarActiveFilter: Style().foreground(AnsiColor(62)), // Purple
    statusBarFilterCount: Style().foreground(AnsiColor(240)), // Dark gray
    noItems: Style().foreground(AnsiColor(240)), // Dark gray
    paginationStyle: Style().foreground(AnsiColor(241)),
    helpStyle: Style().foreground(AnsiColor(241)),
    activePaginationDot: Style()
        .foreground(AnsiColor(62))
        .render(PaginationDots.active),
    inactivePaginationDot: Style()
        .foreground(AnsiColor(241))
        .render(PaginationDots.inactive),
    dividerDot: Style().foreground(AnsiColor(240)).padding(0, 1),
  );
}

/// Filter matches message.
class FilterMatchesMsg extends Msg {
  /// Creates a filter matches message.
  FilterMatchesMsg(this.matches);

  /// The filtered items.
  final List<FilteredItem> matches;
}

/// Status message timeout message.
class StatusMessageTimeoutMsg extends Msg {}

/// List model for interactive lists.
///
/// Features:
/// - Item selection with keyboard navigation
/// - Optional fuzzy filtering
/// - Pagination
/// - Loading spinner
/// - Status messages
/// - Help view
///
/// Example:
/// ```dart
/// final list = ListModel(
///   items: ['Apple', 'Banana', 'Cherry'].map(StringItem.new).toList(),
///   title: 'Fruits',
/// );
/// ```
class ListModel extends ViewComponent implements FrameTickModel {
  /// Creates a new list model.
  ListModel({
    List<ListItem>? items,
    ItemDelegate? delegate,
    this._width = 80,
    this._height = 20,
    this.title = 'List',
    this.showTitle = true,
    this.showFilter = true,
    this.showStatusBar = true,
    this.showPagination = true,
    this.showHelp = true,
    this.filteringEnabled = true,
    this.infiniteScrolling = false,
    this.itemNameSingular = 'item',
    this.itemNamePlural = 'items',
    ListKeyMap? keyMap,
    ListStyles? styles,
    FilterFunc? filter,
    Duration? statusMessageLifetime,
    this.onActivate,
    int initialIndex = 0,
    this.controlled = false,
    this.onChanged,
  }) : _items = items ?? [],
       _delegate = delegate ?? DefaultItemDelegate(),
       keyMap = keyMap ?? ListKeyMap(),
       styles = styles ?? ListStyles.defaults(),
       _filter = filter ?? defaultFilter,
       _useIncrementalFilter = filter == null,
       statusMessageLifetime =
           statusMessageLifetime ?? const Duration(seconds: 1) {
    paginator = PaginatorModel(
      type: PaginationType.dots,
      activeDot: this.styles.activePaginationDot ?? PaginationDots.active,
      inactiveDot: this.styles.inactivePaginationDot ?? PaginationDots.inactive,
    );
    filterInput = TextInputModel(prompt: 'Filter: ', charLimit: 64);
    spinner = SpinnerModel(spinner: Spinners.line);
    help = HelpModel();
    _navigationItems = List<ListItem>.of(visibleItems);
    _navigation = ListNavigationBehavior<ListItem>(
      source: _createNavigationSource(_navigationItems!),
      wrap: infiniteScrolling,
    );
    _behaviors = <Object>[_navigation];
    _updatePagination();
    if (initialIndex != 0) {
      select(initialIndex);
    }
  }

  /// List title.
  String title;

  /// Whether to show the title.
  bool showTitle;

  /// Whether to show the filter input.
  bool showFilter;

  /// Whether to show the status bar.
  bool showStatusBar;

  /// Whether to show pagination.
  bool showPagination;

  /// Whether to show help.
  bool showHelp;

  /// Whether filtering is enabled.
  bool filteringEnabled;

  /// Whether to enable infinite scrolling.
  bool infiniteScrolling;

  /// Singular item name for status.
  String itemNameSingular;

  /// Plural item name for status.
  String itemNamePlural;

  /// Key bindings.
  ListKeyMap keyMap;

  /// List styles.
  ListStyles styles;

  /// Status message lifetime.
  Duration statusMessageLifetime;

  /// Called when the behavior proposes activation for the highlighted item.
  ///
  /// The host owns committing selection or values and may return a [Cmd] to
  /// run with the update. When null, the proposal is returned as a
  /// `Cmd.message(ListActivatedMsg<ListItem>)` for a parent model to handle.
  Cmd? Function(int index, ListItem item)? onActivate;

  /// Whether the host owns the committed highlight.
  ///
  /// When `true`, user navigation and typeahead compute a proposed index and
  /// report it through [onChanged] without moving the internal highlight; the
  /// host commits by calling [select]. When `false` (default), navigation
  /// updates the internal highlight immediately and reports the change through
  /// [onChanged]. A non-zero `initialIndex` seeds the highlight once and never
  /// locks subsequent user changes.
  final bool controlled;

  /// Called with the proposed highlighted index after user navigation or
  /// typeahead.
  ///
  /// Return a [Cmd] to run with the update. Not called for programmatic
  /// [select] or filter-driven changes. In uncontrolled mode the highlight has
  /// already moved; in controlled mode it stays at the previous index until
  /// the host syncs through [select].
  Cmd? Function(int index)? onChanged;

  // Internal state
  List<ListItem> _items;
  final ItemDelegate _delegate;
  final FilterFunc _filter;
  // Default filtering delegates scanning/reuse to IncrementalFilter; a custom
  // FilterFunc keeps the legacy batch path so its ordering and semantics stay
  // exactly as supplied by the caller.
  final bool _useIncrementalFilter;
  IncrementalFilter<ListItem>? _incrementalFilter;
  bool _incrementalFilterDirty = true;
  late PaginatorModel paginator;
  late TextInputModel filterInput;
  late SpinnerModel spinner;
  late HelpModel help;
  // Behavior state is carried explicitly on the model (never in globals).
  // ListModel keeps its existing mutable ViewComponent/update contract, so
  // this field is the single explicit owner of highlight/typeahead mechanics
  // and `_behaviors` is the host's innermost-first dispatch list.
  late final ListNavigationBehavior<ListItem> _navigation;
  late final List<Object> _behaviors;
  List<ListItem>? _navigationItems;
  int _cursor = 0;
  int _width;
  int _height;
  FilterState _filterState = FilterState.unfiltered;
  List<FilteredItem> _filteredItems = [];
  String _statusMessage = '';
  bool _showSpinner = false;
  bool _disableQuitKeybindings = false;

  /// Gets the items.
  List<ListItem> get items => _items;

  /// Sets the items.
  set items(List<ListItem> value) {
    _items = value;
    _invalidateIncrementalFilter();
    if (_filterState != FilterState.unfiltered) {
      _filteredItems = [];
      _runFilter();
    }
    _updatePagination();
    updateKeybindings();
  }

  /// Sets the items (parity with bubbles).
  void setItems(List<ListItem> items) {
    this.items = items;
  }

  /// Inserts an item at the given index.
  void insertItem(int index, ListItem item) {
    _items.insert(index, item);
    _invalidateIncrementalFilter();
    _updatePagination();
    updateKeybindings();
  }

  /// Removes an item at the given index.
  void removeItem(int index) {
    if (index >= 0 && index < _items.length) {
      _items.removeAt(index);
      _invalidateIncrementalFilter();
      if (_filterState != FilterState.unfiltered) {
        _filteredItems.removeWhere((f) => f.index == index);
        // Update indices of remaining filtered items
        for (var i = 0; i < _filteredItems.length; i++) {
          if (_filteredItems[i].index > index) {
            _filteredItems[i] = FilteredItem(
              index: _filteredItems[i].index - 1,
              item: _filteredItems[i].item,
              matches: _filteredItems[i].matches,
            );
          }
        }
        if (_filteredItems.isEmpty) {
          _resetFiltering();
        }
      }
      _updatePagination();
      updateKeybindings();
    }
  }

  /// Sets an item at the given index.
  void setItem(int index, ListItem item) {
    if (index >= 0 && index < _items.length) {
      _items[index] = item;
      _invalidateIncrementalFilter();
      if (_filterState != FilterState.unfiltered) {
        _runFilter();
      }
      _updatePagination();
    }
  }

  /// Sets whether filtering is enabled.
  void setFilteringEnabled(bool enabled) {
    filteringEnabled = enabled;
    updateKeybindings();
  }

  /// Sets whether to show the title.
  void setShowTitle(bool show) {
    showTitle = show;
  }

  /// Sets whether to show the status bar.
  void setShowStatusBar(bool show) {
    showStatusBar = show;
  }

  /// Sets whether to show pagination.
  void setShowPagination(bool show) {
    showPagination = show;
  }

  /// Sets whether to show help.
  void setShowHelp(bool show) {
    showHelp = show;
  }

  /// Sets whether to show the filter.
  void setShowFilter(bool show) {
    showFilter = show;
  }

  /// Gets the width.
  int get width => _width;

  /// Gets the height.
  int get height => _height;

  /// Sets the width.
  void setWidth(int width) {
    setSize(width, _height);
  }

  /// Sets the height.
  void setHeight(int height) {
    setSize(_width, height);
  }

  /// Sets the size.
  void setSize(int width, int height) {
    _width = width;
    _height = height;
    help = help.copyWith(width: width);
    // Update filter input width
    final promptWidth = styles.title.render(filterInput.prompt).length;
    filterInput.width = width - promptWidth;
    _updatePagination();
    updateKeybindings();
  }

  /// Whether runtime frame ticks are currently needed.
  ///
  /// The spinner animates through its own `SpinnerTickMsg`/`Cmd.tick` chain,
  /// so it never needs frame ticks. The list consumes [FrameTickMsg] only to
  /// advance the navigation behavior's typeahead timeout while a prefix is
  /// active, and to budget a pending incremental-filter scan (normally drained
  /// synchronously by `_runFilter`).
  @override
  bool get wantsFrameTicks =>
      _navigation.typeaheadQuery.isNotEmpty ||
      (_incrementalFilter?.done == false);

  /// Whether the spinner is currently showing.
  bool get isShowingSpinner => _showSpinner;

  /// Gets the current status message.
  String get statusMessage => _statusMessage;

  /// Sets the spinner animation.
  void setSpinner(Spinner s) {
    spinner = spinner.copyWith(spinner: s);
  }

  /// Starts the spinner.
  Cmd? startSpinner() {
    _showSpinner = true;
    return spinner.tick();
  }

  /// Stops the spinner.
  void stopSpinner() {
    _showSpinner = false;
  }

  /// Toggles the spinner.
  Cmd? toggleSpinner() {
    if (_showSpinner) {
      stopSpinner();
      return null;
    }
    return startSpinner();
  }

  /// Gets visible items (filtered or all).
  List<ListItem> get visibleItems {
    if (_filterState != FilterState.unfiltered) {
      return _filteredItems.map((f) => f.item).toList();
    }
    return _items;
  }

  /// Gets the current index in the visible items.
  int get index {
    final items = visibleItems;
    if (items.isEmpty) return 0;
    final highlight = _navigation.highlightIndex;
    if (highlight < 0) return 0;
    return highlight.clamp(0, items.length - 1);
  }

  /// Gets the global index in the unfiltered items.
  int get globalIndex {
    final idx = index;
    if (_filteredItems.isEmpty || idx >= _filteredItems.length) {
      return idx;
    }
    return _filteredItems[idx].index;
  }

  /// Gets the cursor position on the current page.
  int get cursor => _cursor;

  /// Gets the selected item, or null if none.
  ListItem? get selectedItem {
    final items = visibleItems;
    final idx = index;
    if (idx < 0 || items.isEmpty || idx >= items.length) {
      return null;
    }
    return items[idx];
  }

  /// Gets match indices for an item (for highlighting).
  List<int>? matchesForItem(int index) {
    if (_filteredItems.isEmpty || index >= _filteredItems.length) {
      return null;
    }
    return _filteredItems[index].matches;
  }

  /// Gets the current filter state.
  FilterState get filterState => _filterState;

  /// Gets the current filter value.
  String get filterValue => filterInput.value;

  /// Whether currently setting a filter.
  bool get settingFilter => _filterState == FilterState.filtering;

  /// Whether a filter is applied.
  bool get isFiltered => _filterState == FilterState.filterApplied;

  /// Move cursor up.
  void cursorUp() {
    _runNavigation((context) => _navigation.moveUp(context));
  }

  /// Move cursor down.
  void cursorDown() {
    _runNavigation((context) => _navigation.moveDown(context));
  }

  /// Go to start.
  void goToStart() {
    _runNavigation((context) => _navigation.moveHome(context));
  }

  /// Go to end.
  void goToEnd() {
    _runNavigation((context) => _navigation.moveEnd(context));
  }

  /// Go to previous page.
  void prevPage() {
    _runNavigation((context) => _navigation.movePageUp(context));
  }

  /// Go to next page.
  void nextPage() {
    _runNavigation((context) => _navigation.movePageDown(context));
  }

  /// Select item at index.
  ///
  /// Programmatic sync point: it does not invoke [onChanged] and applies even
  /// when [controlled] is `true`.
  void select(int index) {
    _syncNavigationSource();
    _navigation.setHighlightIndex(index);
    _syncPaginationFromHighlight();
  }

  /// Reset selection to start.
  void resetSelected() {
    select(0);
  }

  /// Reset the filter.
  void resetFilter() {
    _resetFiltering();
  }

  /// Disable quit keybindings.
  void disableQuitKeybindings() {
    _disableQuitKeybindings = true;
    keyMap.quit.disable();
    keyMap.forceQuit.disable();
  }

  /// Enables quit keybindings.
  void enableQuitKeybindings() {
    _disableQuitKeybindings = false;
    keyMap.quit.enable();
    keyMap.forceQuit.enable();
  }

  /// Set a status message.
  Cmd? newStatusMessage(String message) {
    _statusMessage = message;
    return Cmd.delayed(statusMessageLifetime, () => StatusMessageTimeoutMsg());
  }

  /// Hide the status message.
  void hideStatusMessage() {
    _statusMessage = '';
  }

  /// Update keybindings based on state.
  void updateKeybindings() {
    switch (_filterState) {
      case FilterState.filtering:
        keyMap.cursorUp.disable();
        keyMap.cursorDown.disable();
        keyMap.nextPage.disable();
        keyMap.prevPage.disable();
        keyMap.goToStart.disable();
        keyMap.goToEnd.disable();
        keyMap.filter.disable();
        keyMap.clearFilter.disable();
        keyMap.cancelWhileFiltering.enable();
        keyMap.acceptWhileFiltering.enabled = filterInput.value.isNotEmpty;
        keyMap.quit.disable();
        keyMap.showFullHelp.disable();
        keyMap.closeFullHelp.disable();
        break;

      default:
        final hasItems = _items.isNotEmpty;
        keyMap.cursorUp.enabled = hasItems;
        keyMap.cursorDown.enabled = hasItems;

        final hasPages = paginator.totalPages > 1;
        keyMap.nextPage.enabled = hasPages;
        keyMap.prevPage.enabled = hasPages;

        keyMap.goToStart.enabled = hasItems;
        keyMap.goToEnd.enabled = hasItems;

        keyMap.filter.enabled = filteringEnabled && hasItems;
        keyMap.clearFilter.enabled = _filterState == FilterState.filterApplied;
        keyMap.cancelWhileFiltering.disable();
        keyMap.acceptWhileFiltering.disable();
        keyMap.quit.enabled = !_disableQuitKeybindings;
        keyMap.showFullHelp.enable();
        keyMap.closeFullHelp.enable();
        break;
    }
  }

  void _resetFiltering() {
    if (_filterState == FilterState.unfiltered) return;
    _filterState = FilterState.unfiltered;
    filterInput.reset();
    _filteredItems = [];
    _updatePagination();
    updateKeybindings();
  }

  void _runFilter() {
    if (!_useIncrementalFilter) {
      _runLegacyFilter();
      return;
    }
    final engine = _ensureIncrementalFilter();
    engine.setQuery(filterInput.value);
    // ListModel's ViewComponent contract is synchronous: callers inspect
    // visibleItems/view right after update without waiting for frame ticks, so
    // drain the deterministic engine here. IncrementalFilter remains
    // step()/onFrame()-driven for hosts that budget scans across frames;
    // query extensions still reuse previous candidates across keystrokes.
    while (!engine.done) {
      final worked = engine.step(engine.itemCount);
      if (worked == 0) break;
    }
    _filteredItems = _materializeFilteredItems(engine);
  }

  void _runLegacyFilter() {
    final targets = _items.map((i) => i.filterValue()).toList();
    final ranks = _filter(filterInput.value, targets);
    _filteredItems = ranks
        .map(
          (r) => FilteredItem(
            index: r.index,
            item: _items[r.index],
            matches: r.matchedIndexes,
          ),
        )
        .toList();
  }

  void _invalidateIncrementalFilter() {
    _incrementalFilterDirty = true;
  }

  IncrementalFilter<ListItem> _ensureIncrementalFilter() {
    final existing = _incrementalFilter;
    if (existing != null && !_incrementalFilterDirty) return existing;
    existing?.dispose();
    final engine = IncrementalFilter<ListItem>(
      labelOf: (item, index) => item.filterValue(),
      matcher: _matchListItem,
    );
    engine.addAll(_items);
    _incrementalFilter = engine;
    _incrementalFilterDirty = false;
    return engine;
  }

  // Reuse the existing FilterFunc matching semantics per item (the default
  // fuzzy matcher) and translate its matched character indices to highlight
  // ranges; the incremental engine owns only budgeted scanning and reuse.
  List<TextHighlightRange> _matchListItem(String query, String text) {
    final ranks = _filter(query, <String>[text]);
    if (ranks.isEmpty) return const <TextHighlightRange>[];
    return _indexesToRanges(ranks.first.matchedIndexes);
  }

  List<TextHighlightRange> _indexesToRanges(List<int> indices) {
    if (indices.isEmpty) return const <TextHighlightRange>[];
    final ranges = <TextHighlightRange>[];
    var start = indices.first;
    var end = start + 1;
    for (var i = 1; i < indices.length; i++) {
      final index = indices[i];
      if (index == end) {
        end = index + 1;
      } else {
        ranges.add(TextHighlightRange(startOffset: start, endOffset: end));
        start = index;
        end = index + 1;
      }
    }
    ranges.add(TextHighlightRange(startOffset: start, endOffset: end));
    return ranges;
  }

  List<FilteredItem> _materializeFilteredItems(
    IncrementalFilter<ListItem> engine,
  ) {
    final query = engine.query;
    final scored = <({FilteredItem item, int score})>[];
    for (var i = 0; i < engine.count; i++) {
      final originalIndex = engine.at(i);
      final item = _items[originalIndex];
      final matches = _rangesToIndices(engine.findMatch(i));
      final filtered = FilteredItem(
        index: originalIndex,
        item: item,
        matches: matches,
      );
      // Keep defaultFilter's ascending score order (sum of matched indices,
      // falling back to target length when matchedIndexes is empty).
      final score = matches.isEmpty
          ? item.filterValue().length
          : matches.fold<int>(0, (sum, index) => sum + index);
      scored.add((item: filtered, score: score));
    }
    if (query.isNotEmpty && scored.length > 1) {
      scored.sort((left, right) {
        final byScore = left.score.compareTo(right.score);
        if (byScore != 0) return byScore;
        return left.item.index.compareTo(right.item.index);
      });
    }
    return [for (final entry in scored) entry.item];
  }

  List<int> _rangesToIndices(List<TextHighlightRange> ranges) {
    if (ranges.isEmpty) return const <int>[];
    final indices = <int>[];
    for (final range in ranges) {
      for (var i = range.startOffset; i < range.endOffset; i++) {
        indices.add(i);
      }
    }
    return indices;
  }

  ListSource<ListItem> _createNavigationSource(List<ListItem> items) {
    return ListSourceAdapter<ListItem>(
      items,
      keyOf: (item, index) => item,
      labelOf: (item, index) => item.filterValue(),
      keywordsOf: (item, index) => const <String>[],
      isEnabledOf: (item, index) => true,
    );
  }

  bool _sameNavigationItems(List<ListItem> a, List<ListItem> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  void _syncNavigationSource() {
    _navigation.updateOptions(wrap: infiniteScrolling);
    final current = List<ListItem>.of(visibleItems);
    final previous = _navigationItems;
    if (previous != null && _sameNavigationItems(previous, current)) return;
    _navigationItems = current;
    _navigation.updateSource(_createNavigationSource(current));
  }

  _ListModelBehaviorContext _createBehaviorContext() {
    return _ListModelBehaviorContext(
      ownerId: 'ListModel',
      isFocused: true,
      layout: BehaviorLayout(
        width: _width,
        height: _height,
        pageSize: paginator.perPage,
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
      _applyBehaviorResult(result, context, cmds);
    }
    _commitHighlightChange(previousIndex, previousKey, cmds);
    _syncPaginationFromHighlight();
  }

  /// Offers non-keymap keys to the explicit innermost-first behavior list;
  /// the first [Handled] result stops dispatch. Keymap bindings above call
  /// the behavior's programmatic move methods directly so user-configured
  /// bindings remain authoritative.
  void _dispatchKeyToBehaviors(KeyMsg msg, List<Cmd> cmds) {
    _syncNavigationSource();
    final previousIndex = _navigation.highlightIndex;
    final previousKey = _navigation.highlightKey;
    final context = _createBehaviorContext();
    for (final behavior in _behaviors) {
      if (behavior is KeyHandling) {
        final result = behavior.onKey(msg, context);
        if (result is Handled) {
          _applyBehaviorResult(result, context, cmds);
          break;
        }
      }
    }
    _commitHighlightChange(previousIndex, previousKey, cmds);
    _syncPaginationFromHighlight();
  }

  void _commitHighlightChange(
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
      // Proposals do not mutate the committed highlight until the host syncs
      // through [select].
      if (previousKey != null) {
        _navigation.setHighlightKey(previousKey);
      } else if (previousIndex >= 0) {
        _navigation.setHighlightIndex(previousIndex);
      }
    }
    final callback = onChanged;
    if (callback == null) return;
    final cmd = callback(proposedIndex);
    if (cmd != null) cmds?.add(cmd);
  }

  void _applyBehaviorResult(
    Handled result,
    _ListModelBehaviorContext context,
    List<Cmd>? cmds,
  ) {
    if (cmds != null && context.repaintRequested) {
      cmds.add(Cmd.repaint());
    }
    final effects = <BehaviorEffect>[...context.effects, ...result.effects];
    for (final effect in effects) {
      switch (effect) {
        case Emit(:final message):
          if (cmds == null) continue;
          if (message is ListActivatedMsg<ListItem>) {
            final callback = onActivate;
            if (callback != null) {
              final cmd = callback(message.index, message.item);
              if (cmd != null) cmds.add(cmd);
            } else {
              cmds.add(Cmd.message(message));
            }
          } else {
            cmds.add(Cmd.message(message));
          }
        case Run(:final command):
          cmds?.add(command);
      }
    }
  }

  void _syncPaginationFromHighlight() {
    final items = visibleItems;
    if (items.isEmpty) {
      paginator = paginator.copyWith(page: 0);
      _cursor = 0;
      return;
    }
    final highlight = _navigation.highlightIndex;
    final target = highlight < 0 ? 0 : highlight.clamp(0, items.length - 1);
    final maxPage = math.max(0, paginator.totalPages - 1);
    final page = math.min(target ~/ paginator.perPage, maxPage);
    paginator = paginator.copyWith(page: page);
    _cursor = target - page * paginator.perPage;
  }

  void _updatePagination() {
    var availHeight = _height;

    if (showTitle || (showFilter && filteringEnabled)) {
      availHeight -= 1; // Title line
    }
    if (showStatusBar) {
      availHeight -= 1; // Status line
    }
    if (showPagination) {
      availHeight -= 1; // Pagination line
    }
    if (showHelp) {
      availHeight -= 1; // Help line
    }

    paginator = paginator.copyWith(
      perPage: math.max(
        1,
        availHeight ~/ (_delegate.height + _delegate.spacing),
      ),
    );

    final pages = visibleItems.length;
    if (pages < 1) {
      paginator = paginator.setTotalPages(1);
    } else {
      paginator = paginator.setTotalPages(pages);
    }

    _syncNavigationSource();
    _syncPaginationFromHighlight();
  }

  @override
  Cmd? init() => null;

  @override
  (ListModel, Cmd?) update(Msg msg) {
    final cmds = <Cmd>[];

    if (msg is KeyMsg) {
      if (keyMatches(msg.key, [keyMap.forceQuit])) {
        return (this, Cmd.quit());
      }
    }

    if (msg is FilterMatchesMsg) {
      _filteredItems = msg.matches;
      return (this, null);
    }

    if (msg is SpinnerTickMsg) {
      final (newSpinner, cmd) = spinner.update(msg);
      spinner = newSpinner;
      if (_showSpinner && cmd != null) cmds.add(cmd);
    }

    if (msg is StatusMessageTimeoutMsg) {
      hideStatusMessage();
    }

    if (msg is FrameTickMsg) {
      final context = _createBehaviorContext();
      for (final behavior in _behaviors) {
        if (behavior is FrameAware) behavior.onFrame(msg.delta, context);
      }
      final engine = _incrementalFilter;
      if (engine != null) {
        final scannedBefore = engine.scanned;
        engine.onFrame(msg.delta, context);
        if (engine.scanned != scannedBefore) {
          _filteredItems = _materializeFilteredItems(engine);
          _updatePagination();
        }
      }
    }

    if (_filterState == FilterState.filtering) {
      final cmd = _handleFiltering(msg);
      if (cmd != null) cmds.add(cmd);
    } else {
      final cmd = _handleBrowsing(msg);
      if (cmd != null) cmds.add(cmd);
    }

    return (this, cmds.isNotEmpty ? Cmd.batch(cmds) : null);
  }

  Cmd? _handleBrowsing(Msg msg) {
    final cmds = <Cmd>[];

    if (msg is KeyMsg) {
      if (keyMatches(msg.key, [keyMap.clearFilter])) {
        _resetFiltering();
      } else if (keyMatches(msg.key, [keyMap.quit])) {
        return Cmd.quit();
      } else if (keyMatches(msg.key, [keyMap.cursorUp])) {
        _runNavigation((context) => _navigation.moveUp(context), cmds: cmds);
      } else if (keyMatches(msg.key, [keyMap.cursorDown])) {
        _runNavigation((context) => _navigation.moveDown(context), cmds: cmds);
      } else if (keyMatches(msg.key, [keyMap.prevPage])) {
        _runNavigation(
          (context) => _navigation.movePageUp(context),
          cmds: cmds,
        );
      } else if (keyMatches(msg.key, [keyMap.nextPage])) {
        _runNavigation(
          (context) => _navigation.movePageDown(context),
          cmds: cmds,
        );
      } else if (keyMatches(msg.key, [keyMap.goToStart])) {
        _runNavigation((context) => _navigation.moveHome(context), cmds: cmds);
      } else if (keyMatches(msg.key, [keyMap.goToEnd])) {
        _runNavigation((context) => _navigation.moveEnd(context), cmds: cmds);
      } else if (keyMatches(msg.key, [keyMap.showFullHelp]) ||
          keyMatches(msg.key, [keyMap.closeFullHelp])) {
        help = help.copyWith(showAll: !help.showAll);
        _updatePagination();
      } else if (keyMatches(msg.key, [keyMap.filter]) && filteringEnabled) {
        hideStatusMessage();
        if (filterInput.value.isEmpty) {
          _filteredItems = _items
              .asMap()
              .entries
              .map((e) => FilteredItem(index: e.key, item: e.value))
              .toList();
        }
        goToStart();
        _filterState = FilterState.filtering;
        filterInput.cursorEnd();
        final focusCmd = filterInput.focus();
        if (focusCmd != null) cmds.add(focusCmd);
        updateKeybindings();
      } else if (!_isNavigationKey(msg.key.type)) {
        // Activation (enter), typeahead, and any other non-navigation keys
        // are offered to the behaviour. Navigation keys stay owned by the
        // configurable keyMap above so disabled bindings remain disabled.
        _dispatchKeyToBehaviors(msg, cmds);
      }
    }

    final delegateCmd = _delegate.update(msg, this);
    if (delegateCmd != null) cmds.add(delegateCmd);

    _syncPaginationFromHighlight();

    return cmds.isNotEmpty ? Cmd.batch(cmds) : null;
  }

  bool _isNavigationKey(KeyType type) {
    switch (type) {
      case KeyType.up:
      case KeyType.down:
      case KeyType.pageUp:
      case KeyType.pageDown:
      case KeyType.home:
      case KeyType.end:
        return true;
      default:
        return false;
    }
  }

  Cmd? _handleFiltering(Msg msg) {
    final cmds = <Cmd>[];

    if (msg is KeyMsg) {
      if (keyMatches(msg.key, [keyMap.cancelWhileFiltering])) {
        _resetFiltering();
      } else if (keyMatches(msg.key, [keyMap.acceptWhileFiltering])) {
        hideStatusMessage();
        if (_items.isEmpty) {
          return Cmd.batch(cmds);
        }
        if (visibleItems.isEmpty) {
          _resetFiltering();
          return Cmd.batch(cmds);
        }
        filterInput.blur();
        _filterState = FilterState.filterApplied;
        updateKeybindings();
        if (filterInput.value.isEmpty) {
          _resetFiltering();
        }
      } else {
        // Forward to filter input
        final oldValue = filterInput.value;
        final (_, inputCmd) = filterInput.update(msg);
        if (inputCmd != null) cmds.add(inputCmd);

        // If changed, re-run filter
        if (filterInput.value != oldValue) {
          _runFilter();
          updateKeybindings();
        }
      }
    }

    _updatePagination();
    return Cmd.batch(cmds);
  }

  @override
  String view() {
    final sections = <String>[];
    var availHeight = _height;

    if (showTitle || (showFilter && filteringEnabled)) {
      final titleView = _titleView();
      sections.add(titleView);
      availHeight -= titleView.split('\n').length;
    }

    if (showStatusBar) {
      final statusView = _statusView();
      sections.add(statusView);
      availHeight -= 1;
    }

    String? pagination;
    if (showPagination) {
      pagination = _paginationView();
      availHeight -= 1;
    }

    String? help;
    if (showHelp) {
      help = _helpView();
      availHeight -= 1;
    }

    final content = _populatedView(availHeight);
    sections.add(content);

    if (pagination != null) {
      sections.add(pagination);
    }

    if (help != null) {
      sections.add(help);
    }

    return sections.join('\n');
  }

  String _titleView() {
    var view = '';
    var titleBarStyle = styles.titleBar;

    final spinnerView = spinner.view();
    final spinnerWidth = spinnerView.length;
    const spinnerLeftGap = ' ';
    final spinnerOnLeft =
        titleBarStyle.getPaddingLeft >= spinnerWidth + spinnerLeftGap.length &&
        _showSpinner;

    if (showFilter && _filterState == FilterState.filtering) {
      view += filterInput.view() as String;
    } else if (showTitle) {
      if (_showSpinner && spinnerOnLeft) {
        view += spinnerView + spinnerLeftGap;
        final titleBarGap = titleBarStyle.getPaddingLeft;
        titleBarStyle = titleBarStyle.paddingLeft(
          titleBarGap - spinnerWidth - spinnerLeftGap.length,
        );
      }

      view += styles.title.render(title);

      // Status message
      if (_filterState != FilterState.filtering && _statusMessage.isNotEmpty) {
        view += '  $_statusMessage';
        // Truncate if needed (simplified)
        if (view.length > _width - spinnerWidth) {
          view =
              '${view.substring(0, math.max(0, _width - spinnerWidth - 1))}${EllipsisChars.horizontal}';
        }
      }
    }

    // Spinner on right
    if (_showSpinner && !spinnerOnLeft) {
      final renderedView = titleBarStyle.render(view);
      final availSpace = _width - renderedView.length;
      if (availSpace > spinnerWidth) {
        view += ' ' * (availSpace - spinnerWidth);
        view += spinnerView;
      }
    }

    if (view.isNotEmpty) {
      return titleBarStyle.render(view);
    }
    return view;
  }

  String _statusView() {
    var status = '';

    final totalItems = _items.length;
    final visibleItemsCount = visibleItems.length;

    final itemName = visibleItemsCount != 1 ? itemNamePlural : itemNameSingular;
    final itemsDisplay = '$visibleItemsCount $itemName';

    if (_filterState == FilterState.filtering) {
      if (visibleItemsCount == 0) {
        status = styles.statusEmpty.render('Nothing matched');
      } else {
        status = itemsDisplay;
      }
    } else if (_items.isEmpty) {
      status = styles.statusEmpty.render('No $itemNamePlural');
    } else {
      final filtered = _filterState == FilterState.filterApplied;
      if (filtered) {
        var f = filterInput.value.trim();
        if (f.length > 10) {
          f = '${f.substring(0, 9)}${EllipsisChars.horizontal}';
        }
        status += '“$f” ';
      }
      status += itemsDisplay;
    }

    final numFiltered = totalItems - visibleItemsCount;
    if (numFiltered > 0) {
      status += styles.dividerDot.render(DotChars.bullet);
      status += styles.statusBarFilterCount.render('$numFiltered filtered');
    }

    final rendered = styles.statusBar.render(status);
    // Keep the status line inside the list width at narrow sizes.
    return width > 0 && Layout.visibleLength(rendered) > width
        ? Layout.truncate(rendered, width)
        : rendered;
  }

  String _paginationView() {
    if (paginator.totalPages < 2) {
      return '';
    }

    var s = paginator.view();

    // If the dot pagination is wider than the width of the window
    // use the arabic paginator.
    if (s.length > _width) {
      final oldType = paginator.type;
      paginator = paginator.copyWith(type: PaginationType.arabic);
      s = styles.arabicPagination.render(paginator.view());
      paginator = paginator.copyWith(type: oldType);
    }

    var style = styles.paginationStyle;
    if (_delegate.spacing == 0 && style.getMarginTop == 0) {
      style = style.marginTop(1);
    }

    return style.render(s);
  }

  String _helpView() {
    return styles.helpStyle.render(help.view(keyMap));
  }

  String _populatedView(int height) {
    final items = visibleItems;

    if (items.isEmpty) {
      if (_filterState == FilterState.filtering) {
        return '';
      }
      return styles.noItems.render('No $itemNamePlural.');
    }

    final buffer = StringBuffer();
    final start = paginator.page * paginator.perPage;
    final end = math.min(start + paginator.perPage, items.length);
    final docs = items.sublist(start, end);

    for (var i = 0; i < docs.length; i++) {
      buffer.write(_delegate.render(this, i + start, docs[i]));
      if (i != docs.length - 1) {
        buffer.write('\n' * (_delegate.spacing + 1));
      }
    }

    // Pad to fill available height
    final itemsOnPage = paginator.itemsOnPage(items.length);
    if (itemsOnPage < paginator.perPage) {
      var n =
          (paginator.perPage - itemsOnPage) *
          (_delegate.height + _delegate.spacing);
      if (items.isEmpty) {
        n -= _delegate.height - 1;
      }
      buffer.write('\n' * math.max(0, n));
    }

    return buffer.toString();
  }
}

class _ListModelBehaviorContext implements BehaviorContext {
  _ListModelBehaviorContext({
    required this.ownerId,
    required this.isFocused,
    this.layout,
  });

  @override
  final String ownerId;

  @override
  final bool isFocused;

  @override
  final BehaviorLayout? layout;

  final List<BehaviorEffect> effects = <BehaviorEffect>[];
  bool repaintRequested = false;

  @override
  void requestRebuild() {
    // A TEA model is rendered after every update; no separate rebuild signal
    // is needed for mechanical state changes.
  }

  @override
  void requestRepaint() {
    repaintRequested = true;
  }

  @override
  void capturePointer() {
    throw UnsupportedError('ListModel does not provide pointer capture');
  }

  @override
  void releasePointer() {
    throw UnsupportedError('ListModel does not provide pointer capture');
  }

  @override
  LayerHost? get layerHost => null;

  @override
  void pushLayer(Object layer) {
    throw UnsupportedError('ListModel does not provide behavior layers');
  }

  @override
  void popLayer(Object layer) {
    throw UnsupportedError('ListModel does not provide behavior layers');
  }

  @override
  String? get currentFocus =>
      throw UnsupportedError('ListModel does not provide a focus registry');

  @override
  bool requestFocus(String focusId) {
    throw UnsupportedError('ListModel does not provide a focus registry');
  }

  @override
  bool restoreFocus(String? focusId) {
    throw UnsupportedError('ListModel does not provide a focus registry');
  }

  @override
  void emit(Msg message) {
    effects.add(Emit(message));
  }

  @override
  void run(Cmd command) {
    effects.add(Run(command));
  }
}
