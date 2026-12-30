/// Pointer capture lifecycle over [BehaviorContext] capture services.
///
/// The behavior owns only capture state; the host routes pointer events to
/// the owner while [isCaptured] is true (even outside the owner's bounds) and
/// restores hit-testing when capture ends. Capture is installed lazily on the
/// first [capture] call so construction never touches host capabilities.
///
/// Hosts without pointer capture (for example TEA model hosts whose context
/// throws [UnsupportedError] from `capturePointer`) are handled explicitly:
/// capture is an optional enhancement, so [capture] catches [UnsupportedError]
/// and returns `false` instead of crashing host dispatch. Callers that need
/// pointer capture can check [isSupported] / the return value and degrade to
/// hit-tested pointer delivery.
///
/// {@category TUI}
library;

import '../msg.dart';
import 'behavior.dart';

/// Why a pointer capture was cancelled.
///
/// [escape] and [blur] are driven by [PointerCaptureBehavior.onKey] /
/// [PointerCaptureBehavior.handleBlur] (configurable at construction);
/// [replace] is used when a host or dependent behavior replaces the current
/// capture; [cancel] is an explicit programmatic cancellation; [dispose] is
/// recorded when a still-captured behavior is disposed.
///
/// {@category TUI}
enum PointerCaptureCancelReason {
  /// Escape cancelled the capture.
  escape,

  /// The owner lost focus/input.
  blur,

  /// A newer capture replaced this one.
  replace,

  /// Explicit programmatic cancellation.
  cancel,

  /// The behavior was disposed while still capturing.
  dispose,
}

/// Notification invoked when an active pointer capture is cancelled.
///
/// {@category TUI}
typedef PointerCaptureCancelCallback = void Function(
  PointerCaptureCancelReason reason,
);

/// Owns one owner's pointer-capture lifecycle on top of [BehaviorContext].
///
/// Hosts install a capture by calling [capture] on the dispatching context
/// (`capturePointer`) and release it with [release]/[cancel] (`releasePointer`).
/// Capture is exclusive at the host; replacing another owner's capture is a
/// host operation (the host should cancel the previous owner with
/// [PointerCaptureCancelReason.replace] before installing the new one).
/// Calling [capture] while already captured is idempotent. Hosts forward focus
/// loss (for example a `FocusMsg(false)`) to [handleBlur]; key dispatch also
/// detects an unfocused context. Only [UnsupportedError] is swallowed as an
/// optional-capability signal; other host errors propagate.
///
/// {@category TUI}
final class PointerCaptureBehavior implements KeyHandling, DisposableBehavior {
  /// Creates a pointer capture lifecycle.
  PointerCaptureBehavior({
    this.cancelOnEscape = true,
    this.cancelOnBlur = true,
    this.onCancel,
  });

  /// Whether Escape cancels an active capture in [onKey].
  final bool cancelOnEscape;

  /// Whether blur cancels an active capture in [onKey]/[handleBlur].
  final bool cancelOnBlur;

  /// Invoked after an active capture is cancelled.
  final PointerCaptureCancelCallback? onCancel;

  bool _captured = false;
  bool _unsupported = false;
  bool _disposed = false;
  PointerCaptureCancelReason? _lastCancelReason;
  // `dispose()` has no context parameter, so the context that accepted the
  // capture is retained only while capture is active and cleared on
  // release/cancel. This is the narrow exception to per-dispatch contexts:
  // capture outlives one dispatch and must be releasable from dispose().
  BehaviorContext? _captureContext;

  /// Whether this behavior currently holds pointer capture.
  bool get isCaptured => _captured;

  /// Whether the host supports pointer capture.
  ///
  /// Optimistic before the first capture attempt; becomes `false` after the
  /// host rejects capture with [UnsupportedError]. Hosts without capture are
  /// never re-probed, keeping dispatch free of repeated exceptions.
  bool get isSupported => !_unsupported;

  /// Whether this behavior has been disposed.
  bool get isDisposed => _disposed;

  /// Reason of the most recent cancellation, or `null`.
  PointerCaptureCancelReason? get lastCancelReason => _lastCancelReason;

  /// Requests pointer capture from [context].
  ///
  /// Returns whether capture is now held. Lazy: no host capability is touched
  /// until this method is called. Idempotent while already captured. When
  /// [BehaviorContext.capturePointer] throws [UnsupportedError], capture is
  /// recorded as unsupported and `false` is returned; dispatch never throws.
  bool capture(BehaviorContext context) {
    if (_disposed) return false;
    if (_captured) return true;
    if (_unsupported) return false;
    try {
      context.capturePointer();
    } on UnsupportedError {
      // Capture is optional: a host without it keeps delivering hit-tested
      // pointer events. Record the limitation once instead of crashing the
      // behavior dispatch chain.
      _unsupported = true;
      _captured = false;
      _captureContext = null;
      return false;
    }
    _captured = true;
    _captureContext = context;
    return true;
  }

  /// Releases capture previously acquired with [capture].
  ///
  /// Returns whether capture was held. No callbacks fire for a normal release.
  bool release(BehaviorContext context) {
    if (_disposed || !_captured) return false;
    _captured = false;
    _captureContext = null;
    try {
      context.releasePointer();
    } on UnsupportedError {
      // Defensive: keep local state consistent even if a host that accepted
      // capture rejects release.
    }
    return true;
  }

  /// Cancels active capture for [reason] and notifies [onCancel].
  ///
  /// Returns whether capture was held. Calling cancel/release on an inactive
  /// or disposed behavior is a no-op, so stale tokens cannot affect a newer
  /// capture.
  bool cancel(PointerCaptureCancelReason reason, BehaviorContext context) {
    if (_disposed || !_captured) return false;
    _lastCancelReason = reason;
    release(context);
    onCancel?.call(reason);
    return true;
  }

  /// Cancels capture because the owner lost focus, when [cancelOnBlur] is set.
  bool handleBlur(BehaviorContext context) {
    if (_disposed || !_captured || !cancelOnBlur) return false;
    return cancel(PointerCaptureCancelReason.blur, context);
  }

  @override
  DispatchResult onKey(KeyMsg msg, BehaviorContext context) {
    if (_disposed || !_captured) return const Bubble();
    if (cancelOnBlur && !context.isFocused) {
      cancel(PointerCaptureCancelReason.blur, context);
      return const Bubble();
    }
    if (cancelOnEscape && msg.key.isEscape && !msg.key.isRelease) {
      cancel(PointerCaptureCancelReason.escape, context);
      return const Handled();
    }
    return const Bubble();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (!_captured) return;
    final context = _captureContext;
    _captured = false;
    _captureContext = null;
    _lastCancelReason = PointerCaptureCancelReason.dispose;
    if (context != null) {
      try {
        context.releasePointer();
      } on UnsupportedError {
        // Defensive: disposal must remain safe on partial hosts.
      }
    }
    onCancel?.call(PointerCaptureCancelReason.dispose);
  }
}
