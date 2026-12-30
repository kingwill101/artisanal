/// Focus containment and restore for popup layers.
///
/// {@category TUI}
library;

import '../key.dart';
import '../msg.dart';
import 'behavior.dart';

/// Traps Tab/Shift-Tab focus traversal inside a layer and restores focus when
/// the layer closes.
///
/// The behavior uses the host's minimal focus services on [BehaviorContext]
/// (`currentFocus`, `requestFocus`, `restoreFocus`). Hosts without a focus
/// registry throw [UnsupportedError] from those services. Open/close are
/// transactional at the boundary: if a focus service throws during
/// [activate], no trap state is kept; if it throws during [deactivate], the
/// trap remains active rather than half-closed.
///
/// {@category TUI}
final class FocusTrapBehavior implements KeyHandling, DisposableBehavior {
  /// Creates a focus trap over [focusOrder].
  ///
  /// [initialFocus] defaults to the first id in [focusOrder]. When [wrap] is
  /// true Tab cycles past the ends; when false Tab is still consumed at the
  /// edges so focus cannot escape the trap.
  FocusTrapBehavior({
    List<String> focusOrder = const <String>[],
    this.initialFocus,
    this.restoreFocusOnClose = true,
    this.focusOnClose,
    this.wrap = true,
  }) : _focusOrder = List<String>.unmodifiable(focusOrder);

  List<String> _focusOrder;

  /// Focus id requested when the trap activates; defaults to the first id in
  /// [focusOrder].
  final String? initialFocus;

  /// Whether [deactivate] restores the focus captured on [activate].
  final bool restoreFocusOnClose;

  /// Direct focus target on close, overriding [restoreFocusOnClose].
  final String? focusOnClose;

  /// Whether Tab cycles past the ends of [focusOrder].
  final bool wrap;

  bool _active = false;
  bool _disposed = false;
  String? _previousFocus;

  /// Whether the trap is active.
  bool get isActive => _active;

  /// Whether the behavior has been disposed.
  bool get isDisposed => _disposed;

  /// Current ordered focus ids inside the trap.
  List<String> get focusOrder => _focusOrder;

  /// Focus id captured before activation, when active.
  String? get previousFocus => _previousFocus;

  /// Replaces the focus order without disturbing active state.
  void updateFocusOrder(List<String> order) {
    if (_disposed) return;
    _focusOrder = List<String>.unmodifiable(order);
  }

  /// Activates the trap and focuses [initialFocus] (or the first focus id).
  ///
  /// Returns whether the trap became active. Throws [UnsupportedError] when
  /// the host has no focus registry; in that case no trap state remains.
  bool activate(BehaviorContext context) {
    if (_disposed || _active) return false;
    final previous = context.currentFocus;
    final target =
        initialFocus ?? (_focusOrder.isEmpty ? null : _focusOrder.first);
    if (target != null) {
      try {
        context.requestFocus(target);
      } catch (_) {
        // Roll back any partial focus move before propagating the host error;
        // activation stays all-or-nothing.
        try {
          context.restoreFocus(previous);
        } catch (_) {
          // Preserve the original focus failure.
        }
        rethrow;
      }
    }
    _previousFocus = previous;
    _active = true;
    return true;
  }

  /// Deactivates the trap and restores or directs focus.
  ///
  /// Returns whether the trap was active. Throws [UnsupportedError] when the
  /// host has no focus registry; in that case the trap remains active.
  bool deactivate(BehaviorContext context) {
    if (_disposed || !_active) return false;
    if (focusOnClose != null) {
      context.requestFocus(focusOnClose!);
    } else if (restoreFocusOnClose) {
      context.restoreFocus(_previousFocus);
    }
    _active = false;
    _previousFocus = null;
    return true;
  }

  @override
  DispatchResult onKey(KeyMsg msg, BehaviorContext context) {
    if (_disposed || !_active) return const Bubble();
    final key = msg.key;
    if (key.type != KeyType.tab) return const Bubble();
    if (key.ctrl || key.alt || key.meta || key.hyper || key.superKey) {
      return const Bubble();
    }
    final backwards = key.shift;
    if (_focusOrder.isEmpty) return const Handled();
    final current = context.currentFocus;
    final currentIndex = current == null ? -1 : _focusOrder.indexOf(current);
    final int nextIndex;
    if (currentIndex < 0) {
      nextIndex = backwards ? _focusOrder.length - 1 : 0;
    } else if (backwards) {
      if (currentIndex == 0) {
        if (!wrap) return const Handled();
        nextIndex = _focusOrder.length - 1;
      } else {
        nextIndex = currentIndex - 1;
      }
    } else {
      if (currentIndex == _focusOrder.length - 1) {
        if (!wrap) return const Handled();
        nextIndex = 0;
      } else {
        nextIndex = currentIndex + 1;
      }
    }
    context.requestFocus(_focusOrder[nextIndex]);
    return const Handled();
  }

  @override
  void dispose() {
    if (_disposed) return;
    // No context is available here, so the host owns any pending focus
    // restore; disposal only clears local trap state.
    _disposed = true;
    _active = false;
    _previousFocus = null;
  }
}
