/// Typed, headless behavior primitives shared by Bubble Tea models and the
/// widget framework.
///
/// Behaviors are stateful objects with narrow capability interfaces. They own
/// interaction mechanics (cursor, highlight, typeahead, transient state) while
/// their host owns data and committed value/selection. Behaviors never execute
/// commands or start async work: they report proposals as [BehaviorEffect]s in
/// [Handled] and use the per-dispatch [BehaviorContext] for host services.
///
/// Hosts keep behaviors in an explicit, innermost-first list and stop at the
/// first [Handled] result. Order is never inferred from behavior types or
/// registration.
///
/// {@category TUI}
library;

import '../cmd.dart';
import '../msg.dart';
import 'layer_host.dart';

/// Result of offering an event to a behavior.
sealed class DispatchResult {
  const DispatchResult();

  /// Whether the event was handled and dispatch should stop.
  bool get isHandled => this is Handled;
}

/// The behavior handled the event; dispatch stops.
final class Handled extends DispatchResult {
  /// Creates a handled result with optional host-applied [effects].
  const Handled({this.effects = const <BehaviorEffect>[]});

  /// Effects the host should apply after dispatch.
  final List<BehaviorEffect> effects;
}

/// The behavior did not handle the event; dispatch continues outward.
final class Bubble extends DispatchResult {
  /// Creates a bubble result.
  const Bubble();
}

/// A proposal emitted by a behavior for the host to apply.
sealed class BehaviorEffect {
  const BehaviorEffect();
}

/// Ask the host to deliver [message] to its message loop.
final class Emit extends BehaviorEffect {
  /// Creates an emit effect.
  const Emit(this.message);

  /// Message to deliver.
  final Msg message;
}

/// Ask the host to execute [command].
///
/// The behavior does not run it; the host owns execution.
final class Run extends BehaviorEffect {
  /// Creates a run effect.
  const Run(this.command);

  /// Command to execute.
  final Cmd command;
}

/// Viewport metrics a host exposes to a behavior for one dispatch.
///
/// [pageSize] is an optional hint for page-sized navigation (rows or items
/// visible per page). Hosts that do not know it leave it `null` and behaviors
/// fall back to their configured page size.
final class BehaviorLayout {
  /// Creates layout metrics.
  const BehaviorLayout({this.width = 0, this.height = 0, this.pageSize})
    : assert(width >= 0),
      assert(height >= 0),
      assert(pageSize == null || pageSize > 0);

  /// Viewport width in cells.
  final int width;

  /// Viewport height in cells.
  final int height;

  /// Optional number of items visible on one page.
  final int? pageSize;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BehaviorLayout &&
          width == other.width &&
          height == other.height &&
          pageSize == other.pageSize;

  @override
  int get hashCode => Object.hash(width, height, pageSize);

  @override
  String toString() => 'BehaviorLayout($width x $height, pageSize: $pageSize)';
}

/// Per-dispatch capability object supplied by the host.
///
/// A context is created for one dispatch and never stored globally. Hosts
/// implement services they support; services a host lacks may be explicit
/// no-ops or throw [UnsupportedError] rather than falling back to global state.
///
/// [emit] and [run] report effects from hooks that cannot return a
/// [DispatchResult] (for example [FrameAware.onFrame]). Hosts apply context
/// effects together with the effects on a returned [Handled].
abstract interface class BehaviorContext {
  /// Identifier of the owning host element or model.
  String get ownerId;

  /// Whether the owner currently owns focus/input.
  bool get isFocused;

  /// Current layout metrics, when the host has layout information.
  BehaviorLayout? get layout;

  /// Ask the host to rebuild its view after mechanical state changed.
  void requestRebuild();

  /// Ask the host to repaint without necessarily rebuilding.
  void requestRepaint();

  /// Capture pointer events for the owner.
  void capturePointer();

  /// Release pointer capture for the owner.
  void releasePointer();

  /// Host layer registry, or `null` when the host does not support layers.
  ///
  /// Hosts with a registry implement [pushLayer]/[popLayer] by delegating to
  /// [LayerHost.pushLayer]/[LayerHost.popLayer]. Hosts without one return
  /// `null` here and throw [UnsupportedError] from [pushLayer]/[popLayer].
  LayerHost? get layerHost;

  /// Push [layer] (normally a `LayerEntry`) onto the host's layer stack.
  ///
  /// Hosts without layer support throw [UnsupportedError] rather than
  /// silently dropping the layer.
  void pushLayer(Object layer);

  /// Pop [layer] from the host's layer stack.
  ///
  /// Hosts without layer support throw [UnsupportedError].
  void popLayer(Object layer);

  /// ID of the currently focused element, or `null` when nothing is focused.
  ///
  /// Hosts without a focus registry throw [UnsupportedError], matching the
  /// explicit capability behavior of [capturePointer].
  String? get currentFocus;

  /// Asks the host to focus [focusId]; returns whether focus changed.
  ///
  /// Hosts without a focus registry throw [UnsupportedError].
  bool requestFocus(String focusId);

  /// Restores focus to [focusId], or clears focus when `null`; returns
  /// whether focus changed.
  ///
  /// Hosts without a focus registry throw [UnsupportedError].
  bool restoreFocus(String? focusId);

  /// Report an [Emit] effect.
  void emit(Msg message);

  /// Report a [Run] effect.
  void run(Cmd command);
}

/// Handles keyboard events.
abstract interface class KeyHandling {
  /// Handles [msg] with [context].
  DispatchResult onKey(KeyMsg msg, BehaviorContext context);
}

/// Handles pointer events.
abstract interface class PointerHandling {
  /// Handles [msg] with [context].
  DispatchResult onPointer(MouseMsg msg, BehaviorContext context);
}

/// Handles non-pointer general messages.
abstract interface class MessageHandling {
  /// Handles [msg] with [context].
  DispatchResult onMessage(Msg msg, BehaviorContext context);
}

/// Accepts layout metrics from the host.
abstract interface class LayoutAware {
  /// Called when the host's layout changes.
  void onLayout(BehaviorLayout layout, BehaviorContext context);
}

/// Advances time-driven mechanical state from frame deltas.
abstract interface class FrameAware {
  /// Called with the elapsed [delta] since the previous frame.
  void onFrame(Duration delta, BehaviorContext context);
}

/// Releases resources when the host removes the behavior.
abstract interface class DisposableBehavior {
  /// Disposes the behavior. Implementations should be idempotent.
  void dispose();
}
