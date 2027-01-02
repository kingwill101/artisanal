part of 'scroll_widgets.dart';

/// Scroll controller interface for scrollable widgets.
abstract class ScrollController {
  /// Current scroll offset in rows.
  int get offset;

  /// Visible viewport extent in rows.
  int get viewportExtent;

  /// Total content extent in rows.
  int get contentExtent;

  /// Maximum scroll offset.
  int get maxOffset => math.max(0, contentExtent - viewportExtent);

  /// Scroll percentage in the range `0` to `1`.
  double get scrollPercent => maxOffset == 0 ? 0 : offset / maxOffset;

  /// Jumps to an absolute offset. Returns true if the offset changed.
  bool jumpTo(int offset);

  /// Scrolls by a delta. Returns true if the offset changed.
  bool scrollBy(int delta);

  /// Adds a listener that fires when the scroll offset changes.
  void addListener(void Function() listener);

  /// Removes a previously added listener.
  void removeListener(void Function() listener);
}

/// Default [ScrollController.animateTo] behavior: instant.
///
/// This is an extension rather than a concrete method on [ScrollController]
/// because [ScrollController] implementers outside this library must keep
/// compiling unchanged. [WidgetScrollController] declares an instance
/// `animateTo` with the same signature, which shadows this extension for
/// receivers statically typed as [WidgetScrollController]; callers holding
/// the controller as [ScrollController] get the instant fallback.
extension ScrollControllerAnimateTo on ScrollController {
  /// Jumps instantly to [target], clamped to the scroll range.
  ///
  /// Returns null: no animation is scheduled.
  Cmd? animateTo(
    int target, {
    Duration duration = const Duration(milliseconds: 200),
    Curve curve = Curves.easeOut,
  }) {
    jumpTo(target.clamp(0, maxOffset));
    return null;
  }
}

/// Message delivered on each frame of a [WidgetScrollController.animateTo]
/// animation.
///
/// Carries the controller identity and a generation tag so stale ticks from
/// a cancelled or replaced animation are ignored. Hosts forward matching
/// ticks to [WidgetScrollController.handleAnimateTick] from `handleUpdate`.
class ScrollAnimateTickMsg extends Msg {
  const ScrollAnimateTickMsg(
    this.controller,
    this.time, {
    required this.generation,
  });

  /// The controller whose animation this tick belongs to.
  final WidgetScrollController controller;

  /// Wall-clock time of the tick, used to compute animation progress.
  final DateTime time;

  /// Identifies the animation run that scheduled this tick.
  ///
  /// Ticks with an obsolete generation are ignored after an animation is
  /// cancelled or replaced.
  final int generation;

  @override
  String toString() => 'ScrollAnimateTickMsg($controller, $time, $generation)';
}

/// In-flight [WidgetScrollController.animateTo] animation state.
class _ScrollAnimation {
  _ScrollAnimation({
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

/// A simple [ScrollController] for use with [SingleChildScrollView],
/// [SingleChildScrollView], and [ListView].
///
/// Tracks viewport dimension, content extent, and scroll offset. The viewport
/// render object calls [updateMetrics] after layout; the widget state calls
/// [scrollBy] / [jumpTo] in response to user input.
class WidgetScrollController implements ScrollController {
  /// Creates a controller with an optional initial content-row offset.
  ///
  /// The offset is clamped to the available range when the first layout
  /// supplies viewport and content metrics.
  WidgetScrollController({int initialOffset = 0})
    : _scroll = core_behaviors.ScrollBehavior(offset: initialOffset);

  // Offset/extent clamping and wheel math are delegated to the shared
  // behavior from `package:artisanal/behaviors.dart`; listeners, selection,
  // thumb-drag deferral, and tracing stay local to this widget host.
  final core_behaviors.ScrollBehavior _scroll;
  final Set<void Function()> _listeners = <void Function()>{};

  // True while the user is actively dragging a linked scrollbar thumb.
  // Used by variable-height viewports to avoid anchor corrections that can
  // fight direct drag intent and feel like compensation jumps.
  bool _thumbDragActive = false;

  // Latest measured content extent while thumb drag is active.
  // Changes are deferred until drag ends to avoid mid-drag remapping/clamping.
  int? _deferredContentExtent;

  /// Whether content growth keeps the view pinned to the end while it was at
  /// the end before the layout update.
  bool get stickToEnd => _scroll.stickToEnd;
  set stickToEnd(bool value) => _scroll.stickToEnd = value;

  /// When true, scrolls to the bottom (maxOffset) on the next updateMetrics
  /// call that has non-zero content. Auto-cleared after the jump.
  bool autoScrollToBottom = false;

  /// When true, [animateTo] snaps instantly instead of animating.
  ///
  /// Hosts set this from the ambient reduced-motion policy; users may also
  /// set it directly.
  bool disableAnimations = false;

  _ScrollAnimation? _animation;
  int _animationGeneration = 0;

  // ---- Selection state ----

  /// Start of selection in content coordinates (x, y) where Y includes
  /// scroll offset. Null when no selection is active.
  ({int x, int y})? _selectionStart;

  /// End of selection in content coordinates (x, y) where Y includes
  /// scroll offset. Null when no selection is active.
  ({int x, int y})? _selectionEnd;

  /// Whether a drag-selection is in progress.
  bool _selecting = false;

  /// Timestamp of the last click, for double-click detection.
  DateTime? _lastClickTime;

  /// Position of the last click, for double-click detection.
  ({int x, int y})? _lastClickPos;

  /// Sequential click count at the last click position.
  int _lastClickCount = 0;

  /// The selection start point, or null.
  ({int x, int y})? get selectionStart => _selectionStart;

  /// The selection end point, or null.
  ({int x, int y})? get selectionEnd => _selectionEnd;

  /// Whether a selection is currently active (start and end are set).
  bool get hasSelection => _selectionStart != null && _selectionEnd != null;

  /// Whether a drag-selection is in progress.
  bool get selecting => _selecting;

  /// Whether an attached scrollbar thumb drag is currently active.
  bool get thumbDragActive => _thumbDragActive;

  /// Marks whether an attached scrollbar thumb drag is active.
  ///
  /// Content extent changes are deferred during the drag. Releasing applies
  /// the latest measured extent and clamps the offset if the content shrank.
  void setThumbDragActive(bool active) {
    if (_thumbDragActive == active) return;
    _thumbDragActive = active;
    if (!active && _deferredContentExtent != null) {
      final target = _deferredContentExtent!;
      _deferredContentExtent = null;
      if (target != _scroll.contentExtent) {
        final beforeContent = _scroll.contentExtent;
        final beforeOffset = _scroll.offset;
        final clamped = _scroll.updateMetrics(
          viewportExtent: _scroll.viewportExtent,
          contentExtent: target,
        );
        if (autoScrollToBottom &&
            _scroll.contentExtent > _scroll.viewportExtent) {
          autoScrollToBottom = false;
          _scroll.jumpTo(_scroll.maxOffset);
        }
        // Clamping and extent-only changes both need a repaint so the
        // scrollbar and viewport agree immediately after release.
        _notifyListeners();
        _traceScroll(
          'widget_scroll.metrics.deferred '
          'content=$beforeContent->${_scroll.contentExtent} '
          'offset=$beforeOffset->${_scroll.offset} max=$maxOffset '
          'clamped=$clamped',
        );
      }
      assert(
        _scroll.contentExtent >= 0,
        'setThumbDragActive: content extent must be non-negative',
      );
    }
  }

  /// Sets the selection start and end, and notifies listeners.
  void setSelection({
    required ({int x, int y}) start,
    required ({int x, int y}) end,
  }) {
    _selectionStart = start;
    _selectionEnd = end;
    _notifyListeners();
  }

  /// Clears the current selection and notifies listeners.
  void clearSelection() {
    if (_selectionStart == null && _selectionEnd == null) return;
    _selectionStart = null;
    _selectionEnd = null;
    _selecting = false;
    _notifyListeners();
  }

  /// Extracts the selected text from rendered content [lines].
  ///
  /// [lines] should be the full content lines (not just visible), in order.
  /// Selection coordinates are in content space.
  String getSelectedText(List<String> lines) {
    return extractSelectedText(
      lines,
      selectionStart: _selectionStart,
      selectionEnd: _selectionEnd,
    );
  }

  @override
  int get offset => _scroll.offset;

  @override
  int get viewportExtent => _scroll.viewportExtent;

  @override
  int get contentExtent => _scroll.contentExtent;

  @override
  int get maxOffset => _scroll.maxOffset;

  @override
  double get scrollPercent => _scroll.scrollPercent;

  /// Updates metrics after layout. Returns true if offset was clamped.
  bool updateMetrics({
    required int viewportExtent,
    required int contentExtent,
  }) {
    final prevViewport = _scroll.viewportExtent;
    final prevContent = _scroll.contentExtent;
    final prevOffset = _scroll.offset;
    final nextViewport = math.max(0, viewportExtent);
    final incomingContent = math.max(0, contentExtent);

    bool clamped;
    if (_thumbDragActive) {
      _deferredContentExtent = incomingContent;
      clamped = _scroll.updateMetrics(
        viewportExtent: nextViewport,
        contentExtent: _scroll.contentExtent,
      );
    } else {
      _deferredContentExtent = null;
      clamped = _scroll.updateMetrics(
        viewportExtent: nextViewport,
        contentExtent: incomingContent,
      );
      if (autoScrollToBottom && _scroll.contentExtent > 0) {
        autoScrollToBottom = false;
        if (_scroll.jumpTo(_scroll.maxOffset)) clamped = true;
      }
    }

    if (clamped) _notifyListeners();
    assert(_scroll.offset >= 0, 'updateMetrics: offset must be non-negative');
    assert(
      _scroll.offset <= _scroll.maxOffset,
      'updateMetrics: offset $_scroll.offset exceeds max $maxOffset',
    );
    if (prevViewport != _scroll.viewportExtent ||
        prevContent != _scroll.contentExtent ||
        clamped) {
      _traceScroll(
        'widget_scroll.metrics '
        'view=$prevViewport->${_scroll.viewportExtent} '
        'content=$prevContent->${_scroll.contentExtent} '
        'incoming=$incomingContent drag=$_thumbDragActive '
        'offset=$prevOffset->${_scroll.offset} '
        'max=$maxOffset clamped=$clamped',
      );
    }
    return clamped;
  }

  @override
  bool scrollBy(int delta) {
    _cancelAnimation();
    return _scrollByInternal(delta);
  }

  bool _scrollByInternal(int delta) {
    if (delta == 0) return false;
    final before = _scroll.offset;
    if (!_scroll.scrollBy(delta)) {
      _traceScroll(
        'widget_scroll.scrollBy noop '
        'delta=$delta offset=$before max=$maxOffset',
      );
      return false;
    }
    _notifyListeners();
    _traceScroll(
      'widget_scroll.scrollBy '
      'delta=$delta from=$before to=${_scroll.offset} max=$maxOffset',
    );
    return true;
  }

  @override
  bool jumpTo(int offset) {
    _cancelAnimation();
    return _jumpToInternal(offset);
  }

  bool _jumpToInternal(int offset) {
    final before = _scroll.offset;
    if (!_scroll.jumpTo(offset)) {
      _traceScroll(
        'widget_scroll.jumpTo noop '
        'target=$offset offset=$before max=$maxOffset',
      );
      return false;
    }
    _notifyListeners();
    _traceScroll(
      'widget_scroll.jumpTo '
      'target=$offset from=$before to=${_scroll.offset} max=$maxOffset',
    );
    return true;
  }

  /// Animates the offset to [target], clamped to the scroll range.
  ///
  /// Returns the first tick [Cmd] to schedule, or null when the offset snaps
  /// immediately: [disableAnimations] is set, [duration] is not positive, or
  /// the controller is already at [target]. Callers return the [Cmd] from
  /// their update handler; a host must forward [ScrollAnimateTickMsg]s to
  /// [handleAnimateTick] for the animation to advance.
  ///
  /// This instance method shadows the instant
  /// [ScrollControllerAnimateTo.animateTo] extension for receivers statically
  /// typed as [WidgetScrollController].
  Cmd? animateTo(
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
    _animation = _ScrollAnimation(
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
  /// Returns the next tick [Cmd] while the animation is running, or null
  /// when it settles or [msg] is stale (wrong controller or an obsolete
  /// generation after cancellation or replacement).
  Cmd? handleAnimateTick(ScrollAnimateTickMsg msg) {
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

  Cmd _scheduleAnimateTick(int generation) {
    return Cmd.tick(
      const Duration(milliseconds: 16),
      (time) => ScrollAnimateTickMsg(this, time, generation: generation),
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

  void _notifyListeners() {
    for (final listener in List<void Function()>.from(_listeners)) {
      listener();
    }
  }
}

/// Controller for [Viewport].
class ViewportController implements ScrollController {
  /// Creates a viewport controller.
  ViewportController({ViewportModel? initial})
    : _model = initial ?? ViewportModel(width: 80, height: 24);

  ViewportModel _model;
  ViewportScrollPane? _scrollPane;
  String _content = '';
  ScrollbarChars? _scrollbarChars;
  String? _scrollbarSeparator;
  final Set<void Function()> _listeners = <void Function()>{};

  /// Current immutable viewport model.
  ViewportModel get model => _model;

  @override
  double get scrollPercent => _model.scrollPercent;

  /// Vertical scroll offset in rows.
  int get yOffset => _model.yOffset;

  @override
  int get offset => _model.yOffset;

  @override
  int get viewportExtent => _model.height ?? _model.lines.length;

  @override
  int get contentExtent => _model.lines.length;

  @override
  int get maxOffset => math.max(0, contentExtent - viewportExtent);

  /// Whether content growth keeps the viewport pinned to the end while it
  /// was already at the end.
  bool get stickToEnd => _model.stickToEnd;

  set stickToEnd(bool value) {
    if (_model.stickToEnd == value) return;
    _model = _model.copyWith(stickToEnd: value);
    _notifyListeners();
  }

  /// Replaces viewport content text.
  void setContent(String content) {
    if (content == _content) return;
    _content = content;
    _model = _model.setContent(content);
  }

  /// Applies viewport configuration values.
  void configure({
    int? width,
    int? height,
    int? gutter,
    bool? softWrap,
    bool? fillHeight,
    bool? showLineNumbers,
    bool? mouseWheelEnabled,
    int? mouseWheelDelta,
    int? horizontalStep,
    bool? stickToEnd,
    ViewportKeyMap? keyMap,
    Style? style,
  }) {
    _model = _model.copyWith(
      width: width,
      height: height,
      gutter: gutter,
      softWrap: softWrap,
      fillHeight: fillHeight,
      showLineNumbers: showLineNumbers,
      mouseWheelEnabled: mouseWheelEnabled,
      mouseWheelDelta: mouseWheelDelta,
      horizontalStep: horizontalStep,
      stickToEnd: stickToEnd,
      keyMap: keyMap,
      style: style,
    );
  }

  /// Updates viewport dimensions.
  void setSize(int width, int? height) {
    if (_model.width == width && _model.height == height) return;
    _model = _model.copyWith(width: width, height: height);
  }

  @override
  bool jumpTo(int offset) {
    final next = _model.setYOffset(offset);
    if (identical(next, _model)) return false;
    _model = next;
    _notifyListeners();
    return true;
  }

  @override
  bool scrollBy(int delta) {
    if (delta == 0) return false;
    final next = delta > 0 ? _model.scrollDown(delta) : _model.scrollUp(-delta);
    if (identical(next, _model)) return false;
    _model = next;
    _notifyListeners();
    return true;
  }

  @override
  void addListener(void Function() listener) {
    _listeners.add(listener);
  }

  @override
  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  void _notifyListeners() {
    for (final listener in List<void Function()>.from(_listeners)) {
      listener();
    }
  }

  /// Forwards a message to the underlying [ViewportModel].
  (ViewportModel, Cmd?) update(Msg msg) {
    final Stopwatch? sw = TuiTrace.enabled ? Stopwatch() : null;
    sw?.start();
    final (vp, cmd) = _model.update(msg);
    _model = vp;
    if (sw != null) {
      sw.stop();
      TuiTrace.log(
        'viewport.controller.update ${msg.runtimeType} '
        'y=${_model.yOffset} ${sw.elapsedMicroseconds}us',
      );
    }
    return (vp, cmd);
  }

  /// Returns a reusable scroll-pane helper for scrollbar rendering/interaction.
  ViewportScrollPane scrollPane({
    required String separator,
    required ScrollbarChars chars,
  }) {
    if (_scrollPane == null ||
        _scrollbarSeparator != separator ||
        _scrollbarChars != chars) {
      _scrollPane = ViewportScrollPane(
        viewport: _model,
        separator: separator,
        chars: chars,
      );
      _scrollbarSeparator = separator;
      _scrollbarChars = chars;
    }
    _scrollPane!.viewport = _model;
    return _scrollPane!;
  }
}

/// Controller for scroll position in [VirtualListView].
///
/// Tracks the viewport height, content height, and current offset in rows.
class ListViewController implements ScrollController {
  int _offset = 0;
  int _viewportHeight = 0;
  int _contentHeight = 0;
  final Set<void Function()> _listeners = <void Function()>{};

  @override
  int get offset => _offset;

  @override
  int get viewportExtent => _viewportHeight;

  @override
  int get contentExtent => _contentHeight;

  /// Current viewport height in rows.
  int get viewportHeight => _viewportHeight;

  /// Current content height in rows.
  int get contentHeight => _contentHeight;

  @override
  int get maxOffset => math.max(0, _contentHeight - _viewportHeight);

  @override
  double get scrollPercent => maxOffset == 0 ? 0 : _offset / maxOffset;

  /// Updates the viewport height and clamps offset if needed.
  bool setViewportHeight(int height) {
    if (height < 0) height = 0;
    if (_viewportHeight == height) return false;
    final beforeHeight = _viewportHeight;
    final beforeOffset = _offset;
    _viewportHeight = height;
    final clamped = _clampOffset();
    _traceScroll(
      'list_view.metrics.viewport '
      'view=$beforeHeight->$_viewportHeight '
      'offset=$beforeOffset->$_offset max=$maxOffset clamped=$clamped',
    );
    return clamped;
  }

  /// Updates the content height and clamps offset if needed.
  bool setContentHeight(int height) {
    if (height < 0) height = 0;
    if (_contentHeight == height) return false;
    final beforeHeight = _contentHeight;
    final beforeOffset = _offset;
    _contentHeight = height;
    final clamped = _clampOffset();
    _traceScroll(
      'list_view.metrics.content '
      'content=$beforeHeight->$_contentHeight '
      'offset=$beforeOffset->$_offset max=$maxOffset clamped=$clamped',
    );
    return clamped;
  }

  @override
  bool scrollBy(int delta) {
    if (delta == 0) return false;
    final before = _offset;
    final next = (_offset + delta).clamp(0, maxOffset);
    if (next == _offset) {
      _traceScroll(
        'list_view.scrollBy noop '
        'delta=$delta offset=$before max=$maxOffset',
      );
      return false;
    }
    _offset = next;
    _notifyListeners();
    _traceScroll(
      'list_view.scrollBy '
      'delta=$delta from=$before to=$_offset max=$maxOffset',
    );
    return true;
  }

  @override
  bool jumpTo(int offset) {
    final before = _offset;
    final next = offset.clamp(0, maxOffset);
    if (next == _offset) {
      _traceScroll(
        'list_view.jumpTo noop '
        'target=$offset offset=$before max=$maxOffset',
      );
      return false;
    }
    _offset = next;
    _notifyListeners();
    _traceScroll(
      'list_view.jumpTo '
      'target=$offset from=$before to=$_offset max=$maxOffset',
    );
    return true;
  }

  @override
  void addListener(void Function() listener) {
    _listeners.add(listener);
  }

  @override
  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  void _notifyListeners() {
    for (final listener in List<void Function()>.from(_listeners)) {
      listener();
    }
  }

  bool _clampOffset() {
    final before = _offset;
    final next = _offset.clamp(0, maxOffset);
    if (next == _offset) return false;
    _offset = next;
    _notifyListeners();
    _traceScroll(
      'list_view.clamp '
      'from=$before to=$_offset max=$maxOffset',
    );
    return true;
  }
}
