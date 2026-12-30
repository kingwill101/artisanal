/// Pointer drag mechanics built on pointer capture and frame-relative samples.
///
/// {@category TUI}
library;

import '../msg.dart';
import 'behavior.dart';
import 'pointer_capture_behavior.dart';

/// Callback invoked with an immutable drag sample.
///
/// {@category TUI}
typedef DragSampleCallback = void Function(DragSample sample);

/// Immutable snapshot of one drag step in the coordinate space of the
/// [MouseMsg] delivered to the host.
///
/// [deltaX]/[deltaY] are the per-step deltas since the previous emitted
/// sample (or since the press for the start sample). The reference tui
/// reuses one mutable sample object for allocation-free callbacks; Dart
/// prefers this immutable value type so hosts may retain samples safely in
/// state/lists without defensive copies, at the cost of one tiny allocation
/// per pointer event.
///
/// {@category TUI}
final class DragSample {
  /// Creates a drag sample.
  const DragSample({
    required this.x,
    required this.y,
    required this.deltaX,
    required this.deltaY,
    this.button = MouseButton.left,
  });

  /// Absolute column in the host's coordinate space.
  final int x;

  /// Absolute row in the host's coordinate space.
  final int y;

  /// Horizontal delta since the previous emitted sample.
  final int deltaX;

  /// Vertical delta since the previous emitted sample.
  final int deltaY;

  /// Button that started the drag.
  final MouseButton button;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DragSample &&
          x == other.x &&
          y == other.y &&
          deltaX == other.deltaX &&
          deltaY == other.deltaY &&
          button == other.button;

  @override
  int get hashCode => Object.hash(x, y, deltaX, deltaY, button);

  @override
  String toString() =>
      'DragSample($x,$y d=$deltaX,$deltaY button: ${button.name})';
}

enum _DragPhase { idle, pending, dragging }

/// Recognizes pointer drags and emits immutable [DragSample]s.
///
/// A matching press arms a pending drag and calls
/// [PointerCaptureBehavior.capture] lazily. A move only starts the drag once
/// the Manhattan distance from the press reaches [threshold] (a threshold of
/// zero starts the drag on press). Presses and pointer events while active are
/// [Handled] so they do not leak to controls underneath; events while idle
/// [Bubble].
///
/// The behavior is built on [PointerCaptureBehavior]: when the host supports
/// capture, events outside the owner's bounds keep arriving; when the host
/// throws [UnsupportedError], the capture attempt no-ops and the drag still
/// works from events the host routes normally. Escape/blur cancellation and
/// disposal release capture.
///
/// {@category TUI}
final class DragBehavior
    implements KeyHandling, PointerHandling, DisposableBehavior {
  /// Creates a drag behavior.
  ///
  /// [buttons] filters which press buttons may start a drag (default left).
  /// [threshold] is the minimum Manhattan distance in cells before the drag
  /// starts; `0` starts on press. [cancelOnEscape]/[cancelOnBlur] control
  /// cancellation in [onKey]/[handleBlur].
  DragBehavior({
    Set<MouseButton> buttons = const <MouseButton>{MouseButton.left},
    int threshold = 1,
    this.cancelOnEscape = true,
    this.cancelOnBlur = true,
    this.onStart,
    this.onMove,
    this.onEnd,
    this.onCancel,
  }) : assert(threshold >= 0, 'threshold must not be negative'),
       _buttons = Set<MouseButton>.unmodifiable(buttons),
       _threshold = threshold,
       capture = PointerCaptureBehavior(
         // DragBehavior owns phase and key/blur cancellation because a drag is
         // active even when capture is unsupported (pending/dragging state);
         // the capture object only manages the host capability.
         cancelOnEscape: false,
         cancelOnBlur: false,
       );

  final Set<MouseButton> _buttons;
  final int _threshold;

  /// Whether Escape cancels an active drag.
  final bool cancelOnEscape;

  /// Whether blur cancels an active drag.
  final bool cancelOnBlur;

  /// Capture lifecycle used by this drag.
  final PointerCaptureBehavior capture;

  /// Called when the drag crosses its threshold (or on press when threshold
  /// is zero) with the first sample; its delta is measured from the press.
  final DragSampleCallback? onStart;

  /// Called for each subsequent pointer motion while dragging.
  final DragSampleCallback? onMove;

  /// Called on release after a drag started.
  final DragSampleCallback? onEnd;

  /// Called when a pending or active drag is cancelled.
  final PointerCaptureCancelCallback? onCancel;

  _DragPhase _phase = _DragPhase.idle;
  MouseButton? _button;
  int _pressX = 0;
  int _pressY = 0;
  int _lastX = 0;
  int _lastY = 0;
  DragSample? _lastSample;
  bool _disposed = false;

  /// Allowed press buttons.
  Set<MouseButton> get buttons => _buttons;

  /// Minimum Manhattan distance before the drag starts.
  int get threshold => _threshold;

  /// Whether a press is pending or a drag is underway.
  bool get isActive => _phase != _DragPhase.idle;

  /// Whether the threshold has been crossed and callbacks are firing.
  bool get isDragging => _phase == _DragPhase.dragging;

  /// Whether the host currently holds pointer capture for this drag.
  bool get isCaptured => capture.isCaptured;

  /// Whether the host accepted pointer capture (see [capture]).
  bool get isCaptureSupported => capture.isSupported;

  /// Whether this behavior has been disposed.
  bool get isDisposed => _disposed;

  /// Button that started the current/last drag, or `null`.
  MouseButton? get activeButton => _button;

  /// Most recent emitted sample, or `null` before any drag started.
  DragSample? get lastSample => _lastSample;

  @override
  DispatchResult onPointer(MouseMsg msg, BehaviorContext context) {
    if (_disposed) return const Bubble();
    switch (msg.action) {
      case MouseAction.press:
        if (!_buttons.contains(msg.button)) return const Bubble();
        if (_phase != _DragPhase.idle) {
          cancel(context, reason: PointerCaptureCancelReason.replace);
        }
        _button = msg.button;
        _pressX = msg.x;
        _pressY = msg.y;
        _lastX = msg.x;
        _lastY = msg.y;
        _phase = _DragPhase.pending;
        // Lazy install; unsupported hosts no-op and the drag still tracks
        // events they route to this owner.
        capture.capture(context);
        if (_threshold == 0) {
          _beginDrag(msg, 0, 0);
        }
        return const Handled();
      case MouseAction.motion:
        if (_phase == _DragPhase.idle) return const Bubble();
        if (_phase == _DragPhase.pending) {
          final dx = msg.x - _pressX;
          final dy = msg.y - _pressY;
          if (dx.abs() + dy.abs() < _threshold) return const Handled();
          _beginDrag(msg, msg.x - _lastX, msg.y - _lastY);
          return const Handled();
        }
        final sample = DragSample(
          x: msg.x,
          y: msg.y,
          deltaX: msg.x - _lastX,
          deltaY: msg.y - _lastY,
          button: _button ?? MouseButton.left,
        );
        _lastX = msg.x;
        _lastY = msg.y;
        _lastSample = sample;
        onMove?.call(sample);
        return const Handled();
      case MouseAction.release:
        if (_phase == _DragPhase.idle) return const Bubble();
        if (msg.button != _button && msg.button != MouseButton.none) {
          return const Bubble();
        }
        if (_phase == _DragPhase.pending) {
          // Released before crossing the threshold: a click, not a drag.
          capture.release(context);
          _clearSession();
          return const Handled();
        }
        final sample = DragSample(
          x: msg.x,
          y: msg.y,
          deltaX: msg.x - _lastX,
          deltaY: msg.y - _lastY,
          button: _button ?? MouseButton.left,
        );
        _lastX = msg.x;
        _lastY = msg.y;
        _lastSample = sample;
        capture.release(context);
        _clearSession();
        onEnd?.call(sample);
        return const Handled();
      case MouseAction.wheel:
        return const Bubble();
    }
  }

  @override
  DispatchResult onKey(KeyMsg msg, BehaviorContext context) {
    if (_disposed || _phase == _DragPhase.idle) return const Bubble();
    if (cancelOnBlur && !context.isFocused) {
      cancel(context, reason: PointerCaptureCancelReason.blur);
      return const Bubble();
    }
    if (cancelOnEscape && msg.key.isEscape && !msg.key.isRelease) {
      cancel(context, reason: PointerCaptureCancelReason.escape);
      return const Handled();
    }
    return const Bubble();
  }

  /// Cancels a pending or active drag and releases capture.
  ///
  /// Returns whether anything was cancelled. Calling on an idle/disposed
  /// behavior is a no-op so stale cancellation cannot affect a newer drag.
  bool cancel(
    BehaviorContext context, {
    PointerCaptureCancelReason reason = PointerCaptureCancelReason.cancel,
  }) {
    if (_disposed || _phase == _DragPhase.idle) return false;
    // Capture may not be held when the host does not support it, but phase
    // state still needs clearing; cancel() only releases an active capture.
    capture.cancel(reason, context);
    _clearSession();
    onCancel?.call(reason);
    return true;
  }

  /// Cancels an active drag on focus loss when [cancelOnBlur] is set.
  bool handleBlur(BehaviorContext context) {
    if (_disposed || !cancelOnBlur || _phase == _DragPhase.idle) {
      return false;
    }
    return cancel(context, reason: PointerCaptureCancelReason.blur);
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final wasActive = _phase != _DragPhase.idle;
    _clearSession();
    _lastSample = null;
    capture.dispose();
    if (wasActive) {
      onCancel?.call(PointerCaptureCancelReason.dispose);
    }
  }

  void _beginDrag(MouseMsg msg, int deltaX, int deltaY) {
    _phase = _DragPhase.dragging;
    _lastX = msg.x;
    _lastY = msg.y;
    final sample = DragSample(
      x: msg.x,
      y: msg.y,
      deltaX: deltaX,
      deltaY: deltaY,
      button: _button ?? MouseButton.left,
    );
    _lastSample = sample;
    onStart?.call(sample);
  }

  void _clearSession() {
    _phase = _DragPhase.idle;
    _button = null;
    _pressX = 0;
    _pressY = 0;
    _lastX = 0;
    _lastY = 0;
  }
}
