part of 'scroll_widgets.dart';

/// A scrollbar that decorates a scrollable child.
///
/// Provide a [controller] to read scroll metrics and enable dragging. By
/// default, the scrollbar reserves space to the right; set [overlay] to true
/// to draw it on top of the child.
///
/// For smooth gutters, use space characters with background styling and set
/// [trackUsesBackground] or [thumbUsesBackground] to true. Use [gutterWidth]
/// to reserve extra columns for the track, and [roundedCaps] to round the
/// thumb ends.
///
/// Hover styling requires mouse all-motion mode.
class Scrollbar extends StatefulWidget {
  static const _defaultScrollbarChars = ScrollbarChars();

  Scrollbar({
    required this.child,
    required this.controller,
    this.trackStyle,
    this.thumbStyle,
    this.trackGradient,
    this.thumbGradient,
    this.trackUsesBackground = false,
    this.thumbUsesBackground = false,
    String? trackChar,
    String? thumbChar,
    this.thickness = 1,
    this.gutterWidth,
    this.roundedCaps = false,
    this.thumbCapTopChar,
    this.thumbCapBottomChar,
    this.enableHover = false,
    this.hoverTrackStyle,
    this.hoverThumbStyle,
    this.hoverTrackGradient,
    this.hoverThumbGradient,
    this.hoverTrackChar,
    this.hoverThumbChar,
    this.overlay = false,
    this.gap = 0,
    this.mouseWheelDelta = 3,
    this.scrollBehavior,
    this.enableDrag = true,
    this.zoneId,
    super.key,
  }) : trackChar = trackChar ?? _defaultScrollbarChars.track,
       thumbChar = thumbChar ?? _defaultScrollbarChars.thumb;

  /// The scrollable child to decorate.
  final Widget child;

  /// Scroll controller providing offset and extent information.
  final ScrollController controller;

  /// Optional style for the scrollbar track.
  final Style? trackStyle;

  /// Optional style for the scrollbar thumb.
  final Style? thumbStyle;

  /// Optional gradient for the scrollbar track.
  ///
  /// Use [ScrollbarGradient.background] for smooth gutter fills.
  final ScrollbarGradient? trackGradient;

  /// Optional gradient for the scrollbar thumb.
  ///
  /// Use [ScrollbarGradient.background] for smooth thumb fills.
  final ScrollbarGradient? thumbGradient;

  /// Whether the track style should apply to the background.
  ///
  /// This only affects how the scrollbar is composited when the track uses
  /// spaces (for example, a background-filled gutter).
  final bool trackUsesBackground;

  /// Whether the thumb style should apply to the background.
  ///
  /// This only affects how the scrollbar is composited when the thumb uses
  /// spaces (for example, a background-filled thumb).
  final bool thumbUsesBackground;

  /// Character used for the track.
  final String trackChar;

  /// Character used for the thumb.
  final String thumbChar;

  /// Width of the scrollbar in columns.
  final int thickness;

  /// Optional track width in columns (defaults to [thickness]).
  final int? gutterWidth;

  /// Whether to use rounded cap characters for the thumb.
  final bool roundedCaps;

  /// Optional top cap character for the thumb.
  final String? thumbCapTopChar;

  /// Optional bottom cap character for the thumb.
  final String? thumbCapBottomChar;

  /// Whether hover styling is enabled (requires all-motion mouse mode).
  final bool enableHover;

  /// Optional style for the track when hovered.
  final Style? hoverTrackStyle;

  /// Optional style for the thumb when hovered.
  final Style? hoverThumbStyle;

  /// Optional gradient for the track when hovered.
  final ScrollbarGradient? hoverTrackGradient;

  /// Optional gradient for the thumb when hovered.
  final ScrollbarGradient? hoverThumbGradient;

  /// Optional track character when hovered.
  final String? hoverTrackChar;

  /// Optional thumb character when hovered.
  final String? hoverThumbChar;

  /// Whether the scrollbar is drawn on top of the child.
  ///
  /// When false, the scrollbar reserves space to the right of the child.
  final bool overlay;

  /// Gap between the child and the scrollbar when [overlay] is false.
  final int gap;

  /// Number of rows to scroll per mouse wheel tick.
  final int mouseWheelDelta;

  /// Explicit wheel policy, taking precedence over the inherited scope.
  final ScrollBehavior? scrollBehavior;

  /// Whether dragging the thumb updates scroll offset.
  final bool enableDrag;

  /// Optional zone id for mouse tracking.
  final String? zoneId;

  @override
  State createState() => _ScrollbarState();
}

/// A vertical gradient for scrollbar tracks or thumbs.
class ScrollbarGradient {
  const ScrollbarGradient({
    required this.start,
    required this.end,
    this.useBackground = false,
  });

  /// Creates a gradient that applies to the foreground color.
  const ScrollbarGradient.foreground({required this.start, required this.end})
    : useBackground = false;

  /// Creates a gradient that applies to the background color.
  const ScrollbarGradient.background({required this.start, required this.end})
    : useBackground = true;

  /// Starting color of the gradient.
  final Color start;

  /// Ending color of the gradient.
  final Color end;

  /// Whether the gradient applies to the background color.
  final bool useBackground;
}

class _ScrollbarState extends State<Scrollbar> {
  final _wheel = _ScrollWheelHandler();
  bool _dragging = false;
  int _dragOffset = 0;
  int? _dragOriginY;
  bool _hovering = false;
  bool _hitTestedThisFrame = false;

  // Captured once: `widget.id` is per-build unstable, so deriving the
  // zone id on every access would strand the hover entry added under
  // an earlier id in [_hoveredScrollbars].
  late final String _zoneId = widget.zoneId ?? 'scrollbar-${widget.id}';

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_markNeedsPaintScrollOnly);
  }

  @override
  Cmd? didUpdateWidget(covariant Scrollbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller.removeListener(_markNeedsPaintScrollOnly);
      widget.controller.addListener(_markNeedsPaintScrollOnly);
    }
    return null;
  }

  @override
  void dispose() {
    _setThumbDragActive(false);
    _hoveredScrollbars.remove(_zoneId);
    widget.controller.removeListener(_markNeedsPaintScrollOnly);
    super.dispose();
  }

  void _captureMouse() {
    final element = elementOf(widget);
    element?.captureMouse();
  }

  void _releaseMouse() {
    final element = elementOf(widget);
    element?.releaseMouse();
  }

  void _setHovering(bool next) {
    if (_hovering == next) return;
    _hovering = next;
    if (next) {
      _hoveredScrollbars.add(_zoneId);
    } else {
      _hoveredScrollbars.remove(_zoneId);
    }
    _markNeedsPaintScrollOnly();
  }

  void _markNeedsPaintScrollOnly() {
    final element = elementOf(widget);
    element?.markNeedsPaintScrollOnly();
  }

  void _setThumbDragActive(bool active) {
    final c = widget.controller;
    if (c is WidgetScrollController) {
      c.setThumbDragActive(active);
    }
  }

  /// Returns the [RenderScrollbar] owned by this scrollbar widget, or null.
  RenderScrollbar? _findRenderScrollbar() {
    final el = elementOf(widget);
    if (el == null) return null;
    RenderScrollbar? result;
    void visit(Element e) {
      if (result != null) return;
      if (e is RenderObjectElement && e.renderObject is RenderScrollbar) {
        result = e.renderObject as RenderScrollbar;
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

  /// Computes the global X offset of a render object by summing offsets
  /// up the parent chain.
  static double _globalX(RenderObject ro) {
    var x = 0.0;
    RenderObject? current = ro;
    while (current != null) {
      x += current.offset.dx;
      current = current.parent;
    }
    return x;
  }

  /// Computes the global Y offset of a render object by summing offsets
  /// up the parent chain.
  static double _globalY(RenderObject ro) {
    var y = 0.0;
    RenderObject? current = ro;
    while (current != null) {
      y += current.offset.dy;
      current = current.parent;
    }
    return y;
  }

  ({int left, int top, int width, int height})? _scrollbarGeometry() {
    final rsb = _findRenderScrollbar();
    if (rsb == null) return null;
    return (
      left: _globalX(rsb).round(),
      top: _globalY(rsb).round(),
      width: rsb.size.width.round(),
      height: rsb.size.height.round(),
    );
  }

  int _resolvedTrackWidth(int totalWidth) {
    if (totalWidth <= 0) return 0;
    final requested = math.max(
      widget.thickness,
      widget.gutterWidth ?? widget.thickness,
    );
    return requested.clamp(1, totalWidth);
  }

  ({int startX, int endX}) _globalTrackBounds({
    required int left,
    required int width,
  }) {
    final trackWidth = _resolvedTrackWidth(width);
    final endX = left + width;
    final startX = endX - trackWidth;
    return (startX: startX, endX: endX);
  }

  /// Returns true if hit-test local X falls within the scrollbar track area.
  bool _isOnScrollbarTrack(HitTestMouseMsg msg) {
    final geometry = _scrollbarGeometry();
    if (geometry == null) {
      // If we cannot resolve the render object, be permissive: this message
      // already passed render hit-testing and reached this Scrollbar state.
      return true;
    }

    final bounds = _globalTrackBounds(
      left: geometry.left,
      width: geometry.width,
    );
    return msg.event.x >= bounds.startX && msg.event.x < bounds.endX;
  }

  bool _isMouseOverScrollbarTrack(MouseMsg msg) {
    final geometry = _scrollbarGeometry();
    if (geometry == null) return false;

    final withinVertical =
        msg.y >= geometry.top && msg.y < geometry.top + geometry.height;
    if (!withinVertical) return false;

    final bounds = _globalTrackBounds(
      left: geometry.left,
      width: geometry.width,
    );
    return msg.x >= bounds.startX && msg.x < bounds.endX;
  }

  _ThumbMetrics _thumbMetrics() {
    final viewport = math.max(0, widget.controller.viewportExtent);
    final content = math.max(0, widget.controller.contentExtent);
    final maxOffset = widget.controller.maxOffset;
    if (viewport == 0 || content == 0) {
      return const _ThumbMetrics(
        viewport: 0,
        thumbExtent: 0,
        thumbTop: 0,
        maxThumbTop: 0,
      );
    }

    if (content <= viewport) {
      return _ThumbMetrics(
        viewport: viewport,
        thumbExtent: viewport,
        thumbTop: 0,
        maxThumbTop: 0,
      );
    }

    final thumbExtent = math.max(1, (viewport * viewport) ~/ content);
    final maxThumbTop = math.max(0, viewport - thumbExtent);
    final thumbTop = maxOffset == 0
        ? 0
        : ((widget.controller.offset / maxOffset) * maxThumbTop).round();
    return _ThumbMetrics(
      viewport: viewport,
      thumbExtent: thumbExtent,
      thumbTop: thumbTop,
      maxThumbTop: maxThumbTop,
    );
  }

  void _handlePress(int y) {
    final metrics = _thumbMetrics();
    if (metrics.thumbExtent <= 0) return;
    if (y >= metrics.thumbTop && y < metrics.thumbTop + metrics.thumbExtent) {
      _dragging = true;
      _setThumbDragActive(true);
      _dragOffset = y - metrics.thumbTop;
      _captureMouse();
      return;
    }

    _dragging = true;
    _setThumbDragActive(true);
    _dragOffset = metrics.thumbExtent ~/ 2;
    _captureMouse();
    final targetTop = (y - _dragOffset).clamp(0, metrics.maxThumbTop);
    _jumpToThumb(targetTop, metrics);
  }

  void _handleMotion(int y) {
    if (!_dragging) return;
    final metrics = _thumbMetrics();
    final targetTop = (y - _dragOffset).clamp(0, metrics.maxThumbTop);
    _jumpToThumb(targetTop, metrics);
  }

  void _jumpToThumb(int thumbTop, _ThumbMetrics metrics) {
    if (metrics.maxThumbTop <= 0) return;
    final maxOffset = widget.controller.maxOffset;
    final nextOffset = ((thumbTop / metrics.maxThumbTop) * maxOffset).round();
    final before = widget.controller.offset;
    if (widget.controller.jumpTo(nextOffset)) {
      _markNeedsPaintScrollOnly();
    }
    _traceScroll(
      'scrollbar.jump '
      'id=${widget.id} thumbTop=$thumbTop '
      'offset=$before->${widget.controller.offset} max=$maxOffset',
    );
  }

  @override
  Cmd? handleUpdate(Msg msg) {
    if (!widget.enableDrag) return null;

    // ---- New: render-tree hit-test dispatch ----
    if (msg is HitTestMouseMsg) {
      if (!_isWheelEvent(msg.event)) {
        _hitTestedThisFrame = true;
      }
      // Always handle wheel events regardless of X position (scroll should
      // work anywhere within the scrollbar+content area).
      if (_isWheelEvent(msg.event)) {
        final cmd = _handleLocalScrollbarMouse(msg.event);
        return cmd ?? Cmd.none();
      }
      // For press/drag/release, only handle if the click is on the scrollbar
      // track area.  Without this guard, clicks on content would be
      // misinterpreted as scrollbar interactions because HitTestMouseMsg
      // localX/localY are relative to the deepest hit child, not this widget.
      if (!_isOnScrollbarTrack(msg)) return null;

      final geometry = _scrollbarGeometry();
      final localY = geometry == null
          ? msg.localY.round()
          : msg.event.y - geometry.top;
      final originY = geometry == null
          ? msg.event.y - msg.localY.round()
          : geometry.top;
      final local = msg.event.copyWith(x: msg.event.x, y: localY);

      // Pass the absolute scrollbar origin so subsequent raw MouseMsg motion
      // events (dispatched via mouse capture) can be converted back to local Y.
      return _handleLocalScrollbarMouse(local, originY: originY);
    }

    if (msg is MouseMsg && _dragging && _dragOriginY != null) {
      final localY = msg.y - _dragOriginY!;
      switch (msg.action) {
        case MouseAction.motion:
          _handleMotion(localY);
          return null;
        case MouseAction.release:
          if (msg.button == MouseButton.left ||
              msg.button == MouseButton.none) {
            _dragging = false;
            _setThumbDragActive(false);
            _dragOriginY = null;
            _releaseMouse();
            return null;
          }
          break;
        default:
          break;
      }
    }
    if (msg is MouseMsg &&
        msg.button == MouseButton.left &&
        msg.action == MouseAction.release) {
      _dragging = false;
      _setThumbDragActive(false);
      _dragOriginY = null;
      _releaseMouse();
    }
    if (msg is MouseMsg && widget.enableHover) {
      if (msg.action == MouseAction.motion) {
        if (_hitTestedThisFrame) {
          _hitTestedThisFrame = false;
        } else if (!_isMouseOverScrollbarTrack(msg)) {
          _setHovering(false);
        }
      } else {
        _hitTestedThisFrame = false;
      }
    }
    return null;
  }

  /// Handles a mouse event using local coordinates.
  Cmd? _handleLocalScrollbarMouse(MouseMsg local, {int? originY}) {
    if (widget.enableHover && local.action == MouseAction.motion) {
      _setHovering(true);
    }
    if (_isWheelEvent(local)) {
      final delta = _wheel.delta(
        context,
        local.button,
        widget.controller,
        fallback: widget.mouseWheelDelta,
        behavior: widget.scrollBehavior,
      );
      if (delta == 0) return Cmd.none();
      final before = widget.controller.offset;
      if (widget.controller.scrollBy(delta)) {
        _markNeedsPaintScrollOnly();
      }
      _traceScroll(
        'scrollbar.wheel '
        'id=${widget.id} button=${local.button} delta=$delta '
        'offset=$before->${widget.controller.offset} '
        'max=${widget.controller.maxOffset}',
      );
      return null;
    }

    if (local.action == MouseAction.motion && _dragging) {
      _handleMotion(local.y);
      return null;
    }

    if (local.button == MouseButton.left) {
      switch (local.action) {
        case MouseAction.press:
          _dragOriginY ??= originY ?? 0;
          _handlePress(local.y);
          break;
        case MouseAction.release:
          _dragging = false;
          _setThumbDragActive(false);
          _dragOriginY = null;
          break;
        default:
          break;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return _ScrollbarRender(
      child: widget.child,
      controller: widget.controller,
      trackStyle: widget.trackStyle ?? Style().foreground(theme.border),
      thumbStyle: widget.thumbStyle ?? Style().foreground(theme.onSurface),
      trackGradient: widget.trackGradient,
      thumbGradient: widget.thumbGradient,
      trackUsesBackground: widget.trackUsesBackground,
      thumbUsesBackground: widget.thumbUsesBackground,
      trackChar: widget.trackChar,
      thumbChar: widget.thumbChar,
      thickness: widget.thickness,
      gutterWidth: widget.gutterWidth,
      roundedCaps: widget.roundedCaps,
      thumbCapTopChar: widget.thumbCapTopChar,
      thumbCapBottomChar: widget.thumbCapBottomChar,
      hovered: widget.enableHover && _hovering,
      hoverTrackStyle: widget.hoverTrackStyle,
      hoverThumbStyle: widget.hoverThumbStyle,
      hoverTrackGradient: widget.hoverTrackGradient,
      hoverThumbGradient: widget.hoverThumbGradient,
      hoverTrackChar: widget.hoverTrackChar,
      hoverThumbChar: widget.hoverThumbChar,
      overlay: widget.overlay,
      gap: widget.gap,
      zoneId: _zoneId,
    );
  }
}

class _ThumbMetrics {
  const _ThumbMetrics({
    required this.viewport,
    required this.thumbExtent,
    required this.thumbTop,
    required this.maxThumbTop,
  });

  final int viewport;
  final int thumbExtent;
  final int thumbTop;
  final int maxThumbTop;
}

class _ScrollbarRender extends SingleChildRenderObjectWidget {
  _ScrollbarRender({
    required super.child,
    required this.controller,
    required this.trackStyle,
    required this.thumbStyle,
    required this.trackGradient,
    required this.thumbGradient,
    required this.trackUsesBackground,
    required this.thumbUsesBackground,
    required this.trackChar,
    required this.thumbChar,
    required this.thickness,
    required this.gutterWidth,
    required this.roundedCaps,
    required this.thumbCapTopChar,
    required this.thumbCapBottomChar,
    required this.hovered,
    required this.hoverTrackStyle,
    required this.hoverThumbStyle,
    required this.hoverTrackGradient,
    required this.hoverThumbGradient,
    required this.hoverTrackChar,
    required this.hoverThumbChar,
    required this.overlay,
    required this.gap,
    required this.zoneId,
  });

  final ScrollController controller;
  final Style trackStyle;
  final Style thumbStyle;
  final ScrollbarGradient? trackGradient;
  final ScrollbarGradient? thumbGradient;
  final bool trackUsesBackground;
  final bool thumbUsesBackground;
  final String trackChar;
  final String thumbChar;
  final int thickness;
  final int? gutterWidth;
  final bool roundedCaps;
  final String? thumbCapTopChar;
  final String? thumbCapBottomChar;
  final bool hovered;
  final Style? hoverTrackStyle;
  final Style? hoverThumbStyle;
  final ScrollbarGradient? hoverTrackGradient;
  final ScrollbarGradient? hoverThumbGradient;
  final String? hoverTrackChar;
  final String? hoverThumbChar;
  final bool overlay;
  final int gap;
  final String zoneId;

  @override
  RenderObject createRenderObject() {
    return RenderScrollbar(
      controller: controller,
      trackStyle: trackStyle,
      thumbStyle: thumbStyle,
      trackGradient: trackGradient,
      thumbGradient: thumbGradient,
      trackUsesBackground: trackUsesBackground,
      thumbUsesBackground: thumbUsesBackground,
      trackChar: trackChar,
      thumbChar: thumbChar,
      thickness: thickness,
      gutterWidth: gutterWidth,
      roundedCaps: roundedCaps,
      thumbCapTopChar: thumbCapTopChar,
      thumbCapBottomChar: thumbCapBottomChar,
      hovered: hovered,
      hoverTrackStyle: hoverTrackStyle,
      hoverThumbStyle: hoverThumbStyle,
      hoverTrackGradient: hoverTrackGradient,
      hoverThumbGradient: hoverThumbGradient,
      hoverTrackChar: hoverTrackChar,
      hoverThumbChar: hoverThumbChar,
      overlay: overlay,
      gap: gap,
      zoneId: zoneId,
    );
  }

  @override
  void updateRenderObject(RenderObject renderObject) {
    final scrollbar = renderObject as RenderScrollbar;
    scrollbar
      ..controller = controller
      ..trackStyle = trackStyle
      ..thumbStyle = thumbStyle
      ..trackGradient = trackGradient
      ..thumbGradient = thumbGradient
      ..trackUsesBackground = trackUsesBackground
      ..thumbUsesBackground = thumbUsesBackground
      ..trackChar = trackChar
      ..thumbChar = thumbChar
      ..thickness = thickness
      ..gutterWidth = gutterWidth
      ..roundedCaps = roundedCaps
      ..thumbCapTopChar = thumbCapTopChar
      ..thumbCapBottomChar = thumbCapBottomChar
      ..hovered = hovered
      ..hoverTrackStyle = hoverTrackStyle
      ..hoverThumbStyle = hoverThumbStyle
      ..hoverTrackGradient = hoverTrackGradient
      ..hoverThumbGradient = hoverThumbGradient
      ..hoverTrackChar = hoverTrackChar
      ..hoverThumbChar = hoverThumbChar
      ..overlay = overlay
      ..gap = gap
      ..zoneId = zoneId;
  }

  @override
  Object view() => child?.view() ?? '';
}

/// Render object that draws a vertical scrollbar next to or over child content.
class RenderScrollbar extends RenderBox {
  RenderScrollbar({
    required this.controller,
    required this.trackStyle,
    required this.thumbStyle,
    required this.trackGradient,
    required this.thumbGradient,
    required this.trackUsesBackground,
    required this.thumbUsesBackground,
    required this.trackChar,
    required this.thumbChar,
    required this.thickness,
    required this.gutterWidth,
    required this.roundedCaps,
    required this.thumbCapTopChar,
    required this.thumbCapBottomChar,
    required this.hovered,
    required this.hoverTrackStyle,
    required this.hoverThumbStyle,
    required this.hoverTrackGradient,
    required this.hoverThumbGradient,
    required this.hoverTrackChar,
    required this.hoverThumbChar,
    required this.overlay,
    required this.gap,
    required this.zoneId,
  });

  ScrollController controller;
  Style trackStyle;
  Style thumbStyle;
  ScrollbarGradient? trackGradient;
  ScrollbarGradient? thumbGradient;
  bool trackUsesBackground;
  bool thumbUsesBackground;
  String trackChar;
  String thumbChar;
  int thickness;
  int? gutterWidth;
  bool roundedCaps;
  String? thumbCapTopChar;
  String? thumbCapBottomChar;
  bool hovered;
  Style? hoverTrackStyle;
  Style? hoverThumbStyle;
  ScrollbarGradient? hoverTrackGradient;
  ScrollbarGradient? hoverThumbGradient;
  String? hoverTrackChar;
  String? hoverThumbChar;
  bool overlay;
  int gap;
  String zoneId;

  /// Whether the terminal cell at ([globalX], [globalY]) is on this
  /// scrollbar's track or thumb.
  bool isPointOnTrack(double globalX, double globalY) {
    if (!size.width.isFinite || !size.height.isFinite) return false;
    final width = size.width.round();
    final height = size.height.round();
    if (width <= 0 || height <= 0) return false;
    final viewportExtent = controller.viewportExtent;
    final contentExtent = controller.contentExtent;
    if (viewportExtent <= 0 || contentExtent <= 0) return false;
    final effectiveViewport = math.min(height, viewportExtent);
    if (contentExtent <= effectiveViewport) return false;
    final origin = globalOffset(this);
    final left = origin.x.round();
    final top = origin.y.round();
    final trackWidth = math
        .max(thickness, gutterWidth ?? thickness)
        .clamp(1, width);
    final startX = left + width - trackWidth;
    return globalX >= startX &&
        globalX < left + width &&
        globalY >= top &&
        globalY < top + height;
  }

  @override
  void layout(BoxConstraints constraints) {
    // Repeating the full-width/gutter-width measurement on every offset
    // change reflows the document twice and invalidates its line cache.
    // Keep the existing allocation, but still lay out wrappers above the
    // viewport: some compute their paint output during layout.
    if (paintOnlyDirty &&
        this.constraints == constraints &&
        children.isNotEmpty) {
      final child = children.first;
      child.layout(child.constraints);
      return;
    }
    super.layout(constraints);
    if (children.isNotEmpty) {
      final child = children.first;
      final trackWidth = math
          .max(thickness, gutterWidth ?? thickness)
          .toDouble();
      final reserved = overlay ? 0.0 : (math.max(0, gap) + trackWidth);

      if (overlay || !constraints.hasBoundedWidth) {
        child.layout(constraints);
        size = constraints.constrain(
          Size(
            child.size.width + (overlay ? 0.0 : reserved),
            child.size.height,
          ),
        );
        return;
      }

      // First measure at full width so the child can publish accurate scroll
      // metrics. Only reserve a gutter when scrolling is actually needed.
      child.layout(constraints);
      final needsScrollbar =
          controller.contentExtent > controller.viewportExtent;
      if (needsScrollbar) {
        final maxWidth = math.max(0.0, constraints.maxWidth - reserved);
        final minWidth = math.min(constraints.minWidth, maxWidth);
        child.layout(
          BoxConstraints(
            minWidth: minWidth,
            maxWidth: maxWidth,
            minHeight: constraints.minHeight,
            maxHeight: constraints.maxHeight,
          ),
        );
        size = constraints.constrain(
          Size(child.size.width + reserved, child.size.height),
        );
        return;
      }

      size = constraints.constrain(Size(child.size.width, child.size.height));
    }
  }

  @override
  String paint() {
    if (children.isEmpty) return '';
    final child = children.first;
    final content = child.paint();

    // Use the layout-allocated child size for positioning, not the painted
    // output dimensions.  The painted output's visible width can vary per
    // line (shorter text lines, ANSI escapes, etc.) which causes the
    // scrollbar to shift left/right.  The layout size is stable.
    final layoutW = child.size.width.toInt();
    final layoutH = child.size.height.toInt();
    // Fall back to painted dimensions only when layout reports zero.
    int stableW;
    int stableH;
    if (layoutW > 0 && layoutH > 0) {
      stableW = layoutW;
      stableH = layoutH;
    } else {
      final paintedSize = Layout.getSize(content);
      stableW = layoutW > 0 ? layoutW : paintedSize.width;
      stableH = layoutH > 0 ? layoutH : paintedSize.height;
    }
    if (stableW <= 0 || stableH <= 0) {
      return content;
    }

    var thumbWidth = math.max(1, thickness);
    final trackWidth = math.max(thumbWidth, gutterWidth ?? thumbWidth);
    final isHovered = hovered || _hoveredScrollbars.contains(zoneId);
    final effectiveTrackStyle = isHovered
        ? (hoverTrackStyle ?? trackStyle)
        : trackStyle;
    final effectiveThumbStyle = isHovered
        ? (hoverThumbStyle ?? thumbStyle)
        : thumbStyle;
    final effectiveTrackGradient = isHovered
        ? (hoverTrackGradient ?? trackGradient)
        : trackGradient;
    final effectiveThumbGradient = isHovered
        ? (hoverThumbGradient ?? thumbGradient)
        : thumbGradient;
    final effectiveTrackChar = isHovered
        ? (hoverTrackChar ?? trackChar)
        : trackChar;
    final effectiveThumbChar = isHovered
        ? (hoverThumbChar ?? thumbChar)
        : thumbChar;
    final expandThumbToTrack =
        thumbUsesBackground && effectiveThumbChar.trim().isEmpty;
    if (expandThumbToTrack && trackWidth > thumbWidth) {
      thumbWidth = trackWidth;
    }

    final allowCaps =
        roundedCaps && !thumbUsesBackground && effectiveThumbChar != ' ';
    final capTop = thumbCapTopChar ?? (allowCaps ? BlockShades.upper : null);
    final capBottom =
        thumbCapBottomChar ?? (allowCaps ? BlockShades.lower : null);
    final bar = _renderScrollbar(
      controller: controller,
      height: stableH,
      trackWidth: trackWidth,
      thumbWidth: thumbWidth,
      trackStyle: effectiveTrackStyle,
      thumbStyle: effectiveThumbStyle,
      trackGradient: effectiveTrackGradient,
      thumbGradient: effectiveThumbGradient,
      trackUsesBackground: trackUsesBackground,
      thumbUsesBackground: thumbUsesBackground,
      trackChar: effectiveTrackChar,
      thumbChar: effectiveThumbChar,
      thumbCapTopChar: capTop,
      thumbCapBottomChar: capBottom,
      zoneId: zoneId,
      hasDarkBackground: brightnessOf(this),
    );
    if (bar.isEmpty) return content;

    if (!overlay) {
      final gapW = math.max(0, gap);
      final totalW = stableW + gapW + trackWidth;
      if (!_needsScrollbarCanvasComposition(content)) {
        return _composeScrollbarBesideContent(
          content: content,
          bar: bar,
          contentWidth: stableW,
          height: stableH,
          gapWidth: gapW,
          trackWidth: trackWidth,
        );
      }
      return _composeScrollbarWithCanvas(
        content: content,
        bar: bar,
        width: totalW,
        height: stableH,
        barX: stableW + gapW,
      );
    }

    final canvas = Canvas(stableW, stableH);
    try {
      _drawStyledContent(canvas, content, 0, 0);
      final barX = math.max(0, stableW - trackWidth);
      final barOverwritesSpaces =
          trackUsesBackground ||
          thumbUsesBackground ||
          (effectiveTrackGradient?.useBackground ?? false) ||
          (effectiveThumbGradient?.useBackground ?? false);
      _drawStyledContent(
        canvas,
        bar,
        barX,
        0,
        treatSpacesAsTransparent: !barOverwritesSpaces,
      );
      return canvas.render();
    } finally {
      canvas.dispose();
    }
  }
}
