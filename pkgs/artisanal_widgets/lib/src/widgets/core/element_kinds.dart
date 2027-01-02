part of 'element.dart';

/// Default element for widgets without render objects.
class WidgetElement extends Element {
  WidgetElement(super.widget);

  @override
  void update(Widget newWidget) {
    super.update(newWidget);
    markNeedsBuild();
  }
}

/// Element implementation for [StatelessWidget] nodes.
class StatelessElement extends Element {
  StatelessElement(super.widget);

  @override
  List<Widget> build() {
    final built = (widget as StatelessWidget).build(context);
    return [built];
  }

  @override
  void update(Widget newWidget) {
    // Identical widget instances (const/cached children passed
    // through rebuilds) must not dirty this element — otherwise
    // InheritedWidget subtrees rebuild wholesale on every update
    // regardless of updateShouldNotify.
    if (identical(widget, newWidget)) return;
    super.update(newWidget);
    markNeedsBuild();
  }

  @override
  String render({
    BoxConstraints? constraints,
    DegradationLevel degradationLevel = DegradationLevel.full,
  }) {
    if (_dirty) {
      _owner?.buildScopeFor(_rootOfTree(this), this);
    }
    if (!_shouldRender(degradationLevel)) {
      return '';
    }
    if (_children.isEmpty) return '';
    return _children.first.render(
      constraints: constraints,
      degradationLevel: degradationLevel,
    );
  }
}

/// Element implementation for [InheritedWidget] nodes.
class InheritedElement extends Element {
  InheritedElement(InheritedWidget super.widget);

  final Set<Element> _dependents = <Element>{};

  /// Registers [element] as dependent on this inherited widget.
  void registerDependent(Element element) {
    _dependents.add(element);
    element._inheritedDependencies.add(this);
    if (element._inLifecyclePhase) {
      element._persistentDependencies.add(this);
      element._buildDependencies.remove(this);
    } else {
      element._buildDependencies.add(this);
    }
  }

  /// Removes [element] when it leaves the tree.
  void unregisterDependent(Element element) {
    _dependents.remove(element);
  }

  @override
  void unmount() {
    // Normally descendants remove themselves while unmounting. Clear both
    // sides here as well so a provider removed before a consumer cannot leave
    // a stale reverse edge (for example after an interrupted reconciliation).
    for (final dependent in _dependents) {
      dependent._inheritedDependencies.remove(this);
      dependent._buildDependencies.remove(this);
      dependent._persistentDependencies.remove(this);
    }
    _dependents.clear();
    super.unmount();
  }

  @override
  String render({
    BoxConstraints? constraints,
    DegradationLevel degradationLevel = DegradationLevel.full,
  }) {
    ensureBuilt();
    if (!_shouldRender(degradationLevel)) {
      return '';
    }
    if (_children.isEmpty) return '';
    return _children.first.render(
      constraints: constraints,
      degradationLevel: degradationLevel,
    );
  }

  @override
  void update(Widget newWidget) {
    if (identical(widget, newWidget)) return;
    final oldWidget = widget as InheritedWidget;
    super.update(newWidget);
    markNeedsBuild();

    if ((newWidget as InheritedWidget).updateShouldNotify(oldWidget)) {
      for (final dependent in _dependents) {
        dependent.markNeedsBuild();
        if (dependent is StatefulElement) {
          dependent._fireDidChangeDependencies();
        }
      }
    }
  }
}

/// Element implementation for [StatefulWidget] nodes.
class StatefulElement extends Element {
  StatefulElement(StatefulWidget widget)
    : state = widget.createState(),
      super(widget) {
    state.attach(
      markNeedsBuild: markNeedsBuild,
      enqueueCommand: enqueueCommand,
      context: context,
      widget: widget,
    );
  }

  void _fireDidChangeDependencies() {
    _inLifecyclePhase = true;
    try {
      state.didChangeDependencies();
    } finally {
      _inLifecyclePhase = false;
    }
  }

  @override
  void mount(Element? parent) {
    this.parent = parent;
    _inLifecyclePhase = true;
    try {
      state.initState();
    } finally {
      _inLifecyclePhase = false;
    }
    // Flutter order: initState -> didChangeDependencies -> first build.
    _fireDidChangeDependencies();
    _owner?.queueMountInitCmd(widget.handleInit());
    _owner?.queueMountInitCmd(state.handleInit());
    markNeedsBuild();
    rebuild();
  }

  final State state;

  void enqueueCommand(Cmd command) {
    _owner?.queueDeferredCommand(command);
  }

  /// Commands returned by [State.didUpdateWidget] that have not yet been
  /// drained by [dispatch].  This bridges the gap between the reconciliation
  /// phase (where `didUpdateWidget` runs but cannot feed Cmds into the TEA
  /// loop directly) and the dispatch phase (where Cmds are collected and
  /// returned to the runtime).
  final List<Cmd> _pendingUpdateCmds = [];

  @override
  void update(Widget newWidget) {
    // Identical widgets skip attach/didUpdateWidget/rebuild
    // entirely, matching Element.update's contract.
    if (identical(widget, newWidget)) return;
    final oldWidget = widget as StatefulWidget;
    super.update(newWidget);
    state.attach(
      markNeedsBuild: markNeedsBuild,
      enqueueCommand: enqueueCommand,
      context: context,
      widget: newWidget as StatefulWidget,
    );
    final cmd = state.didUpdateWidget(oldWidget);
    if (cmd != null) {
      final owner = _owner;
      // A frame can reconcile a new root without a message dispatch.
      // Wake the host after rendering instead of waiting for more input.
      if (owner != null &&
          owner.isInFrame &&
          owner._onDeferredCommandQueued != null) {
        owner.queueDeferredCommand(cmd);
      } else {
        _pendingUpdateCmds.add(cmd);
      }
    }
    markNeedsBuild();
  }

  @override
  List<Widget> build() {
    final built = state.build(context);
    return [built];
  }

  @override
  String render({
    BoxConstraints? constraints,
    DegradationLevel degradationLevel = DegradationLevel.full,
  }) {
    if (_dirty) {
      _owner?.buildScopeFor(_rootOfTree(this), this);
    }
    if (!_shouldRender(degradationLevel)) {
      return '';
    }
    if (_children.isEmpty) return '';
    return _children.first.render(
      constraints: constraints,
      degradationLevel: degradationLevel,
    );
  }

  @override
  Cmd? dispatch(Msg msg) {
    // Drain any pending commands from didUpdateWidget before normal dispatch.
    final pending = _drainPendingCmds();
    final baseCmd = super.dispatch(msg);
    return _coalesceCommands([?pending, ?baseCmd]);
  }

  /// Drains and returns any pending commands accumulated by [didUpdateWidget],
  /// or `null` if there are none.
  Cmd? _drainPendingCmds() {
    if (_pendingUpdateCmds.isEmpty) return null;
    final cmd = _pendingUpdateCmds.length == 1
        ? _pendingUpdateCmds.first
        : Cmd.batch(_pendingUpdateCmds.toList());
    _pendingUpdateCmds.clear();
    return cmd;
  }

  @override
  void unmount() {
    // Descendants may still need controllers owned by this state while they
    // detach listeners or clear decorations. Release them before their owner.
    try {
      super.unmount();
    } finally {
      try {
        state.dispose();
      } finally {
        state.detach();
        _owner?.unscheduleBuildFor(this);
      }
    }
  }
}

/// A render-object widget whose children are mounted lazily by index.
///
/// This is for render objects that can compute their visible child range
/// without first reconciling every child widget. The render object should
/// implement [LazyRenderObjectHost] and request concrete render children from
/// the provided [LazyRenderObjectChildManager].
abstract class LazyRenderObjectWidget extends RenderObjectWidget {
  LazyRenderObjectWidget({super.key});

  /// Number of index-addressable children.
  int get childCount;

  /// Builds the child widget for [index].
  Widget buildChild(BuildContext context, int index);

  @override
  List<Widget> get children => const <Widget>[];
}

/// Render object contract for receiving a lazy child manager.
abstract interface class LazyRenderObjectHost {
  set childManager(LazyRenderObjectChildManager? manager);
}

/// Supplies lazily mounted render children to a render object.
abstract interface class LazyRenderObjectChildManager {
  /// Number of index-addressable children.
  int get childCount;

  /// Number of children currently mounted in the element tree.
  int get activeChildCount;

  /// Currently mounted child indices.
  Set<int> get activeChildIndices;

  /// Returns the concrete render object for [index], mounting or updating it.
  RenderObject resolveRenderObject(int index);

  /// Keeps only [indices] mounted, unmounting children outside the set.
  void retainChildIndices(Set<int> indices);
}

class _ElementBuildContext implements BuildContext {
  Element? _element;

  void _bind(Element element) {
    _element = element;
  }

  @override
  Cmd? dispatchToSubtree(Msg msg) {
    final element = _element;
    if (element == null) return null;
    final cmds = <Cmd>[];
    for (final child in element.children.toList()) {
      final cmd = child.dispatch(msg);
      if (cmd != null) {
        // Key messages keep the one-winner policy Element.dispatch
        // uses: the first handler below stops the re-offer.
        if (msg is KeyMsg) return cmd;
        cmds.add(cmd);
      }
    }
    return _coalesceCommands(cmds);
  }

  @override
  Widget get widget {
    final element = _element;
    if (element == null) {
      throw StateError('BuildContext is not bound to an element.');
    }
    return element.widget;
  }

  @override
  T? findAncestorWidgetOfExactType<T extends Widget>() {
    var current = _element?.parent;
    while (current != null) {
      final widget = current.widget;
      if (widget is T) return widget;
      current = current.parent;
    }
    return null;
  }

  @override
  T? dependOnInheritedWidgetOfExactType<T extends InheritedWidget>() {
    final element = _element;
    if (element == null) return null;

    var current = element.parent;
    while (current != null) {
      if (current.widget is T) {
        if (current is InheritedElement) {
          current.registerDependent(element);
        }
        return current.widget as T;
      }
      current = current.parent;
    }
    return null;
  }

  @override
  T? findAncestorStateOfType<T extends State>() {
    var current = _element?.parent;
    while (current != null) {
      if (current is StatefulElement && current.state is T) {
        return current.state as T;
      }
      current = current.parent;
    }
    return null;
  }

  @override
  T? findRootAncestorStateOfType<T extends State>() {
    var current = _element?.parent;
    T? found;
    while (current != null) {
      if (current is StatefulElement && current.state is T) {
        found = current.state as T;
      }
      current = current.parent;
    }
    return found;
  }
}
