part of 'element.dart';

/// Owns an element tree and provides rendering.
class ElementTree {
  /// Creates and mounts an element tree for [rootWidget].
  ElementTree(this.rootWidget, {BuildOwner? owner})
    : _owner = owner ?? BuildOwner() {
    _root = createElement(rootWidget);
    _root._attachOwner(_owner);
    _root.mount(null);
    _owner.enableMountInitCmdCapture();
  }

  /// Root widget used to configure this tree.
  Widget rootWidget;
  late final Element _root;
  BoxConstraints? _rootConstraints;
  DegradationLevel _degradationLevel = DegradationLevel.full;
  final BuildOwner _owner;

  /// The mounted root element.
  Element get root => _root;

  /// The [BuildOwner] managing this tree's build lifecycle and frame timing.
  BuildOwner get owner => _owner;

  /// Whether the tree has pending build work.
  bool get hasDirty => _owner.hasDirty;

  /// Whether the tree has pending paint work.
  bool get hasPaintDirty => _owner.hasPaintDirty;

  /// The element currently capturing mouse input.
  Element? get mouseCapture => _owner.mouseCapture;

  /// Sets the render-time degradation level used by this tree.
  void setDegradationLevel(DegradationLevel level) {
    _degradationLevel = level;
  }

  /// Dispatches [msg] directly to [element].
  Cmd? dispatchTo(Element element, Msg msg) {
    final cmd = element.dispatch(msg);
    _flushDirtyBuilds();
    final mountInit = _owner.drainMountInitCmds();
    return _coalesceCommands([?cmd, ?mountInit]);
  }

  /// Dispatches [msg] directly to the provided [StatefulElement]s.
  ///
  /// Unlike [dispatch], this does not traverse descendants. It is intended
  /// for targeted follow-up delivery such as hover-exit housekeeping for
  /// elements that were hit on the previous mouse-motion frame but are no
  /// longer under the pointer.
  Cmd? dispatchToStatefulElements(Iterable<StatefulElement> elements, Msg msg) {
    final cmds = <Cmd>[];
    final deferBuildFlush = msg is MouseMsg && msg.action == MouseAction.motion;
    for (final element in elements) {
      if (!element.state.mounted) continue;
      final cmd = element.state.handleUpdate(msg);
      if (cmd != null) cmds.add(cmd);
    }
    final mountInit = deferBuildFlush
        ? null
        : () {
            _flushDirtyBuilds();
            return _owner.drainMountInitCmds();
          }();
    return _coalesceCommands([...cmds, ?mountInit]);
  }

  /// Dispatches [msg] by walking UP the element tree from [startElement] to
  /// the root, calling `handleUpdate` on each [StatefulElement]'s state.
  ///
  /// This mirrors Flutter's pointer-event bubbling: the deepest hit element's
  /// ancestors get to handle the event. For most hit-tested mouse events the
  /// first one that produces a [Cmd] wins, but motion events continue bubbling
  /// so nested hover handlers can all observe the same enter/update frame.
  ///
  /// When [visited] is provided, elements already in the set are skipped
  /// and newly visited elements are added.  This prevents a
  /// [GestureDetector] from processing the same event multiple times when
  /// several child render objects bubble up to the same ancestor.
  ///
  /// Use this for [HitTestMouseMsg] dispatch so that a [GestureDetector]
  /// (which is a [StatefulWidget] without its own render object) receives
  /// the event even though only its child's render object was hit.
  Cmd? dispatchBubbleUp(
    Element startElement,
    Msg msg, {
    Set<Element>? visited,
  }) {
    Element? current = startElement;
    final bubbleCmds = <Cmd>[];
    final continueOnMotion =
        msg is HitTestMouseMsg && msg.event.action == MouseAction.motion;
    final deferBuildFlush = continueOnMotion;
    while (current != null) {
      if (current is StatefulElement) {
        if (visited != null) {
          if (!visited.add(current)) {
            // Already dispatched to this element — skip.
            current = current.parent;
            continue;
          }
        }
        final cmd = current.state.handleUpdate(msg);
        if (cmd != null) {
          bubbleCmds.add(cmd);
          if (!continueOnMotion) {
            break;
          }
        }
      }
      current = current.parent;
    }
    final mountInit = deferBuildFlush
        ? null
        : () {
            _flushDirtyBuilds();
            return _owner.drainMountInitCmds();
          }();
    return _coalesceCommands([...bubbleCmds, ?mountInit]);
  }

  /// Overrides constraints used when rendering the root.
  void setRootConstraints(BoxConstraints? constraints) {
    _rootConstraints = constraints;
  }

  /// Updates the tree with a new root widget configuration.
  void update(Widget widget) {
    rootWidget = widget;
    _root.update(widget);
  }

  /// Dispatches [msg] to the root element.
  Cmd? dispatch(Msg msg) {
    final cmd = _root.dispatch(msg);
    _flushDirtyBuilds();
    final mountInit = _owner.drainMountInitCmds();
    return _coalesceCommands([?cmd, ?mountInit]);
  }

  void _flushDirtyBuilds() {
    if (!_owner.hasDirty) return;
    _owner.buildScope(_root);
    if (_owner.hadBuildThisFrame) {
      _owner.schedulePaint();
    }
  }

  /// Collects initialization commands from widgets and state objects.
  Cmd? collectHandleInit() {
    final cmds = <Cmd>[];
    void visit(Element element) {
      final cmd = element.widget.handleInit();
      if (cmd != null) cmds.add(cmd);
      // Also collect init commands from State for StatefulElements.
      if (element is StatefulElement) {
        final stateCmd = element.state.handleInit();
        if (stateCmd != null) cmds.add(stateCmd);
      }
      for (final child in element._children) {
        visit(child);
      }
    }

    visit(_root);
    // Drop any mount-init queue collected during startup traversal to avoid
    // duplicate initialization when startup init commands are executed.
    _owner.clearPendingMountInitCmds();
    return cmds.isEmpty ? null : ParallelCmd(cmds);
  }

  /// Renders one widget frame and returns terminal output.
  String render() {
    final totalSw = Stopwatch()..start();
    final buildSw = Stopwatch()..start();
    _owner.beginFrame(_root);
    buildSw.stop();
    final output = _root.render(
      constraints: _rootConstraints,
      degradationLevel: _degradationLevel,
    );
    totalSw.stop();
    _owner.endFrame(
      totalDuration: totalSw.elapsed,
      buildDuration: buildSw.elapsed,
    );
    if (TuiTrace.enabled &&
        totalSw.elapsedMicroseconds >= _elementTreeRenderTraceThresholdUs) {
      TuiTrace.log(
        'element_tree.render root=${_root.widget.runtimeType} '
        '${totalSw.elapsedMicroseconds}us',
        tag: TraceTag.render,
      );
    }
    return output;
  }

  /// Hit-tests the render tree at the given terminal coordinates and returns
  /// a list of [HitTestElementEntry] objects, deepest first.
  ///
  /// Each entry contains the [Element] whose render object was hit and the
  /// local coordinates within that render object.
  ///
  /// Returns an empty list if nothing was hit (coordinates outside root).
  List<HitTestElementEntry> hitTestAt(double x, double y) {
    // Find the root render object.
    final rootRO = _findRootRenderObject(_root);
    if (rootRO == null) return const [];

    final result = HitTestResult();
    rootRO.hitTest(result, localX: x, localY: y);

    if (result.isEmpty) return const [];

    // Map render objects back to elements.
    final entries = <HitTestElementEntry>[];
    for (final hit in result.path) {
      final ro = hit.renderObject;
      if (ro is RenderObject && ro.element is Element) {
        entries.add(
          HitTestElementEntry(
            element: ro.element! as Element,
            localX: hit.localX,
            localY: hit.localY,
          ),
        );
      }
    }
    return entries;
  }

  /// Walks the element tree to find the root [RenderObject].
  static RenderObject? _findRootRenderObject(Element element) {
    if (element is RenderObjectElement) return element.renderObject;
    for (final child in element._children) {
      final ro = _findRootRenderObject(child);
      if (ro != null) return ro;
    }
    return null;
  }

  /// Unmounts the entire element tree.
  void unmount() => _root.unmount();
}

/// Result of an element-level hit test — pairs an [Element] with the
/// local coordinates at which its render object was hit.
class HitTestElementEntry {
  const HitTestElementEntry({
    required this.element,
    required this.localX,
    required this.localY,
  });

  /// The hit element.
  final Element element;

  /// Local X coordinate relative to the hit render object.
  final double localX;

  /// Local Y coordinate relative to the hit render object.
  final double localY;
}

Cmd? _coalesceCommands(List<Cmd> cmds) {
  if (cmds.isEmpty) return null;
  if (cmds.length == 1) return cmds.first;
  final hasRuntimeManaged = cmds.any(
    (cmd) => cmd is ParallelCmd || cmd is EveryCmd || cmd is StreamCmd,
  );
  return hasRuntimeManaged ? ParallelCmd(cmds) : Cmd.batch(cmds);
}

Element _rootOfTree(Element element) {
  var current = element;
  while (current.parent != null) {
    current = current.parent!;
  }
  return current;
}
