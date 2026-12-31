/// Headless scroll offset, wheel, and stick-to-end mechanics.
///
/// {@category TUI}
library;

import 'dart:math' as math;

/// Mutable scroll mechanics shared by TEA viewports and widget scroll hosts.
///
/// The host owns layout/content extents and calls [updateMetrics] after
/// measuring. This behavior keeps the offset clamped within
/// `[0, maxOffset]`, applies absolute/relative/wheel scroll operations, and
/// can follow content growth when [stickToEnd] is enabled and the view was at
/// the end before the update.
///
/// Wheel policy (fractional accumulation, acceleration, per-surface
/// configuration) remains host-owned: pass the resolved step to [wheelBy] or
/// call [scrollBy] directly. This behavior is distinct from the widget
/// package's wheel-policy `ScrollBehavior`; it owns scroll position mechanics,
/// not input policy.
///
/// {@category TUI}
final class ScrollBehavior {
  /// Creates a scroll behavior with an initial offset and optional metrics.
  ///
  /// The initial offset is clamped below at zero but not against the upper
  /// bound until metrics are supplied through [updateMetrics] or an operation
  /// is applied; hosts may construct with an initial offset before first
  /// layout, matching widget scroll controllers.
  ScrollBehavior({
    int offset = 0,
    int viewportExtent = 0,
    int contentExtent = 0,
    int wheelStep = 3,
    this.stickToEnd = false,
  }) : assert(wheelStep > 0),
       _offset = math.max(0, offset),
       _viewportExtent = math.max(0, viewportExtent),
       _contentExtent = math.max(0, contentExtent),
       _wheelStep = wheelStep;

  int _offset;
  int _viewportExtent;
  int _contentExtent;
  int _wheelStep;

  /// Current scroll offset in rows/columns.
  int get offset => _offset;

  /// Visible viewport extent in rows/columns.
  int get viewportExtent => _viewportExtent;

  /// Total content extent in rows/columns.
  int get contentExtent => _contentExtent;

  /// Maximum scroll offset for the current metrics.
  int get maxOffset => math.max(0, _contentExtent - _viewportExtent);

  /// Scroll position in the range `0` to `1`; `0` when the content fits.
  double get scrollPercent => maxOffset == 0 ? 0 : _offset / maxOffset;

  /// Whether the offset is at the top/start.
  bool get atTop => _offset <= 0;

  /// Whether the offset is at the end/bottom.
  bool get atBottom => _offset >= maxOffset;

  /// Logical rows moved per wheel pulse when no explicit step is supplied.
  int get wheelStep => _wheelStep;

  /// Whether content growth keeps the view pinned to the end while it was at
  /// the end before the update.
  bool stickToEnd;

  set wheelStep(int value) {
    if (value <= 0) {
      throw ArgumentError.value(value, 'wheelStep', 'must be positive');
    }
    _wheelStep = value;
  }

  /// Updates measured extents and clamps the offset.
  ///
  /// When [stickToEnd] is enabled and the view was already at the end before
  /// this update, the offset follows the new end. Returns whether the offset
  /// changed.
  bool updateMetrics({
    required int viewportExtent,
    required int contentExtent,
  }) {
    final previousOffset = _offset;
    final wasAtEnd = _offset >= maxOffset;
    _viewportExtent = math.max(0, viewportExtent);
    _contentExtent = math.max(0, contentExtent);
    if (stickToEnd && wasAtEnd) {
      _offset = maxOffset;
    } else {
      _offset = clampOffset(_offset, maxOffset);
    }
    return _offset != previousOffset;
  }

  /// Clamps the current offset to the current metrics.
  ///
  /// Returns whether the offset changed.
  bool clamp() {
    final next = clampOffset(_offset, maxOffset);
    if (next == _offset) return false;
    _offset = next;
    return true;
  }

  /// Jumps to [offset] (clamped to the current bounds).
  ///
  /// Returns whether the offset changed.
  bool jumpTo(int offset) {
    final next = clampOffset(offset, maxOffset);
    if (next == _offset) return false;
    _offset = next;
    return true;
  }

  /// Scrolls by [delta] (clamped to the current bounds).
  ///
  /// Returns whether the offset changed.
  bool scrollBy(int delta) {
    if (delta == 0) return false;
    return jumpTo(_offset + delta);
  }

  /// Jumps to the start (offset zero). Returns whether the offset changed.
  bool scrollToStart() => jumpTo(0);

  /// Jumps to the end ([maxOffset]). Returns whether the offset changed.
  bool scrollToEnd() => jumpTo(maxOffset);

  /// Signed movement a wheel pulse in [direction] (negative = up/back,
  /// positive = down/forward) would apply at the current bounds.
  int wheelMovement(int direction, {int? step}) {
    if (direction == 0) return 0;
    final magnitude = (step ?? _wheelStep).abs();
    if (magnitude == 0) return 0;
    final signed = direction > 0 ? magnitude : -magnitude;
    final next = clampOffset(_offset + signed, maxOffset);
    return next - _offset;
  }

  /// Applies one bounded wheel pulse in [direction] (negative = up/back,
  /// positive = down/forward). Returns whether the offset changed.
  bool wheelBy(int direction, {int? step}) =>
      scrollBy(wheelMovement(direction, step: step));

  /// Scrolls minimally so the item at [index] is visible in the viewport.
  ///
  /// Item geometry is `[index * itemExtent, (index + 1) * itemExtent)` in the
  /// same units as [offset], [viewportExtent], and [contentExtent]. An item
  /// above the viewport scrolls to its start; an item below scrolls to its end
  /// minus the viewport extent. The result is clamped to `[0, maxOffset]` and
  /// an already fully visible item does not change the offset. Items taller
  /// than the viewport align to their leading edge because they cannot be
  /// fully revealed. A zero-height viewport reveals nothing.
  ///
  /// Returns whether the offset changed. Throws [RangeError] for a negative
  /// [index] and [ArgumentError] for a non-positive [itemExtent].
  bool ensureVisible(int index, {int itemExtent = 1}) {
    if (index < 0) {
      throw RangeError.value(index, 'index', 'must not be negative');
    }
    if (itemExtent <= 0) {
      throw ArgumentError.value(itemExtent, 'itemExtent', 'must be positive');
    }
    if (_viewportExtent <= 0) return false;
    final itemStart = index * itemExtent;
    final itemEnd = itemStart + itemExtent;
    final viewEnd = _offset + _viewportExtent;
    if (itemStart >= _offset && itemEnd <= viewEnd) return false;
    final int target;
    if (itemExtent >= _viewportExtent) {
      target = itemStart;
    } else if (itemStart < _offset) {
      target = itemStart;
    } else {
      target = itemEnd - _viewportExtent;
    }
    return jumpTo(target);
  }

  /// Clamps [offset] into `[0, maxOffset]` without mutating this behavior.
  static int clampOffset(int offset, int maxOffset) {
    final bound = maxOffset < 0 ? 0 : maxOffset;
    if (offset < 0) return 0;
    if (offset > bound) return bound;
    return offset;
  }
}
