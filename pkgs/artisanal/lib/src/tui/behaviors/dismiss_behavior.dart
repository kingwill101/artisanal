/// Escape and outside-press dismissal with explicit layer registration.
///
/// {@category TUI}
library;

import '../key.dart';
import '../msg.dart';
import 'behavior.dart';
import 'layer_host.dart';
import 'position_behavior.dart';

/// Dismisses an open layer on Escape or an outside pointer press.
///
/// The behavior owns open state and registers exactly one [LayerEntry] with
/// the host while open (via [BehaviorContext.pushLayer]); it pops that layer
/// when closed. Hosts route keys/pointers through their [LayerHost] so
/// topmost-first ordering and [keysFirst] are applied consistently. Hosts
/// without a layer stack throw [UnsupportedError] from `pushLayer`/`popLayer`
/// (or return `null` from `context.layerHost`).
///
/// [onRefuse] may veto a user-requested dismissal (Escape or outside press)
/// by returning `true`; [onDismiss] runs after the layer closes with the
/// reason. Programmatic [close] bypasses refusal.
///
/// {@category TUI}
final class DismissBehavior
    implements KeyHandling, PointerHandling, DisposableBehavior {
  /// Creates a dismiss behavior for a layer identified by [id].
  DismissBehavior({
    required this.id,
    this.scope,
    this.focusOwner,
    PopupRect? bounds,
    this.dismissible = true,
    this.keysFirst = true,
    this.dismissOnEscape = true,
    this.dismissOnOutsidePress = true,
    this.onRefuse,
    this.onDismiss,
  }) : // The public option stays `bounds` while the backing field is private
       // so setBounds can keep the active layer metadata in sync.
       // ignore: prefer_initializing_formals
       _bounds = bounds;

  /// Stable layer identity registered while open.
  final Object id;

  /// Optional ownership scope ID for the layer entry.
  final String? scope;

  /// Focus owner metadata for the layer entry.
  final String? focusOwner;

  /// Whether the layer may be dismissed by user input.
  final bool dismissible;

  /// Whether the layer receives keys before the app in host routing.
  final bool keysFirst;

  /// Whether Escape requests dismissal.
  final bool dismissOnEscape;

  /// Whether an outside pointer press requests dismissal.
  final bool dismissOnOutsidePress;

  /// Veto predicate for user-requested dismissal; `true` refuses the close.
  final DismissRefuseCallback? onRefuse;

  /// Runs after the layer closes, with the close reason.
  final DismissCallback? onDismiss;

  PopupRect? _bounds;
  bool _open = false;
  bool _disposed = false;
  bool _closing = false;
  LayerEntry? _pushedLayer;
  DismissReason? _lastDismissReason;

  /// Hit-test bounds used to classify outside presses.
  PopupRect? get bounds => _bounds;

  /// Whether the layer is currently registered/open.
  bool get isOpen => _open;

  /// Whether the behavior has been disposed.
  bool get isDisposed => _disposed;

  /// Layer entry registered with the host while open, or `null`.
  LayerEntry? get activeLayer => _pushedLayer;

  /// Reason of the most recent close, or `null`.
  DismissReason? get lastDismissReason => _lastDismissReason;

  /// Fresh layer metadata snapshot reflecting current bounds/options.
  ///
  /// The `onDismiss` callback handles hosts that dismiss the layer directly
  /// through `LayerHost.dismissTop`; normal behavior dispatch closes through
  /// [requestDismiss]/[close] instead.
  LayerEntry get layer => LayerEntry(
    id: id,
    scope: scope,
    focusOwner: focusOwner,
    dismissible: dismissible,
    keysFirst: keysFirst,
    bounds: _bounds,
    onDismiss: _handleHostDismiss,
  );

  /// Updates outside-press bounds.
  ///
  /// When open, callers should also update the host's layer metadata (for
  /// example via `LayerHost.updateLayer`) if the host routes outside presses
  /// from the stack rather than through this behavior.
  void setBounds(PopupRect? bounds) {
    if (_disposed) return;
    _bounds = bounds;
    if (_open) _pushedLayer = layer;
  }

  /// Registers the layer on the host. Throws [UnsupportedError] when the host
  /// has no layer stack; no open state is kept on failure.
  bool open(BehaviorContext context) {
    if (_disposed || _open) return false;
    if (context.layerHost == null) {
      throw UnsupportedError('Host does not provide a layer stack');
    }
    final entry = layer;
    context.pushLayer(entry);
    _pushedLayer = entry;
    _open = true;
    return true;
  }

  /// Requests dismissal for [reason], consulting [onRefuse].
  ///
  /// Returns whether the layer closed. [Handled] key/pointer dispatch should
  /// still consume the input when this returns `false`; the refusal means the
  /// layer stays open, not that the input leaks to the app.
  bool requestDismiss(DismissReason reason, BehaviorContext context) {
    if (_disposed || !_open) return false;
    if (onRefuse?.call(reason) ?? false) return false;
    return _close(context, reason);
  }

  /// Programmatically closes the layer without consulting [onRefuse].
  bool close(
    BehaviorContext context, {
    DismissReason reason = DismissReason.programmatic,
  }) {
    if (_disposed || !_open) return false;
    return _close(context, reason);
  }

  @override
  DispatchResult onKey(KeyMsg msg, BehaviorContext context) {
    if (_disposed || !_open) return const Bubble();
    if (dismissOnEscape && msg.key.type == KeyType.escape) {
      requestDismiss(DismissReason.escape, context);
      return const Handled();
    }
    return const Bubble();
  }

  @override
  DispatchResult onPointer(MouseMsg msg, BehaviorContext context) {
    if (_disposed || !_open || !dismissOnOutsidePress) return const Bubble();
    if (msg.action != MouseAction.press) return const Bubble();
    final rect = _bounds;
    // Without geometry an outside press cannot be classified; leave routing
    // to the host instead of treating every press as outside.
    if (rect == null) return const Bubble();
    if (rect.contains(msg.x, msg.y)) return const Bubble();
    requestDismiss(DismissReason.outsidePress, context);
    return const Handled();
  }

  @override
  void dispose() {
    if (_disposed) return;
    // Dispose has no context, so the host owns the layer stack teardown;
    // local open state is cleared to make later operations inert.
    _disposed = true;
    _open = false;
    _pushedLayer = null;
    _closing = false;
  }

  bool _close(BehaviorContext context, DismissReason reason) {
    if (_closing) return false;
    _closing = true;
    try {
      final entry = _pushedLayer;
      if (entry != null) context.popLayer(entry);
      _open = false;
      _pushedLayer = null;
      _lastDismissReason = reason;
      onDismiss?.call(reason);
      return true;
    } finally {
      _closing = false;
    }
  }

  void _handleHostDismiss(DismissReason reason) {
    if (_disposed || !_open || _closing) return;
    _open = false;
    _pushedLayer = null;
    _lastDismissReason = reason;
    onDismiss?.call(reason);
  }
}
