/// Render object layer for widget layout and paint.
library;

import '../core/element.dart';

import '../core/widget.dart';

import 'package:artisanal/runtime.dart' show View;
import 'package:artisanal/style.dart' show Layout;

import '../layout/geometry.dart'
    show BoxConstraints, Size, Offset, HitTestResult, HitTestEntry;
import '../media/media_query.dart' show MediaQuery;
import '../theme/theme_scope.dart' show ThemeScope;

/// A render object represents a layout/paintable node.
abstract class RenderObject {
  RenderObject? parent;
  final List<RenderObject> children = [];
  Size size = Size.zero;

  /// Position relative to the parent render object, computed during layout.
  Offset offset = Offset.zero;

  BoxConstraints constraints = BoxConstraints();
  Object? element;
  Object? parentData;
  bool _paintDirty = true;
  bool _paintOnlyDirty = false;

  /// Whether this render object (or a descendant in its subtree) needs paint.
  bool get paintDirty => _paintDirty;

  /// Whether descendants are clipped to this render object's bounds when
  /// painted.
  bool get clipsDescendantsToBounds => false;

  /// Translation applied to descendants when this render object paints them.
  Offset get descendantPaintOffset => Offset.zero;

  /// Clip rectangle applied to descendants, in this render object's
  /// coordinate space, or `null` when descendants are not clipped.
  ({double left, double top, double right, double bottom})?
  get descendantClipBounds {
    if (!clipsDescendantsToBounds) return null;
    return (left: 0, top: 0, right: size.width, bottom: size.height);
  }

  /// Whether all pending invalidations explicitly preserve layout geometry.
  ///
  /// A generic invalidation takes precedence over a later paint-only request.
  /// Initial layout and clean render objects are never paint-only.
  bool get paintOnlyDirty => _paintDirty && _paintOnlyDirty;

  void attach(RenderObject child) {
    children.add(child);
    child.parent = this;
  }

  void detach(RenderObject child) {
    if (!identical(child.parent, this)) return;
    children.remove(child);
    child.parent = null;
  }

  void detachAll(Iterable<RenderObject> detachedChildren) {
    final detachedSet = detachedChildren is Set<RenderObject>
        ? detachedChildren
        : detachedChildren.toSet();
    if (detachedSet.isEmpty) return;

    children.removeWhere(detachedSet.contains);
    for (final child in detachedSet) {
      if (identical(child.parent, this)) {
        child.parent = null;
      }
    }
  }

  void layout(BoxConstraints constraints) {
    this.constraints = constraints;
    size = constraints.constrain(Size.zero);
  }

  String paint();

  /// Performs hit-testing at (localX, localY) in this object's coordinate
  /// space.  Adds matching entries to [result], deepest first.
  ///
  /// Returns `true` if this object or a descendant was hit.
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

    // Test children in reverse order (last painted = on top).
    for (var i = children.length - 1; i >= 0; i--) {
      final child = children[i];
      final paintOffset = descendantPaintOffset;
      final childX = localX - child.offset.dx - paintOffset.dx;
      final childY = localY - child.offset.dy - paintOffset.dy;
      if (childX < 0 ||
          childY < 0 ||
          childX >= child.size.width ||
          childY >= child.size.height) {
        continue;
      }
      if (child.hitTest(result, localX: childX, localY: childY)) {
        break; // deepest hit found via this child
      }
    }

    // Add ourselves — callers walk the path from deepest to shallowest.
    result.add(HitTestEntry(this, localX: localX, localY: localY));
    return true;
  }

  /// Called when a descendant render object's paint output has changed.
  ///
  /// Viewport render objects override this to invalidate their paint cache
  /// so the next [paint] call re-renders the child subtree.
  void markDescendantNeedsPaint() {
    _paintDirty = true;
    _paintOnlyDirty = false;
  }

  /// Marks this render object as needing paint without invalidating
  /// descendant-specific paint caches.
  ///
  /// Use this for scroll-offset-only updates where content is unchanged but
  /// parent render caches must re-read this subtree's paint output.
  void markNeedsPaintOnly() {
    if (!_paintDirty) _paintOnlyDirty = true;
    _paintDirty = true;
  }

  /// Marks this render object's paint state as clean.
  ///
  /// Call this after consuming the latest [paint] output.
  void clearPaintDirty() {
    _paintDirty = false;
    _paintOnlyDirty = false;
  }

  /// Marks this render object and all descendants as paint-clean.
  void clearPaintDirtySubtree() {
    clearPaintDirty();
    for (final child in children) {
      child.clearPaintDirtySubtree();
    }
  }

  void dispose() {
    children.clear();
    parent = null;
  }
}

/// A render object with box constraints.
abstract class RenderBox extends RenderObject {}

/// A render box that delegates paint to a callback.
class RenderDelegateBox extends RenderBox {
  RenderDelegateBox(this._paintDelegate);

  Object Function() _paintDelegate;
  String? _lastPaint;
  BoxConstraints? _lastLayoutConstraints;
  Size? _lastMeasuredSize;

  set paintDelegate(Object Function() value) {
    _paintDelegate = value;
    _lastPaint = null;
    _lastMeasuredSize = null;
  }

  @override
  void layout(BoxConstraints constraints) {
    final lastPaint = _lastPaint;
    final lastSize = _lastMeasuredSize;
    if (lastPaint != null &&
        lastSize != null &&
        _lastLayoutConstraints == constraints) {
      // Delegate output and constraints are unchanged since the
      // last measurement (the setter above invalidates on
      // replacement), so the cached size is still exact. This
      // skips re-measuring the whole painted string per frame.
      this.constraints = constraints;
      size = constraints.constrain(lastSize);
      return;
    }
    super.layout(constraints);
    final content = viewToString(_paintDelegate());
    _lastPaint = content;
    final width = Layout.getWidth(content).toDouble();
    final height = Layout.getHeight(content).toDouble();
    size = constraints.constrain(Size(width, height));
    _lastLayoutConstraints = constraints;
    _lastMeasuredSize = size;
  }

  @override
  String paint() {
    final cached = _lastPaint;
    if (cached != null) return cached;
    return viewToString(_paintDelegate());
  }
}

String viewToString(Object v) {
  if (v is String) return v;
  if (v is View) return v.content;
  return v.toString();
}

/// Base class for widgets that create render objects.
abstract class RenderObjectWidget extends Widget {
  RenderObjectWidget({super.key});

  RenderObject createRenderObject();

  void updateRenderObject(RenderObject renderObject) {}

  void didUnmountRenderObject(RenderObject renderObject) {}
}

/// A render object widget with no children.
abstract class LeafRenderObjectWidget extends RenderObjectWidget {
  LeafRenderObjectWidget({super.key});

  @override
  List<Widget> get children => const [];
}

/// A render object widget with a single child.
abstract class SingleChildRenderObjectWidget extends RenderObjectWidget {
  SingleChildRenderObjectWidget({this.child, super.key});

  final Widget? child;

  @override
  List<Widget> get children => child == null ? const [] : [child!];
}

/// A render object widget with multiple children.
abstract class MultiChildRenderObjectWidget extends RenderObjectWidget {
  MultiChildRenderObjectWidget({required this.children, super.key});

  @override
  final List<Widget> children;
}

/// Ambient background brightness for a render object at layout/paint time.
///
/// Walks the element parent chain (assigned when the render object was
/// created by its element): the nearest [MediaQuery] brightness wins,
/// matching `ThemeScope.of`; otherwise the nearest [ThemeScope] theme's
/// brightness; otherwise `true`. Detached render objects (no element)
/// fall back to `true`.
bool brightnessOf(RenderObject renderObject) {
  final element = renderObject.element;
  return element is Element ? brightnessOfElement(element) : true;
}

/// Ambient background brightness for an element's subtree.
///
/// See [brightnessOf].
bool brightnessOfElement(Element? element) {
  bool? themeDark;
  Element? current = element;
  while (current != null) {
    final widget = current.widget;
    if (widget is MediaQuery) {
      return widget.data.hasDarkBackground;
    }
    themeDark ??= widget is ThemeScope ? widget.theme.hasDarkBackground : null;
    current = current.parent;
  }
  return themeDark ?? true;
}

/// Resolves ambient brightness with an explicit [override] taking
/// precedence over the element chain.
///
/// Widgets that expose an optional `hasDarkBackground` parameter use
/// this so detached rendering (`view()` with no element tree, render
/// objects with no element) can pin brightness explicitly instead of
/// falling back to dark. When [override] is null, the result is the
/// chain lookup of [element] (or [renderObject], when given), which
/// itself falls back to `true` when detached.
bool resolveHasDarkBackground({
  bool? override,
  Element? element,
  RenderObject? renderObject,
}) {
  if (override != null) return override;
  if (renderObject != null) return brightnessOf(renderObject);
  return brightnessOfElement(element);
}

/// Returns the global offset of a [RenderObject].
({double x, double y}) globalOffset(RenderObject renderObject) {
  var x = 0.0;
  var y = 0.0;
  RenderObject? current = renderObject;
  while (current != null) {
    x += current.offset.dx;
    y += current.offset.dy;
    current = current.parent;
  }
  return (x: x, y: y);
}

/// Returns all [RenderObject]s in the subtree of [element].
Iterable<RenderObject> renderObjectsInSubtree(Element element) sync* {
  final ro = element.renderObject;
  if (ro != null) yield ro;
  for (final child in element.children) {
    yield* renderObjectsInSubtree(child);
  }
}

/// Returns the first [RenderOb] in the subtree of [element].
RenderObject? firstRenderObject(Element element) {
  final direct = element.renderObject;
  if (direct != null) return direct;
  for (final child in element.children) {
    final nested = firstRenderObject(child);
    if (nested != null) return nested;
  }
  return null;
}
