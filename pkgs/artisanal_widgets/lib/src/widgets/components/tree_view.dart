import 'package:artisanal/bubbles.dart' as bubbles;
import 'package:artisanal/runtime.dart' as runtime;
import 'package:artisanal/style.dart'
    show Layout, Style, truncateLeftAnsiByCells;

import '_component_foundation.dart';
import 'scroll_area.dart';

/// Builds a widget for one projected [bubbles.TreeRow].
typedef TreeViewItemBuilder<T> = Widget Function(
  BuildContext context,
  bubbles.TreeRow<T> row,
);

/// Handles selection or activation of a tree item.
typedef TreeViewItemCallback<T> = runtime.Cmd? Function(
  bubbles.TreeItem<T> item,
);

/// Handles a change to a branch's expansion state.
typedef TreeViewToggleCallback<T> = runtime.Cmd? Function(
  bubbles.TreeItem<T> item,
  bool expanded,
);

/// A node entry for building a [bubbles.TreeModel] via [treeModelFromNodes].
///
/// Use [TreeView.model] with [bubbles.TreeItem] directly when expansion,
/// selection, and viewport state must be shared with another host.
///
/// Named `TreeViewNode` to avoid collision with the bubbles `TreeNode`
/// interface from `package:artisanal`.
class TreeViewNode<T> {
  const TreeViewNode({
    required this.label,
    this.children = const [],
    this.style,
    this.icon,
    this.expanded = true,
    this.id,
    this.value,
    this.selectable = true,
  });

  /// The text label for this node.
  final String label;

  /// Child nodes.
  final List<TreeViewNode<T>> children;

  /// Optional style override for this node's label.
  final Style? style;

  /// Optional icon/prefix for this node (for example, `"📁"` or `"📄"`).
  final String? icon;

  /// Whether this node's children are initially shown.
  final bool expanded;

  /// Optional stable identity.
  ///
  /// Positional path IDs are generated when this is omitted.
  final String? id;

  /// Optional consumer value used by selection and activation callbacks.
  final T? value;

  /// Whether this node may receive selection.
  final bool selectable;

  /// Creates a [TreeViewNode] from a map structure.
  ///
  /// Expected format:
  /// ```json
  /// {"label": "Root", "children": [...], "icon": "📁"}
  /// ```
  factory TreeViewNode.fromMap(Map<String, dynamic> map) {
    final childrenRaw = map['children'] as List?;
    final children =
        childrenRaw?.map((child) {
          return TreeViewNode<T>.fromMap(child as Map<String, dynamic>);
        }).toList() ??
        const [];
    return TreeViewNode<T>(
      label: (map['label'] ?? map['name'] ?? '') as String,
      children: children,
      icon: map['icon'] as String?,
      expanded: (map['expanded'] as bool?) ?? true,
      id: map['id'] as String?,
      value: map['value'] as T?,
      selectable: (map['selectable'] as bool?) ?? true,
    );
  }
}

/// Creates a [bubbles.TreeModel] from concise [TreeViewNode] entries.
///
/// Positional path IDs are generated for nodes without an [TreeViewNode.id].
/// A node's [TreeViewNode.value] is used when provided; otherwise the node
/// itself is used as the value when `T` accepts it, and a [StateError] with
/// guidance is thrown. Per-node [TreeViewNode.style] is not carried into the
/// model; use `TreeView.model(itemBuilder: ...)` for custom row rendering.
bubbles.TreeModel<T> treeModelFromNodes<T>(
  List<TreeViewNode<T>> nodes, {
  int indentSize = 2,
}) {
  return bubbles.TreeModel<T>(
    items: _treeItemsFromNodes(nodes),
    indentSize: indentSize.clamp(2, 1 << 20),
  );
}

T _nodeValue<T>(TreeViewNode<T> node) {
  if (node is T) return node as T;
  throw StateError(
    'TreeViewNode.value must be provided when the TreeView value '
    'type is not TreeViewNode<T> (node label: "${node.label}").',
  );
}

List<bubbles.TreeItem<T>> _treeItemsFromNodes<T>(List<TreeViewNode<T>> nodes) {
  List<bubbles.TreeItem<T>> convert(
    List<TreeViewNode<T>> source,
    String parentPath,
  ) {
    return [
      for (var index = 0; index < source.length; index++)
        (() {
          final node = source[index];
          final path = parentPath.isEmpty ? '$index' : '$parentPath/$index';
          final id = node.id ?? path;
          return bubbles.TreeItem<T>(
            id: id,
            label: node.label,
            value: node.value ?? _nodeValue(node),
            children: convert(node.children, path),
            icon: node.icon,
            initiallyExpanded: node.expanded,
            selectable: node.selectable,
          );
        })(),
    ];
  }

  return convert(nodes, '');
}

/// An interactive hierarchical tree backed by [bubbles.TreeModel].
///
/// Build the model with [bubbles.TreeModel] directly, or convert concise
/// [TreeViewNode] entries with [treeModelFromNodes]. Use [TreeView.model]
/// when a Bubble Tea application and widget tree need to share expansion,
/// selection, keyboard navigation, and scroll position.
///
/// Mouse taps select rows, toggle branches, and activate leaves. A focused
/// tree supports arrow keys, Vim-style `hjkl`, home/end, page navigation,
/// `H`/`L` horizontal panning, space to toggle, and enter to activate.
///
/// ```dart
/// TreeView<String>.model(
///   model: treeModelFromNodes<String>([
///     TreeViewNode(label: 'src', value: 'src'),
///   ]),
///   height: 12,
///   onActivated: (item) => open(item.value),
/// )
/// ```
class TreeView<T> extends StatefulWidget {
  /// Creates a widget that renders and controls an existing tree model.
  TreeView.model({
    required this.model,
    this.itemBuilder,
    this.labelStyle,
    this.connectorStyle,
    this.height,
    this.width,
    this.showScrollbar = true,
    this.showExpandIndicators = true,
    this.showSelection = true,
    this.autofocus = false,
    this.focusId,
    this.focusController,
    this.onSelected,
    this.onActivated,
    this.onToggle,
    super.key,
  });

  /// Externally owned model.
  final bubbles.TreeModel<T> model;

  /// Optional renderer for projected rows.
  final TreeViewItemBuilder<T>? itemBuilder;

  /// Default style for node labels.
  final Style? labelStyle;

  /// Style for connector lines.
  final Style? connectorStyle;

  /// Optional viewport height.
  final int? height;

  /// Optional horizontal viewport width used to bound panning.
  final int? width;

  /// Whether a scrollbar is shown when [height] constrains the tree.
  final bool showScrollbar;

  /// Whether the default renderer shows branch expansion indicators.
  final bool showExpandIndicators;

  /// Whether the default renderer visually distinguishes the selected row.
  final bool showSelection;

  /// Whether this tree requests keyboard focus on first build.
  final bool autofocus;

  /// Optional identifier used by the focus controller.
  final String? focusId;

  /// Optional controller shared with other focusable widgets.
  final FocusController? focusController;

  /// Called after selection changes.
  final TreeViewItemCallback<T>? onSelected;

  /// Called when a leaf is tapped or the selected item is activated.
  final TreeViewItemCallback<T>? onActivated;

  /// Called after a branch changes expansion state.
  final TreeViewToggleCallback<T>? onToggle;

  @override
  State<TreeView<T>> createState() => _TreeViewState<T>();
}

class _TreeViewState<T> extends State<TreeView<T>> with AnimationMixin {
  late bubbles.TreeModel<T> _model;
  late _TreeModelScrollController<T> _scrollController;
  late final AnimationController _chevron;
  String? _animRowId;
  bool _animWasExpanded = false;

  @override
  void initState() {
    super.initState();
    _model = widget.model;
    _scrollController = _TreeModelScrollController(_model);
    _chevron = createAnimationController(
      value: 1,
      duration: const Duration(milliseconds: 120),
    );
    _chevron.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scrollController.disableAnimations = MediaQuery.disableAnimationsOf(
      context,
    );
  }

  @override
  runtime.Cmd? didUpdateWidget(covariant TreeView<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.model, _model)) {
      final disableAnimations = _scrollController.disableAnimations;
      _scrollController.dispose();
      _model = widget.model;
      _scrollController = _TreeModelScrollController(_model)
        ..disableAnimations = disableAnimations;
    }
    return null;
  }

  void _restartChevron(String rowId, bool wasExpanded) {
    _animRowId = rowId;
    _animWasExpanded = wasExpanded;
    final cmd = _chevron.forward(from: 0);
    if (_chevron.isAnimating) schedule(cmd);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  runtime.Cmd? handleUpdate(runtime.Msg msg) {
    if (msg is _TreeScrollAnimateTickMsg<T> &&
        identical(msg.controller, _scrollController)) {
      return _scrollController.handleAnimateTick(msg);
    }
    return super.handleUpdate(msg);
  }

  runtime.Cmd? _handleKey(runtime.KeyMsg message) {
    final selectedBefore = _model.selectedItem?.id;
    final expandedBefore = <String, bool>{
      for (final row in _model.rows)
        if (row.item.hasChildren) row.item.id: row.isExpanded,
    };
    final isActivation = runtime.keyMatches(message.key, [
      _model.keyMap.activate,
    ]);
    final (_, command) = _model.update(message);
    final selectedAfter = _model.selectedItem;
    final callbackCommands = <runtime.Cmd?>[command];
    if (selectedAfter != null && selectedAfter.id != selectedBefore) {
      callbackCommands.add(widget.onSelected?.call(selectedAfter));
    }
    String? toggledId;
    var toggledWasExpanded = false;
    for (final row in _model.rows) {
      final before = expandedBefore[row.item.id];
      if (before != null && before != row.isExpanded) {
        if (toggledId == null) {
          toggledId = row.item.id;
          toggledWasExpanded = before;
        }
        callbackCommands.add(widget.onToggle?.call(row.item, row.isExpanded));
      }
    }
    if (toggledId != null) _restartChevron(toggledId, toggledWasExpanded);
    var activated = false;
    if (isActivation && selectedAfter != null && widget.onActivated != null) {
      activated = true;
      callbackCommands.add(widget.onActivated!(selectedAfter));
    }
    // Keyboard navigation scrolls inside the model, bypassing the
    // controller; stop any programmatic animation so ticks cannot fight it.
    _scrollController._cancelAnimation();
    setState(() {});
    _scrollController.notify();
    final batched = _batch(callbackCommands);
    if (batched != null) return batched;
    // The key moved selection/expansion (or fired activation) but no
    // callback produced a command: still consumed. Nothing changed
    // (e.g. at a navigation boundary) keeps bubbling.
    final changed =
        selectedAfter?.id != selectedBefore || toggledId != null || activated;
    return changed ? runtime.Cmd.none() : null;
  }

  runtime.Cmd? _handleTap(bubbles.TreeRow<T> row) {
    final changedSelection = _model.select(row.item.id);
    runtime.Cmd? action;
    var changedToggle = false;
    var activated = false;
    if (row.item.hasChildren) {
      final wasExpanded = row.isExpanded;
      changedToggle = _model.toggle(row.item.id);
      if (changedToggle) {
        _restartChevron(row.item.id, wasExpanded);
        action = widget.onToggle?.call(
          row.item,
          _model.isExpanded(row.item.id),
        );
      }
    } else {
      activated = widget.onActivated != null;
      action = widget.onActivated?.call(row.item);
    }
    setState(() {});
    _scrollController.notify();
    final batched = _batch([
      if (changedSelection) widget.onSelected?.call(row.item),
      action,
    ]);
    if (batched != null) return batched;
    final changed = changedSelection || changedToggle || activated;
    return changed ? runtime.Cmd.none() : null;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.height case final height?) {
      _model.height = height.clamp(0, 1 << 20);
    } else {
      _model.height = 0;
    }
    _model.width = widget.width?.clamp(0, 1 << 20) ?? 0;
    _model.setOffset(_model.offset);
    _model.setHorizontalOffset(_model.horizontalOffset);

    final rows = _model.rows;
    Widget result = Column(
      gap: 0,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final row in rows)
          GestureDetector(
            key: ValueKey('tree-row:${row.item.id}'),
            onTap: () => _handleTap(row),
            child:
                widget.itemBuilder?.call(context, row) ??
                _buildDefaultRow(context, row),
          ),
      ],
    );

    if (widget.height case final height?) {
      result = ScrollArea(
        controller: _scrollController,
        height: height,
        showScrollbar: widget.showScrollbar,
        child: result,
      );
    }

    return Focusable(
      controller: widget.focusController ?? FocusScope.of(context),
      focusId: widget.focusId,
      autofocus: widget.autofocus,
      onKey: _handleKey,
      child: result,
    );
  }

  Widget _buildDefaultRow(BuildContext context, bubbles.TreeRow<T> row) {
    final theme = ThemeScope.of(context);
    final labelStyle = copyStyle(
      widget.labelStyle ?? theme.bodyMedium,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(theme.onSurface);
    if (widget.showSelection && row.isSelected) labelStyle.bold();
    final connectorStyle = copyStyle(
      widget.connectorStyle ?? theme.bodySmall,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(theme.border);
    var effectiveExpanded = row.isExpanded;
    if (row.item.id == _animRowId &&
        _chevron.isAnimating &&
        _chevron.value < 0.5) {
      effectiveExpanded = _animWasExpanded;
    }
    final indicator = widget.showExpandIndicators
        ? row.item.hasChildren
              ? effectiveExpanded
                    ? '▾ '
                    : '▸ '
              : '  '
        : '';
    final icon = row.item.icon == null ? '' : '${row.item.icon} ';
    var remainingOffset = _model.horizontalOffset;

    String renderSegment(String value, Style style) {
      if (value.isEmpty) return '';
      final width = Layout.getWidth(value);
      if (remainingOffset >= width) {
        remainingOffset -= width;
        return '';
      }
      final visible = truncateLeftAnsiByCells(value, remainingOffset);
      remainingOffset = 0;
      return style.render(visible);
    }

    return Text(
      '${renderSegment(row.prefix + row.connector, connectorStyle)}'
      '${renderSegment(indicator + icon, labelStyle)}'
      '${renderSegment(row.item.label, labelStyle)}',
      softWrap: false,
      overflow: TextOverflow.clip,
    );
  }
}

/// Tick delivered on each frame of a [_TreeModelScrollController.animateTo]
/// animation.
///
/// Mirrors `ScrollAnimateTickMsg` for widget scroll hosts: carries the
/// controller identity and a generation tag so stale ticks from a cancelled
/// or replaced animation are ignored. [_TreeViewState] forwards matching
/// ticks to [_TreeModelScrollController.handleAnimateTick] from
/// `handleUpdate`.
final class _TreeScrollAnimateTickMsg<T> extends runtime.Msg {
  const _TreeScrollAnimateTickMsg(
    this.controller,
    this.time, {
    required this.generation,
  });

  /// The controller whose animation this tick belongs to.
  final _TreeModelScrollController<T> controller;

  /// Wall-clock time of the tick, used to compute animation progress.
  final DateTime time;

  /// Identifies the animation run that scheduled this tick.
  final int generation;
}

/// In-flight [_TreeModelScrollController.animateTo] animation state.
final class _TreeScrollAnimation {
  _TreeScrollAnimation({
    required this.from,
    required this.to,
    required this.generation,
    required this.duration,
    required this.curve,
  });

  /// Offset the animation started from.
  final int from;

  /// Clamped target offset.
  final int to;

  /// Generation tag carried by this animation's ticks.
  final int generation;

  /// Total animation duration.
  final Duration duration;

  /// Easing curve applied to elapsed progress.
  final Curve curve;

  /// Time of the first tick; null until that tick arrives.
  DateTime? start;
}

final class _TreeModelScrollController<T> extends ScrollController {
  _TreeModelScrollController(this.model);

  final bubbles.TreeModel<T> model;
  final Set<void Function()> _listeners = {};

  /// When true, [animateTo] snaps instantly instead of animating.
  ///
  /// [_TreeViewState] sets this from the ambient reduced-motion policy.
  bool disableAnimations = false;

  _TreeScrollAnimation? _animation;
  int _animationGeneration = 0;

  @override
  int get offset => model.offset;

  @override
  int get viewportExtent => model.height;

  @override
  int get contentExtent => model.rows.length;

  @override
  int get maxOffset => model.maxOffset;

  @override
  double get scrollPercent => maxOffset == 0 ? 0 : offset / maxOffset;

  @override
  bool jumpTo(int offset) {
    _cancelAnimation();
    return _jumpToInternal(offset);
  }

  bool _jumpToInternal(int offset) {
    final changed = model.setOffset(offset);
    if (changed) notify();
    return changed;
  }

  @override
  bool scrollBy(int delta) {
    _cancelAnimation();
    return _scrollByInternal(delta);
  }

  bool _scrollByInternal(int delta) {
    final changed = model.scrollBy(delta);
    if (changed) notify();
    return changed;
  }

  /// Animates the offset to [target], clamped to the scroll range.
  ///
  /// Returns the first tick [runtime.Cmd] to schedule, or null when the
  /// offset snaps immediately: [disableAnimations] is set, [duration] is
  /// not positive, or the controller is already at [target]. A host must
  /// forward [_TreeScrollAnimateTickMsg]s to [handleAnimateTick] for the
  /// animation to advance.
  @override
  runtime.Cmd? animateTo(
    int target, {
    Duration duration = const Duration(milliseconds: 200),
    Curve curve = Curves.easeOut,
  }) {
    final clamped = target.clamp(0, maxOffset);
    if (disableAnimations || duration <= Duration.zero || clamped == offset) {
      jumpTo(clamped);
      return null;
    }
    final generation = ++_animationGeneration;
    _animation = _TreeScrollAnimation(
      from: offset,
      to: clamped,
      generation: generation,
      duration: duration,
      curve: curve,
    );
    return _scheduleAnimateTick(generation);
  }

  /// Advances an in-flight [animateTo] animation for [msg].
  ///
  /// Returns the next tick [runtime.Cmd] while the animation is running, or
  /// null when it settles or [msg] is stale (wrong controller or an obsolete
  /// generation after cancellation or replacement).
  runtime.Cmd? handleAnimateTick(_TreeScrollAnimateTickMsg<T> msg) {
    final animation = _animation;
    if (animation == null ||
        !identical(msg.controller, this) ||
        msg.generation != animation.generation) {
      return null;
    }
    final start = animation.start ??= msg.time;
    final progress = animation.duration == Duration.zero
        ? 1.0
        : (msg.time.difference(start).inMicroseconds /
                  animation.duration.inMicroseconds)
              .clamp(0.0, 1.0);
    final value = progress >= 1.0
        ? animation.to
        : (animation.from +
                  (animation.to - animation.from) *
                      animation.curve.transform(progress))
              .round();
    _jumpToInternal(value);
    if (progress < 1.0) return _scheduleAnimateTick(animation.generation);
    _animation = null;
    return null;
  }

  runtime.Cmd _scheduleAnimateTick(int generation) {
    return runtime.Cmd.tick(
      const Duration(milliseconds: 16),
      (time) =>
          _TreeScrollAnimateTickMsg<T>(this, time, generation: generation),
    );
  }

  void _cancelAnimation() {
    _animation = null;
    _animationGeneration++;
  }

  @override
  void addListener(void Function() listener) {
    _listeners.add(listener);
  }

  @override
  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  void notify() {
    for (final listener in _listeners.toList(growable: false)) {
      listener();
    }
  }

  void dispose() {
    _cancelAnimation();
    _listeners.clear();
  }
}

runtime.Cmd? _batch(Iterable<runtime.Cmd?> commands) {
  final nonNull = commands.whereType<runtime.Cmd>().toList(growable: false);
  if (nonNull.isEmpty) return null;
  if (nonNull.length == 1) return nonNull.single;
  return runtime.Cmd.batch(nonNull);
}
