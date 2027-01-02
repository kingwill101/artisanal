part of 'scroll_widgets.dart';

/// A scrollable list of child widgets.
///
/// Children remain in the element tree (unlike the old implementation that
/// rendered children to strings). Stateful children are fully supported.
/// Every child is built, mounted, and measured on every layout (variable
/// heights and widget separators are exact), so a long list pays for all of
/// its items up front. For large index-based lists that only need the
/// visible window built, prefer [VirtualListView.builder].
///
/// Provide a [ScrollController] to share scroll state with a [Scrollbar].
///
/// Flutter-like constructors are available:
/// - [ListView] for an explicit `children` list
/// - [ListView.builder] for index-based item generation
/// - [ListView.separated] for generated separators between items
typedef IndexedWidgetBuilder = Widget Function(BuildContext context, int index);

typedef IndexedSeparatorBuilder = Widget Function(
  BuildContext context,
  int index,
);

class ListView extends StatefulWidget {
  /// Creates a list view that keeps child widgets mounted.
  ListView({
    List<Widget> children = const <Widget>[],
    this.separator = '\n',
    this.controller,
    this.padding,
    this.handleKeys = true,
    this.mouseWheelDelta = 3,
    this.scrollBehavior,
    super.key,
  }) : _children = children,
       itemBuilder = null,
       separatorBuilder = null,
       itemCount = children.length;

  /// Creates a list view that builds items by index.
  ///
  /// This is not lazy: [itemBuilder] is invoked for every
  /// index in [itemCount] and every built child stays mounted so variable
  /// heights are measured exactly. Results are cached while [itemBuilder],
  /// [separatorBuilder], and [itemCount] compare equal to the previous
  /// widget, so supply a new builder closure when data it captures changes
  /// (an inline lambda gets a new identity on each parent build and rebuilds
  /// as before). Use [VirtualListView.builder] for a truly windowed list.
  ListView.builder({
    required this.itemBuilder,
    required this.itemCount,
    this.separator = '\n',
    this.controller,
    this.padding,
    this.handleKeys = true,
    this.mouseWheelDelta = 3,
    this.scrollBehavior,
    super.key,
  }) : assert(itemCount >= 0),
       _children = null,
       separatorBuilder = null;

  /// Creates a list view with explicit separators between generated items.
  ListView.separated({
    required this.itemBuilder,
    required this.separatorBuilder,
    required this.itemCount,
    this.separator = '\n',
    this.controller,
    this.padding,
    this.handleKeys = true,
    this.mouseWheelDelta = 3,
    this.scrollBehavior,
    super.key,
  }) : assert(itemCount >= 0),
       _children = null;

  final List<Widget>? _children;

  /// Item builder for [ListView.builder] and [ListView.separated].
  final IndexedWidgetBuilder? itemBuilder;

  /// Separator builder for [ListView.separated].
  final IndexedSeparatorBuilder? separatorBuilder;

  /// Number of items produced by [itemBuilder].
  final int itemCount;

  /// Child widgets rendered in order (explicit list constructor only).
  @override
  List<Widget> get children => _children ?? const <Widget>[];

  /// Text inserted between rendered children.
  final String separator;

  /// Optional external scroll controller.
  final ScrollController? controller;

  /// Optional padding around the scrollable content.
  final EdgeInsets? padding;

  /// Whether keyboard keys trigger scrolling.
  final bool handleKeys;

  /// Number of rows scrolled per mouse wheel tick.
  final int mouseWheelDelta;

  /// Explicit wheel policy, taking precedence over the inherited scope.
  final ScrollBehavior? scrollBehavior;

  @override
  State createState() => _ListViewState();
}

class _ListViewState extends State<ListView> {
  final _wheel = _ScrollWheelHandler();
  WidgetScrollController? _ownController;
  bool _disableAnimations = false;

  // Last builder output, reused while the builder identity, separator
  // builder, and item count are unchanged. Shortcut: a stored builder that
  // reads mutated captured state serves stale items until the parent passes
  // a new closure (or an inherited dependency changes); inline lambdas are
  // new instances per parent build and miss the cache as before.
  List<Widget>? _cachedBuiltChildren;
  IndexedWidgetBuilder? _cachedItemBuilder;
  IndexedSeparatorBuilder? _cachedSeparatorBuilder;
  int _cachedItemCount = -1;

  ScrollController get _effectiveController =>
      widget.controller ?? (_ownController ??= WidgetScrollController());

  @override
  void initState() {
    super.initState();
    _effectiveController.addListener(_markNeedsPaintScrollOnly);
  }

  @override
  Cmd? didUpdateWidget(covariant ListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      (oldWidget.controller ?? _ownController)?.removeListener(
        _markNeedsPaintScrollOnly,
      );
      if (widget.controller != null) {
        _ownController = null;
      }
      _effectiveController.addListener(_markNeedsPaintScrollOnly);
      _applyDisableAnimations();
    }
    return null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Inherited inputs the builder may have read can change here; rebuild.
    _cachedBuiltChildren = null;
    _disableAnimations = MediaQuery.disableAnimationsOf(context);
    _applyDisableAnimations();
  }

  void _applyDisableAnimations() {
    final controller = _effectiveController;
    if (controller is WidgetScrollController) {
      controller.disableAnimations = _disableAnimations;
    }
  }

  @override
  void dispose() {
    _effectiveController.removeListener(_markNeedsPaintScrollOnly);
    super.dispose();
  }

  /// Schedules a repaint for scroll-offset changes only. Does NOT invalidate
  /// the viewport's child paint cache because the child content hasn't changed.
  void _markNeedsPaintScrollOnly() {
    final element = elementOf(widget);
    element?.markNeedsPaintScrollOnly();
  }

  bool _scrollBy(int delta) {
    final changed = _effectiveController.scrollBy(delta);
    if (changed) _markNeedsPaintScrollOnly();
    return changed;
  }

  bool _handleKey(terminal_keys.Key key) {
    final viewportHeight = _effectiveController.viewportExtent;
    switch (key.type) {
      case terminal_keys.KeyType.up:
        return _scrollBy(-1);
      case terminal_keys.KeyType.down:
        return _scrollBy(1);
      case terminal_keys.KeyType.pageUp:
        if (viewportHeight <= 0) return false;
        return _scrollBy(-viewportHeight);
      case terminal_keys.KeyType.pageDown:
        if (viewportHeight <= 0) return false;
        return _scrollBy(viewportHeight);
      case terminal_keys.KeyType.home:
        if (_effectiveController.jumpTo(0)) {
          _markNeedsPaintScrollOnly();
          return true;
        }
        return false;
      case terminal_keys.KeyType.end:
        if (_effectiveController.jumpTo(_effectiveController.maxOffset)) {
          _markNeedsPaintScrollOnly();
          return true;
        }
        return false;
      default:
        return false;
    }
  }

  @override
  Cmd? handleUpdate(Msg msg) {
    final controller = _effectiveController;
    if (msg is ScrollAnimateTickMsg &&
        identical(msg.controller, controller) &&
        controller is WidgetScrollController) {
      return controller.handleAnimateTick(msg);
    }
    if (msg is HitTestMouseMsg) {
      final local = msg.event.copyWith(
        x: msg.localX.toInt(),
        y: msg.localY.toInt(),
      );
      if (_isWheelEvent(local)) {
        final delta = _wheel.delta(
          context,
          local.button,
          _effectiveController,
          fallback: widget.mouseWheelDelta,
          behavior: widget.scrollBehavior,
        );
        if (delta != 0) _scrollBy(delta);
        return Cmd.none();
      }
    }
    if (widget.handleKeys && msg is KeyMsg) {
      if (_handleKey(msg.key)) {
        final el = elementOf(widget);
        if (el != null && hasFocusWithin(el, FocusScope.of(context))) {
          return Cmd.none();
        }
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final builtChildren = _buildChildren(context);

    Widget body = _ListViewViewport(
      controller: _effectiveController,
      separator: widget.separator,
      children: builtChildren,
    );

    final padding = widget.padding;
    if (padding != null) {
      body = Padding(padding: padding, child: body);
    }

    return body;
  }

  List<Widget> _buildChildren(BuildContext context) {
    final staticChildren = widget._children;
    if (staticChildren != null) {
      return staticChildren;
    }

    final itemBuilder = widget.itemBuilder;
    if (itemBuilder == null || widget.itemCount <= 0) {
      return const <Widget>[];
    }

    final separatorBuilder = widget.separatorBuilder;
    final cached = _cachedBuiltChildren;
    if (cached != null &&
        _cachedItemBuilder == itemBuilder &&
        _cachedSeparatorBuilder == separatorBuilder &&
        _cachedItemCount == widget.itemCount) {
      return cached;
    }

    final List<Widget> result;
    if (separatorBuilder == null) {
      result = List<Widget>.generate(
        widget.itemCount,
        (index) => itemBuilder(context, index),
      );
    } else {
      final built = <Widget>[];
      for (var i = 0; i < widget.itemCount; i++) {
        built.add(itemBuilder(context, i));
        if (i < widget.itemCount - 1) {
          built.add(separatorBuilder(context, i));
        }
      }
      result = built;
    }
    _cachedBuiltChildren = result;
    _cachedItemBuilder = itemBuilder;
    _cachedSeparatorBuilder = separatorBuilder;
    _cachedItemCount = widget.itemCount;
    return result;
  }
}

/// Internal multi-child render object widget for [ListView].
class _ListViewViewport extends MultiChildRenderObjectWidget {
  _ListViewViewport({
    required this.controller,
    required this.separator,
    required super.children,
  });

  final ScrollController controller;
  final String separator;

  @override
  RenderObject createRenderObject() {
    return RenderListViewScrollViewport(
      controller: controller,
      separator: separator,
    );
  }

  @override
  void updateRenderObject(RenderObject renderObject) {
    final rv = renderObject as RenderListViewScrollViewport;
    if (rv.separator != separator) {
      rv.invalidateChildPaintCache();
    }
    rv
      ..controller = controller
      ..separator = separator;
  }

  @override
  Object view() {
    if (children.isEmpty) return '';
    final buffer = StringBuffer();
    for (var i = 0; i < children.length; i++) {
      final text = renderWidget(children[i]);
      buffer.write(text);
      _writeListItemBoundary(
        buffer,
        itemText: text,
        separator: separator,
        hasNext: i < children.length - 1,
      );
    }
    return buffer.toString();
  }
}

/// Render object for [_ListViewViewport].
///
/// Lays out all children (so they stay in the element tree), paints them,
/// joins with [separator], and clips to the viewport window based on
/// scroll offset.
class RenderListViewScrollViewport extends RenderBox {
  RenderListViewScrollViewport({
    required this.controller,
    required this.separator,
  });

  @override
  bool get clipsDescendantsToBounds => true;

  ScrollController controller;

  String separator;

  // --- Paint cache ---
  List<String>? _cachedChildPaintLines;
  BoxConstraints? _cachedChildConstraints;
  double? _cachedTotalHeight;
  int? _cachedChildCount;

  /// Marks the cached child paint output as stale.
  void invalidateChildPaintCache() {
    _cachedChildPaintLines = null;
  }

  @override
  void markDescendantNeedsPaint() {
    final shouldInvalidateCache = children.any((child) => child.paintDirty);
    super.markDescendantNeedsPaint();
    if (shouldInvalidateCache) {
      invalidateChildPaintCache();
    }
  }

  @override
  void layout(BoxConstraints constraints) {
    super.layout(constraints);

    // Layout all children with unconstrained height.
    final childConstraints = BoxConstraints(
      minWidth: constraints.minWidth,
      maxWidth: constraints.maxWidth,
    );
    var maxChildWidth = 0.0;
    var totalHeight = 0.0;
    var y = 0.0;
    final separatorBreaks = _separatorBreaks(separator);
    for (var i = 0; i < children.length; i++) {
      final child = children[i];
      child.layout(childConstraints);
      child.offset = Offset(0, y);

      maxChildWidth = math.max(maxChildWidth, child.size.width);
      totalHeight += child.size.height;
      y += child.size.height;

      if (i < children.length - 1) {
        totalHeight += separatorBreaks;
        y += separatorBreaks;
      }
    }

    // Invalidate paint cache if constraints, total height, or child count
    // changed.
    if (_cachedChildConstraints != childConstraints ||
        _cachedTotalHeight != totalHeight ||
        _cachedChildCount != children.length) {
      _cachedChildPaintLines = null;
      _cachedChildConstraints = childConstraints;
      _cachedTotalHeight = totalHeight;
      _cachedChildCount = children.length;
    }

    size = constraints.constrain(Size(maxChildWidth, constraints.maxHeight));

    final viewportHeight = size.height.round();
    final contentHeight = totalHeight.round();
    if (controller is WidgetScrollController) {
      (controller as WidgetScrollController).updateMetrics(
        viewportExtent: viewportHeight,
        contentExtent: contentHeight,
      );
    } else if (controller is ListViewController) {
      final lvc = controller as ListViewController;
      lvc.setViewportHeight(viewportHeight);
      lvc.setContentHeight(contentHeight);
    }
  }

  @override
  String paint() {
    if (children.isEmpty) return '';

    // Use cached content lines if available; otherwise paint all children
    // and cache the result.
    final lines = _cachedChildPaintLines ?? _paintAndCacheChildren();
    if (lines.isEmpty) return '';

    final viewportHeight = size.height.round();
    final scrollOffset = controller.offset.clamp(0, controller.maxOffset);

    if (scrollOffset >= lines.length) return '';
    final endLine = math.min(lines.length, scrollOffset + viewportHeight);
    final visible = lines.sublist(scrollOffset, endLine);

    while (visible.length < viewportHeight) {
      visible.add('');
    }

    return visible.join('\n');
  }

  @override
  bool hitTest(
    HitTestResult result, {
    required double localX,
    required double localY,
  }) {
    if (localX < 0 ||
        localY < 0 ||
        localX >= size.width ||
        localY >= size.height) {
      return false;
    }

    if (children.isEmpty) return true;

    final offset = controller.offset.clamp(0, controller.maxOffset).toDouble();
    final contentY = localY + offset;
    final separatorBreaks = _separatorBreaks(separator).toDouble();
    var top = 0.0;

    for (var i = 0; i < children.length; i++) {
      final child = children[i];
      final bottom = top + child.size.height;

      if (contentY >= top && contentY < bottom) {
        final childX = localX - child.offset.dx;
        final childY = contentY - child.offset.dy;
        child.hitTest(result, localX: childX, localY: childY);
        break;
      }

      top = bottom;
      if (i < children.length - 1) {
        top += separatorBreaks;
      }
    }

    // Capture the hit for wheel/key scrolling even when no child is hit.
    return true;
  }

  List<String> _paintAndCacheChildren() {
    final buffer = StringBuffer();
    for (var i = 0; i < children.length; i++) {
      final text = children[i].paint();
      buffer.write(text);
      _writeListItemBoundary(
        buffer,
        itemText: text,
        separator: separator,
        hasNext: i < children.length - 1,
      );
    }
    final allContent = buffer.toString();
    _cachedChildPaintLines = allContent.split('\n');
    return _cachedChildPaintLines!;
  }
}
