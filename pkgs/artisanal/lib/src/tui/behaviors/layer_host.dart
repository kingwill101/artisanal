/// Host-side layer stack and routing semantics for popups and overlays.
///
/// A [LayerHost] is a plain Dart object owned by a Bubbles model or widget
/// State. Hosts delegate their per-dispatch `BehaviorContext.pushLayer` /
/// `popLayer` to [LayerHost.pushLayer] / [LayerHost.popLayer]. The stack owns
/// metadata only; hosts route events through [routeKey] and
/// [outsidePressTarget] so layer ordering is consistent across hosts.
///
/// {@category TUI}
library;

import '../msg.dart';
import 'behavior.dart';
import 'position_behavior.dart';

/// Why a layer was dismissed.
///
/// {@category TUI}
enum DismissReason {
  /// Escape key pressed while the layer was active.
  escape,

  /// A pointer press landed outside the layer bounds.
  outsidePress,

  /// Programmatic close/open-state change.
  programmatic,
}

/// Notification invoked when a layer is dismissed.
///
/// {@category TUI}
typedef DismissCallback = void Function(DismissReason reason);

/// Predicate consulted before a requested dismissal; return `true` to refuse.
///
/// {@category TUI}
typedef DismissRefuseCallback = bool Function(DismissReason reason);

/// Immutable metadata for one active layer in a [LayerHost].
///
/// [id] identifies the layer for push/pop/dismiss routing. [scope] groups
/// layers by ownership scope (for example an app-level vs pane-level stack),
/// [focusOwner] names the focus scope inside the layer, and [dismissible]
/// controls whether outside-press/Escape dismissal may target it. [keysFirst]
/// controls whether the layer receives keys before the app.
///
/// {@category TUI}
final class LayerEntry {
  /// Creates layer metadata.
  const LayerEntry({
    required this.id,
    this.scope,
    this.focusOwner,
    this.dismissible = true,
    this.keysFirst = true,
    this.onDismiss,
    this.bounds,
  });

  /// Stable layer identity.
  final Object id;

  /// Optional ownership scope ID.
  final String? scope;

  /// Focus scope owner inside this layer, when known.
  final String? focusOwner;

  /// Whether dismissal may target this layer.
  final bool dismissible;

  /// Whether this layer receives keys before the app.
  final bool keysFirst;

  /// Notification invoked when the layer is dismissed.
  final DismissCallback? onDismiss;

  /// Optional hit-test rectangle used for outside-press routing.
  final PopupRect? bounds;

  /// Returns a copy with selected fields replaced.
  LayerEntry copyWith({
    String? scope,
    String? focusOwner,
    bool? dismissible,
    bool? keysFirst,
    DismissCallback? onDismiss,
    PopupRect? bounds,
  }) {
    return LayerEntry(
      id: id,
      scope: scope ?? this.scope,
      focusOwner: focusOwner ?? this.focusOwner,
      dismissible: dismissible ?? this.dismissible,
      keysFirst: keysFirst ?? this.keysFirst,
      onDismiss: onDismiss ?? this.onDismiss,
      bounds: bounds ?? this.bounds,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LayerEntry &&
          id == other.id &&
          scope == other.scope &&
          focusOwner == other.focusOwner &&
          dismissible == other.dismissible &&
          keysFirst == other.keysFirst &&
          onDismiss == other.onDismiss &&
          bounds == other.bounds;

  @override
  int get hashCode => Object.hash(
    id,
    scope,
    focusOwner,
    dismissible,
    keysFirst,
    onDismiss,
    bounds,
  );

  @override
  String toString() =>
      'LayerEntry(id: $id, scope: $scope, focusOwner: $focusOwner, '
      'dismissible: $dismissible, keysFirst: $keysFirst)';
}

/// Host-owned stack of active layers with topmost-first routing.
///
/// Push/pop delegate to this object from the host's per-dispatch
/// `BehaviorContext`; hosts without layer support return `null` from
/// `BehaviorContext.layerHost` and throw [UnsupportedError] from
/// `pushLayer`/`popLayer`. The stack deliberately stays pure Dart: it does
/// not know about models, widgets, focus controllers, or rendering.
///
/// Routing rules:
/// - [routeKey] walks layers topmost-first. Layers with `keysFirst` are
///   offered before the app; if the app bubbles, layers with `keysFirst`
///   false are offered topmost-first. The first [Handled] stops routing.
/// - [outsidePressTarget] considers only the topmost layer. An outside press
///   never falls through from an inner layer to an outer layer in the same
///   dispatch, so nested popups dismiss inner-first.
///
/// {@category TUI}
final class LayerHost {
  final List<LayerEntry> _layers = <LayerEntry>[];

  /// Layers from bottom to top (unmodifiable).
  List<LayerEntry> get layers => List<LayerEntry>.unmodifiable(_layers);

  /// Layers from top to bottom (unmodifiable).
  List<LayerEntry> get topFirst =>
      List<LayerEntry>.unmodifiable(_layers.reversed);

  /// Number of active layers.
  int get length => _layers.length;

  /// Whether there are no active layers.
  bool get isEmpty => _layers.isEmpty;

  /// Whether there is at least one active layer.
  bool get isNotEmpty => _layers.isNotEmpty;

  /// Topmost layer, or `null` when empty.
  LayerEntry? get topLayer => _layers.isEmpty ? null : _layers.last;

  /// Topmost layer matching [scope], or `null`.
  LayerEntry? topLayerForScope(String scope) {
    for (var i = _layers.length - 1; i >= 0; i--) {
      final layer = _layers[i];
      if (layer.scope == scope) return layer;
    }
    return null;
  }

  /// Layers matching [scope], bottom to top.
  Iterable<LayerEntry> layersForScope(String scope) =>
      _layers.where((layer) => layer.scope == scope);

  /// Pushes [layer] on top of the stack.
  ///
  /// Throws [ArgumentError] when another layer with the same id is active;
  /// duplicate live layers are a host ownership bug, not a nested stack.
  void pushLayer(LayerEntry layer) {
    if (_indexOf(_idOf(layer)) >= 0) {
      throw ArgumentError.value(
        layer.id,
        'layer.id',
        'a layer with this id is already active',
      );
    }
    _layers.add(layer);
  }

  /// Removes the layer matching [idOrEntry] wherever it sits and returns it.
  ///
  /// Removal does not invoke `onDismiss`; use [dismissTop] for host-managed
  /// dismissal or let a DismissBehavior close through its context.
  LayerEntry? popLayer(Object idOrEntry) {
    final index = _indexOf(_idOf(idOrEntry));
    if (index < 0) return null;
    return _layers.removeAt(index);
  }

  /// Removes and returns the topmost layer without invoking `onDismiss`.
  LayerEntry? popTop() => _layers.isEmpty ? null : _layers.removeLast();

  /// Whether [idOrEntry] is active on the stack.
  bool contains(Object idOrEntry) => _indexOf(_idOf(idOrEntry)) >= 0;

  /// Finds a layer by [idOrEntry], or `null`.
  LayerEntry? findLayer(Object idOrEntry) {
    final index = _indexOf(_idOf(idOrEntry));
    return index < 0 ? null : _layers[index];
  }

  /// Replaces the active layer with the same id, preserving its stack order.
  bool updateLayer(LayerEntry layer) {
    final index = _indexOf(layer.id);
    if (index < 0) return false;
    _layers[index] = layer;
    return true;
  }

  /// Removes every layer without invoking callbacks.
  void clear() {
    _layers.clear();
  }

  /// Removes the topmost layer when it is dismissible and invokes its
  /// `onDismiss` with [reason]. Returns the removed layer or `null`.
  ///
  /// This is the host-managed escape hatch for layers without a behavior.
  /// DismissBehavior dispatch uses its own refusal/callback path instead.
  LayerEntry? dismissTop(DismissReason reason) {
    final top = topLayer;
    if (top == null || !top.dismissible) return null;
    _layers.removeLast();
    top.onDismiss?.call(reason);
    return top;
  }

  /// Routes a key event through the stack.
  ///
  /// See the class docs for keys-first ordering. [deliver] receives one layer
  /// at a time; [app] receives the event when no keys-first layer handles it.
  DispatchResult routeKey(
    KeyMsg msg, {
    required DispatchResult Function(LayerEntry layer, KeyMsg msg) deliver,
    required DispatchResult Function(KeyMsg msg) app,
  }) {
    for (var i = _layers.length - 1; i >= 0; i--) {
      final layer = _layers[i];
      if (!layer.keysFirst) continue;
      final result = deliver(layer, msg);
      if (result is Handled) return result;
    }
    final appResult = app(msg);
    if (appResult is Handled) return appResult;
    for (var i = _layers.length - 1; i >= 0; i--) {
      final layer = _layers[i];
      if (layer.keysFirst) continue;
      final result = deliver(layer, msg);
      if (result is Handled) return result;
    }
    return const Bubble();
  }

  /// Returns the topmost layer eligible for an outside press at ([x], [y]).
  ///
  /// Only the topmost layer participates. A layer is eligible when it is
  /// dismissible and the press lies outside its bounds (a layer without
  /// bounds has no hit-test area, so every press counts as outside it). The
  /// host maps the returned layer to its behavior and calls dismissal there
  /// so refusal/callbacks still run; lower layers are never returned for the
  /// same press.
  LayerEntry? outsidePressTarget(int x, int y) {
    final top = topLayer;
    if (top == null || !top.dismissible) return null;
    final bounds = top.bounds;
    if (bounds != null && bounds.contains(x, y)) return null;
    return top;
  }

  int _indexOf(Object id) {
    for (var i = _layers.length - 1; i >= 0; i--) {
      if (_layers[i].id == id) return i;
    }
    return -1;
  }

  Object _idOf(Object value) => value is LayerEntry ? value.id : value;
}
