/// Shared minimal host context for immediate-mode TEA models that embed
/// behaviors.
///
/// This is the public context for hosts that already render after every update
/// and do not own pointer capture, behavior layers, or a focus registry.
/// Hosts that provide those capabilities, or need callbacks or host-specific
/// semantics, keep their own internal contexts.
///
/// {@category TUI}
library;

import '../cmd.dart';
import '../msg.dart';
import 'behavior.dart';
import 'layer_host.dart';

/// Minimal reusable [BehaviorContext] for an immediate-mode TEA model host.
///
/// Use this context when a host dispatches behaviors but does not expose
/// pointer capture, a behavior layer stack, or a focus registry. Hosts that
/// own those services implement [BehaviorContext] themselves instead: the
/// package's `ListModel`, `PopupModel`, and `TextInputModel` contexts stay
/// internal as host implementation details (`PopupModel` delegates to its
/// layer and focus registries; `ListModel` and `TextInputModel` keep private
/// contexts), and `artisanal_widgets` has its own internal
/// `WidgetBehaviorContext` for rebuild/repaint callbacks. This class is the
/// shared public context for the remaining immediate-mode hosts.
///
/// [emit] and [run] append [Emit]/[Run] effects to [effects] for the host to
/// apply after dispatch; [requestRepaint] sets [repaintRequested] and
/// [requestRebuild] is a no-op because TEA models render after every update.
/// Missing capabilities are explicit: [layerHost] is `null`, and pointer
/// capture, layer push/pop, and focus registry methods throw
/// [UnsupportedError].
///
/// Hosts may create a fresh context per dispatch or reuse one when they do not
/// consume accumulated [effects] across dispatches.
///
/// {@category TUI}
final class ModelBehaviorContext implements BehaviorContext {
  /// Creates a context for [ownerId].
  ///
  /// Hosts gate focus themselves before dispatching keys, so [isFocused]
  /// defaults to `true`; this also keeps programmatic move methods working on
  /// blurred models, matching their existing public contracts. [layout] is
  /// optional host viewport metrics for behaviors that read it.
  ModelBehaviorContext({
    required this.ownerId,
    this.layout,
    this.isFocused = true,
  });

  @override
  final String ownerId;

  @override
  final bool isFocused;

  @override
  final BehaviorLayout? layout;

  /// Effects reported through [emit]/[run] during one dispatch.
  final List<BehaviorEffect> effects = <BehaviorEffect>[];

  /// Whether the behavior asked the host to repaint.
  bool repaintRequested = false;

  @override
  void requestRebuild() {
    // TEA models are rendered after every update; no separate signal exists.
  }

  @override
  void requestRepaint() {
    repaintRequested = true;
  }

  @override
  void capturePointer() {
    throw UnsupportedError('$ownerId does not provide pointer capture');
  }

  @override
  void releasePointer() {
    throw UnsupportedError('$ownerId does not provide pointer capture');
  }

  @override
  void pushLayer(Object layer) {
    throw UnsupportedError('$ownerId does not provide behavior layers');
  }

  @override
  void popLayer(Object layer) {
    throw UnsupportedError('$ownerId does not provide behavior layers');
  }

  // Layer/focus capabilities (added with the popup stack): this minimal
  // TEA host has no layer registry or focus registry, so report null /
  // throw explicitly — same contract as pointer capture above and as
  // ListModel's context. PopupModel provides the real LayerHost + focus.
  @override
  LayerHost? get layerHost => null;

  @override
  String? get currentFocus =>
      throw UnsupportedError('$ownerId does not provide a focus registry');

  @override
  bool requestFocus(String focusId) =>
      throw UnsupportedError('$ownerId does not provide a focus registry');

  @override
  bool restoreFocus(String? focusId) =>
      throw UnsupportedError('$ownerId does not provide a focus registry');

  @override
  void emit(Msg message) {
    effects.add(Emit(message));
  }

  @override
  void run(Cmd command) {
    effects.add(Run(command));
  }
}
