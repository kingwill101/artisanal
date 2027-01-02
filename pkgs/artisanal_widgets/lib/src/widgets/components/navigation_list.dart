import 'package:artisanal/runtime.dart';

import '_component_foundation.dart';
import 'widget_behavior_context.dart';

/// Kind of row rendered by a [NavigationList].
///
/// Item rows come from [NavigationList.items]; header and separator rows are
/// structural rows projected by grouped mode and are never focusable,
/// highlightable, or selectable.
enum NavigationListRowKind {
  /// A row backed by an entry in [NavigationList.items].
  item,

  /// A section header emitted before a group's first item.
  header,

  /// A separator emitted between content rows.
  separator,
}

/// Read-only facts about one row of a [NavigationList].
///
/// Base class of [NavigationListItemSpec], which adds the item-specific facts
/// for item rows. Header and separator builders receive a plain row spec with
/// the structural facts ([kind], [label], [group], [groupLabel]).
class NavigationListRowSpec {
  /// Creates a row spec snapshot.
  const NavigationListRowSpec({
    required this.kind,
    required this.label,
    this.group,
    this.groupLabel,
  });

  /// Creates a section header row spec with [label].
  const NavigationListRowSpec.header(String label, {Object? group})
    : this(
        kind: NavigationListRowKind.header,
        label: label,
        group: group,
        groupLabel: label,
      );

  /// Creates a separator row spec with optional [label] text.
  const NavigationListRowSpec.separator({String label = ''})
    : this(kind: NavigationListRowKind.separator, label: label);

  /// Row kind.
  final NavigationListRowKind kind;

  /// Display text: item label, header label, or separator text.
  ///
  /// For item rows this is the label resolved from [NavigationList.labelOf],
  /// or `item.toString()`. Typeahead matches this label and
  /// [NavigationList.keywordsOf] regardless of what a builder draws.
  final String label;

  /// Group key for the row's section, or `null` when ungrouped.
  ///
  /// Item rows carry the value [NavigationList.groupOf] returned for the item;
  /// header rows carry the key passed to [NavigationList.headerOf]. Separator
  /// rows are ungrouped.
  final Object? group;

  /// Header label of the row's section, or `null` when the row has no header.
  ///
  /// For a header row this equals [label]. For an item row it is the text of
  /// the header emitted for its section (or `null` when ungrouped or the
  /// header was omitted). Separator rows have no header label.
  final String? groupLabel;

  /// Whether this row is an item row.
  bool get isItem => kind == NavigationListRowKind.item;

  /// Whether this row is a section header.
  bool get isHeader => kind == NavigationListRowKind.header;

  /// Whether this row is a separator.
  bool get isSeparator => kind == NavigationListRowKind.separator;
}

/// Read-only facts about one item row of a [NavigationList].
///
/// Passed to [NavigationList.itemBuilder] for each item on every build.
/// Header and separator rows receive [NavigationListRowSpec] instead. Item rows
/// inherit [kind] ([NavigationListRowKind.item]),
/// [isItem]/[isHeader]/[isSeparator], [label], [group], and [groupLabel] from
/// [NavigationListRowSpec]. The spec reflects the list's current state; do not
/// cache it across frames.
class NavigationListItemSpec<T> extends NavigationListRowSpec {
  /// Creates an item row spec snapshot.
  ///
  /// [group] and [groupLabel] are optional so code that constructed specs
  /// before grouped mode existed keeps compiling unchanged; they default to
  /// `null` (ungrouped).
  const NavigationListItemSpec({
    required this.item,
    required this.index,
    required super.label,
    required this.enabled,
    required this.highlighted,
    required this.selected,
    required this.focused,
    super.group,
    super.groupLabel,
  }) : super(kind: NavigationListRowKind.item);

  /// The source item at [index].
  final T item;

  /// Zero-based position in [NavigationList.items].
  final int index;

  /// Whether this item can be highlighted, activated, and selected.
  ///
  /// Disabled rows are skipped by navigation and refused by behavior-owned
  /// selection.
  final bool enabled;

  /// Whether the navigation behavior's highlight cursor is on this row.
  ///
  /// Highlight and selection are independent: the cursor can sit on an
  /// unselected row, and a row can stay selected while the cursor moves away.
  final bool highlighted;

  /// Whether this row is selected.
  ///
  /// When [NavigationList.selectionMode] is [NavigationSelectionMode.none],
  /// this preserves the F1 active-value marker: the item equals the non-null
  /// [NavigationList.value], or the internally updated uncontrolled value
  /// seeded by [NavigationList.defaultValue] and changed by activation.
  ///
  /// When selection is enabled, this reflects `SelectionBehavior` membership
  /// (Space toggles, Shift+Space extends the range) and is independent of
  /// [NavigationList.value] and activation.
  final bool selected;

  /// Whether the list currently owns keyboard focus.
  ///
  /// Focus belongs to the list as a whole, not to an individual row.
  final bool focused;

  /// Whether this item is disabled (`!enabled`).
  bool get disabled => !enabled;
}

/// Builds the row body for one [NavigationList] item.
///
/// The builder controls drawing only. Interaction stays in [NavigationList]
/// and its hosted behaviors ([ListNavigationBehavior] and, when enabled,
/// `SelectionBehavior`): highlight movement, typeahead, disabled skipping,
/// focus, activation and selection proposals, and item order cannot be changed
/// by returning a different widget. See [NavigationList.itemBuilder] for the
/// full contract.
typedef NavigationListItemBuilder<T> = Widget Function(
  BuildContext context,
  NavigationListItemSpec<T> spec,
);

/// Builds the row body for one structural header or separator of a
/// [NavigationList].
///
/// The builder controls drawing only. Interaction stays in [NavigationList]:
/// structural rows are never focusable, highlightable, or selectable, and
/// their order and presence come from the grouped projection
/// ([NavigationList.groupOf], [NavigationList.headerOf],
/// [NavigationList.separatorBetweenGroups], [NavigationList.separatorAfter]).
/// See [NavigationList.headerBuilder] and [NavigationList.separatorBuilder]
/// for the full contract.
typedef NavigationListRowBuilder = Widget Function(
  BuildContext context,
  NavigationListRowSpec spec,
);

/// Selection cardinality for [NavigationList].
///
/// [none] is the default and preserves the F1 active-value contract exactly:
/// [NavigationList.value]/[NavigationList.defaultValue] drive
/// [NavigationListItemSpec.selected], and Space is not consumed by selection.
/// [single] and [multiple] host a `SelectionBehavior` over the same internal
/// `ListSource` as [ListNavigationBehavior]: Space toggles the highlighted row
/// and Shift+Space extends the range from the selection anchor, while Enter
/// keeps activating the highlighted row through [NavigationList.onChanged].
enum NavigationSelectionMode {
  /// No behavior-owned membership selection; the active-value marker only.
  none,

  /// At most one item is selected; selecting another replaces the selection.
  single,

  /// Multiple items may be selected.
  multiple,
}

/// A minimal controlled/uncontrolled list driven by
/// [ListNavigationBehavior] with optional selection hosted by
/// `SelectionBehavior`.
///
/// The shared navigation behavior owns highlight mechanics (arrows, home/end,
/// paging, typeahead, disabled skipping). Activation of the highlighted item
/// is proposed through [onChanged] (Enter): controlled when [value] is
/// non-null, uncontrolled via [defaultValue] when [value] is null. In the
/// default [NavigationSelectionMode.none] mode, the selected marker reflects
/// that active value and the F1 contract is unchanged.
///
/// [selectionMode] enables behavior-owned selection over the same internally
/// built `ListSource`: Space toggles the highlighted row and Shift+Space
/// extends the range from the selection anchor, skipping disabled rows.
/// Selection is controlled when [selectedValues] is non-null (the host accepts
/// proposals by rebuilding with new [selectedValues]) and uncontrolled
/// otherwise, seeded once by [initialSelectedValues]. Enter activation stays
/// independent: it proposes through [onChanged] without changing selection,
/// and while selection is enabled [NavigationListItemSpec.selected] reflects
/// `SelectionBehavior` membership rather than [value] equality. Space and
/// Shift+Space are owned by `SelectionBehavior`; all other keys (including
/// Enter) bubble to [ListNavigationBehavior].
///
/// Selection uses the shared source keys from [keyOf] (defaulting to the row
/// index). Pass a stable [keyOf] so highlight and selection survive item list
/// updates, reorders, and temporary removal from [items]. Without [keyOf], the
/// shared source keys are row indices; uncontrolled selection re-anchors its
/// selected values to their new indices when [items] changes, and controlled
/// selection re-maps [selectedValues] on every update (absent values have no
/// key to preserve).
///
/// Rows draw a default marker + label unless [itemBuilder] replaces the row
/// body while keeping the behavior-owned interaction intact.
///
/// **Grouped mode:** supplying [groupOf] wraps the internal `ListSource` in a
/// `CollectionBehavior` projection. Consecutive items sharing a group key form
/// a section, [headerOf] supplies section header text, and
/// [separatorBetweenGroups]/[separatorAfter] insert separators. Navigation and
/// selection still operate in **item index space** (the wrapped source), so
/// headers and separators are drawing-only rows: they are never focusable,
/// highlightable, or selectable, and arrows/typeahead move between items across
/// groups. Headers and separators render through [headerBuilder] and
/// [separatorBuilder] (or their defaults); [itemBuilder] is only called for
/// item rows. Without [groupOf]/[separatorAfter], the row projection is
/// identical to item order.
///
/// This is the widget-framework proof host for the behavior contract; it is
/// intentionally small (no filtering, popups, or text editing).
class NavigationList<T> extends StatefulWidget {
  /// Creates a navigation list.
  NavigationList({
    required this.items,
    this.value,
    this.defaultValue,
    this.onChanged,
    this.selectionMode = NavigationSelectionMode.none,
    this.initialSelectedValues,
    this.selectedValues,
    this.onSelectionChanged,
    this.labelOf,
    this.keyOf,
    this.keywordsOf,
    this.enabledOf,
    this.groupOf,
    this.headerOf,
    this.separatorBetweenGroups = false,
    this.separatorAfter,
    this.separatorText = '',
    this.itemBuilder,
    this.headerBuilder,
    this.separatorBuilder,
    this.wrap = false,
    this.pageSize = 10,
    this.typeaheadTimeout = const Duration(milliseconds: 500),
    this.autofocus = false,
    this.focusId,
    this.focusController,
    super.key,
  }) : assert(pageSize > 0),
       assert(!typeaheadTimeout.isNegative),
       assert(headerOf == null || groupOf != null, 'headerOf requires groupOf');

  /// Items to display in source order.
  final List<T> items;

  /// Controlled active value. The widget never changes this itself.
  ///
  /// A non-null value makes activation controlled: the host owns the
  /// committed active value and must rebuild with a new [value] to accept a
  /// proposal. When null activation is uncontrolled and uses [defaultValue]
  /// plus its own internal value. When [selectionMode] is
  /// [NavigationSelectionMode.none], this also drives the selected marker;
  /// when selection is enabled, the marker reflects [selectedValues]
  /// membership instead and this value only drives highlight seeding and
  /// activation proposals.
  final T? value;

  /// Initial active value for uncontrolled mode (used when [value] is null).
  ///
  /// Seeds the active value once at mount; it is not a controlled lock-in and
  /// later activations update the internal value normally. Ignored while
  /// [value] is non-null. Independent of [initialSelectedValues].
  final T? defaultValue;

  /// Called when the navigation behavior proposes activation of an item (Enter).
  ///
  /// Return a [Cmd] to run with the update. In controlled mode ([value] is
  /// non-null) the host commits the active value by rebuilding with the new
  /// [value]; in uncontrolled mode the widget applies the value internally
  /// after reporting the proposal. Activation does not change behavior-owned
  /// selection; Space and Shift+Space are reported through [onSelectionChanged]
  /// instead.
  final ValueCmdCallback<T>? onChanged;

  /// Selection cardinality hosted on `SelectionBehavior`.
  ///
  /// Defaults to [NavigationSelectionMode.none], preserving the F1
  /// active-value behavior exactly. [NavigationSelectionMode.single] and
  /// [NavigationSelectionMode.multiple] host a `SelectionBehavior` over the
  /// same internal `ListSource` as [ListNavigationBehavior]: Space toggles the
  /// highlighted row, Shift+Space extends the range from the selection anchor
  /// (replacing the selection and skipping disabled rows), and Enter continues
  /// to activate the highlighted row through [onChanged].
  final NavigationSelectionMode selectionMode;

  /// Initial selected values for uncontrolled selection.
  ///
  /// Used when [selectionMode] is not [NavigationSelectionMode.none] and
  /// [selectedValues] is null. Seeds selection once at mount; later Space
  /// toggles update internal selection while reporting proposals through
  /// [onSelectionChanged]. Ignored while [selectedValues] is non-null or in
  /// [NavigationSelectionMode.none] mode.
  final Iterable<T>? initialSelectedValues;

  /// Controlled selected values for behavior-owned selection.
  ///
  /// A non-null value (including an empty list) makes selection controlled:
  /// the widget never commits a proposal itself and the host accepts one by
  /// rebuilding with new [selectedValues]. When null, selection is uncontrolled
  /// and seeded from [initialSelectedValues]. Ignored in
  /// [NavigationSelectionMode.none] mode.
  ///
  /// Values are matched to [items] by `==`, so include only values present in
  /// the current list. Selection state itself is keyed by the shared source key
  /// ([keyOf], or the row index by default), so provide a stable [keyOf] for
  /// selection to survive item list updates and reorders.
  final Iterable<T>? selectedValues;

  /// Called when behavior-owned selection proposes a complete replacement.
  ///
  /// Receives the selected items present in the current [items] in source
  /// order; keys retained while absent from [items] are not included. Return a
  /// [Cmd] to run with the update. In controlled mode ([selectedValues]
  /// non-null) selection only changes when the host rebuilds with new
  /// [selectedValues]; in uncontrolled mode the internal selection updates
  /// before the proposal is reported. Ignored in [NavigationSelectionMode.none]
  /// mode.
  final ValueCmdCallback<List<T>>? onSelectionChanged;

  /// Label text for each item, used for rendering and typeahead.
  final String Function(T item)? labelOf;

  /// Stable key for each item, used to keep highlight and selection across
  /// reorders and item list updates.
  ///
  /// Defaults to the row index. Pass item identity (for example an id field)
  /// for stable highlight and selection across list updates; without it,
  /// uncontrolled selection still follows selected values to their new row
  /// indices when [items] changes, but selections cannot be retained while an
  /// item is temporarily absent.
  final Object Function(T item)? keyOf;

  /// Extra typeahead keywords for each item.
  final List<String> Function(T item)? keywordsOf;

  /// Whether an item can be highlighted, activated, and selected. Defaults to
  /// all items.
  final bool Function(T item)? enabledOf;

  /// Maps an item to a group key for grouped rendering, or `null` for a flat
  /// list.
  ///
  /// Consecutive items with the same group key form a section, mirroring
  /// `CollectionBehavior` from `artisanal`. Grouping only affects the drawable
  /// projection: item indices, keys, navigation, typeahead, and selection stay
  /// in the flat [items] index space.
  final CollectionGroupOf<T>? groupOf;

  /// Builds the header text for a group key, or `null` to omit the header row.
  ///
  /// Requires [groupOf]. Defaults to `group?.toString()` when omitted (a `null`
  /// group key omits the header under the default); returning `null` from a
  /// supplied callback omits the header for that section.
  final CollectionHeaderOf? headerOf;

  /// Whether a separator row is inserted between sections. Defaults to `false`.
  ///
  /// Separators only appear between adjacent content rows (never leading or
  /// trailing) and are collapsed when both this flag and [separatorAfter]
  /// produce one at the same boundary.
  final bool separatorBetweenGroups;

  /// Reports whether a separator row follows the item at an item index.
  ///
  /// Receives the index in [items] (the navigation/selection index space, not
  /// the drawable row index). Separators are collapsed when adjacent and are
  /// never emitted after the last item.
  final CollectionSeparatorAfter<T>? separatorAfter;

  /// Text carried by generated separator rows. Defaults to `''`.
  ///
  /// The default separator builder draws a themed divider when this is empty
  /// and the text itself otherwise; custom [separatorBuilder]s can read it
  /// from the spec label.
  final String separatorText;

  /// Custom row body builder, or `null` for the default marker + label.
  ///
  /// Receives a [NavigationListItemSpec] with the row's item, index, resolved
  /// label, enabled, highlighted, selected, and focused facts. The default
  /// rendering is exposed as [defaultItemBuilder]; call it from a custom
  /// builder to keep the default drawing for individual rows:
  ///
  /// ```dart
  /// NavigationList<String>(
  ///   items: const ['Alpha', 'Beta'],
  ///   itemBuilder: (context, spec) => spec.item == 'Beta'
  ///       ? Row(children: [Text('★ ${spec.label}')])
  ///       : NavigationList.defaultItemBuilder(context, spec),
  /// )
  /// ```
  ///
  /// **Builder owns drawing:** any widget tree for the row body, including
  /// markers, icons, badges, and styling derived from the spec. The builder
  /// runs during the list's build with the list's `BuildContext`, so
  /// inherited lookups such as `ThemeScope.of(context)` work. The list does
  /// not wrap custom rows in a marker, highlight style, selection background,
  /// or disabled opacity; the builder must draw disabled, highlighted, and
  /// selected treatment itself.
  ///
  /// **The list keeps interaction:** item order, focus, key handling,
  /// highlight movement, disabled skipping (`enabledOf`), activation
  /// proposals (`onChanged`), and typeahead. Typeahead matches
  /// [labelOf]/[keywordsOf], never the rendered builder output, so a custom
  /// row may draw different text without changing search behavior. Nested
  /// focusable widgets inside a custom row are ordinary focus stops and can
  /// take keyboard focus away from the list; the builder must not install its
  /// own key handling expecting to drive list activation.
  ///
  /// **Layout and height are intrinsic:** the component owns row order and
  /// width — rows are stacked in source order as direct children of a stretch
  /// `Column`, so each row receives the list's available width. The component
  /// does not fix or cap row height: a custom row contributes its own
  /// intrinsic height, allowing one-line default rows and multi-line custom
  /// rows to be mixed in the same list. The row root must be a self-sizing
  /// widget (for example `Row`, `Column`, or `Text`), not a flex child such
  /// as `Expanded`, `Flexible`, or a flexible `Spacer`, because the component
  /// supplies the outer `Column` layout.
  ///
  /// **Exceptions are not swallowed:** an exception thrown while calling the
  /// builder propagates to the element build error boundary, replacing the
  /// list with a `TUIErrorWidget` (matching other framework builders such as
  /// `TreeView.itemBuilder`). Do not use exceptions for control flow or
  /// per-row fallbacks; return a widget instead.
  ///
  /// **Item rows only:** in grouped mode, header and separator rows render
  /// through [headerBuilder] and [separatorBuilder] (or their defaults); this
  /// builder is never called for them. The spec still carries [group] and
  /// [groupLabel] section facts for item rows.
  ///
  /// **Performance:** the builder is called for every item on every build of
  /// this widget, including each highlight move and host rebuild. There is no
  /// memoization or caching of built rows. Keep the builder pure and cheap;
  /// move heavy work into the host or into a stateful row widget, and give
  /// stateful row widgets their own keys if they must survive reordering.
  final NavigationListItemBuilder<T>? itemBuilder;

  /// Custom section header builder, or `null` for the default header style.
  ///
  /// Called only for header rows produced by grouped mode, with a
  /// [NavigationListRowSpec] whose [NavigationListRowSpec.isHeader] is true,
  /// [NavigationListRowSpec.label] is the header text, and
  /// [NavigationListRowSpec.group] is the group key. The default rendering is
  /// exposed as [defaultHeaderBuilder] for delegation. Headers are not item
  /// rows: [itemBuilder] is not called for them and the list owns their order,
  /// presence, and non-interactive treatment.
  final NavigationListRowBuilder? headerBuilder;

  /// Custom separator builder, or `null` for the default themed separator.
  ///
  /// Called only for separator rows produced by grouped mode, with a
  /// [NavigationListRowSpec] whose [NavigationListRowSpec.isSeparator] is true
  /// and [NavigationListRowSpec.label] is [separatorText]. The default
  /// rendering is exposed as [defaultSeparatorBuilder] for delegation.
  /// Separators are not item rows: [itemBuilder] is not called for them and
  /// the list owns their order, presence, and non-interactive treatment.
  final NavigationListRowBuilder? separatorBuilder;

  /// Builds the default row body: highlight/selection markers plus the
  /// [NavigationListItemSpec.label].
  ///
  /// This is the exact rendering used when [itemBuilder] is `null`. Call it
  /// from a custom builder to delegate plain rows back to the default:
  ///
  /// ```dart
  /// itemBuilder: (context, spec) => spec.item.isPlain
  ///     ? NavigationList.defaultItemBuilder(context, spec)
  ///     : MyRichRow(spec),
  /// ```
  ///
  /// It reads the ambient [ThemeScope] and respects the [spec] facts; it
  /// performs no interaction logic.
  static Widget defaultItemBuilder<T>(
    BuildContext context,
    NavigationListItemSpec<T> spec,
  ) {
    return _buildDefaultRow(spec, ThemeScope.of(context));
  }

  /// Builds the default section header body: the header label in the theme's
  /// `titleSmall` style.
  ///
  /// This is the exact rendering used when [headerBuilder] is `null`. Call it
  /// from a custom builder to delegate plain headers back to the default:
  ///
  /// ```dart
  /// headerBuilder: (context, spec) => spec.label.isEmpty
  ///     ? NavigationList.defaultHeaderBuilder(context, spec)
  ///     : MyHeader(spec),
  /// ```
  ///
  /// It reads the ambient [ThemeScope] and respects the [spec] facts; it
  /// performs no interaction logic.
  static Widget defaultHeaderBuilder(
    BuildContext context,
    NavigationListRowSpec spec,
  ) {
    return _buildDefaultHeader(spec, ThemeScope.of(context));
  }

  /// Builds the default separator body: a themed [Divider] when the spec has
  /// no label, or the label text in the muted border style.
  ///
  /// This is the exact rendering used when [separatorBuilder] is `null`. Call
  /// it from a custom builder to delegate plain separators back to the
  /// default. It reads the ambient [ThemeScope] and respects the [spec]
  /// facts; it performs no interaction logic.
  static Widget defaultSeparatorBuilder(
    BuildContext context,
    NavigationListRowSpec spec,
  ) {
    return _buildDefaultSeparator(spec, ThemeScope.of(context));
  }

  /// Whether one-step navigation wraps past the ends.
  final bool wrap;

  /// Rows moved per page key when no layout hint is supplied.
  final int pageSize;

  /// Injected typeahead timeout advanced by frame deltas.
  final Duration typeaheadTimeout;

  /// Whether this list requests focus when first mounted.
  final bool autofocus;

  /// Optional focus identifier.
  final String? focusId;

  /// Optional focus controller shared with a parent scope.
  final FocusController? focusController;

  @override
  State<NavigationList<T>> createState() => _NavigationListState<T>();
}

class _NavigationListState<T> extends State<NavigationList<T>> {
  late ListNavigationBehavior<T> _navigation;
  SelectionBehavior<T>? _selection;
  late CollectionBehavior<T> _collection;
  late List<Object> _behaviors;
  T? _uncontrolledValue;
  bool _focused = false;
  bool _repaintRequested = false;

  T? get _selectedValue => widget.value ?? _uncontrolledValue;

  bool get _selectionEnabled =>
      widget.selectionMode != NavigationSelectionMode.none;

  bool get _selectionControlled => widget.selectedValues != null;

  SelectionMode get _selectionBehaviorMode => switch (widget.selectionMode) {
    NavigationSelectionMode.none => throw StateError('selection disabled'),
    NavigationSelectionMode.single => SelectionMode.single,
    NavigationSelectionMode.multiple => SelectionMode.multiple,
  };

  @override
  void initState() {
    super.initState();
    _uncontrolledValue = widget.defaultValue;
    // One source instance is shared by navigation and selection; selection
    // keys are the source keys from keyOf (row index by default). The
    // CollectionBehavior wraps the list source and projects headers and
    // separators for drawing only, so navigation and selection keep using item
    // indices in both flat and grouped modes.
    final source = _collection = _buildCollection();
    _navigation = ListNavigationBehavior<T>(
      source: source,
      wrap: widget.wrap,
      pageSize: widget.pageSize,
      typeaheadTimeout: widget.typeaheadTimeout,
    );
    if (_selectionEnabled) {
      _selection = _createSelection(source, keys: _seedSelectionKeys(source));
    }
    _behaviors = _composeBehaviors();
    _syncHighlightToValue();
  }

  @override
  Cmd? didUpdateWidget(covariant NavigationList<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final itemsChanged = !identical(oldWidget.items, widget.items);
    final projectionChanged =
        itemsChanged ||
        oldWidget.keyOf != widget.keyOf ||
        oldWidget.labelOf != widget.labelOf ||
        oldWidget.keywordsOf != widget.keywordsOf ||
        oldWidget.enabledOf != widget.enabledOf ||
        oldWidget.groupOf != widget.groupOf ||
        oldWidget.headerOf != widget.headerOf ||
        oldWidget.separatorBetweenGroups != widget.separatorBetweenGroups ||
        oldWidget.separatorAfter != widget.separatorAfter ||
        oldWidget.separatorText != widget.separatorText;
    if (projectionChanged) {
      // Without a stable keyOf the source keys are row indices, so selected
      // index keys stop identifying the same values after an item update.
      // Capture the selected values and re-anchor them to their new indices.
      final remapValues =
          itemsChanged &&
              (widget.keyOf == null || oldWidget.keyOf == null) &&
              _selection != null &&
              !_selectionControlled
          ? List<T>.of(_selection!.selectedItems)
          : null;
      final source = _collection = _buildCollection();
      _navigation.updateSource(source);
      _selection?.updateSource(source);
      if (remapValues != null) {
        _selection!.clear();
        _selection!.setSelectedKeys(_keysForValues(source, remapValues));
      }
    }
    _navigation.updateOptions(
      wrap: widget.wrap,
      pageSize: widget.pageSize,
      typeaheadTimeout: widget.typeaheadTimeout,
    );
    _rebindSelection(oldWidget);
    if (oldWidget.value != widget.value) {
      _syncHighlightToValue();
    }
    return null;
  }

  @override
  void dispose() {
    _selection?.dispose();
    _navigation.dispose();
    super.dispose();
  }

  List<Object> _composeBehaviors() => <Object>[
    // Selection runs before navigation so it owns Space/Shift+Space while
    // navigation (typeahead, arrows, Enter) handles everything else.
    if (_selection != null) _selection!,
    _navigation,
  ];

  SelectionBehavior<T> _createSelection(
    ListSource<T> source, {
    required Iterable<Object> keys,
  }) {
    return SelectionBehavior<T>(
      source: source,
      mode: _selectionBehaviorMode,
      initialSelectedKeys: keys,
      controlled: _selectionControlled,
      activeIndex: () => _navigation.highlightIndex,
    );
  }

  /// Seed keys for a newly created selection behavior at mount (or when
  /// selection is first enabled): controlled `selectedValues` wins over
  /// `initialSelectedValues`.
  List<Object> _seedSelectionKeys(ListSource<T> source) {
    final values = widget.selectedValues ?? widget.initialSelectedValues;
    if (values == null) return const <Object>[];
    return _keysForValues(source, values);
  }

  /// Maps item values to keys in the shared [source]. Values are matched by
  /// `==` to the first present item; absent values have no key.
  List<Object> _keysForValues(ListSource<T> source, Iterable<T> values) {
    final keys = <Object>[];
    for (final value in values) {
      for (var index = 0; index < source.length; index++) {
        if (source.itemAt(index) == value) {
          keys.add(source.keyAt(index));
          break;
        }
      }
    }
    return keys;
  }

  void _rebindSelection(NavigationList<T> oldWidget) {
    if (!_selectionEnabled) {
      final existing = _selection;
      if (existing != null) {
        existing.dispose();
        _selection = null;
        _behaviors = _composeBehaviors();
      }
      return;
    }
    final existing = _selection;
    final sameMode = oldWidget.selectionMode == widget.selectionMode;
    final sameControlled =
        (oldWidget.selectedValues != null) == (widget.selectedValues != null);
    if (existing == null || !sameMode || !sameControlled) {
      final List<Object> keys;
      if (_selectionControlled) {
        keys = _keysForValues(_navigation.source, widget.selectedValues!);
      } else if (existing != null) {
        keys = List<Object>.of(existing.selectedKeys);
      } else {
        keys = _seedSelectionKeys(_navigation.source);
      }
      existing?.dispose();
      _selection = _createSelection(_navigation.source, keys: keys);
      _behaviors = _composeBehaviors();
      return;
    }
    if (_selectionControlled) {
      existing.setSelectedKeys(
        _keysForValues(_navigation.source, widget.selectedValues!),
      );
    }
  }

  CollectionBehavior<T> _buildCollection() {
    return CollectionBehavior<T>(
      source: ListSourceAdapter<T>(
        widget.items,
        keyOf: widget.keyOf == null
            ? null
            : (item, index) => widget.keyOf!(item),
        labelOf: widget.labelOf == null
            ? null
            : (item, index) => widget.labelOf!(item),
        keywordsOf: widget.keywordsOf == null
            ? null
            : (item, index) => widget.keywordsOf!(item),
        isEnabledOf: widget.enabledOf == null
            ? null
            : (item, index) => widget.enabledOf!(item),
      ),
      groupOf: widget.groupOf,
      headerOf: widget.headerOf,
      separatorBetweenGroups: widget.separatorBetweenGroups,
      separatorAfter: widget.separatorAfter,
      separatorText: widget.separatorText,
    );
  }

  void _syncHighlightToValue() {
    final value = _selectedValue;
    if (value == null) return;
    final index = widget.items.indexWhere((item) => item == value);
    if (index < 0 || index >= _navigation.source.length) return;
    _navigation.setHighlightKey(_navigation.source.keyAt(index));
  }

  void _setFocused(bool focused) {
    if (_focused == focused) return;
    setState(() {
      _focused = focused;
    });
  }

  WidgetBehaviorContext _createContext() {
    _repaintRequested = false;
    return WidgetBehaviorContext(
      ownerId: widget.focusId ?? widget.id,
      isFocused: _focused,
      onRebuild: () {
        if (mounted) setState(() {});
      },
      onRepaint: () {
        _repaintRequested = true;
      },
    );
  }

  Cmd? _handleKey(KeyMsg msg) {
    final context = _createContext();
    for (final behavior in _behaviors) {
      if (behavior is! KeyHandling) continue;
      final result = behavior.onKey(msg, context);
      if (result is Handled) return _applyEffects(context, result);
    }
    return null;
  }

  Cmd? _applyEffects(WidgetBehaviorContext context, Handled result) {
    final cmds = <Cmd>[];
    for (final effect in <BehaviorEffect>[
      ...context.effects,
      ...result.effects,
    ]) {
      switch (effect) {
        case Emit(:final message):
          if (message is ListActivatedMsg<T>) {
            if (widget.value == null) {
              _uncontrolledValue = message.item;
              if (mounted) setState(() {});
            }
            final callback = widget.onChanged;
            if (callback != null) {
              final cmd = callback(message.item);
              if (cmd != null) cmds.add(cmd);
            } else {
              cmds.add(Cmd.message(message));
            }
          } else if (message is SelectionChangedMsg<T>) {
            // SelectionBehavior updates its own state in uncontrolled mode
            // and leaves the committed keys untouched in controlled mode.
            // The widget reports the complete replacement proposal as values.
            final callback = widget.onSelectionChanged;
            if (callback != null) {
              final cmd = callback(message.items);
              if (cmd != null) cmds.add(cmd);
            } else {
              cmds.add(Cmd.message(message));
            }
          } else {
            cmds.add(Cmd.message(message));
          }
        case Run(:final command):
          cmds.add(command);
      }
    }
    if (_repaintRequested) cmds.add(Cmd.repaint());
    _repaintRequested = false;
    if (cmds.isEmpty) return null;
    return cmds.length == 1 ? cmds.first : Cmd.batch(cmds);
  }

  @override
  Cmd? handleUpdate(Msg msg) {
    if (msg is FrameTickMsg) {
      final context = _createContext();
      for (final behavior in _behaviors) {
        if (behavior is FrameAware) behavior.onFrame(msg.delta, context);
      }
      if (_repaintRequested) {
        _repaintRequested = false;
        return Cmd.repaint();
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final builder = widget.itemBuilder;
    final headerBuilder = widget.headerBuilder;
    final separatorBuilder = widget.separatorBuilder;
    final theme = builder == null ? ThemeScope.of(context) : null;
    final selection = _selection;
    final rows = <Widget>[];

    // Section facts mirror CollectionBehavior's grouping rules so item and
    // header row specs can carry group context without builders re-deriving
    // it from groupOf/headerOf.
    List<Object?>? itemGroups;
    List<String?>? itemGroupLabels;
    final headerGroups = <int, Object?>{};
    final groupOf = widget.groupOf;
    if (groupOf != null) {
      final items = widget.items;
      itemGroups = List<Object?>.filled(items.length, null);
      itemGroupLabels = List<String?>.filled(items.length, null);
      final headerOf = widget.headerOf;
      Object? previousGroup;
      String? currentLabel;
      for (var index = 0; index < items.length; index++) {
        final item = items[index];
        final group = groupOf(index, item);
        if (index == 0 || group != previousGroup) {
          currentLabel = headerOf == null ? group?.toString() : headerOf(group);
          previousGroup = group;
          if (currentLabel != null) {
            final itemRowIndex = _collection.rowIndexForItemIndex(index);
            final headerRowIndex = itemRowIndex - 1;
            if (headerRowIndex >= 0 &&
                _collection.rowAt(headerRowIndex).isHeader) {
              headerGroups[headerRowIndex] = group;
            }
          }
        }
        itemGroups[index] = group;
        itemGroupLabels[index] = currentLabel;
      }
    }

    final rowList = _collection.rows;
    for (var rowIndex = 0; rowIndex < rowList.length; rowIndex++) {
      final row = rowList[rowIndex];
      switch (row.kind) {
        case CollectionRowKind.header:
          final spec = NavigationListRowSpec.header(
            row.text,
            group: headerGroups[rowIndex],
          );
          rows.add(
            headerBuilder != null
                ? headerBuilder(context, spec)
                : NavigationList.defaultHeaderBuilder(context, spec),
          );
        case CollectionRowKind.separator:
          final spec = NavigationListRowSpec.separator(label: row.text);
          rows.add(
            separatorBuilder != null
                ? separatorBuilder(context, spec)
                : NavigationList.defaultSeparatorBuilder(context, spec),
          );
        case CollectionRowKind.item:
          final index = row.sourceIndex!;
          final item = widget.items[index];
          final spec = NavigationListItemSpec<T>(
            item: item,
            index: index,
            label: row.text,
            enabled: row.enabled,
            highlighted: index == _navigation.highlightIndex,
            selected: selection != null
                ? selection.isSelectedIndex(index)
                : item == _selectedValue,
            focused: _focused,
            group: itemGroups?[index],
            groupLabel: itemGroupLabels?[index],
          );
          rows.add(
            builder != null
                ? builder(context, spec)
                : _buildDefaultRow(spec, theme!),
          );
      }
    }
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
    return Focusable(
      controller: widget.focusController ?? FocusScope.of(context),
      focusId: widget.focusId,
      autofocus: widget.autofocus,
      onKey: _handleKey,
      onFocusChange: _setFocused,
      child: content,
    );
  }
}

Widget _buildDefaultRow<T>(NavigationListItemSpec<T> spec, Theme theme) {
  final style = copyStyle(
    theme.bodyMedium,
    hasDarkBackground: theme.hasDarkBackground,
  )..foreground(spec.enabled ? theme.onSurface : theme.muted);
  if (spec.highlighted) {
    style
      ..foreground(theme.primary)
      ..bold();
  }
  if (!spec.enabled) style.dim();
  final marker = '${spec.highlighted ? '>' : ' '}${spec.selected ? '*' : ' '}';
  return Text('$marker ${spec.label}', style: style);
}

Widget _buildDefaultHeader(NavigationListRowSpec spec, Theme theme) {
  return Text(
    spec.label,
    style: copyStyle(
      theme.titleSmall,
      hasDarkBackground: theme.hasDarkBackground,
    ),
  );
}

Widget _buildDefaultSeparator(NavigationListRowSpec spec, Theme theme) {
  final style = copyStyle(
    theme.bodySmall,
    hasDarkBackground: theme.hasDarkBackground,
  )..foreground(theme.border);
  if (spec.label.isEmpty) return Divider(style: style);
  return Text(spec.label, style: style);
}
