import 'package:artisanal/runtime.dart';

import '_component_foundation.dart';

/// A minimal controlled list driven by [ListNavigationBehavior].
///
/// The shared behavior owns highlight mechanics (arrows, home/end, paging,
/// typeahead, disabled skipping). The host widget owns [value]: activation is
/// proposed through [onChanged] and the accepted selection only changes when
/// the parent rebuilds with a new [value].
///
/// This is the widget-framework proof host for the behavior contract; it is
/// intentionally small (no filtering, popups, or text editing).
class NavigationList<T> extends StatefulWidget {
  /// Creates a controlled navigation list.
  NavigationList({
    required this.items,
    this.value,
    this.onChanged,
    this.labelOf,
    this.keyOf,
    this.keywordsOf,
    this.enabledOf,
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
  final T? value;

  /// Called when the behavior proposes activation of an item.
  ///
  /// Return a [Cmd] to run with the update. The host commits selection by
  /// rebuilding with the new [value].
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
  bool _focused = false;
  bool _repaintRequested = false;

  @override
  void initState() {
    super.initState();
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
    if (oldWidget.value != widget.value && widget.value != null) {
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
    final value = widget.value;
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

  _WidgetBehaviorContext _createContext() {
    _repaintRequested = false;
    return _WidgetBehaviorContext(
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

  Cmd? _applyEffects(_WidgetBehaviorContext context, Handled result) {
    final cmds = <Cmd>[];
    for (final effect in <BehaviorEffect>[
      ...context.effects,
      ...result.effects,
    ]) {
      switch (effect) {
        case Emit(:final message):
          if (message is ListActivatedMsg<T>) {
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
    final theme = ThemeScope.of(context);
    final rows = <Widget>[];
    for (var index = 0; index < widget.items.length; index++) {
      final item = widget.items[index];
      final highlighted = index == _navigation.highlightIndex;
      final selected = item == widget.value;
      final enabled = widget.enabledOf?.call(item) ?? true;
      final label = widget.labelOf?.call(item) ?? item.toString();
      final style = copyStyle(theme.bodyMedium)
        ..foreground(enabled ? theme.onSurface : theme.muted);
      if (highlighted) {
        style
          ..foreground(theme.primary)
          ..bold();
      }
      if (!enabled) style.dim();
      final marker = '${highlighted ? '>' : ' '}${selected ? '*' : ' '}';
      rows.add(Text('$marker $label', style: style));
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

class _WidgetBehaviorContext implements BehaviorContext {
  _WidgetBehaviorContext({
    required this.ownerId,
    required this.isFocused,
    required this.onRebuild,
    required this.onRepaint,
  });

  @override
  final String ownerId;

  @override
  final bool isFocused;

  @override
  BehaviorLayout? get layout => null;

  final void Function() onRebuild;
  final void Function() onRepaint;
  final List<BehaviorEffect> effects = <BehaviorEffect>[];

  @override
  void requestRebuild() => onRebuild();

  @override
  void requestRepaint() => onRepaint();

  @override
  void capturePointer() {
    throw UnsupportedError('NavigationList does not provide pointer capture');
  }

  @override
  void releasePointer() {
    throw UnsupportedError('NavigationList does not provide pointer capture');
  }

  @override
  LayerHost? get layerHost => null;

  @override
  void pushLayer(Object layer) {
    throw UnsupportedError('NavigationList does not provide behavior layers');
  }

  @override
  void popLayer(Object layer) {
    throw UnsupportedError('NavigationList does not provide behavior layers');
  }

  @override
  String? get currentFocus => throw UnsupportedError(
    'NavigationList does not provide a focus registry',
  );

  @override
  bool requestFocus(String focusId) {
    throw UnsupportedError('NavigationList does not provide a focus registry');
  }

  @override
  bool restoreFocus(String? focusId) {
    throw UnsupportedError('NavigationList does not provide a focus registry');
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
