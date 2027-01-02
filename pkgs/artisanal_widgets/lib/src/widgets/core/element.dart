/// Element tree for widgets.
@experimental
library;

import 'dart:collection';

import 'package:meta/meta.dart' show experimental;

import 'package:artisanal/runtime.dart'
    show
        Cmd,
        EveryCmd,
        DegradationLevel,
        HitTestMouseMsg,
        MouseMsg,
        MouseAction,
        ParallelCmd,
        Msg,
        RenderMetrics,
        StreamCmd,
        TraceTag,
        TuiTrace,
        KeyMsg;

import 'framework.dart';
import 'key.dart';
import '../layout/geometry.dart' show BoxConstraints, HitTestResult;
import '../rendering/render_object.dart';
import '../rendering/render_layout.dart' show RenderFlex, FlexParentData;
import '../layout/enums.dart' show FlexFit;
import '../layout/error_widget.dart' show TUIErrorWidget;
import '../layout/flexible.dart' show Flexible;
import '../layout/positioned.dart' show Positioned;
import '../layout/spacer.dart' show Spacer;
import '../layout/stack.dart' show RenderStack, StackParentData;
import 'widget.dart';
import '../app/performance.dart';

part 'build_owner.dart';
part 'element_kinds.dart';
part 'render_object_element.dart';
part 'element_tree.dart';

const int _elementTreeRenderTraceThresholdUs = 5000;

final Expando<Element> _elementForWidget = Expando<Element>('widgetElement');

/// Returns the mounted [Element] associated with [widget], if any.
Element? elementOf(Widget widget) => _elementForWidget[widget];

void _bindElement(Widget widget, Element element) {
  _elementForWidget[widget] = element;
}

StateError _duplicateSiblingKeyError(Key key, String ownerDescription) =>
    StateError(
      'Duplicate key $key in $ownerDescription. '
      'Keys must be unique among siblings.',
    );

/// Throws when [widgets] repeats a non-null key. Duplicate sibling keys
/// corrupt reconciliation (the middle-section keyed map overwrites
/// earlier entries, leaking the overwritten element without unmount),
/// so this is a hard [StateError] in every mode, mirroring
/// Navigator's page-key check.
///
/// Index loop with a lazily allocated set: keyless lists (the common
/// case) allocate nothing.
void _throwOnDuplicateWidgetKeys(
  List<Widget> widgets,
  String ownerDescription,
) {
  Set<Key>? seen;
  for (var i = 0; i < widgets.length; i++) {
    final key = widgets[i].key;
    if (key == null) continue;
    seen ??= <Key>{};
    if (!seen.add(key)) {
      throw _duplicateSiblingKeyError(key, ownerDescription);
    }
  }
}

/// [_throwOnDuplicateWidgetKeys] over the mounted [children] elements.
void _throwOnDuplicateChildKeys(
  List<Element> children,
  String ownerDescription,
) {
  Set<Key>? seen;
  for (var i = 0; i < children.length; i++) {
    final key = children[i].widget.key;
    if (key == null) continue;
    seen ??= <Key>{};
    if (!seen.add(key)) {
      throw _duplicateSiblingKeyError(key, ownerDescription);
    }
  }
}

bool _sameWidgetInstances(List<Widget> a, List<Widget> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!identical(a[i], b[i])) return false;
  }
  return true;
}

/// Creates an element for a widget.
Element createElement(Widget widget) {
  if (widget is ElementFactory) {
    return (widget as ElementFactory).createElement();
  }
  if (widget is StatefulWidget) {
    return StatefulElement(widget);
  }
  if (widget is StatelessWidget) {
    return StatelessElement(widget);
  }
  if (widget is InheritedWidget) {
    return InheritedElement(widget);
  }
  if (widget is LazyRenderObjectWidget) {
    return LazyRenderObjectElement(widget);
  }
  if (widget is RenderObjectWidget) {
    return RenderObjectElement(widget);
  }
  return WidgetElement(widget);
}

/// A widget that supplies its own element implementation.
abstract interface class ElementFactory {
  Element createElement();
}

/// A mounted widget instance in the tree.
abstract class Element {
  Element(this.widget) {
    (context as _ElementBuildContext)._bind(this);
    _bindElement(widget, this);
  }

  Widget widget;
  Element? parent;
  final List<Element> _children = [];
  late final UnmodifiableListView<Element> _childrenView =
      UnmodifiableListView<Element>(_children);
  final BuildContext context = _ElementBuildContext();
  BuildOwner? _owner;
  bool _dirty = false;
  bool _isRebuilding = false;
  // Inherited elements retain their dependents so they can invalidate them
  // when their value changes. Keep the reverse edge as well: without it,
  // unmounted subtrees remain strongly reachable from every inherited
  // provider they read (ThemeScope, FocusScope, etc.).
  final Set<InheritedElement> _inheritedDependencies = <InheritedElement>{};
  // Registrations made outside initState/didChangeDependencies (build
  // reads and transient handler reads) are pruned at the next build
  // start; build then re-registers what it still reads. Registrations
  // made in initState/didChangeDependencies persist until unmount —
  // widgets subscribe there precisely so later changes reach them
  // without a build-phase read (Router, AnimationMixin, scroll views).
  final Set<InheritedElement> _buildDependencies = <InheritedElement>{};
  final Set<InheritedElement> _persistentDependencies = <InheritedElement>{};
  bool _inLifecyclePhase = false;
  int _subtreeFocusCacheEpoch = -1;
  bool _subtreeFocusCacheValue = false;

  /// The child elements for this node, in paint order.
  List<Element> get children => _childrenView;

  /// Mounts this element under [parent] and performs its initial build.
  void mount(Element? parent) {
    this.parent = parent;
    _owner?.queueMountInitCmd(widget.handleInit());
    markNeedsBuild();
    rebuild();
  }

  /// Updates this element with a new widget configuration.
  void update(Widget newWidget) {
    if (identical(widget, newWidget)) return;
    Widget.transferCachedView(widget, newWidget);
    widget = newWidget;
    _bindElement(widget, this);
  }

  /// Rebuilds this element if it is currently dirty.
  void rebuild() {
    if (!_dirty) return;
    _rebuildWith(build);
  }

  /// Reconciles children during layout using the normal build error boundary.
  void rebuildForLayout(List<Widget> Function() buildChildren) {
    _rebuildWith(buildChildren);
  }

  void _rebuildWith(List<Widget> Function() buildChildren) {
    if (_isRebuilding) {
      throw StateError('Cannot recursively rebuild ${widget.runtimeType}.');
    }
    _isRebuilding = true;
    try {
      _dirty = false;
      // Ensure the element is removed from the dirty set once rebuilt.
      // Without this, the dirty queue grows unbounded and render time
      // increases with each frame.
      _owner?.didRebuild(this);
      _pruneBuildDependencies();
      try {
        updateChildren(buildChildren());
      } catch (error, stackTrace) {
        final details = stackTrace.toString().split('\n').take(6).join('\n');
        updateChildren([
          TUIErrorWidget(
            message: 'Build failed in ${widget.runtimeType}: $error',
            details: details,
          ),
        ]);
      }
    } finally {
      _isRebuilding = false;
    }
  }

  /// Ensures the element is built before it is rendered.
  void ensureBuilt() {
    if (_dirty) rebuild();
  }

  /// Marks this element dirty so it participates in the next build scope.
  void markNeedsBuild() {
    _markDirty();
  }

  /// Whether the [BuildOwner] managing this element had dirty elements
  /// during the current frame's build phase.
  ///
  /// This is useful for render objects to determine if cached paint output
  /// might be stale because a descendant was rebuilt.
  bool get hadBuildThisFrame => _owner?.hadBuildThisFrame ?? false;

  /// Schedules a repaint and invalidates ancestor render caches.
  void markNeedsPaint() {
    _owner?.schedulePaint();
    _markRenderSubtreeNeedsPaint(invalidateDescendantCaches: true);
    _markRenderAncestorsNeedsPaint(invalidateDescendantCaches: true);
  }

  /// Schedules a repaint for scroll-only changes.
  ///
  /// Marks the relevant render subtree and ancestors as paint-dirty without
  /// forcing descendant cache invalidation.
  void markNeedsPaintScrollOnly() {
    _owner?.schedulePaint();
    _markRenderSubtreeNeedsPaint(invalidateDescendantCaches: false);
    _markRenderAncestorsNeedsPaint(invalidateDescendantCaches: false);
  }

  /// Captures mouse events for this element subtree.
  void captureMouse({bool steal = false}) {
    _owner?.captureMouse(this, steal: steal);
  }

  /// Releases mouse capture for this element subtree.
  void releaseMouse() {
    _owner?.releaseMouse(this);
  }

  RenderObjectElement? _renderObjectHost() {
    Element? current = this;
    while (current != null) {
      if (current is RenderObjectElement) return current;
      current = current.parent;
    }
    return null;
  }

  void _markRenderSubtreeNeedsPaint({
    required bool invalidateDescendantCaches,
  }) {
    void visit(Element element) {
      if (element is RenderObjectElement) {
        if (invalidateDescendantCaches) {
          element.renderObject.markDescendantNeedsPaint();
        } else {
          element.renderObject.markNeedsPaintOnly();
        }
        return;
      }
      for (final child in element._children) {
        visit(child);
      }
    }

    visit(this);
  }

  void _markRenderAncestorsNeedsPaint({
    required bool invalidateDescendantCaches,
  }) {
    Element? current = parent;
    while (current != null) {
      if (current is RenderObjectElement) {
        if (invalidateDescendantCaches) {
          current.renderObject.markDescendantNeedsPaint();
        } else {
          current.renderObject.markNeedsPaintOnly();
        }
      }
      current = current.parent;
    }
  }

  /// Drops build/handler-phase inherited registrations (both sides).
  /// Persistent (lifecycle-phase) registrations are kept.
  void _pruneBuildDependencies() {
    if (_buildDependencies.isEmpty) return;
    for (final inherited in _buildDependencies) {
      if (_persistentDependencies.contains(inherited)) continue;
      inherited.unregisterDependent(this);
      _inheritedDependencies.remove(inherited);
    }
    _buildDependencies.clear();
  }

  void _markDirty() {
    if (_dirty) return;
    _dirty = true;
    _owner?.scheduleBuildFor(this);
  }

  /// Current depth from the tree root.
  int get depth {
    var depth = 0;
    var current = parent;
    while (current != null) {
      depth++;
      current = current.parent;
    }
    return depth;
  }

  /// The render object hosted by this element, or `null`.
  RenderObject? get renderObject => null;

  bool _shouldRender(DegradationLevel degradationLevel) {
    // At index 0 every signal renders: shouldRenderAt's clamped
    // maxVisibleLevel is always >= 0 regardless of priority, stale, or
    // focus boost, so skip the signal read and the focus walk.
    if (degradationLevel.index == 0) return true;
    final signal = widget.degradationSignal;
    if (!signal.focusBoost) {
      return widget.shouldRenderAt(
        degradationLevel,
        subtreeHasFocusedWidget: false,
      );
    }
    return widget.shouldRenderAt(
      degradationLevel,
      subtreeHasFocusedWidget: _subtreeHasFocusedWidget(),
    );
  }

  bool _subtreeHasFocusedWidget() {
    final owner = _owner;
    if (owner == null || !owner.isInFrame) {
      return _computeSubtreeHasFocusedWidget();
    }
    final epoch = owner.focusTraversalEpoch;
    if (_subtreeFocusCacheEpoch == epoch) {
      return _subtreeFocusCacheValue;
    }

    final value = _computeSubtreeHasFocusedWidget();
    _subtreeFocusCacheEpoch = owner.focusTraversalEpoch;
    _subtreeFocusCacheValue = value;
    return value;
  }

  bool _computeSubtreeHasFocusedWidget() {
    for (final child in _children) {
      if (child._subtreeHasFocusedWidget()) {
        return true;
      }
    }
    return false;
  }

  /// Builds this element's child widget list.
  List<Widget> build() => widget.children;

  /// Reconcile old children with new widgets using Flutter's algorithm.
  ///
  /// Matching strategy:
  /// - Walk from the top matching by [Widget.canUpdate] (runtimeType + key).
  /// - Walk from the bottom matching the same way.
  /// - For the middle section, build a keyed map from old children that have
  ///   explicit keys. Unkeyed old children in the middle are unmounted.
  /// - Walk the middle of the new list, looking up matches by key.
  /// - Unmount any remaining unmatched keyed old children.
  ///
  /// WARNING: unkeyed children that land in the middle section are always
  /// unmounted, even when a same-type subsequence exists in the new list.
  /// Key unkeyed siblings in dynamic lists (any list that can gain, lose,
  /// or reorder entries in the middle) or their state is lost on insertion.
  void updateChildren(List<Widget> newWidgets) {
    // Guard before any mutation: a duplicate key in the incoming or
    // mounted sibling list would silently leak elements (see
    // _throwOnDuplicateWidgetKeys).
    final ownerDescription = 'children of ${widget.runtimeType}';
    _throwOnDuplicateWidgetKeys(newWidgets, ownerDescription);
    _throwOnDuplicateChildKeys(_children, ownerDescription);
    if (_children.isEmpty && newWidgets.isEmpty) return;

    var structureChanged = false;

    int newChildrenTop = 0;
    int oldChildrenTop = 0;
    int newChildrenBottom = newWidgets.length - 1;
    int oldChildrenBottom = _children.length - 1;

    final newChildren = List<Element?>.filled(newWidgets.length, null);

    // Scan from the top: match while canUpdate holds.
    while (oldChildrenTop <= oldChildrenBottom &&
        newChildrenTop <= newChildrenBottom) {
      final oldChild = _children[oldChildrenTop];
      final newWidget = newWidgets[newChildrenTop];
      if (!Widget.canUpdate(oldChild.widget, newWidget)) break;
      oldChild.update(newWidget);
      newChildren[newChildrenTop] = oldChild;
      newChildrenTop++;
      oldChildrenTop++;
    }

    // Scan from the bottom: match while canUpdate holds.
    while (oldChildrenTop <= oldChildrenBottom &&
        newChildrenTop <= newChildrenBottom) {
      final oldChild = _children[oldChildrenBottom];
      final newWidget = newWidgets[newChildrenBottom];
      if (!Widget.canUpdate(oldChild.widget, newWidget)) break;
      // Don't update yet — just narrow the window. We update bottom matches
      // after the middle is resolved so indices are stable.
      oldChildrenBottom--;
      newChildrenBottom--;
    }

    // Build a keyed map of the remaining old children in the middle.
    final haveOldChildren = oldChildrenTop <= oldChildrenBottom;
    Map<Key, Element>? oldKeyedChildren;
    if (haveOldChildren) {
      oldKeyedChildren = <Key, Element>{};
      while (oldChildrenTop <= oldChildrenBottom) {
        final oldChild = _children[oldChildrenTop];
        if (oldChild.widget.key != null) {
          oldKeyedChildren[oldChild.widget.key!] = oldChild;
        } else {
          // Unkeyed old children in the middle cannot be matched — unmount.
          oldChild.unmount();
          structureChanged = true;
        }
        oldChildrenTop++;
      }
    }

    // Walk the middle of the new list, matching by key.
    while (newChildrenTop <= newChildrenBottom) {
      Element? oldChild;
      final newWidget = newWidgets[newChildrenTop];
      if (newWidget.key != null && oldKeyedChildren != null) {
        oldChild = oldKeyedChildren[newWidget.key!];
        if (oldChild != null) {
          if (Widget.canUpdate(oldChild.widget, newWidget)) {
            oldKeyedChildren.remove(newWidget.key!);
          } else {
            oldChild = null;
          }
        }
      }

      if (oldChild != null) {
        oldChild.update(newWidget);
        newChildren[newChildrenTop] = oldChild;
      } else {
        final element = createElement(newWidget);
        element._attachOwner(_owner);
        element.mount(this);
        newChildren[newChildrenTop] = element;
        structureChanged = true;
      }
      newChildrenTop++;
    }

    // Now update the bottom matches (we deferred these earlier).
    assert(
      newWidgets.length - newChildrenTop == _children.length - oldChildrenTop,
    );
    newChildrenBottom = newWidgets.length - 1;
    oldChildrenBottom = _children.length - 1;
    while (newChildrenTop <= newChildrenBottom) {
      final oldChild = _children[oldChildrenTop];
      final newWidget = newWidgets[newChildrenTop];
      assert(Widget.canUpdate(oldChild.widget, newWidget));
      oldChild.update(newWidget);
      newChildren[newChildrenTop] = oldChild;
      newChildrenTop++;
      oldChildrenTop++;
    }

    // Unmount leftover keyed old children that were not reused.
    if (oldKeyedChildren != null && oldKeyedChildren.isNotEmpty) {
      for (final oldChild in oldKeyedChildren.values) {
        oldChild.unmount();
        structureChanged = true;
      }
    }

    _children
      ..clear()
      ..addAll(newChildren.cast<Element>());

    if (structureChanged) {
      final host = _renderObjectHost();
      if (host != null && !host._isRebuilding) {
        host._markDirty();
      }
    }
  }

  /// Renders this element subtree to a terminal string.
  String render({
    BoxConstraints? constraints,
    DegradationLevel degradationLevel = DegradationLevel.full,
  }) {
    if (!_shouldRender(degradationLevel)) {
      return '';
    }
    if (_dirty) {
      _owner?.buildScopeFor(_rootOfTree(this), this);
    }
    return viewToString(widget.view());
  }

  /// Dispatches a message through interception, children, then self handlers.
  Cmd? dispatch(Msg msg) {
    rebuild();

    // --- 1. Interception Phase (Top-down) ---
    // Widgets can override handleIntercept to catch messages before children.
    Cmd? interceptCmd;
    if (this is StatefulElement) {
      interceptCmd = (this as StatefulElement).state.handleIntercept(msg);
    } else {
      interceptCmd = widget.handleIntercept(msg);
    }
    if (interceptCmd != null) return interceptCmd;

    // --- 2. Children Phase ---
    final cmds = <Cmd>[];
    final children = msg is KeyMsg ? _children.reversed : _children;
    for (final child in children) {
      final cmd = child.dispatch(msg);
      if (cmd != null) {
        // Keyboard events use a "one-winner" policy with bubbling.
        // If a child handled it, we stop propagation.
        if (msg is KeyMsg) return cmd;
        cmds.add(cmd);
      }
    }

    // --- 3. Self Phase (Bottom-up) ---
    Cmd? selfCmd;
    if (this is StatefulElement) {
      selfCmd = (this as StatefulElement).state.handleUpdate(msg);
    } else {
      selfCmd = widget.handleUpdate(msg);
    }

    if (selfCmd != null) {
      if (msg is KeyMsg) return selfCmd;
      cmds.add(selfCmd);
    }

    return _coalesceCommands(cmds);
  }

  /// Unmounts this element and all descendants.
  void unmount() {
    // Avoid retaining unmounted elements in the dirty set.
    _owner?.unscheduleBuildFor(this);
    _owner?.releaseMouse(this);
    for (final inherited in _inheritedDependencies) {
      inherited.unregisterDependent(this);
    }
    _inheritedDependencies.clear();
    _buildDependencies.clear();
    _persistentDependencies.clear();
    for (final child in _children) {
      child.unmount();
    }
    _children.clear();
    // Descendant teardown callbacks (e.g. focus-loss notifications)
    // may have called setState on this element while it unmounts,
    // re-registering it dirty after the unschedule above. The
    // element is going away, so drop any final registration rather
    // than stranding a detached entry in the dirty queue.
    _owner?.unscheduleBuildFor(this);
    parent = null;
  }

  void _attachOwner(BuildOwner? owner) {
    _owner = owner;
    for (final child in _children) {
      child._attachOwner(owner);
    }
  }
}
