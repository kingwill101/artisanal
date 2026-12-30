/// Host context shared by immediate-mode TEA models that embed behaviors.
///
/// This file is internal to `artisanal`: hosts that already render after every
/// update do not need a rebuild signal, and these models do not expose pointer
/// capture or behavior layers. Keeping the context here avoids duplicating the
/// same [BehaviorContext] boilerplate in every component.
library;

import '../cmd.dart';
import '../msg.dart';
import 'behavior.dart';

/// Minimal [BehaviorContext] for a TEA model host.
final class ModelBehaviorContext implements BehaviorContext {
  /// Creates a context for [ownerId].
  ///
  /// Hosts gate focus themselves before dispatching keys, so [isFocused]
  /// defaults to `true`; this also keeps programmatic move methods working on
  /// blurred models, matching their existing public contracts.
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

  @override
  void emit(Msg message) {
    effects.add(Emit(message));
  }

  @override
  void run(Cmd command) {
    effects.add(Run(command));
  }
}
