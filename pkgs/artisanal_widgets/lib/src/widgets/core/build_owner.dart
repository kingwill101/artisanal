part of 'element.dart';

/// Schedules and rebuilds dirty elements.
class BuildOwner {
  /// Creates a build owner.
  BuildOwner({this.debugRebuilds = false, DateTime Function()? nowProvider})
    : _nowProvider = nowProvider ?? DateTime.now;

  /// Enables per-element rebuild logging to stdout.
  final bool debugRebuilds;
  final DateTime Function() _nowProvider;
  final Set<Element> _dirty = <Element>{};
  bool _needsPaint = false;
  Element? _mouseCapture;
  bool _hadBuildThisFrame = false;
  bool _inFrame = false;
  int _focusTraversalEpoch = 0;

  // Init commands from elements mounted after initial app startup.
  bool _captureMountInitCmds = false;
  final List<Cmd> _pendingMountInitCmds = <Cmd>[];

  final List<Cmd> _pendingDeferredCmds = <Cmd>[];
  void Function()? _onDeferredCommandQueued;

  /// Wakes the host when a build is requested outside frame traversal.
  void Function()? onBuildScheduled;

  /// Notifies the runtime when a frame mounts children with init commands.
  ///
  /// The host should enqueue an event and drain commands afterward, not execute
  /// effects from inside the layout/paint traversal.
  void Function()? onMountInitDuringFrame;

  // --- Frame timing instrumentation ---
  final List<WidgetFrameTimingCallback> _frameTimingCallbacks = [];
  final List<WidgetFrameTiming> _recentTimings = [];
  static const int _maxRecentTimings = 120;
  int _widgetFrameCount = 0;

  // Accumulated phase durations for the current frame.
  Duration _currentBuildDuration = Duration.zero;
  Duration _currentLayoutDuration = Duration.zero;
  Duration _currentPaintDuration = Duration.zero;

  /// Whether there are dirty elements waiting to rebuild.
  bool get hasDirty => _dirty.isNotEmpty;

  /// Whether a repaint has been requested for the current frame.
  bool get hasPaintDirty => _needsPaint;

  /// Monotonic epoch used to memoize subtree focus scans during a frame.
  int get focusTraversalEpoch => _focusTraversalEpoch;

  /// Whether a managed [ElementTree.render] frame is currently active.
  bool get isInFrame => _inFrame;

  /// Whether any elements were rebuilt during the current frame's build phase.
  ///
  /// Set to `true` at the start of [beginFrame] if there are dirty elements,
  /// then cleared in [endFrame]. Render objects can check this to decide
  /// whether cached paint output is still valid.
  bool get hadBuildThisFrame => _hadBuildThisFrame;

  /// The element currently holding mouse capture, if any.
  Element? get mouseCapture => _mouseCapture;

  /// Starts collecting init commands from newly mounted elements.
  void enableMountInitCmdCapture() {
    _captureMountInitCmds = true;
  }

  /// Queues an init command produced by a newly mounted element.
  void queueMountInitCmd(Cmd? cmd) {
    if (!_captureMountInitCmds || cmd == null) return;
    final wasEmpty = _pendingMountInitCmds.isEmpty;
    _pendingMountInitCmds.add(cmd);
    if (wasEmpty && _inFrame) onMountInitDuringFrame?.call();
  }

  /// Drains queued mount-init commands.
  Cmd? drainMountInitCmds() {
    if (_pendingMountInitCmds.isEmpty) return null;
    final drained = _pendingMountInitCmds.toList();
    _pendingMountInitCmds.clear();
    return _coalesceCommands(drained);
  }

  /// Drops queued mount-init commands without returning them.
  void clearPendingMountInitCmds() {
    _pendingMountInitCmds.clear();
  }

  /// Queues a lifecycle command and wakes the app event loop to execute it.
  void queueDeferredCommand(Cmd command) {
    final wasEmpty = _pendingDeferredCmds.isEmpty;
    _pendingDeferredCmds.add(command);
    if (wasEmpty) _onDeferredCommandQueued?.call();
  }

  /// Drains lifecycle commands queued outside normal message dispatch.
  Cmd? drainDeferredCommands() {
    if (_pendingDeferredCmds.isEmpty) return null;
    final drained = _pendingDeferredCmds.toList();
    _pendingDeferredCmds.clear();
    return _coalesceCommands(drained);
  }

  /// Installs the event-loop wake callback and wakes it for queued work.
  void setDeferredCommandCallback(void Function()? callback) {
    _onDeferredCommandQueued = callback;
    if (callback != null && _pendingDeferredCmds.isNotEmpty) callback();
  }

  /// Recent widget frame timings (up to [_maxRecentTimings]).
  List<WidgetFrameTiming> get recentTimings =>
      List.unmodifiable(_recentTimings);

  /// Total widget frames rendered so far.
  int get widgetFrameCount => _widgetFrameCount;

  /// Registers a callback invoked after each widget frame with timing data.
  void addFrameTimingCallback(WidgetFrameTimingCallback callback) {
    _frameTimingCallbacks.add(callback);
  }

  /// Removes a previously registered frame timing callback.
  void removeFrameTimingCallback(WidgetFrameTimingCallback callback) {
    _frameTimingCallbacks.remove(callback);
  }

  /// Records layout duration accumulated by a [RenderObjectElement] during
  /// the current frame.
  void recordLayout(Duration duration) {
    _currentLayoutDuration += duration;
  }

  /// Records paint duration accumulated by a [RenderObjectElement] during
  /// the current frame.
  void recordPaint(Duration duration) {
    _currentPaintDuration += duration;
  }

  /// Returns a [PerformanceMetricsSnapshot] combining the given runtime
  /// metrics with widget-level timing data.
  PerformanceMetricsSnapshot performanceSnapshot(RenderMetrics? renderMetrics) {
    return PerformanceMetricsSnapshot(
      renderMetrics: renderMetrics,
      widgetTimings: List.unmodifiable(_recentTimings),
      widgetFrameCount: _widgetFrameCount,
    );
  }

  /// Schedules [element] to rebuild in the next build scope.
  void scheduleBuildFor(Element element) {
    final wasEmpty = _dirty.isEmpty;
    _dirty.add(element);
    if (wasEmpty && !_inFrame) onBuildScheduled?.call();
  }

  /// Removes [element] from the dirty queue if present.
  void unscheduleBuildFor(Element element) {
    _dirty.remove(element);
  }

  /// Marks the frame as needing a paint pass.
  void schedulePaint() {
    _needsPaint = true;
  }

  /// Routes subsequent mouse messages to [element].
  ///
  /// First capture wins while a capture is active, so the innermost
  /// detector on a press keeps the release feed; pass [steal] when the
  /// caller is a drag detector that must own the gesture even if an
  /// inner tap-only detector captured first.
  void captureMouse(Element element, {bool steal = false}) {
    if (_mouseCapture != null &&
        !identical(_mouseCapture, element) &&
        !steal) {
      return;
    }
    _mouseCapture = element;
  }

  /// Clears mouse capture when [element] currently owns it.
  void releaseMouse(Element element) {
    if (identical(_mouseCapture, element)) {
      _mouseCapture = null;
    }
  }

  /// Notifies the owner that [element] finished rebuilding.
  void didRebuild(Element element) {
    _dirty.remove(element);
    // Track that a rebuild occurred even outside beginFrame's buildScope
    // (e.g., during dispatch).  This ensures that paint caches (like the
    // scroll viewport's) are invalidated when a child widget was rebuilt
    // during message dispatch before the render pass begins.
    _hadBuildThisFrame = true;

    // Mark render-object ancestors as paint-dirty so viewport/list caches can
    // invalidate only along the changed subtree path instead of relying on a
    // frame-global "some build happened" signal.
    Element? current = element;
    while (current != null) {
      if (current is RenderObjectElement) {
        current.renderObject.markDescendantNeedsPaint();
      }
      current = current.parent;
    }

    // Ensure a paint pass is scheduled even when this rebuild happened during
    // message dispatch (outside the normal build phase).
    _needsPaint = true;
  }

  /// Starts a frame by resetting accumulators and running the build phase.
  void beginFrame(Element root) {
    _inFrame = true;
    // Reset per-frame phase accumulators.
    _currentBuildDuration = Duration.zero;
    _currentLayoutDuration = Duration.zero;
    _currentPaintDuration = Duration.zero;
    _focusTraversalEpoch++;
    // Preserve any `true` value set by didRebuild() during the dispatch
    // phase that precedes this render pass.  Without `||`, elements rebuilt
    // during dispatch (e.g., a HoverTracker setState) would be invisible to
    // viewport paint-cache invalidation because their dirty flags were
    // already cleared before beginFrame runs.
    _hadBuildThisFrame = _hadBuildThisFrame || _dirty.isNotEmpty;
    buildScope(root);
  }

  /// Ends a frame and publishes collected timing information.
  void endFrame({Duration? totalDuration, Duration? buildDuration}) {
    _needsPaint = false;
    _hadBuildThisFrame = false;
    _inFrame = false;

    _widgetFrameCount++;

    final timing = WidgetFrameTiming(
      frameNumber: _widgetFrameCount,
      buildDuration: buildDuration ?? _currentBuildDuration,
      layoutDuration: _currentLayoutDuration,
      paintDuration: _currentPaintDuration,
      totalDuration: totalDuration ?? Duration.zero,
      timestamp: _nowProvider(),
    );

    _recentTimings.add(timing);
    if (_recentTimings.length > _maxRecentTimings) {
      _recentTimings.removeAt(0);
    }

    for (final callback in _frameTimingCallbacks) {
      callback(timing);
    }
  }

  /// Rebuilds all dirty elements that are descendants of [root].
  void buildScope(Element root) {
    if (_dirty.isEmpty) return;

    var safety = 0;
    while (_dirty.isNotEmpty && safety < 1000) {
      safety++;
      final candidates = _dirty.where((e) => _isDescendantOf(e, root)).toList();
      if (candidates.isEmpty) break;

      candidates.sort((a, b) => a.depth.compareTo(b.depth));

      final toBuild = <Element>[];
      final dirtySet = _dirty.toSet();
      for (final element in candidates) {
        if (_hasDirtyAncestor(element, dirtySet)) continue;
        toBuild.add(element);
      }

      if (toBuild.isEmpty) break;

      for (final element in toBuild) {
        if (!_dirty.remove(element)) continue;
        _logBuild(element);
        element.rebuild();
      }
    }
  }

  /// Rebuilds [element] when it is dirty and under [root].
  void buildScopeFor(Element root, Element element) {
    if (!_dirty.remove(element)) return;
    if (!_isDescendantOf(element, root)) return;
    _logBuild(element);
    element.rebuild();
  }

  void _logBuild(Element element) {
    if (!debugRebuilds) return;
    final label = element.widget.runtimeType.toString();
    final key = element.widget.key;
    final keyLabel = key is ValueKey<Object?>
        ? key.value.toString()
        : key.toString();
    TuiTrace.log('BuildOwner: rebuild $label($keyLabel)');
  }

  bool _hasDirtyAncestor(Element element, Set<Element> dirty) {
    var current = element.parent;
    while (current != null) {
      if (dirty.contains(current)) return true;
      current = current.parent;
    }
    return false;
  }

  bool _isDescendantOf(Element element, Element root) {
    if (identical(element, root)) return true;
    var current = element.parent;
    while (current != null) {
      if (identical(current, root)) return true;
      current = current.parent;
    }
    return false;
  }
}
