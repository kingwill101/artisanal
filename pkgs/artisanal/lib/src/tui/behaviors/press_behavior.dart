/// Control activation for Enter/Space keys and left clicks.
///
/// {@category TUI}
library;

import '../msg.dart';
import 'behavior.dart';

/// Activates a control from keyboard or pointer input.
///
/// Enter/Space activate only while the owner is focused ([BehaviorContext]
/// `isFocused`), so background controls do not steal accept keys; a left click
/// activates regardless of focus because the host already resolved the hit
/// target. When the behavior is disabled, unfocused for keys, or not
/// activated, it returns [Bubble] so the event continues to outer behaviors.
///
/// Controls that behave like an option (checkbox/radio/menu item) can set
/// [spaceSelectsOption] so Space routes to [onSelect] instead of [onPress]
/// (falling back to [onPress] when no [onSelect] is supplied); Enter and left
/// clicks still activate through [onPress].
///
/// {@category TUI}
final class PressBehavior
    implements KeyHandling, PointerHandling, DisposableBehavior {
  /// Creates a press behavior.
  PressBehavior({
    this.enabled = true,
    this.spaceSelectsOption = false,
    this.onPress,
    this.onSelect,
  });

  /// Whether activation is allowed. Disabled controls bubble all input.
  bool enabled;

  /// Whether Space selects an option through [onSelect] instead of pressing.
  final bool spaceSelectsOption;

  /// Called on Enter/left click or programmatic [press]; Space too unless
  /// [spaceSelectsOption] routes it elsewhere.
  final void Function()? onPress;

  /// Called on Space when [spaceSelectsOption] is true. Falls back to
  /// [onPress] when `null`.
  final void Function()? onSelect;

  bool _disposed = false;

  /// Whether this behavior has been disposed.
  bool get isDisposed => _disposed;

  /// Activates the control programmatically.
  ///
  /// Respects [enabled] and requires an activation callback; focus is not
  /// required because the host is explicitly invoking it. Returns whether
  /// activation fired.
  bool press() {
    if (_disposed || !enabled) return false;
    final callback = onPress;
    if (callback == null) return false;
    callback();
    return true;
  }

  @override
  DispatchResult onKey(KeyMsg msg, BehaviorContext context) {
    if (_disposed || !enabled || !context.isFocused) return const Bubble();
    final key = msg.key;
    if (key.isRelease) return const Bubble();
    if (key.ctrl || key.alt || key.meta || key.hyper || key.superKey) {
      return const Bubble();
    }
    if (key.isSpaceLike && spaceSelectsOption) {
      final callback = onSelect ?? onPress;
      if (callback == null) return const Bubble();
      callback();
      return const Handled();
    }
    if (!key.isAccept) return const Bubble();
    final callback = onPress;
    if (callback == null) return const Bubble();
    callback();
    return const Handled();
  }

  @override
  DispatchResult onPointer(MouseMsg msg, BehaviorContext context) {
    if (_disposed || !enabled) return const Bubble();
    if (msg.action != MouseAction.press || msg.button != MouseButton.left) {
      return const Bubble();
    }
    final callback = onPress;
    if (callback == null) return const Bubble();
    callback();
    return const Handled();
  }

  @override
  void dispose() {
    _disposed = true;
  }
}
