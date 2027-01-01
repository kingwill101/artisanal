import 'package:artisanal/style.dart';
import 'package:artisanal/tui.dart';

/// A selection demo built on [CollectionBehavior], [ListNavigationBehavior],
/// and a controlled [SelectionBehavior] host.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/selection_demo.dart
/// ```
///
/// The headless [SelectionModel] projects grouped rows through
/// [CollectionBehavior] (section headers and separators are drawable but not
/// navigable), moves the highlight with [ListNavigationBehavior] (disabled rows
/// are skipped), and stages every selection change through a controlled
/// [SelectionBehavior]. The host owns the committed selection: behavior
/// proposals arrive through [SelectionChangedMsg] and only become visible after
/// the host applies them with [SelectionModel.commitPendingSelection] or
/// `setSelectedKeys`.
///
/// Keys:
/// - `↑`/`↓` or `k`/`j`: move the highlight
/// - `space`: toggle the highlighted item
/// - `shift+space`: extend the range from the anchor to the highlighted item
/// - `a`: select all enabled items (respects the cardinality cap)
/// - `c`: clear the selection
/// - `m`: toggle single/multiple selection mode
/// - `enter`: activate the highlighted item
/// - `q` or `ctrl+c`: quit
Future<void> main() async {
  await runProgram(
    SelectionDemoModel(),
    legacyOptions: const ProgramOptions(altScreen: true),
  );
}

/// One selectable row in the selection demo.
final class SelectionEntry {
  /// Creates an entry.
  const SelectionEntry({
    required this.id,
    required this.label,
    required this.group,
    this.enabled = true,
  });

  /// Stable selection key.
  final String id;

  /// Display label.
  final String label;

  /// Group key used for section headers and separators.
  final String group;

  /// Whether the row can be highlighted and selected.
  final bool enabled;
}

/// Deterministic demo entries with groups and a disabled row.
const List<SelectionEntry> selectionEntries = <SelectionEntry>[
  SelectionEntry(id: 'apple', label: 'Apple', group: 'fruit'),
  SelectionEntry(id: 'banana', label: 'Banana', group: 'fruit'),
  SelectionEntry(id: 'cherry', label: 'Cherry', group: 'fruit'),
  SelectionEntry(id: 'carrot', label: 'Carrot', group: 'veg'),
  SelectionEntry(id: 'celery', label: 'Celery', group: 'veg', enabled: false),
  SelectionEntry(id: 'daikon', label: 'Daikon', group: 'veg'),
  SelectionEntry(id: 'oats', label: 'Oats', group: 'grain'),
  SelectionEntry(id: 'quinoa', label: 'Quinoa', group: 'grain'),
];

/// TEA wrapper around the headless [SelectionModel].
final class SelectionDemoModel implements Model {
  /// Creates the demo model, optionally wrapping an existing [SelectionModel].
  SelectionDemoModel({SelectionModel? selection})
    : selection = selection ?? SelectionModel();

  /// Headless selection state.
  final SelectionModel selection;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case final KeyMsg keyMsg:
        if (selection.handleKey(keyMsg)) return (this, Cmd.quit());
      case WindowSizeMsg():
        break;
      case _:
        break;
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: selection.fallbackText(),
    windowTitle: 'Artisanal selection demo',
    paint: (frame) => frame.render(SelectionFrame(selection), frame.area),
  );
}

/// Headless selection state for the demo.
///
/// Nothing here touches a terminal, timer, or wall clock; tests drive
/// [handleKey] and the controlled selection methods directly.
final class SelectionModel {
  /// Creates a selection model over [entries].
  SelectionModel({
    List<SelectionEntry>? entries,
    SelectionMode mode = SelectionMode.multiple,
    this.maxSelected = defaultMaxSelected,
  }) {
    _mode = mode;
    final source = ListSourceAdapter<SelectionEntry>(
      entries ?? selectionEntries,
      keyOf: (entry, _) => entry.id,
      labelOf: (entry, _) => entry.label,
      isEnabledOf: (entry, _) => entry.enabled,
    );
    _collection = CollectionBehavior<SelectionEntry>(
      source: source,
      groupOf: (_, entry) => entry.group,
      headerOf: (group) => switch (group) {
        'fruit' => 'Fruits',
        'veg' => 'Vegetables',
        'grain' => 'Grains',
        _ => null,
      },
      separatorBetweenGroups: true,
      separatorText: '---',
    );
    _navigation = ListNavigationBehavior<SelectionEntry>(
      source: _collection,
      pageSize: 5,
    );
    _selection = _createSelection(const <Object>[]);
  }

  /// Default multiple-selection cardinality cap.
  static const int defaultMaxSelected = 6;

  /// Maximum number of selected items in multiple mode.
  final int maxSelected;

  final _SelectionBehaviorContext _context = const _SelectionBehaviorContext();

  late final CollectionBehavior<SelectionEntry> _collection;
  late final ListNavigationBehavior<SelectionEntry> _navigation;
  late SelectionBehavior<SelectionEntry> _selection;
  SelectionMode _mode = SelectionMode.multiple;
  List<Object> _committedKeys = const <Object>[];
  SelectionChangedMsg<SelectionEntry>? _pendingProposal;
  SelectionEntry? _lastActivated;

  /// Collection projection including headers and separators.
  CollectionBehavior<SelectionEntry> get collection => _collection;

  /// Keyboard navigation behavior over the collection's item projection.
  ListNavigationBehavior<SelectionEntry> get navigation => _navigation;

  /// Controlled selection behavior; its internal selection only changes when
  /// the host commits a proposal with `setSelectedKeys`.
  SelectionBehavior<SelectionEntry> get selection => _selection;

  /// Current selection cardinality mode.
  SelectionMode get mode => _mode;

  /// Highlighted item index in the collection's item index space, or `-1`.
  int get highlightIndex => _navigation.highlightIndex;

  /// Highlighted stable key, or `null` when no row is enabled.
  Object? get highlightKey => _navigation.highlightKey;

  /// Highlighted entry, or `null` when no row is enabled.
  SelectionEntry? get highlightedEntry => _navigation.highlightedItem;

  /// Drawable rows including section headers, items, and separators.
  List<CollectionRow<SelectionEntry>> get rows => _collection.rows;

  /// Committed selection keys owned by the host, in source order.
  List<Object> get committedKeys => _committedKeys;

  /// Proposal waiting for the host to commit, or `null` when caught up.
  SelectionChangedMsg<SelectionEntry>? get pendingProposal => _pendingProposal;

  /// Last item activated with Enter, or `null` before any activation.
  SelectionEntry? get lastActivated => _lastActivated;

  /// Number of committed selected keys.
  int get selectedCount => _committedKeys.length;

  SelectionBehavior<SelectionEntry> _createSelection(
    Iterable<Object?> initialSelectedKeys,
  ) {
    return SelectionBehavior<SelectionEntry>(
      source: _collection,
      mode: _mode,
      maxSelected: maxSelected,
      initialSelectedKeys: initialSelectedKeys,
      controlled: true,
      activeIndex: () => _navigation.highlightIndex,
      onSelectionChanged: (proposal) {
        _pendingProposal = proposal;
      },
    );
  }

  /// Applies the staged proposal to the committed host selection and echoes it
  /// back into the controlled behavior.
  bool commitPendingSelection() {
    final proposal = _pendingProposal;
    if (proposal == null) return false;
    _pendingProposal = null;
    _committedKeys = List<Object>.unmodifiable(proposal.keys);
    _selection.setSelectedKeys(proposal.keys);
    return true;
  }

  /// Toggles the highlighted item through the controlled behavior and commits
  /// the resulting proposal.
  bool toggleHighlighted() {
    final index = _navigation.highlightIndex;
    if (index < 0) return false;
    final changed = _selection.toggleIndex(index);
    if (changed) commitPendingSelection();
    return changed;
  }

  /// Extends the selection from the anchor to the highlighted item and commits
  /// the resulting proposal.
  bool extendToHighlighted() {
    final index = _navigation.highlightIndex;
    if (index < 0) return false;
    final changed = _selection.extendToIndex(index);
    if (changed) commitPendingSelection();
    return changed;
  }

  /// Selects all enabled items (multiple mode) and commits the proposal.
  bool selectAll() {
    final changed = _selection.selectAll();
    if (changed) commitPendingSelection();
    return changed;
  }

  /// Clears the selection and commits the proposal.
  bool clearSelection() {
    final changed = _selection.clear();
    if (changed) commitPendingSelection();
    return changed;
  }

  /// Switches between single and multiple selection, preserving committed keys
  /// up to the new cardinality limit.
  void setMode(SelectionMode mode) {
    if (mode == _mode) return;
    _mode = mode;
    _selection.dispose();
    _selection = _createSelection(_committedKeys);
    _committedKeys = List<Object>.unmodifiable(_selection.selectedKeys);
    _pendingProposal = null;
  }

  /// Handles one key event; returns `true` when the app should quit.
  bool handleKey(KeyMsg msg) {
    final key = msg.key;
    if (key.isRelease) return false;
    if (_isCtrlC(key)) return true;
    if (_isPlainRune(key, 0x71)) return true; // q
    if (_isPlainRune(key, 0x6d)) {
      setMode(
        _mode == SelectionMode.multiple
            ? SelectionMode.single
            : SelectionMode.multiple,
      );
      return false;
    }
    if (_isPlainRune(key, 0x61)) {
      selectAll();
      return false;
    }
    if (_isPlainRune(key, 0x63)) {
      clearSelection();
      return false;
    }

    final navigationResult = _navigation.onKey(msg, _context);
    if (navigationResult is Handled) {
      _applyEffects(navigationResult.effects);
      return false;
    }
    final selectionResult = _selection.onKey(msg, _context);
    if (selectionResult is Handled) {
      _applyEffects(selectionResult.effects);
    }
    return false;
  }

  void _applyEffects(List<BehaviorEffect> effects) {
    for (final effect in effects) {
      if (effect is! Emit) continue;
      final message = effect.message;
      if (message is SelectionChangedMsg<SelectionEntry>) {
        _pendingProposal = message;
        commitPendingSelection();
      } else if (message is ListActivatedMsg<SelectionEntry>) {
        _lastActivated = message.item;
      }
    }
  }

  /// One text line per drawable row: headers, items, and separators.
  List<String> renderRows() {
    final lines = <String>[];
    for (final row in rows) {
      switch (row.kind) {
        case CollectionRowKind.header:
          lines.add('## ${row.text}');
        case CollectionRowKind.separator:
          lines.add(row.text.isEmpty ? '---' : row.text);
        case CollectionRowKind.item:
          final highlight = row.sourceIndex == highlightIndex;
          final selected = _committedKeys.contains(row.key);
          final cursor = highlight ? '>' : ' ';
          final mark = selected ? '[x]' : '[ ]';
          final disabled = row.enabled ? '' : ' (disabled)';
          lines.add('$cursor $mark ${row.text}$disabled');
      }
    }
    return lines;
  }

  /// Plain-text fallback and visible row representation.
  List<String> renderLines() {
    final lines = <String>[
      'SELECTION DEMO   mode=${_mode.name}   '
          'selected=${_committedKeys.length}/${_collection.length}   '
          'max=$maxSelected',
      'highlight: ${highlightedEntry?.label ?? '(none)'}   '
          'anchor: ${_selection.anchorKey ?? '(none)'}',
      '',
      ...renderRows(),
      '',
      'selected: ${_committedKeys.isEmpty ? '(none)' : _committedKeys.join(', ')}',
    ];
    if (_lastActivated != null) {
      lines.add('activated: ${_lastActivated!.label}');
    }
    lines.add(
      '↑/↓ move   space toggle   shift+space range   a all   c clear   '
      'm mode   enter activate   q quit',
    );
    return lines;
  }

  /// Plain-text fallback for non-frame renderers.
  String fallbackText() => renderLines().join('\n');
}

/// Frame renderer for [SelectionFrame] / [SelectionModel].
final class SelectionFrame implements FrameRenderable {
  /// Creates a frame renderer for [model].
  const SelectionFrame(this.model);

  /// Model being rendered.
  final SelectionModel model;

  @override
  void render(Frame frame, FrameArea area) {
    if (area.width <= 0 || area.height <= 0) return;
    final sections = FrameLayout.vertical(area, const [
      FrameLength(2),
      FrameFill(),
      FrameLength(2),
    ]);
    final header = sections[0];
    final list = sections[1];
    final footer = sections[2];

    final title = 'SELECTION DEMO';
    final status =
        'mode=${model.mode.name}  selected=${model.selectedCount}'
        '/${model.collection.length}  max=${model.maxSelected}';
    frame.write(
      Style().foreground(Colors.cyan).bold().render(_clip(title, header.width)),
      target: header,
      wrap: false,
    );
    if (header.height > 1) {
      final info = Style()
          .foreground(Colors.gray)
          .render(_clip(status, header.width));
      frame.write(
        info,
        target: FrameArea(header.x, header.y + 1, header.width, 1),
        wrap: false,
      );
    }

    final rows = model.renderRows().take(list.height).toList();
    for (var line = 0; line < list.height; line++) {
      final text = line < rows.length ? rows[line] : '';
      final isSelected = text.startsWith('>') && text.contains('[x]');
      final isHighlighted = text.startsWith('>');
      final isHeader = text.startsWith('## ');
      final isSeparator = text == '---';
      Style style;
      if (isSelected) {
        style = Style().foreground(Colors.black).background(Colors.cyan).bold();
      } else if (isHighlighted) {
        style = Style().foreground(Colors.yellow).bold();
      } else if (isHeader) {
        style = Style().foreground(Colors.yellow).bold();
      } else if (isSeparator) {
        style = Style().foreground(Colors.gray);
      } else if (text.contains('(disabled)')) {
        style = Style().foreground(Colors.gray);
      } else {
        style = Style();
      }
      frame.write(
        style.render(_clip(text, list.width)),
        target: FrameArea(list.x, list.y + line, list.width, 1),
        wrap: false,
      );
    }

    final selectedText =
        'selected: ${model.committedKeys.isEmpty ? '(none)' : model.committedKeys.join(', ')}';
    final activated = model.lastActivated == null
        ? ''
        : '   activated: ${model.lastActivated!.label}';
    final footerStyle = Style().foreground(Colors.gray);
    frame.write(
      footerStyle.render(_clip('$selectedText$activated', footer.width)),
      target: footer,
      wrap: false,
    );
    if (footer.height > 1) {
      frame.write(
        footerStyle.render(
          _clip(
            '↑/↓ move  space toggle  shift+space range  a all  c clear  '
            'm mode  enter activate  q quit',
            footer.width,
          ),
        ),
        target: FrameArea(footer.x, footer.y + 1, footer.width, 1),
        wrap: false,
      );
    }
  }

  String _clip(String text, int width) {
    if (width <= 0) return '';
    final runes = text.runes.toList(growable: false);
    if (runes.length <= width) return text.padRight(width);
    return String.fromCharCodes(runes.take(width)).padRight(width);
  }
}

bool _isCtrlC(Key key) =>
    key.ctrl && key.runes.length == 1 && key.runes.first == 0x63;

bool _isPlainRune(Key key, int rune) =>
    !key.ctrl &&
    !key.alt &&
    !key.meta &&
    !key.hyper &&
    !key.superKey &&
    key.runes.length == 1 &&
    key.runes.first == rune;

/// Minimal behavior host context for the TEA model.
final class _SelectionBehaviorContext implements BehaviorContext {
  const _SelectionBehaviorContext();

  @override
  String get ownerId => 'selection-demo';

  @override
  bool get isFocused => true;

  @override
  BehaviorLayout? get layout => null;

  @override
  void requestRebuild() {}

  @override
  void requestRepaint() {}

  @override
  void capturePointer() =>
      throw UnsupportedError('selection demo has no pointer capture');

  @override
  void releasePointer() =>
      throw UnsupportedError('selection demo has no pointer capture');

  @override
  LayerHost? get layerHost => null;

  @override
  void pushLayer(Object layer) =>
      throw UnsupportedError('selection demo has no behavior layers');

  @override
  void popLayer(Object layer) =>
      throw UnsupportedError('selection demo has no behavior layers');

  @override
  String? get currentFocus =>
      throw UnsupportedError('selection demo has no focus registry');

  @override
  bool requestFocus(String focusId) =>
      throw UnsupportedError('selection demo has no focus registry');

  @override
  bool restoreFocus(String? focusId) =>
      throw UnsupportedError('selection demo has no focus registry');

  @override
  void emit(Msg message) {}

  @override
  void run(Cmd command) {}
}
