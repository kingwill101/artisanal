part of 'scroll_widgets.dart';

/// A string-backed scrollable viewport powered by [ViewportModel].
///
/// Use this when content already exists as rendered text and you want line
/// wrapping, line numbers, key handling, and optional integrated scrollbar
/// behavior.
class Viewport extends StatefulWidget {
  /// Creates a viewport widget.
  Viewport({
    required this.content,
    this.width,
    this.height,
    this.gutter = 0,
    this.softWrap = false,
    this.fillHeight = false,
    this.showLineNumbers = false,
    this.mouseWheelEnabled = true,
    this.mouseWheelDelta = 3,
    this.scrollBehavior,
    this.horizontalStep = 6,
    this.keyMap,
    this.style,
    this.controller,
    this.showScrollbar = false,
    this.scrollbarSeparator = ' ',
    this.scrollbarChars = const ScrollbarChars(),
    this.enableSelection = false,
    this.handleKeys = true,
    this.zoneId,
    super.key,
  });

  /// Source content rendered by the viewport.
  final String content;

  /// Optional explicit viewport width in columns.
  final int? width;

  /// Optional explicit viewport height in rows.
  final int? height;

  /// Gutter width before content.
  final int gutter;

  /// Whether long lines should soft-wrap.
  final bool softWrap;

  /// Whether to pad output to the configured height.
  final bool fillHeight;

  /// Whether to show line numbers.
  final bool showLineNumbers;

  /// Whether mouse wheel messages should scroll content.
  final bool mouseWheelEnabled;

  /// Rows to scroll per wheel tick.
  final int mouseWheelDelta;

  /// Explicit wheel policy, taking precedence over the inherited scope.
  final ScrollBehavior? scrollBehavior;

  /// Horizontal scroll amount for applicable keybindings.
  final int horizontalStep;

  /// Optional keybinding overrides.
  final ViewportKeyMap? keyMap;

  /// Optional style overrides.
  final Style? style;

  /// Optional external controller.
  final ViewportController? controller;

  /// Whether to render an integrated scrollbar.
  final bool showScrollbar;

  /// Separator inserted between content and scrollbar.
  final String scrollbarSeparator;

  /// Characters used for scrollbar rendering.
  final ScrollbarChars scrollbarChars;

  /// Whether text selection support is enabled.
  final bool enableSelection;

  /// Whether key messages are forwarded to the viewport model.
  final bool handleKeys;

  /// Optional mouse zone id override.
  final String? zoneId;

  @override
  State createState() => _ViewportState();
}

class _ViewportState extends State<Viewport> {
  final _wheel = _ScrollWheelHandler();
  late ViewportController _controller;
  bool _controllerAttached = false;

  String get _zoneId => widget.zoneId ?? 'viewport-${widget.id}';

  @override
  void initState() {
    super.initState();
    _attachController(widget.controller);
    _syncController();
  }

  @override
  Cmd? didUpdateWidget(covariant Viewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      _attachController(widget.controller);
    }
    _syncController();
    return null;
  }

  void _attachController(ViewportController? controller) {
    if (_controllerAttached) {
      _controller.removeListener(_markNeedsPaint);
    }
    _controller = controller ?? ViewportController();
    _controller.addListener(_markNeedsPaint);
    _controllerAttached = true;
  }

  @override
  void dispose() {
    if (_controllerAttached) {
      _controller.removeListener(_markNeedsPaint);
    }
    super.dispose();
  }

  void _syncController() {
    _controller.configure(
      width: widget.width,
      height: widget.height,
      gutter: widget.gutter,
      softWrap: widget.softWrap,
      fillHeight: widget.fillHeight,
      showLineNumbers: widget.showLineNumbers,
      mouseWheelEnabled: widget.mouseWheelEnabled,
      mouseWheelDelta: widget.mouseWheelDelta,
      horizontalStep: widget.horizontalStep,
      keyMap: widget.keyMap,
      style: widget.style,
    );
    _controller.setContent(widget.content);
  }

  void _markNeedsPaint() {
    final element = elementOf(widget);
    element?.markNeedsPaint();
  }

  @override
  Widget build(BuildContext context) {
    return _ViewportRender(
      controller: _controller,
      zoneId: _zoneId,
      width: widget.width,
      height: widget.height,
      showScrollbar: widget.showScrollbar,
      scrollbarSeparator: widget.scrollbarSeparator,
      scrollbarChars: widget.scrollbarChars,
    );
  }

  /// Handles a mouse event using local coordinates (from hit-testing or zone).
  Cmd? _handleLocalMouse(MouseMsg local) {
    final selectionEnabled =
        widget.enableSelection && !textSelectionDisabledFor(context);
    if (widget.mouseWheelEnabled &&
        !(local.shift && !widget.softWrap && widget.horizontalStep > 0) &&
        (local.button == MouseButton.wheelUp ||
            local.button == MouseButton.wheelDown)) {
      final delta = _wheel.delta(
        context,
        local.button,
        _controller,
        fallback: widget.mouseWheelDelta,
        behavior: widget.scrollBehavior,
      );
      if (_controller.scrollBy(delta)) _markNeedsPaint();
      return Cmd.none();
    }
    if (widget.showScrollbar) {
      final pane = _controller.scrollPane(
        separator: widget.scrollbarSeparator,
        chars: widget.scrollbarChars,
      );
      pane.originX = 0;
      pane.originY = 0;
      if (!selectionEnabled && !pane.consumesMouse(local)) {
        return null;
      }
      final prev = pane.viewport;
      final (newPane, cmd) = pane.update(local);
      _controller._model = newPane.viewport;
      _traceScroll(
        'viewport.mouse '
        'id=${widget.id} scrollbar=true action=${local.action} '
        'button=${local.button} local=(${local.x},${local.y}) '
        'offset=${prev.yOffset}->${newPane.viewport.yOffset} '
        'max=${_controller.maxOffset} cmd=${cmd != null}',
      );
      if (!identical(prev, newPane.viewport) || cmd != null) {
        _markNeedsPaint();
      }
      return cmd;
    }
    if (!selectionEnabled && !_isWheelEvent(local)) {
      return null;
    }
    final prev = _controller.model;
    final (next, cmd) = _controller.update(local);
    _traceScroll(
      'viewport.mouse '
      'id=${widget.id} scrollbar=false action=${local.action} '
      'button=${local.button} local=(${local.x},${local.y}) '
      'offset=${prev.yOffset}->${next.yOffset} '
      'max=${_controller.maxOffset} cmd=${cmd != null}',
    );
    if (!identical(prev, next) || cmd != null) {
      _markNeedsPaint();
    }
    return cmd;
  }

  @override
  Cmd? handleUpdate(Msg msg) {
    // ---- New: render-tree hit-test dispatch ----
    if (msg is HitTestMouseMsg) {
      final local = msg.event.copyWith(
        x: msg.localX.toInt(),
        y: msg.localY.toInt(),
      );
      if (local.x >= 0 && local.y >= 0) {
        final cmd = _handleLocalMouse(local);
        if (_isWheelEvent(local)) return cmd ?? Cmd.none();
        return cmd;
      }
    }

    if (msg is MouseMsg && widget.showScrollbar) {
      if (msg.action == MouseAction.release) {
        final pane = _controller.scrollPane(
          separator: widget.scrollbarSeparator,
          chars: widget.scrollbarChars,
        );
        pane.originX = 0;
        pane.originY = 0;
        pane.update(msg.copyWith(x: -1, y: -1));
      }
    }

    if (widget.handleKeys && msg is KeyMsg) {
      if (!(widget.enableSelection && !textSelectionDisabledFor(context)) &&
          msg.key.char == 'c' &&
          msg.key.ctrl) {
        return null;
      }
      final prev = _controller.model;
      final (next, cmd) = _controller.update(msg);
      final changed = !identical(prev, next);
      if (changed || cmd != null) {
        _markNeedsPaint();
      }
      if (cmd != null) return cmd;
      return changed ? Cmd.none() : null;
    }

    return null;
  }
}

class _ViewportRender extends LeafRenderObjectWidget {
  _ViewportRender({
    required this.controller,
    required this.zoneId,
    required this.width,
    required this.height,
    required this.showScrollbar,
    required this.scrollbarSeparator,
    required this.scrollbarChars,
  });

  final ViewportController controller;
  final String zoneId;
  final int? width;
  final int? height;
  final bool showScrollbar;
  final String scrollbarSeparator;
  final ScrollbarChars scrollbarChars;

  @override
  RenderObject createRenderObject() {
    return RenderViewport(
      controller: controller,
      zoneId: zoneId,
      width: width,
      height: height,
      showScrollbar: showScrollbar,
      scrollbarSeparator: scrollbarSeparator,
      scrollbarChars: scrollbarChars,
    );
  }

  @override
  void updateRenderObject(RenderObject renderObject) {
    final viewport = renderObject as RenderViewport;
    viewport
      ..controller = controller
      ..zoneId = zoneId
      ..width = width
      ..height = height
      ..showScrollbar = showScrollbar
      ..scrollbarSeparator = scrollbarSeparator
      ..scrollbarChars = scrollbarChars;
  }

  @override
  Object view() {
    return _renderViewportString(
      controller: controller,
      zoneId: zoneId,
      showScrollbar: showScrollbar,
      scrollbarSeparator: scrollbarSeparator,
      scrollbarChars: scrollbarChars,
    );
  }
}

/// Render object backing [Viewport].
class RenderViewport extends RenderBox {
  @override
  bool get clipsDescendantsToBounds => true;

  RenderViewport({
    required this.controller,
    required this.zoneId,
    required this.width,
    required this.height,
    required this.showScrollbar,
    required this.scrollbarSeparator,
    required this.scrollbarChars,
  });

  ViewportController controller;
  String zoneId;
  int? width;
  int? height;
  bool showScrollbar;
  String scrollbarSeparator;
  ScrollbarChars scrollbarChars;

  bool _effectiveScrollbar = false;

  @override
  void layout(BoxConstraints constraints) {
    super.layout(constraints);

    final maxWidth =
        width ??
        (constraints.hasBoundedWidth
            ? constraints.maxWidth.round()
            : controller.model.width);
    final boundedHeight = constraints.hasBoundedHeight
        ? constraints.maxHeight.round()
        : null;
    final viewportHeight = height ?? boundedHeight;
    final layoutHeight =
        viewportHeight ??
        controller.model.height ??
        controller.model.lines.length;

    var contentWidth = math.max(0, maxWidth);
    var totalWidth = contentWidth;
    _effectiveScrollbar =
        showScrollbar && maxWidth > scrollbarSeparator.length + 1;
    if (_effectiveScrollbar) {
      contentWidth = math.max(1, maxWidth - scrollbarSeparator.length - 1);
      totalWidth = contentWidth + scrollbarSeparator.length + 1;
    }

    controller.setSize(contentWidth, viewportHeight);

    size = constraints.constrain(
      Size(totalWidth.toDouble(), layoutHeight.toDouble()),
    );
  }

  @override
  String paint() {
    return _renderViewportString(
      controller: controller,
      zoneId: zoneId,
      showScrollbar: _effectiveScrollbar,
      scrollbarSeparator: scrollbarSeparator,
      scrollbarChars: scrollbarChars,
    );
  }
}

String _renderViewportString({
  required ViewportController controller,
  required String zoneId,
  required bool showScrollbar,
  required String scrollbarSeparator,
  required ScrollbarChars scrollbarChars,
}) {
  final Stopwatch? sw = TuiTrace.enabled ? Stopwatch() : null;
  sw?.start();
  String content;
  if (showScrollbar) {
    final pane = controller.scrollPane(
      separator: scrollbarSeparator,
      chars: scrollbarChars,
    );
    pane.originX = 0;
    pane.originY = 0;
    content = pane.view();
  } else {
    content = controller.model.view();
  }

  final result = content;
  if (sw != null) {
    sw.stop();
    TuiTrace.log(
      'viewport.render zone=$zoneId scrollbar=$showScrollbar '
      'len=${result.length} ${sw.elapsedMicroseconds}us',
    );
  }
  return result;
}
