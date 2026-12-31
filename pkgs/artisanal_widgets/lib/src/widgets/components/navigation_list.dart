import 'package:artisanal/runtime.dart';

import '_component_foundation.dart';
import 'widget_behavior_context.dart';

/// Read-only facts about one row of a [NavigationList].
///
/// Passed to [NavigationList.itemBuilder] for each item on every build. The
/// spec reflects the list's current state; do not cache it across frames.
class NavigationListItemSpec<T> {
  /// Creates a row spec snapshot.
  const NavigationListItemSpec({
    required this.item,
    required this.index,
    required this.label,
    required this.enabled,
    required this.highlighted,
    required this.selected,
    required this.focused,
  });

  /// The source item at [index].
  final T item;

  /// Zero-based position in [NavigationList.items].
  final int index;

  /// Label resolved from [NavigationList.labelOf], or `item.toString()`.
  ///
  /// Typeahead matches this label and [NavigationList.keywordsOf] regardless
  /// of what the builder draws.
  final String label;

  /// Whether this item can be highlighted and activated.
  final bool enabled;

  /// Whether the behavior's highlight cursor is on this row.
  final bool highlighted;

  /// Whether this item equals the controlled [NavigationList.value].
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
/// and [ListNavigationBehavior]: highlight movement, typeahead, disabled
/// skipping, focus, activation proposals, and item order cannot be changed
/// by returning a different widget. See [NavigationList.itemBuilder] for the
/// full contract.
typedef NavigationListItemBuilder<T> = Widget Function(
  BuildContext context,
  NavigationListItemSpec<T> spec,
);

/// A minimal controlled/uncontrolled list driven by
/// [ListNavigationBehavior].
///
/// The shared behavior owns highlight mechanics (arrows, home/end, paging,
/// typeahead, disabled skipping). Selection is controlled when [value] is
/// non-null: activation is proposed through [onChanged] and the selected marker
/// only changes when the parent rebuilds with a new [value]. When [value] is
/// null the list is uncontrolled: [defaultValue] seeds selection once and
/// activation updates the internal selection while still reporting [onChanged]
/// proposals.
///
/// Rows draw a default marker + label unless [itemBuilder] replaces the row
/// body while keeping the behavior-owned interaction intact.
///
/// This is the widget-framework proof host for the behavior contract; it is
/// intentionally small (no filtering, popups, or text editing).
class NavigationList<T> extends StatefulWidget {
  /// Creates a controlled navigation list.
  NavigationList({
    required this.items,
    this.value,
    this.defaultValue,
    this.onChanged,
    this.labelOf,
    this.keyOf,
    this.keywordsOf,
    this.enabledOf,
    this.itemBuilder,
    this.wrap = false,
    this.pageSize = 10,
    this.typeaheadTimeout = const Duration(milliseconds: 500),
    this.autofocus = false,
    this.focusId,
    this.focusController,
    super.key,
  }) : assert(pageSize > 0),
       assert(!typeaheadTimeout.isNegative);

  /// Items to display in source order.
  final List<T> items;

  /// Controlled selected value. The widget never changes this itself.
  ///
  /// A non-null value makes the list controlled: the host owns the committed
  /// selection and must rebuild with a new [value] to accept a proposal. When
  /// null the list is uncontrolled and uses [defaultValue] plus its own
  /// internal selection state.
  final T? value;

  /// Initial selected value for uncontrolled mode (used when [value] is null).
  ///
  /// Seeds selection once at mount; it is not a controlled lock-in and later
  /// activations update the internal selection normally. Ignored while [value]
  /// is non-null.
  final T? defaultValue;

  /// Called when the behavior proposes activation of an item.
  ///
  /// Return a [Cmd] to run with the update. In controlled mode ([value] is
  /// non-null) the host commits selection by rebuilding with the new [value];
  /// in uncontrolled mode the widget applies the selection internally after
  /// reporting the proposal.
  final ValueCmdCallback<T>? onChanged;

  /// Label text for each item, used for rendering and typeahead.
  final String Function(T item)? labelOf;

  /// Stable key for each item, used to keep highlight across reorders.
  ///
  /// Defaults to the item index. Pass item identity for reorder stability.
  final Object Function(T item)? keyOf;

  /// Extra typeahead keywords for each item.
  final List<String> Function(T item)? keywordsOf;

  /// Whether an item can be highlighted and activated. Defaults to all.
  final bool Function(T item)? enabledOf;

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
  /// **Performance:** the builder is called for every item on every build of
  /// this widget, including each highlight move and host rebuild. There is no
  /// memoization or caching of built rows. Keep the builder pure and cheap;
  /// move heavy work into the host or into a stateful row widget, and give
  /// stateful row widgets their own keys if they must survive reordering.
  final NavigationListItemBuilder<T>? itemBuilder;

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
  late final List<Object> _behaviors;
  T? _uncontrolledValue;
  bool _focused = false;
  bool _repaintRequested = false;

  T? get _selectedValue => widget.value ?? _uncontrolledValue;

  @override
  void initState() {
    super.initState();
    _uncontrolledValue = widget.defaultValue;
    _navigation = ListNavigationBehavior<T>(
      source: _buildSource(),
      wrap: widget.wrap,
      pageSize: widget.pageSize,
      typeaheadTimeout: widget.typeaheadTimeout,
    );
    _behaviors = <Object>[_navigation];
    _syncHighlightToValue();
  }

  @override
  Cmd? didUpdateWidget(covariant NavigationList<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.items, widget.items) ||
        oldWidget.keyOf != widget.keyOf ||
        oldWidget.labelOf != widget.labelOf ||
        oldWidget.keywordsOf != widget.keywordsOf ||
        oldWidget.enabledOf != widget.enabledOf) {
      _navigation.updateSource(_buildSource());
    }
    _navigation.updateOptions(
      wrap: widget.wrap,
      pageSize: widget.pageSize,
      typeaheadTimeout: widget.typeaheadTimeout,
    );
    if (oldWidget.value != widget.value) {
      _syncHighlightToValue();
    }
    return null;
  }

  @override
  void dispose() {
    _navigation.dispose();
    super.dispose();
  }

  ListSource<T> _buildSource() {
    return ListSourceAdapter<T>(
      widget.items,
      keyOf: widget.keyOf == null ? null : (item, index) => widget.keyOf!(item),
      labelOf: widget.labelOf == null
          ? null
          : (item, index) => widget.labelOf!(item),
      keywordsOf: widget.keywordsOf == null
          ? null
          : (item, index) => widget.keywordsOf!(item),
      isEnabledOf: widget.enabledOf == null
          ? null
          : (item, index) => widget.enabledOf!(item),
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
    final theme = builder == null ? ThemeScope.of(context) : null;
    final rows = <Widget>[];
    for (var index = 0; index < widget.items.length; index++) {
      final item = widget.items[index];
      final spec = NavigationListItemSpec<T>(
        item: item,
        index: index,
        label: widget.labelOf?.call(item) ?? item.toString(),
        enabled: widget.enabledOf?.call(item) ?? true,
        highlighted: index == _navigation.highlightIndex,
        selected: item == _selectedValue,
        focused: _focused,
      );
      rows.add(
        builder != null
            ? builder(context, spec)
            : _buildDefaultRow(spec, theme!),
      );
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
  final style = copyStyle(theme.bodyMedium)
    ..foreground(spec.enabled ? theme.onSurface : theme.muted);
  if (spec.highlighted) {
    style
      ..foreground(theme.primary)
      ..bold();
  }
  if (!spec.enabled) style.dim();
  final marker = '${spec.highlighted ? '>' : ' '}${spec.selected ? '*' : ' '}';
  return Text('$marker ${spec.label}', style: style);
}
