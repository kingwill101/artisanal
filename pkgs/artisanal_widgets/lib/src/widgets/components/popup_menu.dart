import 'package:artisanal_widgets/src/widgets/core/element.dart';
import 'package:artisanal_widgets/src/widgets/core/mouse_input_claim.dart';

import '_component_foundation.dart';
import '_picker_scroll_controller.dart';
import 'button.dart';
import 'frame.dart' as widget_frame;

import 'dart:math' as math;

import 'package:artisanal/terminal.dart' as terminal_keys;

import 'package:artisanal/runtime.dart';
import 'package:artisanal/style.dart' show Color, Border, Style;

/// Base class for entries used in [PopupMenuButton].
abstract class PopupMenuEntry<T> extends StatelessWidget {
  PopupMenuEntry({super.key});

  /// Whether this entry can be selected.
  bool get enabled;

  /// Whether this entry represents [value].
  bool represents(T? value);
}

/// A selectable menu entry for [PopupMenuButton].
class PopupMenuItem<T> extends PopupMenuEntry<T> {
  PopupMenuItem({
    required this.value,
    required this.child,
    this.enabled = true,
    this.onTap,
    super.key,
  });

  final T value;
  final Widget child;
  @override
  final bool enabled;

  /// Optional callback executed before [PopupMenuButton.onSelected].
  final CmdCallback? onTap;

  @override
  bool represents(T? value) => this.value == value;

  @override
  Widget build(BuildContext context) => child;
}

/// A selectable menu entry with a check indicator.
class CheckedPopupMenuItem<T> extends PopupMenuItem<T> {
  CheckedPopupMenuItem({
    required super.value,
    required super.child,
    this.checked = false,
    super.enabled = true,
    super.onTap,
    super.key,
  });

  final bool checked;
}

/// A non-selectable divider entry for [PopupMenuButton].
class PopupMenuDivider<T> extends PopupMenuEntry<T> {
  PopupMenuDivider({this.height = 1, super.key}) : assert(height > 0);

  final int height;

  @override
  bool get enabled => false;

  @override
  bool represents(T? value) => false;

  @override
  Widget build(BuildContext context) => SizedBox(height: height);
}

/// Flutter-style popup menu button.
///
/// Pressing the trigger opens a dropdown menu under the button.
class PopupMenuButton<T> extends StatefulWidget {
  PopupMenuButton({
    required this.items,
    this.onSelected,
    this.onCanceled,
    this.initialValue,
    this.child,
    this.icon,
    this.enabled = true,
    this.size = ButtonSize.small,
    this.variant = ButtonVariant.outline,
    this.menuBorder = Border.rounded,
    this.menuBorderColor,
    this.menuBackground,
    this.menuSelectedBackground,
    this.menuSelectedForeground,
    this.menuForeground,
    this.itemPadding,
    this.menuMaxHeight,
    this.autofocus = false,
    this.focusId,
    this.focusController,
    super.key,
  });

  final List<PopupMenuEntry<T>> items;
  final ValueCmdCallback<T>? onSelected;
  final CmdCallback? onCanceled;
  final T? initialValue;
  final Widget? child;
  final Widget? icon;
  final bool enabled;
  final ButtonSize size;
  final ButtonVariant variant;
  final Border? menuBorder;
  final Color? menuBorderColor;
  final Color? menuBackground;
  final Color? menuSelectedBackground;
  final Color? menuSelectedForeground;
  final Color? menuForeground;
  final EdgeInsets? itemPadding;

  /// Whether to request keyboard focus for the trigger button on first build.
  final bool autofocus;

  /// Optional identifier used by the focus controller for the trigger.
  final String? focusId;

  /// Optional controller to manage focus for the trigger.
  final FocusController? focusController;

  /// Maximum total menu height in terminal rows, including border.
  ///
  /// When null (the default) the menu is capped to the rows available
  /// below the trigger so the highlighted item always stays on screen;
  /// longer menus scroll.
  final int? menuMaxHeight;

  @override
  State createState() => _PopupMenuButtonState<T>();
}

class _PopupMenuButtonState<T> extends State<PopupMenuButton<T>> {
  bool _open = false;
  int _highlightedIndex = -1;
  OverlayEntry? _floatingEntry;
  _PopupMenuFloatingMenuState<T>? _floatingMenuState;
  int _menuLeft = 0;
  int _menuTop = 0;
  T? _currentValue;

  /// Copy of the items as of the last change detection. Comparing
  /// against [PopupMenuButton.items] of the previous widget is not
  /// enough: hosts may mutate the same list instance in place, which
  /// would make the old and new lists alias each other.
  late List<PopupMenuEntry<T>> _itemsSnapshot;
  final _scrollController = PickerScrollController();
  final Map<Object, String> _renderedTextLineCache = <Object, String>{};
  final Map<Object, Widget> _menuRowWidgetCache = <Object, Widget>{};
  int? _cachedMenuRowWidth;

  @override
  void initState() {
    super.initState();
    _currentValue = widget.initialValue;
    _itemsSnapshot = List<PopupMenuEntry<T>>.of(widget.items);
  }

  List<int> get _selectableIndexes {
    final indexes = <int>[];
    for (var i = 0; i < widget.items.length; i++) {
      final entry = widget.items[i];
      if (entry is PopupMenuItem<T> && entry.enabled) {
        indexes.add(i);
      }
    }
    return indexes;
  }

  bool get _hasSelectableItems => _selectableIndexes.isNotEmpty;

  int _defaultHighlightedIndex() {
    final selectable = _selectableIndexes;
    if (selectable.isEmpty) return -1;

    final selectedValue = _currentValue;
    if (selectedValue != null) {
      for (final index in selectable) {
        if (widget.items[index].represents(selectedValue)) {
          return index;
        }
      }
    }
    return selectable.first;
  }

  bool get _usingFloatingOverlay => _floatingEntry != null;

  ({int x, int y, int width, int height})? _triggerGeometry() {
    final host = elementOf(widget);
    if (host == null) return null;
    final root = firstRenderObject(host);
    if (root == null) return null;
    final anchor = bestPopupAnchorRenderObject(host, root);
    final global = globalOffset(anchor);
    return (
      x: global.x.floor(),
      y: global.y.floor(),
      width: anchor.size.width.toInt(),
      height: anchor.size.height.toInt(),
    );
  }

  void _insertFloatingEntry(OverlayState overlayState) {
    final trigger = _triggerGeometry();
    if (trigger == null) return;

    _menuLeft = trigger.x;
    _menuTop = trigger.y + trigger.height;
    _floatingEntry = OverlayEntry(
      builder: (context) {
        final media = MediaQuery.of(context);
        final menuWidth = _menuRowWidth() + 2;
        final menuHeight = _cappedMenuHeight(
          _availableRowsBelow(_menuTop, media.size.height.toInt()),
        );
        final left = _menuLeft.clamp(
          0,
          math.max(0, media.size.width.toInt() - menuWidth),
        );
        final top = _menuTop.clamp(
          0,
          math.max(0, media.size.height.toInt() - menuHeight),
        );

        return Positioned(
          left: left,
          top: top,
          child: _PopupMenuFloatingMenu<T>(owner: this),
        );
      },
    );

    overlayState.insert(_floatingEntry!);
  }

  void _removeFloatingEntry() {
    final entry = _floatingEntry;
    if (entry == null) return;
    _floatingEntry = null;
    entry.remove();
  }

  void _markFloatingEntryNeedsBuild() {
    _floatingEntry?.markNeedsBuild();
  }

  int get _borderRows => widget.menuBorder == null ? 0 : 2;

  /// Rows available below [anchorTop]. Anchor geometry can degenerate
  /// to the full-screen root (anchorTop at/past the last row); fall back
  /// to the full screen height and let the position clamp place the menu.
  int _availableRowsBelow(int anchorTop, int screenHeight) {
    final available = screenHeight - anchorTop;
    return available < 2 ? screenHeight : available;
  }

  /// Total menu height (rows incl. border) capped to the explicit
  /// [PopupMenuButton.menuMaxHeight] and to [availableRows] rows below
  /// the menu's anchor.
  int _cappedMenuHeight(int availableRows) {
    var cap = _menuContentHeight() + _borderRows;
    final explicit = widget.menuMaxHeight;
    if (explicit != null) cap = math.min(cap, math.max(1, explicit));
    cap = math.min(cap, math.max(1, availableRows));
    // Never below border + one content row (when there is content):
    // layout, placement, and hit testing must agree on the total.
    if (_menuContentHeight() > 0) {
      cap = math.max(cap, _borderRows + 1);
    }
    return cap;
  }

  ({int left, int top, int width, int height})? _floatingMenuRect() {
    if (!_usingFloatingOverlay) return null;
    final media = MediaQuery.of(context);
    final width = _menuRowWidth() + 2;
    final height = _cappedMenuHeight(
      _availableRowsBelow(_menuTop, media.size.height.toInt()),
    );
    final left = _menuLeft
        .clamp(0, math.max(0, media.size.width.toInt() - width))
        .toInt();
    final top = _menuTop
        .clamp(0, math.max(0, media.size.height.toInt() - height))
        .toInt();
    return (left: left, top: top, width: width, height: height);
  }

  int? _menuIndexAtLocal({
    required int localX,
    required int localY,
    required int menuWidth,
    required int menuHeight,
  }) {
    if (localX < 0 || localX >= menuWidth) return null;
    if (localY < 1 || localY >= menuHeight - 1) return null;

    // Only apply the scroll offset when the menu is actually scrolling;
    // a stale offset from a previous (taller) menu must not shift rows
    // when the content now fits in a plain Column.
    final scrolling = menuHeight - _borderRows < _menuContentHeight();
    var rowOffset = localY - 1 + (scrolling ? _scrollController.offset : 0);
    for (var i = 0; i < widget.items.length; i++) {
      final entry = widget.items[i];
      final height = entry is PopupMenuDivider<T> ? entry.height : 1;
      if (rowOffset < height) {
        return entry is PopupMenuItem<T> && entry.enabled ? i : null;
      }
      rowOffset -= height;
    }
    return null;
  }

  Cmd? _setHighlightedIndex(int nextIndex) {
    if (_highlightedIndex == nextIndex) return null;
    _scrollController.revealSelection();
    if (_usingFloatingOverlay) {
      _highlightedIndex = nextIndex;
      final menuState = _floatingMenuState;
      if (menuState != null) {
        menuState.rebuild();
      } else {
        _markFloatingEntryNeedsBuild();
      }
      return null;
    }
    setState(() {
      _highlightedIndex = nextIndex;
    });
    return Cmd.none();
  }

  /// Value comparison for cache invalidation: hosts recreate the item
  /// list (and item objects) on every rebuild, so identity checks would
  /// miss constantly and defeat the row caches.
  bool _itemsEqual(List<PopupMenuEntry<T>> a, List<PopupMenuEntry<T>> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i];
      final y = b[i];
      if (identical(x, y)) continue;
      if (x.runtimeType != y.runtimeType || x.enabled != y.enabled) {
        return false;
      }
      if (x is PopupMenuDivider<T> && y is PopupMenuDivider<T>) {
        if (x.height != y.height) return false;
      } else if (x is PopupMenuItem<T> && y is PopupMenuItem<T>) {
        if (x.value != y.value) return false;
        if (x is CheckedPopupMenuItem<T> &&
            y is CheckedPopupMenuItem<T> &&
            x.checked != y.checked) {
          return false;
        }
        final xLabel = _menuItemLabel(x);
        final yLabel = _menuItemLabel(y);
        if (xLabel != yLabel) return false;
        if (xLabel == null && !identical(x.child, y.child)) return false;
      } else {
        return false;
      }
    }
    return true;
  }

  @override
  Cmd? didUpdateWidget(covariant PopupMenuButton<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Only invalidate when the entries actually changed. Clearing on
    // every rebuild (e.g. every mouse-motion hover in the host) not only
    // defeats the caches below, it also kept the floating entry
    // perpetually dirty, forcing full-tree relayouts per motion event.
    final itemsChanged = !_itemsEqual(_itemsSnapshot, widget.items);
    if (itemsChanged) {
      _itemsSnapshot = List<PopupMenuEntry<T>>.of(widget.items);
      _renderedTextLineCache.clear();
      _menuRowWidgetCache.clear();
      _cachedMenuRowWidth = null;
    }

    if (oldWidget.initialValue != widget.initialValue) {
      _currentValue = widget.initialValue;
    }

    if (!_open) return null;

    if (!widget.enabled || !_hasSelectableItems) {
      return _closeMenu(canceled: true);
    }

    if (_usingFloatingOverlay) {
      final trigger = _triggerGeometry();
      // Appearance properties are read by the floating frame builder,
      // which only rebuilds when marked dirty: include them here.
      var geometryChanged =
          itemsChanged ||
          oldWidget.menuMaxHeight != widget.menuMaxHeight ||
          oldWidget.menuBackground != widget.menuBackground ||
          oldWidget.menuBorder != widget.menuBorder ||
          oldWidget.menuBorderColor != widget.menuBorderColor ||
          oldWidget.itemPadding != widget.itemPadding ||
          oldWidget.menuForeground != widget.menuForeground ||
          oldWidget.menuSelectedBackground != widget.menuSelectedBackground ||
          oldWidget.menuSelectedForeground != widget.menuSelectedForeground;
      if (trigger != null) {
        final left = trigger.x;
        final top = trigger.y + trigger.height;
        geometryChanged =
            geometryChanged || left != _menuLeft || top != _menuTop;
        _menuLeft = left;
        _menuTop = top;
      }
      if (geometryChanged) _markFloatingEntryNeedsBuild();
    }

    return null;
  }

  Cmd? _openMenu() {
    if (_open || !widget.enabled || !_hasSelectableItems) return null;
    final overlayState = Overlay.maybeOf(context);
    setState(() {
      _open = true;
      _highlightedIndex = _defaultHighlightedIndex();
    });
    _scrollController.revealSelection();
    if (overlayState != null) {
      _insertFloatingEntry(overlayState);
    }
    return Cmd.none();
  }

  Cmd? _closeMenu({bool canceled = false}) {
    if (!_open) return null;
    _scrollController.jumpTo(0);
    _removeFloatingEntry();
    setState(() {
      _open = false;
      _highlightedIndex = -1;
    });
    if (canceled) {
      return widget.onCanceled?.call() ?? Cmd.none();
    }
    return Cmd.none();
  }

  Cmd? _toggleMenu() {
    if (_open) return _closeMenu(canceled: true);
    return _openMenu();
  }

  Cmd? _selectAt(int index) {
    if (index < 0 || index >= widget.items.length) return null;
    final entry = widget.items[index];
    if (entry is! PopupMenuItem<T> || !entry.enabled) return null;

    final cmds = <Cmd>[];
    final itemCmd = entry.onTap?.call();
    if (itemCmd != null) cmds.add(itemCmd);
    final selectedCmd = widget.onSelected?.call(entry.value);
    if (selectedCmd != null) cmds.add(selectedCmd);
    _currentValue = entry.value;
    _closeMenu();

    if (cmds.isEmpty) return Cmd.none();
    if (cmds.length == 1) return cmds.first;
    return Cmd.batch(cmds);
  }

  Cmd? _moveHighlight(int delta) {
    final selectable = _selectableIndexes;
    if (selectable.isEmpty) return Cmd.none();

    var cursor = selectable.indexOf(_highlightedIndex);
    if (cursor < 0) cursor = 0;
    cursor = (cursor + delta) % selectable.length;
    if (cursor < 0) cursor += selectable.length;
    return _setHighlightedIndex(selectable[cursor]) ?? Cmd.none();
  }

  Cmd? _handleOpenKey(KeyMsg msg) {
    final key = msg.key;

    if (key.type == terminal_keys.KeyType.escape) {
      return _closeMenu(canceled: true) ?? Cmd.none();
    }
    if (key.type == terminal_keys.KeyType.up || key.char == 'k') {
      return _moveHighlight(-1);
    }
    if (key.type == terminal_keys.KeyType.down || key.char == 'j') {
      return _moveHighlight(1);
    }
    if (key.type == terminal_keys.KeyType.enter ||
        key.type == terminal_keys.KeyType.space ||
        key.char == ' ') {
      return _selectAt(_highlightedIndex) ?? Cmd.none();
    }

    // Trap key presses while the popup is open.
    return Cmd.none();
  }

  @override
  Cmd? handleIntercept(Msg msg) {
    if (!_open) return null;
    if (msg is KeyMsg) return _handleOpenKey(msg);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final triggerChild =
        widget.child ?? widget.icon ?? Text(_defaultTriggerLabel());
    final trigger = Button(
      child: Row(gap: 1, children: [triggerChild, Text('v')]),
      onPressed: _toggleMenu,
      variant: widget.variant,
      size: widget.size,
      enabled: widget.enabled && _hasSelectableItems,
      autofocus: widget.autofocus,
      focusId: widget.focusId,
      focusController: widget.focusController,
    );

    if (!_open) return trigger;

    // Floating overlay mode: menu is rendered via an OverlayEntry and should
    // not consume layout space where the trigger lives.
    if (_usingFloatingOverlay) return trigger;

    final menu = _buildMenuFrame(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      gap: 0,
      children: [trigger, menu],
    );
  }

  String _defaultTriggerLabel() {
    final selected = _selectedItemFor(_currentValue);
    if (selected == null) return 'Menu';
    if (selected.child is Text) {
      final data = (selected.child as Text).data;
      if (data != null && data.trim().isNotEmpty) {
        return data.trim();
      }
    }
    return selected.value.toString();
  }

  PopupMenuItem<T>? _selectedItemFor(T? value) {
    if (value == null) return null;
    for (final entry in widget.items) {
      if (entry is! PopupMenuItem<T>) continue;
      if (entry.represents(value)) return entry;
    }
    return null;
  }

  Widget _buildMenuFrame(BuildContext context) {
    final theme = ThemeScope.of(context);
    final rows = _buildMenuRows(theme);
    final media = MediaQuery.of(context);
    final screenHeight = media.size.height.round();
    final int availableRows;
    if (_usingFloatingOverlay) {
      availableRows = _availableRowsBelow(_menuTop, screenHeight);
    } else {
      final trigger = _triggerGeometry();
      availableRows = trigger != null
          ? _availableRowsBelow(trigger.y + trigger.height, screenHeight)
          : screenHeight - 1;
    }
    final visibleHeight = _cappedMenuHeight(availableRows) - _borderRows;
    final contentHeight = _menuContentHeight();
    final Widget child;
    if (visibleHeight >= contentHeight) {
      child = Column(gap: 0, children: rows);
    } else {
      child = SizedBox(
        width: _menuRowWidth() + 2,
        height: math.max(1, visibleHeight),
        child: SingleChildScrollView(
          controller: _scrollController,
          handleKeys: false,
          child: Column(gap: 0, children: rows),
        ),
      );
    }
    return widget_frame.Frame(
      border: widget.menuBorder,
      borderColor: widget.menuBorderColor ?? theme.border,
      background: widget.menuBackground ?? theme.surface,
      child: child,
    );
  }

  List<Widget> _buildMenuRows(Theme theme) {
    final rows = <Widget>[];
    _scrollController.selectedRow = null;
    final width = _menuRowWidth();
    final itemPadding =
        widget.itemPadding ??
        const EdgeInsets.symmetric(horizontal: 1, vertical: 0);
    final bodyMedium = theme.bodyMedium;
    final bodySmall = theme.bodySmall;
    final labelSmall = theme.labelSmall;

    for (var i = 0; i < widget.items.length; i++) {
      final entry = widget.items[i];
      if (entry is PopupMenuDivider<T>) {
        final dividerKey = (
          'divider',
          i,
          width,
          theme.border,
          theme.hasDarkBackground,
        );
        final cachedDivider = _menuRowWidgetCache[dividerKey];
        if (cachedDivider != null) {
          rows.add(cachedDivider);
        } else {
          final divider = Padding(
            padding: EdgeInsets.symmetric(horizontal: 1),
            child: Text(
              '-' * width,
              style: copyStyle(
                bodySmall,
                hasDarkBackground: theme.hasDarkBackground,
              )..foreground(theme.border),
            ),
          );
          _menuRowWidgetCache[dividerKey] = divider;
          rows.add(divider);
        }
        for (var h = 1; h < entry.height; h++) {
          rows.add(SizedBox(height: 1));
        }
        continue;
      }

      if (entry is! PopupMenuItem<T>) continue;
      final selected = i == _highlightedIndex;
      final selectedBg =
          widget.menuSelectedBackground ?? theme.listRowSelectedBackground;
      final selectedFg =
          widget.menuSelectedForeground ?? theme.listRowSelectedForeground;
      final normalFg = widget.menuForeground ?? theme.listRowForeground;
      final foreground = selected ? selectedFg : normalFg;
      final textStyle = copyStyle(
        bodyMedium,
        hasDarkBackground: theme.hasDarkBackground,
      )..foreground(foreground);
      if (!entry.enabled) {
        textStyle.dim();
      }

      final markerStyle = copyStyle(
        labelSmall,
        hasDarkBackground: theme.hasDarkBackground,
      )..foreground(foreground);
      if (selected) markerStyle.bold();
      if (!entry.enabled) markerStyle.dim();

      final checkmark = entry is CheckedPopupMenuItem<T> && entry.checked
          ? 'x'
          : ' ';
      final lineLabel = _menuItemLabel(entry);
      // Value-based key: hosts recreate item objects and style objects
      // on every rebuild, so identity-based keys never hit the cache.
      final rowKey = (
        'row',
        i,
        width,
        selected,
        _usingFloatingOverlay,
        itemPadding,
        selectedBg,
        selectedFg,
        normalFg,
        entry.enabled,
        checkmark,
        lineLabel,
        theme.hasDarkBackground,
      );
      final cachedRow = _menuRowWidgetCache[rowKey];
      if (cachedRow != null) {
        if (selected) _scrollController.selectedRow = cachedRow;
        rows.add(cachedRow);
        continue;
      }

      final row = lineLabel != null
          ? Text(
              _renderedTextMenuLine(
                entry: entry,
                label: lineLabel,
                marker: selected ? '>' : ' ',
                checkmark: checkmark,
                styleKey: (
                  foreground,
                  selected,
                  entry.enabled,
                  theme.hasDarkBackground,
                ),
                textStyle: textStyle,
                markerStyle: markerStyle,
              ),
              softWrap: false,
            )
          : Row(
              gap: 1,
              children: [
                Text(selected ? '>' : ' ', style: markerStyle),
                Text(checkmark, style: markerStyle),
                Expanded(child: _menuItemChild(entry, textStyle)),
              ],
            );

      Widget tile = Container(
        width: width,
        color: selected ? selectedBg : null,
        padding: itemPadding,
        child: row,
      );

      if (entry.enabled && !_usingFloatingOverlay) {
        tile = GestureDetector(
          onTap: () => _selectAt(i),
          onEnter: (_) => _setHighlightedIndex(i),
          child: tile,
        );
      }

      if (selected) _scrollController.selectedRow = tile;
      _menuRowWidgetCache[rowKey] = tile;
      rows.add(tile);
    }

    return rows;
  }

  Widget _menuItemChild(PopupMenuItem<T> item, Style style) {
    if (item.child is! Text) return item.child;
    final label = _menuItemLabel(item);
    if (label == null) return item.child;
    return Text(label, style: style, softWrap: false);
  }

  String? _menuItemLabel(PopupMenuItem<T> item) {
    if (item.child is! Text) return null;
    final text = item.child as Text;
    return text.data;
  }

  String _renderedTextMenuLine({
    required PopupMenuItem<T> entry,
    required String label,
    required String marker,
    required String checkmark,
    required Object styleKey,
    required Style textStyle,
    required Style markerStyle,
  }) {
    final cacheKey = (label, marker, checkmark, styleKey);
    final cached = _renderedTextLineCache[cacheKey];
    if (cached != null) return cached;

    final rendered =
        '${markerStyle.render('$marker $checkmark')} ${textStyle.render(label)}';
    _renderedTextLineCache[cacheKey] = rendered;
    return rendered;
  }

  int _menuRowWidth() {
    final cachedWidth = _cachedMenuRowWidth;
    if (cachedWidth != null) return cachedWidth;
    var width = 8;
    for (final entry in widget.items) {
      if (entry is! PopupMenuItem<T>) continue;
      final labelLength = _menuItemLabelLength(entry);
      width = math.max(width, labelLength + 7);
    }
    _cachedMenuRowWidth = width;
    return width;
  }

  int _menuContentHeight() {
    var height = 0;
    for (final entry in widget.items) {
      if (entry is PopupMenuDivider<T>) {
        height += entry.height;
      } else if (entry is PopupMenuItem<T>) {
        height += 1;
      }
    }
    return math.max(1, height);
  }

  int _menuItemLabelLength(PopupMenuItem<T> item) {
    if (item.child is Text) {
      final data = (item.child as Text).data;
      if (data != null) {
        return math.max(1, Style.visibleLength(data));
      }
    }
    return math.max(1, Style.visibleLength(item.value.toString()));
  }

  @override
  void dispose() {
    _removeFloatingEntry();
    super.dispose();
  }
}

class _PopupMenuFloatingMenu<T> extends StatefulWidget {
  _PopupMenuFloatingMenu({required this.owner});

  final _PopupMenuButtonState<T> owner;

  @override
  State<_PopupMenuFloatingMenu<T>> createState() =>
      _PopupMenuFloatingMenuState<T>();
}

class _PopupMenuFloatingMenuState<T> extends State<_PopupMenuFloatingMenu<T>>
    with AnimationMixin
    implements MouseInputClaimant {
  late final AnimationController _fade;

  @override
  Cmd? handleInit() => _fade.forward(curve: Curves.easeOut);

  @override
  bool claimsMouseInput(HitTestMouseMsg msg) {
    final owner = widget.owner;
    if (!owner._open) return false;
    final event = msg.event;
    if (event.button != MouseButton.left) return false;
    if (event.action != MouseAction.press &&
        event.action != MouseAction.release) {
      return false;
    }
    final menuRect = owner._floatingMenuRect();
    if (menuRect == null) return false;
    final hoveredIndex = owner._menuIndexAtLocal(
      localX: event.x - menuRect.left,
      localY: event.y - menuRect.top,
      menuWidth: menuRect.width,
      menuHeight: menuRect.height,
    );
    return hoveredIndex != null;
  }

  void rebuild() {
    if (!mounted) return;
    setState(() {});
  }

  void _attach(_PopupMenuButtonState<T> owner) {
    owner._floatingMenuState = this;
  }

  void _detach(_PopupMenuButtonState<T> owner) {
    if (identical(owner._floatingMenuState, this)) {
      owner._floatingMenuState = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _fade = createAnimationController(
      duration: const Duration(milliseconds: 120),
    );
    _fade.addListener(() {
      if (mounted) setState(() {});
    });
    _attach(widget.owner);
  }

  @override
  Cmd? didUpdateWidget(covariant _PopupMenuFloatingMenu<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.owner, widget.owner)) {
      _detach(oldWidget.owner);
      _attach(widget.owner);
    }
    return null;
  }

  @override
  Cmd? handleUpdate(Msg msg) {
    final owner = widget.owner;
    if (!owner._open) return null;

    if (msg is HitTestMouseMsg) {
      final menuRect = owner._floatingMenuRect();
      if (menuRect == null) return null;
      final hoveredIndex = owner._menuIndexAtLocal(
        localX: msg.event.x - menuRect.left,
        localY: msg.event.y - menuRect.top,
        menuWidth: menuRect.width,
        menuHeight: menuRect.height,
      );
      final event = msg.event;
      if (event.action == MouseAction.motion) {
        if (hoveredIndex == null) return null;
        return owner._setHighlightedIndex(hoveredIndex);
      }
      if (event.action == MouseAction.release &&
          event.button == MouseButton.left) {
        if (hoveredIndex == null) return null;
        return owner._selectAt(hoveredIndex);
      }
    }

    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Opacity(
      // Floor at 0.01 on the first frame so menu items stay hit-testable
      // and findable while the fade runs.
      opacity: _fade.value.clamp(0.01, 1.0),
      child: widget.owner._buildMenuFrame(context),
    );
  }

  @override
  void dispose() {
    _detach(widget.owner);
    super.dispose();
  }
}

/// Returns the render object to use as the anchor for a popup menu.
RenderObject bestPopupAnchorRenderObject(Element host, RenderObject root) {
  final rootWidth = root.size.width;
  final rootHeight = root.size.height;
  if (rootWidth <= 0 || rootHeight <= 0) return root;

  RenderObject? best;
  for (final candidate in renderObjectsInSubtree(host)) {
    if (identical(candidate, root)) continue;

    final width = candidate.size.width;
    final height = candidate.size.height;
    if (width <= 0 || height <= 0) continue;
    if (height > rootHeight + 0.001) continue;
    if (width >= rootWidth - 0.001) continue;

    if (best == null || width > best.size.width) {
      best = candidate;
    }
  }

  if (best == null) return root;

  // Only switch anchors when the descendant is materially narrower.
  if (rootWidth - best.size.width < 2) return root;
  return best;
}
