/// Back-button dispatch machinery for declarative routing.
///
/// Mirrors Flutter's `BackButtonDispatcher` hierarchy: a
/// [RootBackButtonDispatcher] owns a priority stack of
/// [ChildBackButtonDispatcher]s. Invoking the root offers the back
/// action to dispatchers from highest to lowest priority; the first
/// callback returning `true` handles it. `Router` installs one child
/// dispatcher and routes the Escape key through it (when a
/// dispatcher is provided), letting delegates decide what Back means
/// declaratively instead of imperatively popping routes.
library;

import 'dart:async' show FutureOr;

/// A callback offered a back action; returns `true` when it handled
/// the action (so dispatch stops).
typedef BackButtonCallback = FutureOr<bool> Function();

/// A node in the back-button priority stack.
///
/// Concrete dispatchers are [RootBackButtonDispatcher] (the base) and
/// [ChildBackButtonDispatcher] (obtained via `takePriority`).
abstract class BackButtonDispatcher {
  /// This dispatcher's own callbacks, in registration order.
  List<BackButtonCallback> get _ownCallbacks;

  /// This dispatcher's child dispatchers, lowest to highest priority.
  List<ChildBackButtonDispatcher> get _children;

  /// Registers [callback] to be offered back actions.
  void addCallback(BackButtonCallback callback);

  /// Unregisters a previously added [callback].
  void removeCallback(BackButtonCallback callback);

  /// Offers the back action to this dispatcher's children (highest
  /// priority first) and then its own callbacks. Returns `true` when
  /// some callback handled it.
  Future<bool> invokeCallback();

  /// Whether any callback is registered on this dispatcher or, for
  /// containers, on any descendant.
  bool get hasCallbacks;

  /// Claims (or re-claims) the highest priority in this dispatcher's
  /// stack and returns the child dispatcher to register callbacks on.
  ///
  /// On a [RootBackButtonDispatcher] this creates a new child; on a
  /// [ChildBackButtonDispatcher] it moves that child to the top.
  ChildBackButtonDispatcher takePriority();

  /// Continues dispatch from this dispatcher: children from highest
  /// priority down (skipping [skipped], the child that already
  /// declined), then this dispatcher's own callbacks.
  Future<bool> _invokeSkipping(
    BackButtonDispatcher? skipped, {
    Set<BackButtonDispatcher>? visited,
  }) async {
    // Snapshot: callbacks may mutate the stack (takePriority /
    // addCallback) during dispatch. `visited` threads through
    // fallthrough so each dispatcher is offered the action at
    // most once per invocation — without it, a declining child
    // falls through to its parent, which re-offers to siblings
    // that fall through again, ping-ponging forever when a
    // callback claims a fresh priority mid-dispatch.
    final seen = visited ?? <BackButtonDispatcher>{};
    for (final child in _children.toList().reversed) {
      if (identical(child, skipped) || seen.contains(child)) continue;
      seen.add(child);
      if (await child._invokeInSequence(visited: seen)) return true;
    }
    return _invokeOwnCallbacks();
  }

  /// Runs this dispatcher's own callbacks from most recently added to
  /// oldest, stopping at the first that handles the action.
  Future<bool> _invokeOwnCallbacks() async {
    for (final callback in _ownCallbacks.toList().reversed) {
      if (await callback()) return true;
    }
    return false;
  }
}

/// The root of a back-button priority stack.
///
/// Pass one to `Router(backButtonDispatcher:)`; the router takes a
/// child priority from it. Nested routers take priorities from their
/// parent's child dispatcher.
final class RootBackButtonDispatcher extends BackButtonDispatcher {
  /// Creates an empty root dispatcher.
  RootBackButtonDispatcher();

  final List<BackButtonCallback> _callbacks = [];
  final List<ChildBackButtonDispatcher> _childList = [];

  @override
  List<BackButtonCallback> get _ownCallbacks => _callbacks;

  @override
  List<ChildBackButtonDispatcher> get _children => _childList;

  @override
  void addCallback(BackButtonCallback callback) => _callbacks.add(callback);

  @override
  void removeCallback(BackButtonCallback callback) =>
      _callbacks.remove(callback);

  @override
  bool get hasCallbacks =>
      _callbacks.isNotEmpty || _childList.any((child) => child.hasCallbacks);

  @override
  ChildBackButtonDispatcher takePriority() {
    final child = ChildBackButtonDispatcher(this);
    _childList.add(child);
    return child;
  }

  /// Moves [child] to the highest priority.
  void _moveToTop(ChildBackButtonDispatcher child) {
    _childList.remove(child);
    _childList.add(child);
  }

  /// The currently highest-priority child, if any.
  ChildBackButtonDispatcher? get _topChild =>
      _childList.isEmpty ? null : _childList.last;

  @override
  Future<bool> invokeCallback() => _invokeSkipping(null);
}

/// A child priority slot in a [BackButtonDispatcher] stack.
///
/// Created by `takePriority()` on the parent dispatcher (or directly
/// with a parent). Only the highest-priority child (see
/// [hasPriority]) has its callbacks invoked by the parent; others are
/// skipped until they re-claim priority with [takePriority].
final class ChildBackButtonDispatcher extends BackButtonDispatcher {
  /// Creates a child dispatcher under [parent]. Children created this
  /// way join the parent's stack only after [takePriority].
  ChildBackButtonDispatcher(this._parent);

  final BackButtonDispatcher _parent;
  final List<BackButtonCallback> _callbacks = [];
  final List<ChildBackButtonDispatcher> _childList = [];

  @override
  List<BackButtonCallback> get _ownCallbacks => _callbacks;

  @override
  List<ChildBackButtonDispatcher> get _children => _childList;

  /// The parent dispatcher this child competes for priority under.
  BackButtonDispatcher get parent => _parent;

  @override
  void addCallback(BackButtonCallback callback) => _callbacks.add(callback);

  @override
  void removeCallback(BackButtonCallback callback) =>
      _callbacks.remove(callback);

  @override
  bool get hasCallbacks =>
      _callbacks.isNotEmpty || _childList.any((child) => child.hasCallbacks);

  /// Whether this dispatcher currently holds the highest priority in
  /// its parent (recursively: every ancestor must also be topmost).
  bool get hasPriority {
    final parent = _parent;
    if (parent is RootBackButtonDispatcher) {
      return identical(parent._topChild, this);
    }
    if (parent is ChildBackButtonDispatcher) {
      return parent.hasPriority && identical(parent._topChild, this);
    }
    return false;
  }

  @override
  ChildBackButtonDispatcher takePriority() {
    final parent = _parent;
    if (parent is RootBackButtonDispatcher) {
      parent._moveToTop(this);
    } else if (parent is ChildBackButtonDispatcher) {
      parent.takePriority();
      parent._moveToTop(this);
    }
    return this;
  }

  /// Detaches this dispatcher from its parent's priority stack and
  /// clears its callbacks (recursively detaching child dispatchers).
  /// Idempotent: safe to call more than once, and the dispatcher can
  /// rejoin the stack with [takePriority]. Owners (e.g. `Router`)
  /// must call this when dropping a child slot so the parent stack
  /// does not retain a dead dispatcher that still claims priority.
  void removeFromParent() {
    _parent._children.remove(this);
    _callbacks.clear();
    for (final child in _childList.toList()) {
      child.removeFromParent();
    }
    _childList.clear();
  }

  /// Detaches from the parent stack; see [removeFromParent].
  void dispose() => removeFromParent();

  /// Creates and registers a new child dispatcher at the highest
  /// priority under this dispatcher (for nested routers).
  ChildBackButtonDispatcher createChildDispatcher() {
    final child = ChildBackButtonDispatcher(this);
    _childList.add(child);
    return child;
  }

  /// Moves [child] to the highest priority under this dispatcher.
  void _moveToTop(ChildBackButtonDispatcher child) {
    _childList.remove(child);
    _childList.add(child);
  }

  /// The currently highest-priority child of this dispatcher, if any.
  ChildBackButtonDispatcher? get _topChild =>
      _childList.isEmpty ? null : _childList.last;

  @override
  Future<bool> invokeCallback() async {
    if (!hasPriority) return false;
    return _invokeInSequence();
  }

  /// Runs this child's callbacks, then continues dispatch to the
  /// rest of the parent's stack. Used for parent-driven fallthrough,
  /// where priority order (not [hasPriority]) selects the next child.
  Future<bool> _invokeInSequence({Set<BackButtonDispatcher>? visited}) async {
    if (await _invokeOwnCallbacks()) return true;
    return _parent._invokeSkipping(this, visited: visited);
  }
}
