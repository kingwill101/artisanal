part of 'element.dart';

/// Element for render object widgets.
class RenderObjectElement extends Element {
  RenderObjectElement(RenderObjectWidget super.widget)
    : _renderObject = widget.createRenderObject() {
    _renderObject.element = this;
  }

  final RenderObject _renderObject;

  @override
  RenderObject get renderObject => _renderObject;

  /// Reattaches concrete render children after layout-time reconciliation.
  void syncRenderChildrenForLayout() {
    _buildDescendants(degradationLevel: DegradationLevel.full);
    _syncRenderChildren(degradationLevel: DegradationLevel.full);
  }

  @override
  void update(Widget newWidget) {
    if (identical(widget, newWidget)) return;
    final oldChildren = widget.children;
    super.update(newWidget);
    final renderWidget = newWidget as RenderObjectWidget;
    renderWidget.updateRenderObject(renderObject);
    if (_sameWidgetInstances(oldChildren, renderWidget.children)) {
      markNeedsPaint();
    } else {
      markNeedsBuild();
    }
  }

  @override
  void rebuild() {
    super.rebuild();
    _buildDescendants(degradationLevel: DegradationLevel.full);
    _syncRenderChildren(degradationLevel: DegradationLevel.full);
  }

  @override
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
    _buildDescendants(degradationLevel: degradationLevel);
    _syncRenderChildren(degradationLevel: degradationLevel);
    final roType = TuiTrace.enabled ? renderObject.runtimeType.toString() : '';
    final span = TuiTrace.begin(
      'ro.render',
      tag: TraceTag.render,
      extra: roType,
    );
    final layoutSw = Stopwatch()..start();
    renderObject.layout(constraints ?? BoxConstraints());
    layoutSw.stop();

    final paintSw = Stopwatch()..start();
    final result = renderObject.paint();
    paintSw.stop();

    // A frame consumed the latest paint output for this subtree.
    // Keep paint-dirty flags edge-triggered so unchanged branches can be
    // skipped by parent render objects on subsequent frames.
    renderObject.clearPaintDirtySubtree();

    // Report phase durations to BuildOwner for frame timing.
    _owner?.recordLayout(layoutSw.elapsed);
    _owner?.recordPaint(paintSw.elapsed);

    span.end(
      extra:
          'layout=${layoutSw.elapsedMicroseconds}us '
          'paint=${paintSw.elapsedMicroseconds}us '
          'size=${renderObject.size.width.toInt()}x${renderObject.size.height.toInt()}',
    );

    return result;
  }

  @override
  void unmount() {
    _detachFromParent();
    (widget as RenderObjectWidget).didUnmountRenderObject(renderObject);
    renderObject.dispose();
    super.unmount();
  }

  void _syncRenderChildren({required DegradationLevel degradationLevel}) {
    if (renderObject is RenderFlex) {
      final flexChildren = <RenderObject>[];
      final flexData = <RenderObject, FlexParentData>{};

      for (final child in _children) {
        final info = _flexInfoFor(child.widget);
        for (final renderChild in _collectRenderChildren(
          child,
          degradationLevel: degradationLevel,
        )) {
          flexChildren.add(renderChild);
          if (info != null) {
            flexData[renderChild] = info;
          }
        }
      }

      if (_syncFlexRenderChildrenIfUnchanged(flexChildren, flexData)) {
        return;
      }

      for (final child in List<RenderObject>.from(renderObject.children)) {
        renderObject.detach(child);
      }
      for (final renderChild in flexChildren) {
        renderChild.parentData =
            flexData[renderChild] ??
            const FlexParentData(flex: 0, fit: FlexFit.loose);
        renderObject.attach(renderChild);
      }
      return;
    }

    if (renderObject is RenderStack) {
      final stackChildren = <RenderObject>[];
      final stackData = <RenderObject, StackParentData>{};

      for (final child in _children) {
        final info = _stackInfoFor(child.widget);
        for (final renderChild in _collectRenderChildren(
          child,
          degradationLevel: degradationLevel,
        )) {
          stackChildren.add(renderChild);
          if (info != null) {
            stackData[renderChild] = info;
          }
        }
      }

      if (_syncStackRenderChildrenIfUnchanged(stackChildren, stackData)) {
        return;
      }

      for (final child in List<RenderObject>.from(renderObject.children)) {
        renderObject.detach(child);
      }
      for (final renderChild in stackChildren) {
        renderChild.parentData = stackData[renderChild];
        renderObject.attach(renderChild);
      }
      return;
    }

    final nextChildren = <RenderObject>[];
    for (final child in _children) {
      for (final renderChild in _collectRenderChildren(
        child,
        degradationLevel: degradationLevel,
      )) {
        nextChildren.add(renderChild);
      }
    }

    if (_sameRenderChildOrder(nextChildren)) {
      return;
    }

    for (final child in List<RenderObject>.from(renderObject.children)) {
      renderObject.detach(child);
    }
    for (final renderChild in nextChildren) {
      renderObject.attach(renderChild);
    }
  }

  bool _syncFlexRenderChildrenIfUnchanged(
    List<RenderObject> nextChildren,
    Map<RenderObject, FlexParentData> nextData,
  ) {
    if (!_sameRenderChildOrder(nextChildren)) return false;
    final currentChildren = renderObject.children;
    for (var i = 0; i < currentChildren.length; i++) {
      final child = currentChildren[i];
      final nextParentData =
          nextData[child] ?? const FlexParentData(flex: 0, fit: FlexFit.loose);
      if (!_sameFlexParentData(child.parentData, nextParentData)) {
        child.parentData = nextParentData;
      }
    }
    return true;
  }

  bool _syncStackRenderChildrenIfUnchanged(
    List<RenderObject> nextChildren,
    Map<RenderObject, StackParentData> nextData,
  ) {
    if (!_sameRenderChildOrder(nextChildren)) return false;
    final currentChildren = renderObject.children;
    for (var i = 0; i < currentChildren.length; i++) {
      final child = currentChildren[i];
      final nextParentData = nextData[child];
      if (!_sameStackParentData(child.parentData, nextParentData)) {
        child.parentData = nextParentData;
      }
    }
    return true;
  }

  bool _sameRenderChildOrder(List<RenderObject> nextChildren) {
    final currentChildren = renderObject.children;
    if (currentChildren.length != nextChildren.length) return false;
    for (var i = 0; i < currentChildren.length; i++) {
      if (!identical(currentChildren[i], nextChildren[i])) {
        return false;
      }
    }
    return true;
  }

  bool _sameFlexParentData(Object? current, FlexParentData next) {
    if (current is! FlexParentData) return false;
    return current.flex == next.flex && current.fit == next.fit;
  }

  bool _sameStackParentData(Object? current, StackParentData? next) {
    if (current == null || next == null) return current == next;
    if (current is! StackParentData) return false;
    return current.left == next.left &&
        current.right == next.right &&
        current.top == next.top &&
        current.bottom == next.bottom &&
        current.width == next.width &&
        current.height == next.height;
  }

  void _buildDescendants({required DegradationLevel degradationLevel}) {
    for (final child in _children) {
      _ensureSubtreeBuilt(child, degradationLevel: degradationLevel);
    }
  }

  void _ensureSubtreeBuilt(
    Element element, {
    required DegradationLevel degradationLevel,
  }) {
    if (!element._shouldRender(degradationLevel)) {
      return;
    }
    element.ensureBuilt();
    for (final child in element._children) {
      _ensureSubtreeBuilt(child, degradationLevel: degradationLevel);
    }
  }

  Iterable<RenderObject> _collectRenderChildren(
    Element element, {
    required DegradationLevel degradationLevel,
  }) sync* {
    if (!element._shouldRender(degradationLevel)) {
      return;
    }
    if (element is RenderObjectElement) {
      yield element.renderObject;
      return;
    }

    if (!const bool.fromEnvironment('dart.vm.product') &&
        element is WidgetElement &&
        !element.widget.debugRenderObjectPassthrough) {
      throw AssertionError(
        'Non-render widget `${element.widget.runtimeType}` was placed under '
        'render-object parent `${widget.runtimeType}`.\n'
        'Widgets that render visual output must extend StatelessWidget, '
        'StatefulWidget, or RenderObjectWidget so they are preserved during '
        'render-child flattening.\n'
        'If this widget is an intentional pass-through wrapper, override '
        '`debugRenderObjectPassthrough => true`.',
      );
    }

    for (final child in element._children) {
      yield* _collectRenderChildren(child, degradationLevel: degradationLevel);
    }
  }

  FlexParentData? _flexInfoFor(Widget widget) {
    if (widget is Flexible) {
      return FlexParentData(flex: widget.flex, fit: widget.fit);
    }
    if (widget is Spacer && widget.flex != null) {
      return FlexParentData(flex: widget.flex!, fit: FlexFit.tight);
    }
    return null;
  }

  StackParentData? _stackInfoFor(Widget widget) {
    if (widget is Positioned) {
      return StackParentData(
        left: widget.left,
        right: widget.right,
        top: widget.top,
        bottom: widget.bottom,
        width: widget.width,
        height: widget.height,
      );
    }
    return null;
  }

  void _detachFromParent() {
    var current = parent;
    while (current != null) {
      if (current is RenderObjectElement) {
        if (identical(renderObject.parent, current.renderObject)) {
          current.renderObject.detach(renderObject);
        }
        break;
      }
      current = current.parent;
    }
  }
}

/// Element implementation for [LazyRenderObjectWidget].
class LazyRenderObjectElement extends RenderObjectElement
    implements LazyRenderObjectChildManager {
  LazyRenderObjectElement(LazyRenderObjectWidget super.widget) {
    final host = renderObject;
    if (host is LazyRenderObjectHost) {
      (host as LazyRenderObjectHost).childManager = this;
    }
  }

  final Map<int, Element> _lazyChildren = <int, Element>{};
  final Map<int, int> _childEpochs = <int, int>{};
  final Map<int, RenderObject> _lazyRenderChildren = <int, RenderObject>{};
  final List<int> _retainRemoveScratch = <int>[];

  int _configurationEpoch = 0;
  DegradationLevel _renderDegradationLevel = DegradationLevel.full;

  LazyRenderObjectWidget get _lazyWidget => widget as LazyRenderObjectWidget;

  @override
  int get childCount => _lazyWidget.childCount;

  @override
  int get activeChildCount => _lazyChildren.length;

  @override
  Set<int> get activeChildIndices => Set<int>.unmodifiable(_lazyChildren.keys);

  @override
  void update(Widget newWidget) {
    super.update(newWidget);
    _configurationEpoch++;
    _dropOutOfRangeChildren();
    renderObject.markDescendantNeedsPaint();
  }

  @override
  void rebuild() {
    if (!_dirty) return;
    _isRebuilding = true;
    try {
      _dirty = false;
      _owner?.didRebuild(this);
    } finally {
      _isRebuilding = false;
    }
  }

  @override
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

    _renderDegradationLevel = degradationLevel;
    final roType = TuiTrace.enabled ? renderObject.runtimeType.toString() : '';
    final span = TuiTrace.begin(
      'ro.render',
      tag: TraceTag.render,
      extra: roType,
    );
    final layoutSw = Stopwatch()..start();
    renderObject.layout(constraints ?? BoxConstraints());
    layoutSw.stop();

    final paintSw = Stopwatch()..start();
    final result = renderObject.paint();
    paintSw.stop();

    renderObject.clearPaintDirtySubtree();
    _owner?.recordLayout(layoutSw.elapsed);
    _owner?.recordPaint(paintSw.elapsed);

    span.end(
      extra:
          'layout=${layoutSw.elapsedMicroseconds}us '
          'paint=${paintSw.elapsedMicroseconds}us '
          'size=${renderObject.size.width.toInt()}x${renderObject.size.height.toInt()}',
    );

    return result;
  }

  @override
  RenderObject resolveRenderObject(int index) {
    RangeError.checkValidIndex(index, null, 'index', childCount);
    var element = _lazyChildren[index];
    final needsConfiguration = _childEpochs[index] != _configurationEpoch;

    if (element == null || needsConfiguration) {
      final nextWidget = _lazyWidget.buildChild(context, index);
      if (element != null && Widget.canUpdate(element.widget, nextWidget)) {
        element.update(nextWidget);
        element.markNeedsPaint();
      } else {
        if (element != null) {
          _unmountLazyChild(index);
        }
        element = createElement(nextWidget);
        _lazyChildren[index] = element;
        _childEpochs[index] = _configurationEpoch;
        element._attachOwner(_owner);
        element.mount(this);
        _syncLazyChildList();
      }
      _childEpochs[index] = _configurationEpoch;
      element = _lazyChildren[index]!;
    }

    _ensureSubtreeBuilt(element, degradationLevel: _renderDegradationLevel);
    final renderChildren = _collectRenderChildren(
      element,
      degradationLevel: _renderDegradationLevel,
    ).toList(growable: false);
    if (renderChildren.length != 1) {
      throw StateError(
        'Lazy render child at index $index produced '
        '${renderChildren.length} render objects; expected exactly one.',
      );
    }

    final renderChild = renderChildren.single;
    _syncAttachedRenderChild(index, renderChild);
    return renderChild;
  }

  @override
  void retainChildIndices(Set<int> indices) {
    if (_lazyChildren.isEmpty) return;
    final removeIndices = _retainRemoveScratch;
    removeIndices.clear();
    final limit = childCount;
    for (final index in _lazyChildren.keys) {
      if (index >= 0 && index < limit && indices.contains(index)) continue;
      removeIndices.add(index);
    }
    final changed = _unmountLazyChildren(removeIndices, syncChildList: false);
    removeIndices.clear();
    if (changed) {
      _syncLazyChildList();
    }
  }

  @override
  void unmount() {
    final host = renderObject;
    if (host is LazyRenderObjectHost) {
      (host as LazyRenderObjectHost).childManager = null;
    }
    if (_unmountLazyChildren(
      _lazyChildren.keys.toList(),
      syncChildList: false,
    )) {
      _syncLazyChildList();
    }
    super.unmount();
  }

  void _dropOutOfRangeChildren() {
    final removeIndices = <int>[];
    for (final index in _lazyChildren.keys.toList()) {
      if (index < childCount) continue;
      removeIndices.add(index);
    }
    final changed = _unmountLazyChildren(removeIndices, syncChildList: false);
    if (changed) {
      _syncLazyChildList();
    }
  }

  void _syncAttachedRenderChild(int index, RenderObject renderChild) {
    final previous = _lazyRenderChildren[index];
    if (identical(previous, renderChild)) {
      if (!identical(renderChild.parent, renderObject)) {
        renderObject.attach(renderChild);
      }
      return;
    }

    if (previous != null && identical(previous.parent, renderObject)) {
      renderObject.detach(previous);
    }
    _lazyRenderChildren[index] = renderChild;
    if (!identical(renderChild.parent, renderObject)) {
      renderObject.attach(renderChild);
    }
  }

  void _unmountLazyChild(int index, {bool syncChildList = true}) {
    _unmountLazyChildren(<int>[index], syncChildList: syncChildList);
  }

  bool _unmountLazyChildren(
    Iterable<int> indices, {
    required bool syncChildList,
  }) {
    final renderChildren = <RenderObject>[];
    final elements = <Element>[];
    var changed = false;

    for (final index in indices) {
      final renderChild = _lazyRenderChildren.remove(index);
      if (renderChild != null) {
        changed = true;
        if (identical(renderChild.parent, renderObject)) {
          renderChildren.add(renderChild);
        }
      }

      final child = _lazyChildren.remove(index);
      if (child != null) {
        changed = true;
        elements.add(child);
      }
      _childEpochs.remove(index);
    }

    renderObject.detachAll(renderChildren);
    for (final child in elements) {
      child.unmount();
    }
    if (changed && syncChildList) {
      _syncLazyChildList();
    }
    return changed;
  }

  void _syncLazyChildList() {
    final entries = _lazyChildren.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    _children
      ..clear()
      ..addAll(entries.map((entry) => entry.value));
  }
}
