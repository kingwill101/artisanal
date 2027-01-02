part of 'scroll_widgets.dart';

/// A scrollable container for a single child widget.
///
/// Unlike [Viewport] which takes a pre-rendered [String], this widget keeps
/// its child in the element tree so that stateful widgets work correctly.
/// The child is laid out with unconstrained height, and only the visible
/// portion (determined by the scroll offset) is painted.
///
/// Provide a [ScrollController] to share scroll state with a [Scrollbar].
///
/// ```dart
/// Scrollbar(
///   controller: ctrl,
///   child: SingleChildScrollView(
///     controller: ctrl,
///     child: Column(children: [...]),
///   ),
/// )
/// ```
class SingleChildScrollView extends StatefulWidget {
  SingleChildScrollView({
    required this.child,
    this.padding,
    this.controller,
    this.handleKeys = true,
    this.mouseWheelDelta = 3,
    this.scrollBehavior,
    this.enableSelection = false,
    this.autoCopySelectionOnMouseUp = false,
    this.autoCopySelectionOnExit = false,
    this.clearSelectionAfterAutoCopy = true,
    DateTime Function()? nowProvider,
    super.key,
  }) : nowProvider = nowProvider ?? _defaultNowProvider;

  /// The widget to render inside the scrollable viewport.
  final Widget child;

  /// Optional padding to apply around [child].
  final EdgeInsets? padding;

  /// Optional controller for programmatic scrolling.
  ///
  /// If omitted, an internal [WidgetScrollController] is created.
  final ScrollController? controller;

  /// Whether to handle keyboard scrolling (arrow keys/PageUp/PageDown).
  final bool handleKeys;

  /// Number of rows to scroll per mouse wheel tick.
  final int mouseWheelDelta;

  /// Explicit wheel policy, taking precedence over the inherited scope.
  final ScrollBehavior? scrollBehavior;

  /// Whether in-app text selection is enabled.
  ///
  /// When true, click+drag inside the content area selects text.
  /// Double-click selects a word. Ctrl+C copies the selection to clipboard.
  final bool enableSelection;

  /// Whether to auto-copy selected text when mouse button is released.
  final bool autoCopySelectionOnMouseUp;

  /// Whether to auto-copy selected text immediately when drag leaves the
  /// scroll view's hit-test area.
  final bool autoCopySelectionOnExit;

  /// Whether to clear selection after auto-copy.
  final bool clearSelectionAfterAutoCopy;

  /// Logical clock used for click sequencing.
  final DateTime Function() nowProvider;

  @override
  State createState() => _SingleChildScrollViewState();
}

class _SingleChildScrollViewState extends State<SingleChildScrollView> {
  final _wheel = _ScrollWheelHandler();
  WidgetScrollController? _ownController;
  MouseMsg? _lastSelectionHitMouse;
  bool _disableAnimations = false;

  ScrollController get _effectiveController =>
      widget.controller ?? (_ownController ??= WidgetScrollController());

  @override
  void initState() {
    super.initState();
    _effectiveController.addListener(_markNeedsPaintScrollOnly);
  }

  @override
  Cmd? didUpdateWidget(covariant SingleChildScrollView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      (oldWidget.controller ?? _ownController)?.removeListener(
        _markNeedsPaintScrollOnly,
      );
      if (widget.controller != null) {
        // External controller provided; discard our own.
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

  void _markNeedsPaint() {
    final element = elementOf(widget);
    element?.markNeedsPaint();
  }

  bool _scrollBy(int delta) {
    final before = _effectiveController.offset;
    final changed = _effectiveController.scrollBy(delta);
    final after = _effectiveController.offset;
    if (changed) _markNeedsPaintScrollOnly();
    _traceScroll(
      'single_child_scroll.scrollBy '
      'id=${widget.id} delta=$delta from=$before to=$after '
      'max=${_effectiveController.maxOffset} changed=$changed',
    );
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
    final selectionEnabled =
        widget.enableSelection && !textSelectionDisabledFor(context);
    // Render-tree hit-test dispatch (mouse wheel + selection).
    if (msg is HitTestMouseMsg) {
      if (selectionEnabled) {
        _lastSelectionHitMouse = msg.event;
      }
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
        _traceScroll(
          'single_child_scroll.wheel '
          'id=${widget.id} local=(${local.x},${local.y}) '
          'button=${local.button} delta=$delta '
          'offset=${_effectiveController.offset} '
          'max=${_effectiveController.maxOffset}',
        );
        if (delta != 0) _scrollBy(delta);
        return Cmd.none();
      }
      // Handle selection via mouse press/drag/release.
      if (selectionEnabled) {
        final cmd = _handleSelectionMouse(msg);
        if (cmd != null) return cmd;
      }
    }
    if (msg is MouseMsg && selectionEnabled && widget.autoCopySelectionOnExit) {
      final ctrl = _effectiveController;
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

    // Keyboard scrolling and copy.
    if (msg is KeyMsg) {
      if (selectionEnabled) {
        final cmd = _handleSelectionKey(msg);
        if (cmd != null) return cmd;
      }
      if (widget.handleKeys && _handleKey(msg.key)) {
        // Consume only when focus is inside this scroll view; unfocused
        // scroll views scroll but let ancestors handle the key too
        // (e.g. dashboard selection movement on arrow keys).
        final el = elementOf(widget);
        if (el != null && hasFocusWithin(el, FocusScope.of(context))) {
          return Cmd.none();
        }
      }
    }

    return null;
  }

  /// Handles mouse events for text selection.
  Cmd? _handleSelectionMouse(HitTestMouseMsg msg) {
    final ctrl = _effectiveController;
    if (ctrl is! WidgetScrollController) return null;

    final event = msg.event;
    // Content coordinates: Use screen-space event.x for X (localX from the
    // deepest hit may be relative to a child, not the viewport).
    // For Y we use event.y minus the viewport's global Y offset, then add
    // the scroll offset to convert to content space.
    // localY from HitTestMouseMsg is relative to the deepest-hit render
    // object (e.g., a Text widget), not the viewport, so it's always ~0.
    final ro = _findRenderViewport();
    final vpGlobalY = ro != null ? _roGlobalY(ro) : 0.0;
    final vpGlobalX = ro != null ? _roGlobalX(ro) : 0.0;
    final contentX = (event.x - vpGlobalX).toInt();
    final viewportLocalY = (event.y - vpGlobalY).toInt();
    final contentY = viewportLocalY + ctrl.offset;

    // Motion and release events may have button == none (terminal motion
    // packets don't always re-report the held button). Handle them based on
    // the _selecting flag rather than requiring button == left.
    if (event.action == MouseAction.motion && ctrl._selecting) {
      final viewportHeight = ctrl.viewportExtent;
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
          final lines = _getPaintedContentLines(ro);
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
          final lines = _getPaintedContentLines(ro);
          final (lineStart, lineEnd) = findLineAt(lines, contentY);
          ctrl._selectionStart = (x: lineStart, y: contentY);
          ctrl._selectionEnd = (x: lineEnd, y: contentY);
          ctrl._selecting = false;
          _markNeedsPaint();
        }
        return null;
      }

      // Start new selection.
      ctrl._selectionStart = pos;
      ctrl._selectionEnd = pos;
      ctrl._selecting = true;
      _markNeedsPaint();
      return null;
    }

    return null;
  }

  /// Handles Ctrl+C for copying selection to clipboard.
  Cmd? _handleSelectionKey(KeyMsg msg) {
    final ctrl = _effectiveController;
    if (ctrl is! WidgetScrollController) return null;

    if (msg.key.char == 'c' && msg.key.ctrl) {
      if (ctrl.hasSelection) {
        return _copyCurrentSelection(clearAfterCopy: false);
      }
    }
    return null;
  }

  Cmd? _copyCurrentSelection({required bool clearAfterCopy}) {
    final ctrl = _effectiveController;
    if (ctrl is! WidgetScrollController) return null;
    if (!ctrl.hasSelection) return null;

    final ro = _findRenderViewport();
    if (ro == null) {
      if (clearAfterCopy) {
        ctrl.clearSelection();
      }
      return null;
    }

    final lines = _getPaintedContentLines(ro);
    final text = ctrl.getSelectedText(lines);
    if (text.isEmpty) {
      if (clearAfterCopy) {
        ctrl.clearSelection();
      }
      return null;
    }

    if (clearAfterCopy) {
      ctrl.clearSelection();
    }
    return Cmd.setClipboard(text);
  }

  /// Finds the [RenderSingleChildViewport] owned by this widget.
  RenderSingleChildViewport? _findRenderViewport() {
    final el = elementOf(widget);
    if (el == null) return null;
    RenderSingleChildViewport? result;
    void visit(Element e) {
      if (result != null) return;
      if (e is RenderObjectElement &&
          e.renderObject is RenderSingleChildViewport) {
        result = e.renderObject as RenderSingleChildViewport;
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

  /// Extracts ALL content lines from the child's paint output (before
  /// viewport slicing).
  List<String> _getPaintedContentLines(RenderSingleChildViewport ro) {
    return ro.cachedContentLines;
  }

  @override
  Widget build(BuildContext context) {
    Widget child = widget.child;
    final pad = widget.padding;
    if (pad != null && !pad.isZero) {
      child = Padding(padding: pad, child: child);
    }
    return _SingleChildViewport(
      controller: _effectiveController,
      selectionHighlightStyle: selectionHighlightStyleForTheme(
        ThemeScope.of(context),
      ),
      child: child,
    );
  }
}

/// Internal render-object widget for [SingleChildScrollView].
///
/// Keeps the child in the element tree. The render object lays the child
/// out with unconstrained height, then clips its paint output to the
/// viewport window.
class _SingleChildViewport extends SingleChildRenderObjectWidget {
  _SingleChildViewport({
    required this.controller,
    required this.selectionHighlightStyle,
    required super.child,
  });

  final ScrollController controller;
  final Style selectionHighlightStyle;

  @override
  RenderObject createRenderObject() {
    return RenderSingleChildViewport(
      controller: controller,
      selectionHighlightStyle: selectionHighlightStyle,
    );
  }

  @override
  void updateRenderObject(RenderObject renderObject) {
    final ro = renderObject as RenderSingleChildViewport;
    ro
      ..controller = controller
      ..selectionHighlightStyle = selectionHighlightStyle;
  }

  @override
  Object view() => child?.view() ?? '';
}

/// Render object for [_SingleChildViewport].
///
/// Lays out the child with unconstrained height (so the child can be taller
/// than the viewport). On paint, it takes the child's rendered string,
/// skips `offset` lines, and returns only `viewportHeight` lines.
class RenderSingleChildViewport extends RenderBox {
  RenderSingleChildViewport({
    required this._controller,
    required this.selectionHighlightStyle,
  });

  @override
  bool get clipsDescendantsToBounds => true;

  ScrollController _controller;
  Style selectionHighlightStyle;

  ScrollController get controller => _controller;
  set controller(ScrollController value) {
    if (_controller != value) {
      _controller = value;
    }
  }

  // --- Paint cache ---
  // Caches the child's paint output to avoid re-rendering it on every scroll
  // frame. Invalidated when the child's constraints or size change, or when
  // [invalidateChildPaintCache] is called (e.g., on widget rebuild).
  List<String>? _cachedChildPaintLines;
  BoxConstraints? _cachedChildConstraints;
  Size? _cachedChildSize;

  /// Marks the cached child paint output as stale so it will be recomputed
  /// on the next [paint] call.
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

  /// Returns the cached content lines (all lines before viewport slicing).
  /// If no cache exists, paints the child and caches the result.
  List<String> get cachedContentLines {
    if (_cachedChildPaintLines != null) return _cachedChildPaintLines!;
    if (children.isEmpty) return const [];
    final child = children.first;
    final content = child.paint();
    if (content.isEmpty) return const [];
    _cachedChildPaintLines = content.split('\n');
    return _cachedChildPaintLines!;
  }

  @override
  void layout(BoxConstraints constraints) {
    super.layout(constraints);
    if (children.isEmpty) return;

    final child = children.first;
    // Let the child have unconstrained height so it can be as tall as it wants.
    // For the cross-axis (width), use tight constraints when bounded so the
    // child fills the full viewport width (matches Flutter's behavior).
    final childConstraints = BoxConstraints(
      minWidth: constraints.hasBoundedWidth
          ? constraints.maxWidth
          : constraints.minWidth,
      maxWidth: constraints.maxWidth,
      minHeight: 0,
      maxHeight: double.infinity,
    );
    // Scrolling changes the viewport slice, not the static document. Generic
    // descendant changes still mark the child dirty and require fresh layout.
    if (child.paintDirty || child.constraints != childConstraints) {
      child.layout(childConstraints);
    }

    // Invalidate paint cache if child constraints or size changed.
    if (_cachedChildConstraints != childConstraints ||
        _cachedChildSize != child.size) {
      _cachedChildPaintLines = null;
      _cachedChildConstraints = childConstraints;
      _cachedChildSize = child.size;
    }

    // Our size is constrained to the parent. A viewport must never
    // report an infinite size: with unbounded height we shrink-wrap to
    // the content height (mirroring how unbounded width already resolves
    // to the content width above), so ancestors never see Infinity.
    final resolvedHeight = constraints.hasBoundedHeight
        ? constraints.maxHeight
        : (child.size.height.isFinite ? child.size.height : 0.0);
    size = constraints.constrain(
      Size(
        constraints.hasBoundedWidth ? constraints.maxWidth : child.size.width,
        resolvedHeight,
      ),
    );

    // Update controller metrics.
    final viewportHeight = size.height.isNaN || size.height.isInfinite
        ? 0
        : size.height.round();
    final contentHeight =
        child.size.height.isNaN || child.size.height.isInfinite
        ? 0
        : child.size.height.round();
    if (_controller is WidgetScrollController) {
      (_controller as WidgetScrollController).updateMetrics(
        viewportExtent: viewportHeight,
        contentExtent: contentHeight,
      );
    } else if (_controller is ListViewController) {
      final lvc = _controller as ListViewController;
      lvc.setViewportHeight(viewportHeight);
      lvc.setContentHeight(contentHeight);
    }
    // For ViewportController or other custom controllers, the caller is
    // responsible for updating metrics.
  }

  @override
  String paint() {
    if (children.isEmpty) return '';

    // Use cached content lines if available; otherwise paint the child and
    // cache the result.
    final lines = cachedContentLines;
    if (lines.isEmpty) return '';

    final viewportHeight = size.height.round();
    final scrollOffset = _controller.offset.clamp(0, _controller.maxOffset);

    // Skip `scrollOffset` lines, take `viewportHeight` lines.
    if (scrollOffset >= lines.length) return '';
    final endLine = math.min(lines.length, scrollOffset + viewportHeight);
    var visible = lines.sublist(scrollOffset, endLine);

    // Apply selection highlighting if controller has an active selection.
    if (_controller is WidgetScrollController) {
      final ctrl = _controller as WidgetScrollController;
      if (ctrl.hasSelection) {
        visible = applySelectionHighlighting(
          visible,
          offset: scrollOffset,
          selectionStart: ctrl.selectionStart,
          selectionEnd: ctrl.selectionEnd,
          highlightStyle: selectionHighlightStyle,
        );
      }
    }

    // If fewer lines than viewport, pad with empty lines to fill height.
    while (visible.length < viewportHeight) {
      visible.add('');
    }

    return suppressOverflowingTerminalGraphics(
      visible.join('\n'),
      viewportHeight,
    );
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

    // Adjust Y by scroll offset when testing children.
    for (var i = children.length - 1; i >= 0; i--) {
      final child = children[i];
      final childX = localX - child.offset.dx;
      final childY = localY + _controller.offset - child.offset.dy;
      if (child.hitTest(result, localX: childX, localY: childY)) {
        break;
      }
    }

    return true;
  }
}
