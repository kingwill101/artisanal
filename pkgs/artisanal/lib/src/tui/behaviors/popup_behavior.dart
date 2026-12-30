/// Popup composition over position, dismissal, and focus trapping.
///
/// {@category TUI}
library;

import '../msg.dart';
import 'behavior.dart';
import 'dismiss_behavior.dart';
import 'focus_trap_behavior.dart';
import 'layer_host.dart';
import 'position_behavior.dart';

/// Composes [PositionBehavior], [DismissBehavior], and [FocusTrapBehavior]
/// into one popup behavior with open/close/toggle state.
///
/// The host owns the [LayerHost] and per-dispatch [BehaviorContext]; this
/// behavior delegates layer registration, dismissal, and focus services
/// through that context. `open` is transactional: focus is activated before
/// the layer is pushed, and a layer push failure restores focus instead of
/// leaving a half-open popup. `close` restores/directs focus after the layer
/// is popped.
///
/// {@category TUI}
final class PopupBehavior
    implements KeyHandling, PointerHandling, DisposableBehavior {
  /// Creates a popup behavior.
  ///
  /// [placement] options live on [position]; dismissal options forward to
  /// [dismiss]; trap options forward to [focusTrap].
  PopupBehavior({
    required Object id,
    String? scope,
    String? focusOwner,
    PositionBehavior? position,
    List<String> focusOrder = const <String>[],
    String? initialFocus,
    bool restoreFocusOnClose = true,
    String? focusOnClose,
    bool wrapFocus = true,
    bool dismissible = true,
    bool keysFirst = true,
    bool dismissOnEscape = true,
    bool dismissOnOutsidePress = true,
    DismissRefuseCallback? onRefuse,
    DismissCallback? onDismiss,
    this.onOpenChanged,
  }) : position = position ?? const PositionBehavior(),
       focusTrap = FocusTrapBehavior(
         focusOrder: focusOrder,
         initialFocus: initialFocus,
         restoreFocusOnClose: restoreFocusOnClose,
         focusOnClose: focusOnClose,
         wrap: wrapFocus,
       ),
       dismiss = DismissBehavior(
         id: id,
         scope: scope,
         focusOwner: focusOwner,
         dismissible: dismissible,
         keysFirst: keysFirst,
         dismissOnEscape: dismissOnEscape,
         dismissOnOutsidePress: dismissOnOutsidePress,
         onRefuse: onRefuse,
         onDismiss: onDismiss,
       );

  /// Placement policy used by [place].
  final PositionBehavior position;

  /// Focus containment/restore behavior for the open popup.
  final FocusTrapBehavior focusTrap;

  /// Dismissal and layer-registration behavior for the open popup.
  final DismissBehavior dismiss;

  /// Called after an open/close transition with the new open state.
  final void Function(bool open)? onOpenChanged;
  PopupPlacement? _placement;
  bool _disposed = false;

  /// Whether the popup is currently open.
  bool get isOpen => dismiss.isOpen;

  /// Whether the behavior has been disposed.
  bool get isDisposed => _disposed;

  /// Most recent placement computed by [place], if any.
  PopupPlacement? get placement => _placement;

  /// Layer id.
  Object get id => dismiss.id;

  /// Computes and stores a placement, updating dismissal bounds to match.
  PopupPlacement place({
    required PopupRect anchor,
    required int width,
    required int height,
    required PopupRect bounds,
  }) {
    final result = position.place(
      anchor: anchor,
      width: width,
      height: height,
      bounds: bounds,
    );
    _placement = result;
    dismiss.setBounds(result.rect);
    return result;
  }

  /// Opens the popup, registering its layer and applying initial focus.
  ///
  /// Returns whether the popup transitioned from closed to open. Throws
  /// [UnsupportedError] when the host lacks layer or focus services; in that
  /// case no layer or focus state is left behind.
  bool open(BehaviorContext context) {
    if (_disposed || isOpen) return false;
    // Focus first: a host without a focus registry fails before any layer is
    // pushed. A layer push failure rolls focus back.
    focusTrap.activate(context);
    try {
      final opened = dismiss.open(context);
      if (!opened) {
        focusTrap.deactivate(context);
        return false;
      }
    } catch (_) {
      try {
        focusTrap.deactivate(context);
      } catch (_) {
        // Preserve the original layer failure.
      }
      rethrow;
    }
    onOpenChanged?.call(true);
    return true;
  }

  /// Closes the popup programmatically, bypassing [DismissRefuseCallback].
  bool close(
    BehaviorContext context, {
    DismissReason reason = DismissReason.programmatic,
  }) {
    if (_disposed || !isOpen) return false;
    final closed = dismiss.close(context, reason: reason);
    if (!closed) return false;
    _completeClose(context);
    return true;
  }

  /// Requests dismissal honoring the configured [DismissRefuseCallback].
  bool requestDismiss(DismissReason reason, BehaviorContext context) {
    if (_disposed || !isOpen) return false;
    final closed = dismiss.requestDismiss(reason, context);
    if (!closed) return false;
    _completeClose(context);
    return true;
  }

  /// Toggles open state and returns the new open state.
  bool toggle(BehaviorContext context) {
    if (_disposed) return false;
    if (isOpen) {
      close(context);
      return isOpen;
    }
    open(context);
    return isOpen;
  }

  @override
  DispatchResult onKey(KeyMsg msg, BehaviorContext context) {
    if (_disposed || !isOpen) return const Bubble();
    final result = dismiss.onKey(msg, context);
    if (!isOpen) _completeClose(context);
    return result;
  }

  @override
  DispatchResult onPointer(MouseMsg msg, BehaviorContext context) {
    if (_disposed || !isOpen) return const Bubble();
    final result = dismiss.onPointer(msg, context);
    if (!isOpen) _completeClose(context);
    return result;
  }

  @override
  void dispose() {
    if (_disposed) return;
    // Dispose cannot pop because it has no context; hosts clear their layer
    // stack on teardown. Local state becomes inert and idempotent.
    _disposed = true;
    dismiss.dispose();
    focusTrap.dispose();
  }

  void _completeClose(BehaviorContext context) {
    try {
      focusTrap.deactivate(context);
    } finally {
      onOpenChanged?.call(false);
    }
  }
}
