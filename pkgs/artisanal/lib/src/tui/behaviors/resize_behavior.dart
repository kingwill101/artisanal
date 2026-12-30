/// Resizable edge/divider behavior built on drag and arrow keys.
///
/// {@category TUI}
library;

import '../frame_layout.dart' show FrameAxis;
import '../key.dart';
import '../msg.dart';
import 'behavior.dart';
import 'drag_behavior.dart';
import 'pointer_capture_behavior.dart';

int _clampSize(int value, int min, int? max) {
  final lower = value < min ? min : value;
  return max == null || lower <= max ? lower : max;
}

/// Resizes an extent from pointer drag on an edge/divider and arrow keys.
///
/// [size] is kept clamped to [min]/[max]. Arrow keys move by [step] along
/// [axis] (`left`/`right` for horizontal, `up`/`down` for vertical) while
/// focused; pointer drag delegates to [DragBehavior] with the raw cell delta
/// along [axis] (drag is continuous, not quantized by [step]). [reverse]
/// flips the sign for top/left edges whose growing direction is negative.
///
/// [onResize] fires when the clamped size actually changes; [onUpdate] fires
/// for every accepted resize input with the clamped result, including steps
/// clamped to the same value. Escape/blur cancels an active drag and restores
/// the size from before the drag, notifying [onResize] if it changed.
///
/// Pointer capture uses [DragBehavior]'s unsupported-host semantics: capture is
/// optional and skipped when [BehaviorContext.capturePointer] throws
/// [UnsupportedError]; drag still works for events delivered while in bounds.
///
/// {@category TUI}
final class ResizeBehavior
    implements KeyHandling, PointerHandling, DisposableBehavior {
  /// Creates a resize behavior starting at [size].
  ResizeBehavior({
    required int size,
    int min = 0,
    int? max,
    int step = 1,
    this.axis = FrameAxis.horizontal,
    this.reverse = false,
    this.enabled = true,
    int dragThreshold = 1,
    bool cancelOnEscape = true,
    this.onResize,
    this.onUpdate,
    this.onCancel,
  }) : assert(min >= 0, 'min must not be negative'),
       assert(max == null || max >= min, 'max must be >= min'),
       assert(step > 0, 'step must be positive'),
       assert(dragThreshold >= 0, 'dragThreshold must not be negative'),
       _min = min,
       _max = max,
       _step = step,
       _size = _clampSize(size, min, max) {
    _drag = DragBehavior(
      threshold: dragThreshold,
      cancelOnEscape: cancelOnEscape,
      onStart: _handleDragStart,
      onMove: _handleDragMove,
      onEnd: _handleDragEnd,
      onCancel: _handleDragCancel,
    );
  }

  final int _min;
  final int? _max;
  final int _step;
  late final DragBehavior _drag;
  int _size;
  int _dragStartSize = 0;
  int _dragDelta = 0;
  bool _disposed = false;

  /// Called when the clamped size changes (drag, arrow keys, or cancel
  /// restore).
  final void Function(int size)? onResize;

  /// Called for every accepted resize input with the clamped size, even when
  /// clamping leaves it unchanged.
  final void Function(int size)? onUpdate;

  /// Called when an active drag is cancelled.
  final PointerCaptureCancelCallback? onCancel;

  /// Current clamped extent.
  int get size => _size;

  /// Lower bound.
  int get min => _min;

  /// Optional upper bound (`null` means unbounded).
  int? get max => _max;

  /// Arrow-key increment.
  int get step => _step;

  /// Axis resized by drag and arrow keys.
  final FrameAxis axis;

  /// Whether positive pointer/arrow movement shrinks the extent.
  final bool reverse;

  /// Whether input is enabled.
  final bool enabled;

  /// Whether a drag is pending or active.
  bool get isActive => _drag.isActive;

  /// Whether the drag threshold has been crossed.
  bool get isDragging => _drag.isDragging;

  /// Whether the host currently holds pointer capture for this resize.
  bool get isCaptured => _drag.isCaptured;

  /// Whether the host supports pointer capture.
  bool get isCaptureSupported => _drag.isCaptureSupported;

  /// Whether this behavior has been disposed.
  bool get isDisposed => _disposed;

  /// Updates [size] programmatically, clamped to bounds, without callbacks.
  ///
  /// If a drag is active the drag baseline shifts by the same amount so
  /// continued motion remains relative to the new host value.
  void setSize(int size) {
    if (_disposed) return;
    final next = _clampSize(size, _min, _max);
    if (next == _size) return;
    final diff = next - _size;
    _size = next;
    if (_drag.isActive) _dragStartSize += diff;
  }

  @override
  DispatchResult onKey(KeyMsg msg, BehaviorContext context) {
    if (_disposed) return const Bubble();
    if (_drag.isActive) return _drag.onKey(msg, context);
    if (!enabled || !context.isFocused || msg.key.isRelease) {
      return const Bubble();
    }
    final delta = _keyDelta(msg.key);
    if (delta == null) return const Bubble();
    _applySize(_size + delta);
    return const Handled();
  }

  @override
  DispatchResult onPointer(MouseMsg msg, BehaviorContext context) {
    if (_disposed || !enabled) return const Bubble();
    return _drag.onPointer(msg, context);
  }

  /// Cancels an active drag, restoring the pre-drag size.
  bool cancel(
    BehaviorContext context, {
    PointerCaptureCancelReason reason = PointerCaptureCancelReason.cancel,
  }) {
    if (_disposed) return false;
    return _drag.cancel(context, reason: reason);
  }

  /// Cancels an active drag on focus loss when enabled.
  bool handleBlur(BehaviorContext context) {
    if (_disposed) return false;
    return _drag.handleBlur(context);
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _drag.dispose();
    _dragStartSize = _size;
    _dragDelta = 0;
  }

  int? _keyDelta(Key key) {
    if (key.ctrl || key.alt || key.meta || key.hyper || key.superKey) {
      return null;
    }
    final int direction;
    if (axis == FrameAxis.horizontal) {
      if (key.type == KeyType.right) {
        direction = 1;
      } else if (key.type == KeyType.left) {
        direction = -1;
      } else {
        return null;
      }
    } else {
      if (key.type == KeyType.down) {
        direction = 1;
      } else if (key.type == KeyType.up) {
        direction = -1;
      } else {
        return null;
      }
    }
    return (reverse ? -direction : direction) * _step;
  }

  void _applySize(int proposed) {
    final next = _clampSize(proposed, _min, _max);
    final changed = next != _size;
    _size = next;
    if (changed) onResize?.call(next);
    onUpdate?.call(next);
  }

  void _handleDragStart(DragSample sample) {
    if (_disposed) return;
    _dragStartSize = _size;
    _dragDelta = 0;
    _applyDragSample(sample);
  }

  void _handleDragMove(DragSample sample) {
    if (_disposed) return;
    _applyDragSample(sample);
  }

  void _handleDragEnd(DragSample sample) {
    if (_disposed) return;
    _applyDragSample(sample);
  }

  void _applyDragSample(DragSample sample) {
    final rawDelta = axis == FrameAxis.horizontal
        ? sample.deltaX
        : sample.deltaY;
    _dragDelta += reverse ? -rawDelta : rawDelta;
    _applySize(_dragStartSize + _dragDelta);
  }

  void _handleDragCancel(PointerCaptureCancelReason reason) {
    final start = _clampSize(_dragStartSize, _min, _max);
    _dragStartSize = _size;
    _dragDelta = 0;
    // Cancel restores the pre-drag extent; dispose leaves the host's current
    // value untouched while still releasing capture.
    if (!_disposed && reason != PointerCaptureCancelReason.dispose) {
      if (start != _size) _applySize(start);
    }
    onCancel?.call(reason);
  }
}
