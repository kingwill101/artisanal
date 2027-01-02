import 'dart:math' as math;

import 'package:artisanal/style.dart' show Layout, PanelBoxChars;

import '_component_foundation.dart';
import '_picker_scroll_controller.dart';
import 'frame.dart' as widget_frame;

import 'package:artisanal/terminal.dart' as terminal_keys;
import 'package:artisanal/tui.dart' as core;

import 'package:artisanal/runtime.dart';
import 'package:artisanal/style.dart' show Color, Border;

/// A searchable, grouped list displayed in a modal overlay.
///
/// Modeled after VS Code's command palette / Ctrl+P picker. Matching,
/// selection, and the visible window are owned by Artisanal's
/// [core.CommandPaletteController] so TEA and widget hosts rank items identically.
///
/// This widget keeps mouse hit-testing, focus trapping, and theme chrome.
/// Keyboard-only hosts can instead paint [core.renderCommandPaletteBody]
/// through Artisanal's TEA `CommandPaletteOverlay`; sharing that ANSI leaf
/// here would drop pointer targeting and per-row theme styles.
///
/// Supports:
/// - Shared deterministic ranking (exact > prefix > contains > metadata > typo)
/// - Searchable tags, descriptions, and groups
/// - Grouped items with section headers
/// - Keyboard navigation (up/down arrows, enter to select, esc to dismiss)
/// - Mouse click selection
/// - Fully themeable via [CommandPaletteThemeData]
///
/// ```dart
/// CommandPalette(
///   open: _showPalette,
///   title: 'Commands',
///   items: [
///     core.CommandPaletteItem(label: 'Open File', shortcut: 'ctrl+o', group: 'File', tags: ['open', 'load']),
///     core.CommandPaletteItem(label: 'Save', shortcut: 'ctrl+s', group: 'File', tags: ['write', 'persist']),
///     core.CommandPaletteItem(label: 'Find', shortcut: 'ctrl+f', group: 'Edit', tags: ['search']),
///   ],
///   onDismiss: () { setState(() => _showPalette = false); return null; },
///   child: myAppContent,
/// )
/// ```
class CommandPalette extends StatefulWidget {
  CommandPalette({
    required this.child,
    required this.items,
    this.open = false,
    this.title,
    this.hint,
    this.onDismiss,
    this.onSelect,
    this.background,
    this.selectedBackground,
    this.selectedForeground,
    this.border,
    this.borderColor,
    this.width,
    this.maxHeight,
    this.backdropOpacity = 0.6,
    this.previewBuilder,
    this.previewWidth = 44,
    super.key,
  });

  /// Background content shown behind the palette.
  final Widget child;

  /// Available items to display and filter.
  final List<core.CommandPaletteItem> items;

  /// Whether the palette is visible.
  final bool open;

  /// Optional title shown at the top of the palette.
  final String? title;

  /// Placeholder hint text for the search input.
  final String? hint;

  /// Called when the palette should be dismissed (esc key or backdrop tap).
  final CmdCallback? onDismiss;

  /// Called when an item is selected. Receives the selected item.
  final ValueCmdCallback<core.CommandPaletteItem>? onSelect;

  /// Background color override.
  final Color? background;

  /// Background color for the selected item.
  final Color? selectedBackground;

  /// Foreground color for the selected item.
  final Color? selectedForeground;

  /// Border style override.
  final Border? border;

  /// Border color override.
  final Color? borderColor;

  /// Width of the palette in columns.
  final int? width;

  /// Maximum height of the palette in rows.
  final int? maxHeight;

  /// Opacity used to dim the background while open.
  final double backdropOpacity;

  /// Optional preview pane rendered beside the list for the
  /// selected item. Returning null hides the preview for that item.
  final Widget? Function(core.CommandPaletteItem item)? previewBuilder;

  /// Width of the preview pane when [previewBuilder] is provided.
  final int previewWidth;

  @override
  State<CommandPalette> createState() => _CommandPaletteState();

  /// Returns ranked matches for [query] with deterministic scoring and
  /// explainable evidence.
  ///
  /// Public for testing and parity-validation workflows.
  static List<core.CommandPaletteMatch> matchItems(
    List<core.CommandPaletteItem> items,
    String query,
  ) => core.matchCommandPaletteItems(items, query);
}

class _CommandPaletteState extends State<CommandPalette> with AnimationMixin {
  late final core.CommandPaletteController _paletteController;
  late final AnimationController _fade;
  final _listController = PickerScrollController();

  int get _selectedIndex => _paletteController.selectedIndex;
  set _selectedIndex(int value) => _paletteController.selectedIndex = value;

  List<core.CommandPaletteItem> get _filteredItems =>
      _paletteController.filteredItems;

  @override
  void initState() {
    super.initState();
    _paletteController = core.CommandPaletteController(items: widget.items);
    _fade = createAnimationController(
      value: widget.open ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 120),
    );
    _fade.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  Cmd? didUpdateWidget(CommandPalette oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.items, widget.items)) {
      _paletteController.updateItems(widget.items);
    }
    if (!oldWidget.open && widget.open) {
      final cmd = _fade.forward(from: 0.0);
      if (_fade.isAnimating) schedule(cmd);
      return null;
    }
    // No reverse on close: the dialog unmounts immediately when open
    // flips false, so a reverse would only leave in-flight tick state
    // behind (which also delays focus restoration after the trap pops).
    if (oldWidget.open && !widget.open) {
      _fade.stop();
      return null;
    }
    return null;
  }

  void _onSearchChanged(String value) {
    setState(() {
      _paletteController.updateQuery(value);
      _listController.jumpTo(0);
    });
  }

  void _setSelectedIndex(int nextIndex) {
    if (_filteredItems.isEmpty) {
      _selectedIndex = 0;
      return;
    }

    _paletteController.selectIndex(nextIndex);
    // The measured selected row (assigned in build) drives the reveal on
    // the next layout, including any group headers above it.
    _listController.revealSelection();
  }

  Cmd? _highlightHoveredIndex(int index) {
    final items = _filteredItems;
    if (index < 0 || index >= items.length) return null;
    if (_selectedIndex == index) return null;
    setState(() {
      _selectedIndex = index;
      _listController.revealSelection();
    });
    return Cmd.none();
  }

  Cmd? _selectCurrent() {
    final items = _filteredItems;
    if (_selectedIndex >= 0 && _selectedIndex < items.length) {
      final item = items[_selectedIndex];
      if (widget.onSelect != null) return widget.onSelect!(item) ?? Cmd.none();
      if (item.onSelect != null) return item.onSelect!() ?? Cmd.none();
      return Cmd.none();
    }
    return Cmd.none();
  }

  Cmd? _handleKey(KeyMsg msg) {
    final key = msg.key;

    // Escape dismisses
    if (key.type == terminal_keys.KeyType.escape) {
      return widget.onDismiss?.call() ?? Cmd.none();
    }

    // Enter selects
    if (key.type == terminal_keys.KeyType.enter) {
      return _selectCurrent();
    }

    // Arrow navigation
    if (key.type == terminal_keys.KeyType.up) {
      setState(() {
        if (_filteredItems.isNotEmpty) {
          _setSelectedIndex(_selectedIndex - 1);
        }
      });
      return Cmd.none();
    }
    if (key.type == terminal_keys.KeyType.down) {
      setState(() {
        if (_filteredItems.isNotEmpty) {
          _setSelectedIndex(_selectedIndex + 1);
        }
      });
      return Cmd.none();
    }

    // Keep focus trapped while open: consume modified and focus-nav keys.
    if (key.ctrl || key.alt || key.type == terminal_keys.KeyType.tab) {
      return Cmd.none();
    }

    return null;
  }

  @override
  Cmd? handleIntercept(Msg msg) {
    if (!widget.open) return null;
    if (msg is KeyMsg) return _handleKey(msg);
    return null;
  }

  @override
  Cmd? handleUpdate(Msg msg) {
    if (!widget.open) return null;
    if (msg is MouseMsg) return Cmd.none();
    return null;
  }

  @override
  Widget build(BuildContext context) {
    // Always keep a stable Stack so [child] (often a Navigator) is never
    // remounted when the palette opens/closes.
    final theme = ThemeScope.of(context);
    final cpTheme = theme.commandPaletteTheme;
    final media = MediaQuery.of(context);

    final bg = widget.background ?? cpTheme?.background ?? theme.surface;
    final fg = cpTheme?.foreground ?? theme.onSurface;
    final selBg =
        widget.selectedBackground ??
        cpTheme?.selectedBackground ??
        theme.listRowSelectedBackground;
    final selFg =
        widget.selectedForeground ??
        cpTheme?.selectedForeground ??
        theme.listRowSelectedForeground;
    final headerFg = cpTheme?.headerForeground ?? theme.muted;
    final shortcutFg = cpTheme?.shortcutForeground ?? theme.muted;
    final searchBg = cpTheme?.searchBackground ?? theme.background;
    final bdr = widget.border ?? cpTheme?.border;
    final bdrColor = widget.borderColor ?? cpTheme?.borderColor ?? theme.border;
    final paletteWidth =
        widget.width ??
        cpTheme?.width ??
        math.min(60, media.size.width.toInt() - 4);
    final maxH =
        widget.maxHeight ?? cpTheme?.maxHeight ?? media.size.height.toInt() - 6;

    final items = _filteredItems;
    final headerStyle =
        copyStyle(theme.labelSmall, hasDarkBackground: theme.hasDarkBackground)
          ..foreground(headerFg)
          ..bold();
    final normalStyle = copyStyle(
      theme.bodyMedium,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(fg);
    final selectedStyle =
        copyStyle(theme.bodyMedium, hasDarkBackground: theme.hasDarkBackground)
          ..foreground(selFg)
          ..bold();
    final shortcutStyle = copyStyle(
      theme.labelSmall,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(shortcutFg);
    final selectedShortcutStyle = copyStyle(
      theme.labelSmall,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(theme.listRowSelectedMutedForeground);

    // Build grouped item list
    final rows = <Widget>[];
    _listController.selectedRow = null;
    String? lastGroup;

    for (var i = 0; i < items.length; i++) {
      final item = items[i];

      // Section header
      if (item.group != null && item.group != lastGroup) {
        lastGroup = item.group;
        if (rows.isNotEmpty) {
          rows.add(SizedBox(height: 1));
        }
        rows.add(
          Padding(
            padding: const EdgeInsets.only(left: 3, right: 3),
            child: Text(item.group!, style: headerStyle),
          ),
        );
      }

      // Item row
      final isSelected = i == _selectedIndex;
      final itemStyle = isSelected ? selectedStyle : normalStyle;
      final itemShortcutStyle = isSelected
          ? selectedShortcutStyle
          : shortcutStyle;

      // Allocate the row label-first: the label is the primary scan
      // target, so it gets its natural width (ellipsized only when
      // the row itself cannot hold it) and the description takes
      // whatever remains, ellipsizing — or hiding when fewer than
      // four cells remain — instead of starving the label to a stub
      // like "Sea" while a long description renders in full.
      // Row padding (3+3) + list container padding (1+1) + frame border.
      final innerWidth = paletteWidth.toInt() - 8 - (bdr == null ? 0 : 2);
      final shortcutWidth = item.shortcut == null
          ? 0
          : Layout.visibleLength(item.shortcut!) + 2;
      final hasDescription =
          item.description != null && item.description!.isNotEmpty;
      final descriptionWidth = hasDescription
          ? Layout.visibleLength(item.description!) + 1
          : 0;
      final labelNatural = Layout.visibleLength(item.label);
      final labelMaxAvailable = innerWidth - shortcutWidth;
      final labelBudget = math.max(
        0,
        math.min(labelNatural, labelMaxAvailable),
      );
      final labelMaxWidth = labelBudget > 3 ? labelBudget : null;
      final descBudget = labelMaxAvailable - labelBudget - 1;
      final showDescription = hasDescription && descBudget >= 4;

      Widget row = Row(
        children: [
          Expanded(
            child: Text(
              item.label,
              style: itemStyle,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              maxWidth: labelMaxWidth,
            ),
          ),
          if (showDescription)
            SizedBox(
              // Explicit bound (not Flexible, which would reserve half
              // the row even for a one-character description).
              width: math.min(descriptionWidth, descBudget + 1).toDouble(),
              child: Padding(
                padding: const EdgeInsets.only(left: 1),
                child: Text(
                  item.description!,
                  style: itemShortcutStyle,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  maxWidth: descBudget > 3 ? descBudget : null,
                ),
              ),
            ),
          if (item.shortcut != null)
            Padding(
              padding: const EdgeInsets.only(left: 2),
              child: Text(
                item.shortcut!,
                style: itemShortcutStyle,
                softWrap: false,
              ),
            ),
        ],
      );

      row = GestureDetector(
        onEnter: (_) => _highlightHoveredIndex(i),
        onTap: () {
          setState(() => _selectedIndex = i);
          return _selectCurrent();
        },
        child: Container(
          color: isSelected ? selBg : null,
          padding: const EdgeInsets.only(left: 3, right: 3),
          child: row,
        ),
      );

      if (isSelected) _listController.selectedRow = row;
      rows.add(row);
    }

    final selectedItem = items.isEmpty
        ? null
        : items[_selectedIndex.clamp(0, items.length - 1)];
    final previewWidget = widget.previewBuilder != null && selectedItem != null
        ? widget.previewBuilder!(selectedItem)
        : null;

    // Build the palette dialog
    final titleRow = widget.title != null
        ? Row(
            children: [
              Expanded(
                child: Text(
                  widget.title!,
                  style:
                      copyStyle(
                          theme.titleSmall,
                          hasDarkBackground: theme.hasDarkBackground,
                        )
                        ..foreground(fg)
                        ..bold(),
                ),
              ),
              Text(
                'esc',
                style: copyStyle(
                  theme.labelSmall,
                  hasDarkBackground: theme.hasDarkBackground,
                )..foreground(theme.muted),
              ),
            ],
          )
        : null;

    final reservedRows = (titleRow != null ? 5 : 3);
    final availableListRows = math.max(3, maxH - reservedRows);
    final listHeight = math.max(
      3,
      math.min(rows.length + 1, availableListRows),
    );

    final listBody = rows.isEmpty
        ? Padding(
            padding: const EdgeInsets.only(left: 3, right: 3),
            child: Text(
              'No results found',
              style: copyStyle(
                theme.bodySmall,
                hasDarkBackground: theme.hasDarkBackground,
              )..foreground(theme.muted),
            ),
          )
        : SingleChildScrollView(
            controller: _listController,
            handleKeys: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: rows,
            ),
          );

    // FocusScope trap (via Modal) + autofocus so search steals from prompt.
    final dialog = ClipRect(
      child: SizedBox(
        width:
            paletteWidth +
            (previewWidget == null ? 0 : widget.previewWidth + 1),
        child: Container(
          color: bg,
          child: widget_frame.Frame(
            border: bdr,
            borderColor: bdrColor,
            padding: const EdgeInsets.only(top: 1, bottom: 1),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (titleRow != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 4, right: 4),
                    child: titleRow,
                  ),
                SizedBox(height: 1),
                Padding(
                  padding: const EdgeInsets.only(left: 4, right: 4),
                  child: Container(
                    color: searchBg,
                    padding: const EdgeInsets.only(left: 1, right: 1),
                    child: TextField(
                      focusId: 'command-palette-search',
                      prompt: '',
                      placeholder: widget.hint ?? 'Search',
                      onChanged: _onSearchChanged,
                      autofocus: true,
                    ),
                  ),
                ),
                SizedBox(height: 1),
                if (previewWidget == null)
                  SizedBox(
                    height: listHeight,
                    child: Container(
                      color: bg,
                      padding: const EdgeInsets.only(left: 1, right: 1),
                      child: listBody,
                    ),
                  )
                else
                  SizedBox(
                    height: listHeight,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Container(
                            color: bg,
                            padding: const EdgeInsets.only(left: 1, right: 1),
                            child: listBody,
                          ),
                        ),
                        Text(PanelBoxChars.single.vertical),
                        SizedBox(
                          width: widget.previewWidth,
                          child: previewWidget,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        Opacity(
          opacity: (1.0 - widget.backdropOpacity * _fade.value).clamp(0.2, 1.0),
          child: IgnorePointer(ignoring: widget.open, child: widget.child),
        ),
        if (widget.open) ...[
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            bottom: 0,
            child: GestureDetector(
              onTap: () => widget.onDismiss?.call(),
              child: Container(),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            bottom: 0,
            child: Center(
              child: FocusScope(
                isTrapped: true,
                child: Opacity(
                  opacity: _fade.value.clamp(0.01, 1.0),
                  child: dialog,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
