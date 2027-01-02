part of 'scroll_widgets.dart';

/// A render-object driven list view that only paints visible items.
///
/// This is optimized for long lists. By default it assumes fixed-height rows
/// using [itemExtent]. When [variableHeight] is true, each child is measured
/// on demand and the list uses [estimatedItemExtent] for items that have not
/// been measured yet.
class VirtualListView extends StatefulWidget {
  /// Creates a virtualized list view.
  VirtualListView({
    required List<Widget> children,
    this.width,
    this.height,
    this.itemExtent = 1,
    this.estimatedItemExtent,
    this.variableHeight = false,
    this.cacheExtentItems = 0,
    this.separator = '\n',
    this.handleKeys = true,
    this.mouseWheelEnabled = true,
    this.mouseWheelDelta = 3,
    this.scrollBehavior,
    this.enableSelection = false,
    this.autoCopySelectionOnMouseUp = false,
    this.autoCopySelectionOnExit = false,
    this.clearSelectionAfterAutoCopy = true,
    this.controller,
    this.zoneId,
    DateTime Function()? nowProvider,
    super.key,
  }) : assert(cacheExtentItems >= 0),
       _children = children,
       itemBuilder = null,
       itemCount = children.length,
       nowProvider = nowProvider ?? _defaultNowProvider;

  /// Creates a virtualized list view that lazily builds children by index.
  VirtualListView.builder({
    required this.itemBuilder,
    required this.itemCount,
    this.width,
    this.height,
    this.itemExtent = 1,
    this.estimatedItemExtent,
    this.variableHeight = false,
    this.cacheExtentItems = 0,
    this.separator = '\n',
    this.handleKeys = true,
    this.mouseWheelEnabled = true,
    this.mouseWheelDelta = 3,
    this.scrollBehavior,
    this.enableSelection = false,
    this.autoCopySelectionOnMouseUp = false,
    this.autoCopySelectionOnExit = false,
    this.clearSelectionAfterAutoCopy = true,
    this.controller,
    this.zoneId,
    DateTime Function()? nowProvider,
    super.key,
  }) : assert(itemCount >= 0),
       assert(cacheExtentItems >= 0),
       _children = null,
       nowProvider = nowProvider ?? _defaultNowProvider;

  /// Child widgets rendered by index.
  @override
  List<Widget> get children => _children ?? const <Widget>[];

  final List<Widget>? _children;

  /// Item builder used by [VirtualListView.builder].
  final IndexedWidgetBuilder? itemBuilder;

  /// Number of list items.
  final int itemCount;

  /// Optional explicit width in columns.
  final int? width;

  /// Optional explicit height in rows.
  final int? height;

  /// Fixed item height used when [variableHeight] is false.
  final int itemExtent;

  /// Estimated height in rows for items when [variableHeight] is true.
  ///
  /// Defaults to [itemExtent] when null.
  final int? estimatedItemExtent;

  /// Whether to measure children dynamically instead of using [itemExtent].
  final bool variableHeight;

  /// Number of off-screen item elements to retain before and after the
  /// visible range when using the builder constructor.
  final int cacheExtentItems;

  /// Text inserted between items.
  final String separator;

  /// Whether keyboard keys trigger scrolling.
  final bool handleKeys;

  /// Whether mouse wheel messages trigger scrolling.
  final bool mouseWheelEnabled;

  /// Number of rows scrolled per mouse wheel tick.
  final int mouseWheelDelta;

  /// Explicit wheel policy, taking precedence over the inherited scope.
  final ScrollBehavior? scrollBehavior;

  /// Whether in-app text selection is enabled.
  final bool enableSelection;

  /// Whether to auto-copy selected text when mouse button is released.
  final bool autoCopySelectionOnMouseUp;

  /// Whether to auto-copy selected text immediately when drag leaves bounds.
  final bool autoCopySelectionOnExit;

  /// Whether to clear selection after auto-copy.
  final bool clearSelectionAfterAutoCopy;

  /// Optional external scroll controller.
  final ScrollController? controller;

  /// Optional mouse zone id override.
  final String? zoneId;

  /// Logical clock used for wheel acceleration and click sequencing.
  final DateTime Function() nowProvider;

  @override
  State createState() => _VirtualListViewState();
}

class _VirtualListViewState extends State<VirtualListView> {
  final _wheel = _ScrollWheelHandler();
  late ScrollController _controller;
  bool _controllerAttached = false;
  MouseMsg? _lastSelectionHitMouse;
  bool _disableAnimations = false;

  String get _zoneId => widget.zoneId ?? 'listview-${widget.id}';

  @override
  void initState() {
    super.initState();
    _attachController(widget.controller);
  }

  @override
  Cmd? didUpdateWidget(covariant VirtualListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      _attachController(widget.controller);
    }
    return null;
  }

  void _attachController(ScrollController? controller) {
    if (_controllerAttached) {
      _controller.removeListener(_markNeedsPaintScrollOnly);
    }
    _controller = controller ?? ListViewController();
    _controller.addListener(_markNeedsPaintScrollOnly);
    _controllerAttached = true;
    _applyDisableAnimations();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disableAnimations = MediaQuery.disableAnimationsOf(context);
    _applyDisableAnimations();
  }

  void _applyDisableAnimations() {
    final controller = _controller;
    if (controller is WidgetScrollController) {
      controller.disableAnimations = _disableAnimations;
    }
  }

  @override
  void dispose() {
    if (_controllerAttached) {
      _controller.removeListener(_markNeedsPaintScrollOnly);
    }
    super.dispose();
  }

  void _markNeedsPaint() {
    final element = elementOf(widget);
    element?.markNeedsPaint();
  }

  void _markNeedsPaintScrollOnly() {
    final element = elementOf(widget);
    element?.markNeedsPaintScrollOnly();
  }

  bool _scrollBy(int delta) {
    final before = _controller.offset;
    final changed = _controller.scrollBy(delta);
    final after = _controller.offset;
    if (changed) {
      _markNeedsPaintScrollOnly();
    }
    _traceScroll(
      'virtual_list.scrollBy '
      'id=${widget.id} delta=$delta from=$before to=$after '
      'max=${_controller.maxOffset} changed=$changed',
    );
    return changed;
  }

  bool _handleKey(terminal_keys.Key key) {
    final viewportHeight = _controller.viewportExtent > 0
        ? _controller.viewportExtent
        : null;
    switch (key.type) {
      case terminal_keys.KeyType.up:
        return _scrollBy(-1);
      case terminal_keys.KeyType.down:
        return _scrollBy(1);
      case terminal_keys.KeyType.pageUp:
        if (viewportHeight == null) return false;
        return _scrollBy(-viewportHeight);
      case terminal_keys.KeyType.pageDown:
        if (viewportHeight == null) return false;
        return _scrollBy(viewportHeight);
      case terminal_keys.KeyType.home:
        if (_controller.jumpTo(0)) {
          _markNeedsPaintScrollOnly();
          return true;
        }
        return false;
      case terminal_keys.KeyType.end:
        if (_controller.jumpTo(_controller.maxOffset)) {
          _markNeedsPaintScrollOnly();
          return true;
        }
        return false;
      default:
        return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectionHighlightStyle = selectionHighlightStyleForTheme(
      ThemeScope.of(context),
    );
    final itemBuilder = widget.itemBuilder;
    if (itemBuilder != null) {
      return _VirtualListBuilderViewport(
        controller: _controller,
        zoneId: _zoneId,
        width: widget.width,
        height: widget.height,
        itemExtent: widget.itemExtent,
        estimatedItemExtent: widget.estimatedItemExtent,
        variableHeight: widget.variableHeight,
        cacheExtentItems: widget.cacheExtentItems,
        separator: widget.separator,
        selectionHighlightStyle: selectionHighlightStyle,
        itemBuilder: itemBuilder,
        itemCount: widget.itemCount,
      );
    }
    return _VirtualListViewport(
      controller: _controller,
      zoneId: _zoneId,
      width: widget.width,
      height: widget.height,
      itemExtent: widget.itemExtent,
      estimatedItemExtent: widget.estimatedItemExtent,
      variableHeight: widget.variableHeight,
      cacheExtentItems: widget.cacheExtentItems,
      separator: widget.separator,
      selectionHighlightStyle: selectionHighlightStyle,
      children: widget.children,
    );
  }

  @override
  Cmd? handleUpdate(Msg msg) {
    final controller = _controller;
    if (msg is ScrollAnimateTickMsg &&
        identical(msg.controller, controller) &&
        controller is WidgetScrollController) {
      return controller.handleAnimateTick(msg);
    }
    Cmd? cmd;
    final selectionEnabled =
        widget.enableSelection && !textSelectionDisabledFor(context);

    // ---- New: render-tree hit-test dispatch ----
    if (msg is HitTestMouseMsg) {
      if (selectionEnabled) {
        _lastSelectionHitMouse = msg.event;
      }
      if (widget.mouseWheelEnabled) {
        final local = msg.event.copyWith(
          x: msg.localX.toInt(),
          y: msg.localY.toInt(),
        );
        if (_isWheelEvent(local)) {
          final delta = _wheel.delta(
            context,
            local.button,
            _controller,
            fallback: widget.mouseWheelDelta,
            behavior: widget.scrollBehavior,
            timestamp: Duration(
              microseconds: widget.nowProvider().microsecondsSinceEpoch,
            ),
          );
          _traceScroll(
            'virtual_list.wheel.hit '
            'id=${widget.id} local=(${local.x},${local.y}) '
            'button=${local.button} delta=$delta '
            'offset=${_controller.offset} max=${_controller.maxOffset}',
          );
          if (delta != 0) _scrollBy(delta);
          return cmd ?? Cmd.none();
        }
      }
      if (selectionEnabled) {
        cmd = _handleSelectionMouse(msg) ?? cmd;
      }
    }

    if (msg is MouseMsg && selectionEnabled && widget.autoCopySelectionOnExit) {
      final ctrl = _controller;
      if (ctrl is WidgetScrollController && ctrl._selecting) {
        final sameAsHit =
            _lastSelectionHitMouse != null && msg == _lastSelectionHitMouse;
        if (!sameAsHit &&
            (msg.action == MouseAction.motion ||
                msg.action == MouseAction.release)) {
          ctrl._selecting = false;
          return _copyCurrentSelection(
            clearAfterCopy: widget.clearSelectionAfterAutoCopy,
          );
        }
      }
    }

    if (msg is KeyMsg) {
      if (selectionEnabled) {
        final selectionCmd = _handleSelectionKey(msg);
        if (selectionCmd != null) return selectionCmd;
      }
      if (widget.handleKeys && _handleKey(msg.key)) {
        final el = elementOf(widget);
        if (el != null && hasFocusWithin(el, FocusScope.of(context))) {
          return Cmd.none();
        }
      }
    }

    return cmd;
  }

  Cmd? _handleSelectionMouse(HitTestMouseMsg msg) {
    final ctrl = _controller;
    if (ctrl is! WidgetScrollController) return null;

    final event = msg.event;
    final ro = _findRenderViewport();
    final vpGlobalY = ro != null ? _roGlobalY(ro) : 0.0;
    final vpGlobalX = ro != null ? _roGlobalX(ro) : 0.0;
    final contentX = (event.x - vpGlobalX).toInt();
    final viewportLocalY = (event.y - vpGlobalY).toInt();
    final contentY = viewportLocalY + ctrl.offset;

    if (event.action == MouseAction.motion && ctrl._selecting) {
      final viewportHeight = _controller.viewportExtent;
      final scrollDelta = _selectionAutoScrollDelta(
        localY: viewportLocalY,
        viewportHeight: viewportHeight,
      );
      if (scrollDelta != 0) {
        _scrollBy(scrollDelta);
      }
      final clampedLocalY = _clampSelectionViewportY(
        viewportLocalY,
        viewportHeight,
      );
      ctrl._selectionEnd = (x: contentX, y: clampedLocalY + ctrl.offset);
      _markNeedsPaint();
      return null;
    }
    if (event.action == MouseAction.release && ctrl._selecting) {
      ctrl._selecting = false;
      if (widget.autoCopySelectionOnMouseUp) {
        return _copyCurrentSelection(
          clearAfterCopy: widget.clearSelectionAfterAutoCopy,
        );
      }
      return null;
    }

    if (event.button == MouseButton.left && event.action == MouseAction.press) {
      final now = widget.nowProvider();
      final pos = (x: contentX, y: contentY);
      final isSequential =
          ctrl._lastClickTime != null &&
          now.difference(ctrl._lastClickTime!) <
              const Duration(milliseconds: 500) &&
          ctrl._lastClickPos == pos;
      final clickCount = isSequential
          ? math.min(ctrl._lastClickCount + 1, 3)
          : 1;
      ctrl
        .._lastClickTime = now
        .._lastClickPos = pos
        .._lastClickCount = clickCount;

      if (clickCount == 2) {
        final ro = _findRenderViewport();
        if (ro != null) {
          final lines = ro.allContentLinesForSelection();
          final (wordStart, wordEnd) = findWordAt(lines, contentX, contentY);
          ctrl._selectionStart = (x: wordStart, y: contentY);
          ctrl._selectionEnd = (x: wordEnd, y: contentY);
          ctrl._selecting = false;
          _markNeedsPaint();
        }
        return null;
      }
      if (clickCount >= 3) {
        final ro = _findRenderViewport();
        if (ro != null) {
          final lines = ro.allContentLinesForSelection();
          final (lineStart, lineEnd) = findLineAt(lines, contentY);
          ctrl._selectionStart = (x: lineStart, y: contentY);
          ctrl._selectionEnd = (x: lineEnd, y: contentY);
          ctrl._selecting = false;
          _markNeedsPaint();
        }
        return null;
      }

      ctrl._selectionStart = pos;
      ctrl._selectionEnd = pos;
      ctrl._selecting = true;
      _markNeedsPaint();
      return null;
    }

    return null;
  }

  Cmd? _handleSelectionKey(KeyMsg msg) {
    final ctrl = _controller;
    if (ctrl is! WidgetScrollController) return null;
    if (msg.key.char == 'c' && msg.key.ctrl && ctrl.hasSelection) {
      return _copyCurrentSelection(clearAfterCopy: false);
    }
    return null;
  }

  Cmd? _copyCurrentSelection({required bool clearAfterCopy}) {
    final ctrl = _controller;
    if (ctrl is! WidgetScrollController) return null;
    if (!ctrl.hasSelection) return null;

    final ro = _findRenderViewport();
    if (ro == null) {
      if (clearAfterCopy) ctrl.clearSelection();
      return null;
    }

    final lines = ro.allContentLinesForSelection();
    final text = ctrl.getSelectedText(lines);
    if (text.isEmpty) {
      if (clearAfterCopy) ctrl.clearSelection();
      return null;
    }

    if (clearAfterCopy) {
      ctrl.clearSelection();
    }
    return Cmd.setClipboard(text);
  }

  RenderListViewport? _findRenderViewport() {
    final el = elementOf(widget);
    if (el == null) return null;
    RenderListViewport? result;
    void visit(Element e) {
      if (result != null) return;
      if (e is RenderObjectElement && e.renderObject is RenderListViewport) {
        result = e.renderObject as RenderListViewport;
        return;
      }
      for (final child in e.children) {
        visit(child);
        if (result != null) return;
      }
    }

    visit(el);
    return result;
  }
}

class _VirtualListViewport extends MultiChildRenderObjectWidget {
  _VirtualListViewport({
    required this.controller,
    required this.zoneId,
    required this.width,
    required this.height,
    required this.itemExtent,
    required this.estimatedItemExtent,
    required this.variableHeight,
    required this.cacheExtentItems,
    required this.separator,
    required this.selectionHighlightStyle,
    required super.children,
  });

  final ScrollController controller;
  final String zoneId;
  final int? width;
  final int? height;
  final int itemExtent;
  final int? estimatedItemExtent;
  final bool variableHeight;
  final int cacheExtentItems;
  final String separator;
  final Style selectionHighlightStyle;

  @override
  RenderObject createRenderObject() {
    return RenderListViewport(
      controller: controller,
      zoneId: zoneId,
      width: width,
      height: height,
      itemExtent: itemExtent,
      estimatedItemExtent: estimatedItemExtent,
      variableHeight: variableHeight,
      cacheExtentItems: cacheExtentItems,
      separator: separator,
      selectionHighlightStyle: selectionHighlightStyle,
    );
  }

  @override
  void updateRenderObject(RenderObject renderObject) {
    final viewport = renderObject as RenderListViewport;
    viewport
      ..controller = controller
      ..zoneId = zoneId
      ..width = width
      ..height = height
      ..itemExtent = itemExtent
      ..estimatedItemExtent = estimatedItemExtent
      ..variableHeight = variableHeight
      ..cacheExtentItems = cacheExtentItems
      ..separator = separator
      ..selectionHighlightStyle = selectionHighlightStyle;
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

class _VirtualListBuilderViewport extends LazyRenderObjectWidget {
  _VirtualListBuilderViewport({
    required this.controller,
    required this.zoneId,
    required this.width,
    required this.height,
    required this.itemExtent,
    required this.estimatedItemExtent,
    required this.variableHeight,
    required this.cacheExtentItems,
    required this.separator,
    required this.selectionHighlightStyle,
    required this.itemBuilder,
    required this.itemCount,
  });

  final ScrollController controller;
  final String zoneId;
  final int? width;
  final int? height;
  final int itemExtent;
  final int? estimatedItemExtent;
  final bool variableHeight;
  final int cacheExtentItems;
  final String separator;
  final Style selectionHighlightStyle;
  final IndexedWidgetBuilder itemBuilder;

  final int itemCount;

  @override
  int get childCount => itemCount;

  @override
  Widget buildChild(BuildContext context, int index) {
    return itemBuilder(context, index);
  }

  @override
  RenderObject createRenderObject() {
    return RenderListViewport(
      controller: controller,
      zoneId: zoneId,
      width: width,
      height: height,
      itemExtent: itemExtent,
      estimatedItemExtent: estimatedItemExtent,
      variableHeight: variableHeight,
      cacheExtentItems: cacheExtentItems,
      separator: separator,
      selectionHighlightStyle: selectionHighlightStyle,
    );
  }

  @override
  void updateRenderObject(RenderObject renderObject) {
    final viewport = renderObject as RenderListViewport;
    viewport
      ..controller = controller
      ..zoneId = zoneId
      ..width = width
      ..height = height
      ..itemExtent = itemExtent
      ..estimatedItemExtent = estimatedItemExtent
      ..variableHeight = variableHeight
      ..cacheExtentItems = cacheExtentItems
      ..separator = separator
      ..selectionHighlightStyle = selectionHighlightStyle;
  }

  @override
  Object view() => '';
}

/// Render object backing [VirtualListView].
///
/// It virtualizes painting to only include visible items and supports both
/// fixed-height and variable-height modes.
class RenderListViewport extends RenderBox implements LazyRenderObjectHost {
  static const int _smallListExactResolutionLimit = 20_000;

  @override
  bool get clipsDescendantsToBounds => true;

  RenderListViewport({
    required this.controller,
    required this.zoneId,
    required this.width,
    required this.height,
    required this.itemExtent,
    required this.estimatedItemExtent,
    required this.variableHeight,
    required this.cacheExtentItems,
    required this.separator,
    required this.selectionHighlightStyle,
  });

  ScrollController controller;
  String zoneId;
  int? width;
  int? height;
  int itemExtent;
  int? estimatedItemExtent;
  bool variableHeight;
  int cacheExtentItems;
  String separator;
  Style selectionHighlightStyle;
  LazyRenderObjectChildManager? _childManager;

  final Map<int, int> _measuredHeights = <int, int>{};
  final Map<int, _ChildPaintSnapshot> _childPaintCache =
      <int, _ChildPaintSnapshot>{};
  final _FenwickTree _strideTree = _FenwickTree(0);
  int _cachedItemCount = -1;
  int _cachedSeparatorBreaks = -1;
  int? _lastMaxWidth;
  bool _needsRepaint = false;
  int _lastPaintOffset = -1;
  int _lastPaintViewportHeight = -1;
  int _lastOffsetInItem = 0;
  final List<_VisibleItemHit> _lastVisibleHits = <_VisibleItemHit>[];
  String? _cachedVisibleContent;
  int _cachedVisibleOffset = -1;
  int _cachedVisibleViewportHeight = -1;
  int _cachedVisibleMaxWidth = -1;
  int _cachedVisibleItemCount = -1;
  int _cachedVisibleSeparatorBreaks = -1;
  bool _cachedVisibleVariableHeight = false;

  @override
  set childManager(LazyRenderObjectChildManager? manager) {
    if (identical(_childManager, manager)) return;
    _childManager = manager;
    _clearMeasurements();
  }

  int get _itemCount => _childManager?.childCount ?? children.length;

  int get debugActiveChildCount =>
      _childManager?.activeChildCount ?? children.length;

  Set<int> get debugActiveChildIndices =>
      _childManager?.activeChildIndices ?? const <int>{};

  /// Returns the content-space row of an already mounted item render object.
  ///
  /// Virtual items retain local offsets; their position in the list is applied
  /// during painting and hit testing rather than stored in [RenderObject.offset].
  /// Coordinate consumers such as shared text selection must include this row
  /// when walking from an item into its viewport. Unmounted children return null
  /// without materializing additional items.
  int? contentOffsetForChild(RenderObject child) {
    final indices =
        _childManager?.activeChildIndices ??
        Iterable<int>.generate(children.length);
    for (final index in indices) {
      if (!identical(_childAt(index), child)) continue;
      if (!variableHeight) {
        return index * (math.max(1, itemExtent) + _separatorBreaks(separator));
      }
      return _itemStartOffset(index);
    }
    return null;
  }

  RenderObject _childAt(int index) {
    final manager = _childManager;
    if (manager != null) {
      return manager.resolveRenderObject(index);
    }
    return children[index];
  }

  void _retainActiveChildIndices(Set<int> indices) {
    _childManager?.retainChildIndices(indices);
  }

  bool _setMetrics({required int viewportExtent, required int contentExtent}) {
    final c = controller;
    if (c is WidgetScrollController) {
      return c.updateMetrics(
        viewportExtent: viewportExtent,
        contentExtent: contentExtent,
      );
    }
    if (c is ListViewController) {
      final changedViewport = c.setViewportHeight(viewportExtent);
      final changedContent = c.setContentHeight(contentExtent);
      return changedViewport || changedContent;
    }
    return false;
  }

  bool _setContentExtent(int contentExtent) {
    final c = controller;
    if (c is WidgetScrollController) {
      return c.updateMetrics(
        viewportExtent: c.viewportExtent,
        contentExtent: contentExtent,
      );
    }
    if (c is ListViewController) {
      return c.setContentHeight(contentExtent);
    }
    return false;
  }

  void _invalidateVisiblePaintCache() {
    _cachedVisibleContent = null;
    _cachedVisibleOffset = -1;
    _cachedVisibleViewportHeight = -1;
    _cachedVisibleMaxWidth = -1;
    _cachedVisibleItemCount = -1;
    _cachedVisibleSeparatorBreaks = -1;
  }

  void _invalidateMeasurements() {
    // Keep the measured-height cache valid; prefix queries now read directly
    // from the Fenwick tree.
  }

  void _clearMeasurements() {
    assert(
      _strideTree.total >= 0,
      '_clearMeasurements: stride tree total must be non-negative (was ${_strideTree.total})',
    );
    _invalidateMeasurements();
    _measuredHeights.clear();
    _childPaintCache.clear();
    _invalidateVisiblePaintCache();
    _strideTree.resize(0);
    _cachedItemCount = -1;
    _cachedSeparatorBreaks = -1;
  }

  void _preMeasureItems({
    required int itemCount,
    required int maxWidth,
    required int estimate,
    required int separatorBreaks,
    required int viewportHeight,
  }) {
    if (maxWidth <= 0 || viewportHeight <= 0 || itemCount == 0) return;
    final firstVisible = debugResolveOffsetForContentOffset(controller.offset)
        .index;
    final visibleItems = (viewportHeight + estimate - 1) ~/ estimate;
    final start = firstVisible;
    final end = math.min(
      itemCount,
      firstVisible + visibleItems + cacheExtentItems,
    );
    for (var i = start; i < end; i++) {
      if (_measuredHeights.containsKey(i)) continue;
      final resolved = _resolveChildPaint(index: i, maxWidth: maxWidth);
      if (_measuredHeights[i] != resolved.measured) {
        _storeMeasuredHeight(
          index: i,
          measured: resolved.measured,
          itemCount: itemCount,
          estimate: estimate,
          separatorBreaks: separatorBreaks,
        );
      }
    }
  }

  @override
  void markDescendantNeedsPaint() {
    super.markDescendantNeedsPaint();
    _needsRepaint = true;
    _invalidateVisiblePaintCache();
  }

  void _resetRepaintFlag() {
    _needsRepaint = false;
  }

  void _resetVisibleHitCache() {
    _lastVisibleHits.clear();
    _lastPaintOffset = -1;
    _lastPaintViewportHeight = -1;
    _lastOffsetInItem = 0;
  }

  bool _canUseVisiblePaintCache({
    required int offset,
    required int viewportHeight,
    required int maxWidth,
    required int itemCount,
    required int separatorBreaks,
    required bool isVariableHeight,
  }) {
    if (_needsRepaint || _cachedVisibleContent == null) return false;
    return _cachedVisibleOffset == offset &&
        _cachedVisibleViewportHeight == viewportHeight &&
        (_cachedVisibleMaxWidth - maxWidth).abs() <= 4 &&
        _cachedVisibleItemCount == itemCount &&
        _cachedVisibleSeparatorBreaks == separatorBreaks &&
        _cachedVisibleVariableHeight == isVariableHeight;
  }

  void _storeVisiblePaintCache({
    required String visible,
    required int offset,
    required int viewportHeight,
    required int maxWidth,
    required int itemCount,
    required int separatorBreaks,
    required bool isVariableHeight,
  }) {
    _cachedVisibleContent = visible;
    _cachedVisibleOffset = offset;
    _cachedVisibleViewportHeight = viewportHeight;
    _cachedVisibleMaxWidth = maxWidth;
    _cachedVisibleItemCount = itemCount;
    _cachedVisibleSeparatorBreaks = separatorBreaks;
    _cachedVisibleVariableHeight = isVariableHeight;
  }

  void _syncCache(int itemCount, int separatorBreaks, int estimate) {
    if (_cachedItemCount != itemCount ||
        _cachedSeparatorBreaks != separatorBreaks) {
      _traceScroll(
        'virtual_list.sync_cache_rebuild '
        'zone=$zoneId items=$itemCount estimate=$estimate '
        'sep=$separatorBreaks prevItems=$_cachedItemCount prevSep=$_cachedSeparatorBreaks',
      );
      _cachedItemCount = itemCount;
      _cachedSeparatorBreaks = separatorBreaks;
      _measuredHeights.removeWhere((index, _) => index >= itemCount);
      _childPaintCache.removeWhere((index, _) => index >= itemCount);
      _strideTree.setAll(itemCount, 0);
      int expectedTotal = 0;
      for (var i = 0; i < itemCount; i++) {
        final height = _resolveItemHeight(i, estimate);
        final stride = height + (i < itemCount - 1 ? separatorBreaks : 0);
        _strideTree.set(i, stride);
        expectedTotal += stride;
      }
      assert(
        _strideTree.total == expectedTotal,
        '_syncCache: stride tree total $_strideTree.total != $expectedTotal',
      );
    }
  }

  ({String text, int measured}) _resolveChildPaint({
    required int index,
    required int maxWidth,
  }) {
    final child = _childAt(index);
    final cached = _childPaintCache[index];
    if (cached != null &&
        identical(cached.child, child) &&
        (cached.maxWidth - maxWidth).abs() <= 4 &&
        !child.paintDirty) {
      return (text: cached.text, measured: cached.measured);
    }

    child.layout(
      BoxConstraints(
        minWidth: maxWidth.toDouble(),
        maxWidth: maxWidth.toDouble(),
      ),
    );
    final text = child.paint();
    final measured = math.max(1, child.size.height.round());
    _childPaintCache[index] = _ChildPaintSnapshot(
      child: child,
      text: text,
      measured: measured,
      maxWidth: maxWidth,
    );
    child.clearPaintDirty();
    return (text: text, measured: measured);
  }

  int _resolveAdaptiveEstimate(int baseEstimate) {
    if (_measuredHeights.isEmpty) return baseEstimate;
    var measuredTotal = 0;
    for (final height in _measuredHeights.values) {
      measuredTotal += height;
    }
    final measuredAvg = (measuredTotal / _measuredHeights.length).round();
    final blended = ((baseEstimate * 2) + (measuredAvg * 3)) ~/ 5;
    return math.max(1, blended);
  }

  int _resolveItemHeight(int index, int estimate) {
    final measured = _measuredHeights[index];
    return measured ?? estimate;
  }

  int _resolveStride(
    int index,
    int itemCount,
    int estimate,
    int separatorBreaks,
  ) {
    final height = _resolveItemHeight(index, estimate);
    return height + (index < itemCount - 1 ? separatorBreaks : 0);
  }

  int _estimatedContentHeight() {
    return _strideTree.total;
  }

  int _itemStartOffset(int index) {
    return _strideTree.prefixSum(index);
  }

  int _findStartIndexForOffset(int targetOffset) {
    if (_strideTree.total <= 0) return 0;
    final clampedOffset = targetOffset.clamp(0, _strideTree.total);
    final index = _strideTree.lowerBoundForCount(clampedOffset);
    return index == _strideTree.total
        ? math.max(0, _cachedItemCount - 1)
        : index;
  }

  ({int index, int offsetInItem}) debugResolveOffsetForContentOffset(
    int contentOffset,
  ) {
    if (_cachedItemCount <= 0) return (index: 0, offsetInItem: 0);

    final rawOffset = contentOffset.toInt();
    final targetOffset = _cachedItemCount <= _smallListExactResolutionLimit
        ? rawOffset.clamp(0, 0x7fffffff)
        : contentOffset.clamp(0, math.max(0, _strideTree.total - 1)).toInt();

    if (size.width <= 0) {
      final index = _findStartIndexForOffset(targetOffset);
      return (
        index: index,
        offsetInItem: targetOffset - _itemStartOffset(index),
      );
    }

    if (_childManager == null &&
        _cachedItemCount <= _smallListExactResolutionLimit) {
      return _resolveOffsetForContentOffsetByMeasuring(
        contentOffset: targetOffset,
      );
    }

    final index = _findStartIndexForOffset(targetOffset);
    return (index: index, offsetInItem: targetOffset - _itemStartOffset(index));
  }

  ({int index, int offsetInItem}) _resolveOffsetForContentOffsetByMeasuring({
    required int contentOffset,
  }) {
    final itemCount = _cachedItemCount;
    if (itemCount <= 0) return (index: 0, offsetInItem: 0);

    final maxWidth = size.width.round();
    if (maxWidth <= 0) {
      final index = _findStartIndexForOffset(
        contentOffset.clamp(0, math.max(0, _strideTree.total - 1)),
      );
      return (
        index: index,
        offsetInItem: contentOffset - _itemStartOffset(index),
      );
    }

    final separatorBreaks = _separatorBreaks(separator);
    final estimate = math.max(1, estimatedItemExtent ?? itemExtent).toInt();
    var remainingOffset = contentOffset.clamp(0, 0x7fffffff);
    for (var i = 0; i < itemCount; i++) {
      final height = _resolveItemHeight(i, estimate);
      var stride = height + (i < itemCount - 1 ? separatorBreaks : 0);

      final hasMeasured = _measuredHeights.containsKey(i);
      if (!hasMeasured) {
        final resolved = _resolveChildPaint(index: i, maxWidth: maxWidth);
        final measured = resolved.measured;
        if (_measuredHeights[i] != measured) {
          _storeMeasuredHeight(
            index: i,
            measured: measured,
            itemCount: itemCount,
            estimate: estimate,
            separatorBreaks: separatorBreaks,
          );
        }
        stride = measured + (i < itemCount - 1 ? separatorBreaks : 0);
      }

      if (remainingOffset < stride) {
        return (index: i, offsetInItem: remainingOffset);
      }
      remainingOffset -= stride;
    }

    return (index: itemCount - 1, offsetInItem: 0);
  }

  void _storeMeasuredHeight({
    required int index,
    required int measured,
    required int itemCount,
    required int estimate,
    required int separatorBreaks,
  }) {
    if (_measuredHeights[index] == measured) return;
    assert(measured >= 1, '_storeMeasuredHeight: height $measured < 1');
    assert(
      index >= 0 && index < _strideTree.size,
      '_storeMeasuredHeight: index $index out of range [0, $_strideTree.size)',
    );
    _measuredHeights[index] = measured;
    _strideTree.set(
      index,
      measured + (index < itemCount - 1 ? separatorBreaks : 0),
    );
    _invalidateMeasurements();
  }

  int _offsetForAnchor({
    required int itemCount,
    required int separatorBreaks,
    required int estimate,
    required int anchorIndex,
    required int anchorOffsetInItem,
  }) {
    if (itemCount <= 0) return 0;
    final idx = anchorIndex.clamp(0, itemCount - 1);
    final itemStart = _itemStartOffset(idx);
    final stride = _resolveStride(idx, itemCount, estimate, separatorBreaks);
    final clampedInItem = stride <= 0
        ? 0
        : anchorOffsetInItem.clamp(0, stride - 1);
    return itemStart + clampedInItem;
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

    final itemCount = _itemCount;
    if (itemCount == 0) return false;

    final separatorBreaks = _separatorBreaks(separator);
    final offset = controller.offset.clamp(0, controller.maxOffset);
    final contentY = localY + offset;

    if (!variableHeight) {
      final stride = math.max(1, itemExtent).toInt() + separatorBreaks;
      final index = stride > 0 ? (contentY ~/ stride).toInt() : 0;
      if (index < 0 || index >= itemCount) return false;
      final childTop = (index * stride).toInt();
      final childBottom = childTop + math.max(1, itemExtent).toInt();
      if (contentY < childTop || contentY >= childBottom) return false;
      final child = _childAt(index);
      final childX = localX - child.offset.dx;
      final childY = contentY - childTop - child.offset.dy;
      return child.hitTest(result, localX: childX, localY: childY);
    }

    if (_lastPaintOffset == offset &&
        _lastPaintViewportHeight == size.height.round() &&
        _lastVisibleHits.isNotEmpty) {
      final bufferY = localY.toInt() + _lastOffsetInItem;
      for (final hit in _lastVisibleHits) {
        if (bufferY >= hit.bufferStart && bufferY < hit.bufferEnd) {
          final child = _childAt(hit.index);
          final childX = localX - child.offset.dx;
          final childY = bufferY - hit.bufferStart - child.offset.dy;
          return child.hitTest(result, localX: childX, localY: childY);
        }
      }
    }

    // Variable-height hit testing favors correctness, with a Fenwick seed.
    final estimate = math.max(1, estimatedItemExtent ?? itemExtent).toInt();
    _syncCache(itemCount, separatorBreaks, estimate);
    final resolved = debugResolveOffsetForContentOffset(contentY.toInt());
    var i = resolved.index;
    var top = _itemStartOffset(i);
    while (i > 0 && top > contentY) {
      i--;
      top = _itemStartOffset(i);
    }
    for (; i < itemCount; i++) {
      final childHeight = _resolveItemHeight(i, estimate);
      final bottom = top + childHeight;
      if (contentY >= top && contentY < bottom) {
        final child = _childAt(i);
        final childX = localX - child.offset.dx;
        final childY = contentY - top - child.offset.dy;
        return child.hitTest(result, localX: childX, localY: childY);
      }

      top = bottom;
      if (i < itemCount - 1) {
        final sepBottom = top + separatorBreaks;
        if (contentY >= top && contentY < sepBottom) return false;
        top = sepBottom;
      }
    }
    return false;
  }

  @override
  void layout(BoxConstraints constraints) {
    super.layout(constraints);

    final maxWidth =
        width ??
        (constraints.hasBoundedWidth ? constraints.maxWidth.round() : 0);
    final boundedHeight = constraints.hasBoundedHeight
        ? constraints.maxHeight.round()
        : null;
    final viewportHeight = height ?? boundedHeight;
    final separatorBreaks = _separatorBreaks(separator);
    final itemCount = _itemCount;
    if (variableHeight) {
      if (_lastMaxWidth != maxWidth) {
        assert(
          _lastMaxWidth == null || (_lastMaxWidth! - maxWidth).abs() <= 100,
          'layout: maxWidth jumped from $_lastMaxWidth to $maxWidth',
        );
        final widthDiff = _lastMaxWidth != null
            ? (_lastMaxWidth! - maxWidth).abs()
            : 0;
        _traceScroll(
          'virtual_list.clear_measurements '
          'zone=$zoneId reason=_lastMaxWidth($_lastMaxWidth)!=maxWidth($maxWidth)'
          ' diff=$widthDiff',
        );
        _lastMaxWidth = maxWidth;
        if (widthDiff > 4) {
          _clearMeasurements();
        }
      }
      final baseEstimate = math
          .max(1, estimatedItemExtent ?? itemExtent)
          .toInt();
      final estimate = _resolveAdaptiveEstimate(baseEstimate);
      _syncCache(itemCount, separatorBreaks, estimate);
      _preMeasureItems(
        itemCount: itemCount,
        maxWidth: maxWidth,
        estimate: estimate,
        separatorBreaks: separatorBreaks,
        viewportHeight: viewportHeight ?? estimate,
      );
      final contentHeight = _estimatedContentHeight();
      final layoutHeight = viewportHeight ?? contentHeight;
      _setMetrics(
        viewportExtent: layoutHeight.toInt(),
        contentExtent: contentHeight.toInt(),
      );
      size = constraints.constrain(
        Size(maxWidth.toDouble(), layoutHeight.toDouble()),
      );
      return;
    }

    final itemHeight = math.max(1, itemExtent).toInt();
    final contentHeight = itemCount == 0
        ? 0
        : itemCount * itemHeight + (itemCount - 1) * separatorBreaks;
    final layoutHeight = viewportHeight ?? contentHeight;

    _setMetrics(
      viewportExtent: layoutHeight.toInt(),
      contentExtent: contentHeight.toInt(),
    );

    size = constraints.constrain(
      Size(maxWidth.toDouble(), layoutHeight.toDouble()),
    );
  }

  @override
  String paint() {
    final maxWidth = size.width.round();
    final viewportHeight = size.height.round();
    final separatorBreaks = _separatorBreaks(separator);
    final itemCount = _itemCount;
    final hasSelection =
        controller is WidgetScrollController &&
        (controller as WidgetScrollController).hasSelection;
    if (itemCount == 0 || viewportHeight <= 0) {
      _invalidateVisiblePaintCache();
      _resetVisibleHitCache();
      _retainActiveChildIndices(const <int>{});
      _resetRepaintFlag();
      return '';
    }

    final offset = controller.offset.clamp(0, controller.maxOffset);
    if (!hasSelection &&
        _canUseVisiblePaintCache(
          offset: offset,
          viewportHeight: viewportHeight,
          maxWidth: maxWidth,
          itemCount: itemCount,
          separatorBreaks: separatorBreaks,
          isVariableHeight: variableHeight,
        )) {
      final cached = _cachedVisibleContent!;
      _resetRepaintFlag();
      return cached;
    }

    if (variableHeight) {
      final baseEstimate = math
          .max(1, estimatedItemExtent ?? itemExtent)
          .toInt();
      final estimate = _resolveAdaptiveEstimate(baseEstimate);
      _syncCache(itemCount, separatorBreaks, estimate);
      final liveIndices = <int>{};
      ({
        String visible,
        bool heightsChanged,
        int anchorIndex,
        int anchorOffsetInItem,
      })
      buildVisibleForOffset(int target) {
        _resetVisibleHitCache();
        liveIndices.clear();
        final resolved = debugResolveOffsetForContentOffset(target);
        var startIndex = resolved.index;
        var offsetInItem = resolved.offsetInItem;
        if (startIndex >= itemCount) {
          startIndex = itemCount - 1;
          offsetInItem = 0;
        }
        final requiredLines = offsetInItem + viewportHeight;

        final buffer = StringBuffer();
        var lineCount = 0;
        var measuredHeightsChanged = false;
        _lastPaintOffset = target;
        _lastPaintViewportHeight = viewportHeight;
        _lastOffsetInItem = offsetInItem;

        for (
          var i = startIndex;
          i < itemCount && lineCount < requiredLines;
          i++
        ) {
          liveIndices.add(i);
          final itemStart = lineCount;
          final resolved = _resolveChildPaint(index: i, maxWidth: maxWidth);
          final text = resolved.text;
          final measured = resolved.measured;
          if (_measuredHeights[i] != measured) {
            _storeMeasuredHeight(
              index: i,
              measured: measured,
              itemCount: itemCount,
              estimate: estimate,
              separatorBreaks: separatorBreaks,
            );
            measuredHeightsChanged = true;
          }
          buffer.write(text);
          lineCount += measured;
          final itemEnd = lineCount;
          if (itemEnd > offsetInItem && itemStart < requiredLines) {
            _lastVisibleHits.add(
              _VisibleItemHit(
                index: i,
                bufferStart: itemStart,
                bufferEnd: itemEnd,
              ),
            );
          }
          _writeListItemBoundary(
            buffer,
            itemText: text,
            separator: separator,
            hasNext: i < itemCount - 1,
          );
          if (i < itemCount - 1 && separator.isNotEmpty) {
            lineCount += separatorBreaks;
          }
        }

        final content = buffer.toString();
        return (
          visible: _sliceLines(content, offsetInItem, viewportHeight),
          heightsChanged: measuredHeightsChanged,
          anchorIndex: startIndex,
          anchorOffsetInItem: offsetInItem,
        );
      }

      var workingOffset = offset;
      var rendered = buildVisibleForOffset(workingOffset);

      if (rendered.heightsChanged) {
        _traceScroll(
          'virtual_list.measurements_changed '
          'zone=$zoneId items=$itemCount estimate=$estimate '
          'offset=$workingOffset max=${controller.maxOffset}',
        );
        final contentHeight = _estimatedContentHeight();
        _setContentExtent(contentHeight);

        // Stabilize viewport anchor when measured heights change: keep the
        // same first visible item and intra-item line, and move absolute
        // offset to match the new prefix sum. This prevents apparent jumps
        // backward/forward while estimates converge during scrolling.
        final anchorOffset = _offsetForAnchor(
          itemCount: itemCount,
          separatorBreaks: separatorBreaks,
          estimate: estimate,
          anchorIndex: rendered.anchorIndex,
          anchorOffsetInItem: rendered.anchorOffsetInItem,
        ).clamp(0, controller.maxOffset);
        final currentOffset = controller.offset.clamp(0, controller.maxOffset);
        final suppressAnchorAdjust =
            controller is WidgetScrollController &&
            (controller as WidgetScrollController).thumbDragActive;
        if (anchorOffset != currentOffset && !suppressAnchorAdjust) {
          _traceScroll(
            'virtual_list.anchor_adjust '
            'zone=$zoneId from=$currentOffset to=$anchorOffset '
            'anchorIndex=${rendered.anchorIndex} '
            'anchorInItem=${rendered.anchorOffsetInItem} '
            'contentHeight=$contentHeight max=${controller.maxOffset}',
          );
          controller.jumpTo(anchorOffset);
        } else if (anchorOffset != currentOffset && suppressAnchorAdjust) {
          _traceScroll(
            'virtual_list.anchor_skip '
            'zone=$zoneId from=$currentOffset target=$anchorOffset '
            'anchorIndex=${rendered.anchorIndex} '
            'anchorInItem=${rendered.anchorOffsetInItem} '
            'contentHeight=$contentHeight max=${controller.maxOffset}',
          );
        }

        final nextOffset = controller.offset.clamp(0, controller.maxOffset);
        if (nextOffset != workingOffset) {
          _traceScroll(
            'virtual_list.offset_resolved '
            'zone=$zoneId $workingOffset->$nextOffset max=${controller.maxOffset}',
          );
          _resetRepaintFlag();
          workingOffset = nextOffset;
          rendered = buildVisibleForOffset(workingOffset);
        }
      }

      _storeVisiblePaintCache(
        visible: _applySelectionIfNeeded(rendered.visible, workingOffset),
        offset: workingOffset,
        viewportHeight: viewportHeight,
        maxWidth: maxWidth,
        itemCount: itemCount,
        separatorBreaks: separatorBreaks,
        isVariableHeight: true,
      );

      _retainBufferedChildIndices(liveIndices, itemCount);
      _resetRepaintFlag();
      return _cachedVisibleContent!;
    }

    _resetVisibleHitCache();

    final itemHeight = math.max(1, itemExtent).toInt();
    final stride = itemHeight + separatorBreaks;
    final startIndex = stride > 0 ? offset ~/ stride : 0;
    final offsetInStride = stride > 0 ? offset % stride : 0;
    final requiredLines = offsetInStride + viewportHeight;

    final buffer = StringBuffer();
    final liveIndices = <int>{};
    var lineCount = 0;
    for (var i = startIndex; i < itemCount && lineCount < requiredLines; i++) {
      liveIndices.add(i);
      final resolved = _resolveChildPaint(index: i, maxWidth: maxWidth);
      final text = resolved.text;
      buffer.write(text);
      lineCount += resolved.measured;
      _writeListItemBoundary(
        buffer,
        itemText: text,
        separator: separator,
        hasNext: i < itemCount - 1,
      );
      if (i < itemCount - 1 && separator.isNotEmpty) {
        lineCount += separatorBreaks;
      }
    }

    final visible = _applySelectionIfNeeded(
      _sliceLines(buffer.toString(), offsetInStride, viewportHeight),
      offset,
    );
    _storeVisiblePaintCache(
      visible: visible,
      offset: offset,
      viewportHeight: viewportHeight,
      maxWidth: maxWidth,
      itemCount: itemCount,
      separatorBreaks: separatorBreaks,
      isVariableHeight: false,
    );
    _retainBufferedChildIndices(liveIndices, itemCount);
    _resetRepaintFlag();
    return visible;
  }

  void _retainBufferedChildIndices(Set<int> liveIndices, int itemCount) {
    if (cacheExtentItems <= 0 || liveIndices.isEmpty) {
      _retainActiveChildIndices(liveIndices);
      return;
    }

    var first = itemCount;
    var last = -1;
    for (final index in liveIndices) {
      if (index < first) first = index;
      if (index > last) last = index;
    }
    final retainStart = math.max(0, first - cacheExtentItems).toInt();
    final retainEnd = math.min(itemCount - 1, last + cacheExtentItems).toInt();
    for (var i = retainStart; i <= retainEnd; i++) {
      liveIndices.add(i);
    }
    _retainActiveChildIndices(liveIndices);
  }

  List<String> allContentLinesForSelection() {
    final itemCount = _itemCount;
    if (itemCount == 0) return const <String>[];
    final maxWidth = size.width.round();
    final buffer = StringBuffer();
    for (var i = 0; i < itemCount; i++) {
      final resolved = _resolveChildPaint(index: i, maxWidth: maxWidth);
      final text = resolved.text;
      buffer.write(text);
      _writeListItemBoundary(
        buffer,
        itemText: text,
        separator: separator,
        hasNext: i < itemCount - 1,
      );
    }
    return buffer.toString().split('\n');
  }

  String _applySelectionIfNeeded(String visible, int offset) {
    final c = controller;
    if (c is! WidgetScrollController || !c.hasSelection) return visible;
    final lines = visible.split('\n');
    final highlighted = applySelectionHighlighting(
      lines,
      offset: offset,
      selectionStart: c.selectionStart,
      selectionEnd: c.selectionEnd,
      highlightStyle: selectionHighlightStyle,
    );
    return highlighted.join('\n');
  }
}

class _FenwickTree {
  _FenwickTree(int length) : _size = length {
    _tree = List<int>.filled(_size + 1, 0);
  }

  int _size;
  late List<int> _tree;

  int get size => _size;

  void resize(int length) {
    if (_size == length) return;
    _size = length;
    _tree = List<int>.filled(_size + 1, 0);
  }

  int get total => _prefixSum(_size);

  void setAll(int length, int value) {
    resize(length);
    if (_size == 0) return;
    _tree = List<int>.filled(_size + 1, 0);
    for (var i = 0; i < _size; i++) {
      _add(i, value);
    }
  }

  void set(int index, int value) {
    if (index < 0 || index >= _size) return;
    final current = _valueAt(index);
    _add(index, value - current);
  }

  int _valueAt(int index) {
    if (_size == 0) return 0;
    return prefixSum(index + 1) - prefixSum(index);
  }

  void _add(int index, int delta) {
    var i = index + 1;
    while (i <= _size) {
      _tree[i] += delta;
      i += i & -i;
    }
  }

  int _prefixSum(int exclusive) {
    var i = exclusive;
    var sum = 0;
    while (i > 0) {
      sum += _tree[i];
      i -= i & -i;
    }
    return sum;
  }

  int prefixSum(int exclusive) {
    if (exclusive <= 0) return 0;
    if (exclusive >= _size) return total;
    return _prefixSum(exclusive);
  }

  int rangeSum(int startExclusive, int endExclusive) {
    if (startExclusive < 0) startExclusive = 0;
    if (endExclusive < startExclusive) return 0;
    return prefixSum(endExclusive) - prefixSum(startExclusive);
  }

  int lowerBoundForCount(int target) {
    if (_size == 0) return 0;
    if (target < 0) return 0;
    if (target >= total) return _size;

    var idx = 0;
    var bit = 1;
    while (bit << 1 <= _size) {
      bit <<= 1;
    }

    var sum = 0;
    while (bit != 0) {
      final next = idx + bit;
      if (next <= _size && sum + _tree[next] <= target) {
        idx = next;
        sum += _tree[next];
      }
      bit >>= 1;
    }
    return idx;
  }
}

class _VisibleItemHit {
  const _VisibleItemHit({
    required this.index,
    required this.bufferStart,
    required this.bufferEnd,
  });

  final int index;
  final int bufferStart;
  final int bufferEnd;
}

class _ChildPaintSnapshot {
  const _ChildPaintSnapshot({
    required this.child,
    required this.text,
    required this.measured,
    required this.maxWidth,
  });

  final RenderObject child;
  final String text;
  final int measured;
  final int maxWidth;
}

String _sliceLines(String text, int startLine, int maxLines) {
  if (text.isEmpty || maxLines <= 0) return '';

  var start = 0;
  var line = 0;
  while (line < startLine && start < text.length) {
    final nl = text.indexOf('\n', start);
    if (nl == -1) return '';
    start = nl + 1;
    line++;
  }

  var end = start;
  var taken = 0;
  while (taken < maxLines && end < text.length) {
    final nl = text.indexOf('\n', end);
    if (nl == -1) {
      end = text.length;
      taken++;
      break;
    }
    end = nl + 1;
    taken++;
  }

  if (taken <= 0) return '';
  var out = text.substring(start, end);
  if (out.endsWith('\n')) {
    out = out.substring(0, out.length - 1);
  }
  return suppressOverflowingTerminalGraphics(out, maxLines);
}
