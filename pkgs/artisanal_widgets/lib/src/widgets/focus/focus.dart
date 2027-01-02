library;

import 'package:artisanal/runtime.dart' show Cmd, Msg, KeyMsg, TuiTrace;
import 'package:artisanal/terminal.dart' show KeyType;

import '../core/element.dart' show Element, StatefulElement;
import '../core/framework.dart'
    show BuildContext, InheritedWidget, State, StatefulWidget;

import 'package:artisanal_widgets/src/widgets/layout/_layout_core.dart'
    show GestureDetector;
import 'package:artisanal_widgets/src/widgets/core/widget.dart';
import 'package:listen/listen.dart' show VoidCallback;

export 'package:listen/listen.dart' show VoidCallback;

typedef FocusListener = void Function();
typedef FocusKeyCallback = Cmd? Function(KeyMsg msg);
typedef FocusChangedCallback = void Function(bool focused);

/// Controls which focusable widget is currently focused.
class FocusController {
  /// Controllers currently holding focus, across all trees in this
  /// isolate. Tab recovery consults it so an idle controller that
  /// dispatch visits before a focused sibling subtree cannot steal
  /// Tab from the focused control, which consumes Tab when
  /// dispatch reaches it.
  static int _controllersWithFocus = 0;

  String? _focusedIdValue;

  String? get _focusedId => _focusedIdValue;

  set _focusedId(String? value) {
    if (_focusedIdValue == null && value != null) {
      _controllersWithFocus++;
    } else if (_focusedIdValue != null && value == null) {
      _controllersWithFocus--;
    }
    _focusedIdValue = value;
  }

  final Set<FocusListener> _listeners = <FocusListener>{};
  final Map<String, String?> _parents = {};
  final List<String> _focusableIds = [];
  String? _trapId;

  /// Nested focus traps (outer → inner). [trapId] is the last entry.
  final List<String> _trapStack = <String>[];

  /// Focus captured when each trap was pushed, parallel to [_trapStack].
  ///
  /// Restoring per frame keeps nested traps (for example stacked dialogs)
  /// in LIFO order: closing an inner modal returns focus to the control that
  /// was focused before it opened, not to the outermost pre-trap focus.
  final List<String?> _trapSavedFocus = <String?>[];

  /// The currently focused ID, if any.
  String? get focusedId => _focusedId;

  /// The ID of the current focus trap, if any.
  String? get trapId => _trapId;

  /// Returns true when any widget is focused.
  bool get hasFocus => _focusedId != null;

  /// Returns true when [id] matches the current focus.
  ///
  /// When [searchPath] is true, returns true if [id] is an ancestor of the
  /// currently focused widget.
  bool isFocused(String id, {bool searchPath = false}) {
    if (_focusedId == id) return true;
    if (searchPath && _focusedId != null) {
      var current = _focusedId;
      while (current != null) {
        if (current == id) return true;
        current = _parents[current];
      }
    }
    return false;
  }

  /// Returns true if [id] is [ancestorId] or one of its descendants.
  bool isDescendant(String id, String ancestorId) {
    var current = id as String?;
    while (current != null) {
      if (current == ancestorId) return true;
      current = _parents[current];
    }
    return false;
  }

  /// Registers a parent-child relationship for focus IDs to support bubbling.
  ///
  /// If [focusable] is true, the ID is added to the navigation order.
  void register(String id, {String? parentId, bool focusable = true}) {
    if (id == parentId) return; // Prevent cycles
    if (TuiTrace.enabled) {
      TuiTrace.log(
        'focus.register id=$id parentId=$parentId focusable=$focusable ids=$_focusableIds',
      );
    }
    _parents[id] = parentId;
    if (focusable) {
      if (!_focusableIds.contains(id)) {
        _focusableIds.add(id);
      }
    } else {
      // Keep the ancestry entry (descendants still resolve through this
      // node for trap checks) but leave navigation membership.
      _focusableIds.remove(id);
    }
  }

  /// Unregisters a focus ID.
  void unregister(String id) {
    if (TuiTrace.enabled) {
      TuiTrace.log(
        'focus.unregister id=$id wasFocused=${_focusedId == id} trapId=$_trapId savedFocus=$_trapSavedFocus',
      );
    }
    _parents.remove(id);
    _focusableIds.remove(id);
    // Clean children that referenced this ID as their parent — they are
    // orphaned now and leaving them causes stale ancestry chains that
    // break isDescendant() checks.
    _parents.removeWhere((_, parentId) => parentId == id);
    if (_focusedId == id) {
      _focusedId = null;
      _notify();
    }
    if (_trapId == id) {
      _trapId = null;
    }
    for (var i = 0; i < _trapSavedFocus.length; i++) {
      if (_trapSavedFocus[i] == id) {
        _trapSavedFocus[i] = null;
      }
    }
  }

  /// Sets or clears the focus trap.
  ///
  /// Traps nest: push with a non-null [id], pop with `null`. Only the
  /// innermost trap is active. When a trap is pushed, focus that sits
  /// outside it is cleared so dialog/palette fields with autofocus can
  /// claim the caret. Each trap frame saves the focus that was active when
  /// it was pushed, and popping restores that focus when it is still
  /// registered and inside the remaining trap. Nested dialogs therefore
  /// restore focus in order as they close.
  void setTrap(String? id) {
    if (TuiTrace.enabled) {
      TuiTrace.log(
        'focus.setTrap id=$id prev=$_trapId stack=$_trapStack '
        'focusedId=$_focusedId savedFocus=$_trapSavedFocus',
      );
    }

    if (id != null) {
      // Re-pushing the same id is a no-op (rebuild of trapped scope).
      if (_trapStack.isEmpty || _trapStack.last != id) {
        _trapStack.add(id);
        _trapSavedFocus.add(_focusedId);
        if (TuiTrace.enabled) {
          TuiTrace.log('focus.setTrap saved=$_focusedId');
        }
      }
      _trapId = id;
      if (_focusedId != null && !isDescendant(_focusedId!, id)) {
        if (TuiTrace.enabled) {
          TuiTrace.log(
            'focus.setTrap cleared-outside focusedId=$_focusedId trapId=$id',
          );
        }
        _focusedId = null;
        _notify();
      }
      return;
    }

    // Pop innermost trap.
    if (_trapStack.isEmpty) {
      _trapId = null;
      return;
    }
    _trapStack.removeLast();
    final restore = _trapSavedFocus.isEmpty
        ? null
        : _trapSavedFocus.removeLast();
    if (_trapStack.isNotEmpty) {
      _trapId = _trapStack.last;
      if (TuiTrace.enabled) {
        TuiTrace.log('focus.setTrap pop → trapId=$_trapId restore=$restore');
      }
      if (restore != null &&
          _focusableIds.contains(restore) &&
          isDescendant(restore, _trapId!)) {
        _focusedId = restore;
        if (TuiTrace.enabled) {
          TuiTrace.log('focus.setTrap inner restored focusedId=$_focusedId');
        }
      } else if (_focusedId != null && !isDescendant(_focusedId!, _trapId!)) {
        _focusedId = null;
      }
      _notify();
      return;
    }

    // Outermost trap cleared — restore pre-trap focus when possible.
    _trapId = null;
    if (TuiTrace.enabled) {
      TuiTrace.log(
        'focus.setTrap clearing restore=$restore ids=$_focusableIds '
        'focusedId=$_focusedId',
      );
    }
    if (restore != null && _focusableIds.contains(restore)) {
      _focusedId = restore;
      if (TuiTrace.enabled) {
        TuiTrace.log('focus.setTrap restored focusedId=$_focusedId');
      }
      _notify();
      return;
    }
    _focusedId = null;
    if (TuiTrace.enabled) {
      TuiTrace.log('focus.setTrap stale-restore, cleared focusedId');
    }
    _notify();
  }

  /// Moves focus to the next focusable widget.
  ///
  /// If a trap is active, only navigates within the trapped subtree.
  void next() {
    final candidates = _getVisibleCandidates();
    if (candidates.isEmpty) return;

    final index = _focusedId == null ? -1 : candidates.indexOf(_focusedId!);
    final nextIndex = (index + 1) % candidates.length;
    requestFocus(candidates[nextIndex]);
  }

  /// Resumes keyboard traversal after focus was cleared (e.g. the
  /// focused node was disabled and later re-enabled): moves focus to
  /// the first visible candidate (last for [backwards]) only when
  /// nothing currently holds focus. Returns true when the key was
  /// consumed. Scope/input dispatch boundaries call this *after*
  /// focused controls have had their chance to decline the key, so an
  /// idle scope never steals Tab from a focused control elsewhere.
  bool recoverTabTraversal({required bool backwards}) {
    if (_focusedId != null) return false;
    // Focus held elsewhere wins: the focused control consumes Tab
    // when dispatch reaches it, so recovery here would steal the
    // key and strand traversal inside this idle controller.
    if (_controllersWithFocus > 0) return false;
    if (_getVisibleCandidates().isEmpty) return false;
    if (backwards) {
      previous();
    } else {
      next();
    }
    return true;
  }

  /// Moves focus to the previous focusable widget.
  ///
  /// If a trap is active, only navigates within the trapped subtree.
  void previous() {
    final candidates = _getVisibleCandidates();
    if (candidates.isEmpty) return;

    final index = _focusedId == null ? 0 : candidates.indexOf(_focusedId!);
    final prevIndex = (index - 1 + candidates.length) % candidates.length;
    requestFocus(candidates[prevIndex]);
  }

  List<String> _getVisibleCandidates() {
    if (_trapId == null) return _focusableIds;
    return _focusableIds.where((id) => isDescendant(id, _trapId!)).toList();
  }

  /// Requests focus for [id]. Returns true when focus changed.
  bool requestFocus(String id) {
    if (TuiTrace.enabled) {
      TuiTrace.log(
        'focus.requestFocus id=$id current=$_focusedId trapId=$_trapId',
      );
    }
    if (_focusedId == id) return false;

    // Check trap
    if (_trapId != null && !isDescendant(id, _trapId!)) {
      if (TuiTrace.enabled) {
        TuiTrace.log(
          'focus.requestFocus DENIED id=$id trapId=$_trapId parents=$_parents',
        );
      }
      return false;
    }

    _focusedId = id;
    if (TuiTrace.enabled) {
      TuiTrace.log('focus.requestFocus OK focusedId=$_focusedId');
    }
    _notify();
    return true;
  }

  /// Clears focus. Returns true when focus changed.
  bool clearFocus() {
    if (_focusedId == null) return false;
    _focusedId = null;
    _notify();
    return true;
  }

  /// Adds a listener that fires when focus changes.
  void addListener(FocusListener listener) {
    _listeners.add(listener);
  }

  /// Removes a previously added listener.
  void removeListener(FocusListener listener) {
    _listeners.remove(listener);
  }

  void _notify() {
    for (final listener in List<FocusListener>.from(_listeners)) {
      listener();
    }
  }
}

/// Whether [controller]'s current focus lies within [element]'s subtree
/// (including [element] itself when it is a [Focusable]).
///
/// Scroll views use this to consume keyboard scrolling only when focus
/// is inside them; unfocused scroll views still scroll but let the key
/// bubble to ancestors (e.g. dashboard selection movement on arrows).
bool hasFocusWithin(Element element, FocusController? controller) {
  final focusedId = controller?.focusedId;
  if (focusedId == null) return false;
  bool visit(Element current) {
    if (current is StatefulElement &&
        current.state is _FocusableState &&
        (current.state as _FocusableState)._focusId == focusedId) {
      return true;
    }
    for (final child in current.children) {
      if (visit(child)) return true;
    }
    return false;
  }

  return visit(element);
}

/// Provides a [FocusController] to descendants.
class FocusScope extends StatefulWidget {
  FocusScope({
    required this.child,
    this.controller,
    this.isTrapped = false,
    super.key,
  });

  /// The subtree that can access the scope controller.
  final Widget child;

  /// Optional controller for this scope.
  final FocusController? controller;

  /// Whether this scope traps focus within its subtree.
  ///
  /// When true, focus cannot move to widgets outside this scope.
  final bool isTrapped;

  /// Returns the nearest [FocusController] from the widget tree.
  static FocusController? of(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_FocusScopeProvider>()
        ?.controller;
  }

  /// Returns the nearest ancestor scope's focus ID.
  ///
  /// This is used by widgets like [TextField] that need to register
  /// in the focus tree for trap ancestry checks but live outside
  /// `focus.dart` and cannot access private state types.
  static String? nearestScopeId(BuildContext context) {
    final state = context.findAncestorStateOfType<_FocusScopeState>();
    return state?._focusId;
  }

  @override
  State createState() => _FocusScopeState();
}

class _FocusScopeState extends State<FocusScope> {
  FocusController? _controller;
  FocusController? _localController;
  String? _parentId;
  late final String _fallbackFocusId = widget.id;

  String get _focusId => _fallbackFocusId;

  @override
  void initState() {
    super.initState();
    _resolveController();
  }

  @override
  Cmd? didUpdateWidget(covariant FocusScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.isTrapped != widget.isTrapped) {
      _resolveController();
    }
    return null;
  }

  void _resolveController() {
    _controller?.removeListener(_handleControllerChange);
    final fromScope = FocusScope.of(context);
    if (TuiTrace.enabled) {
      TuiTrace.log(
        'focus.scope.resolve id=$_focusId fromScope=${fromScope != null} isTrapped=${widget.isTrapped}',
      );
    }
    _controller =
        widget.controller ??
        fromScope ??
        (_localController ??= FocusController());
    _controller?.addListener(_handleControllerChange);

    // Register scope in focus tree
    final parentFocusable = context.findAncestorStateOfType<_FocusableState>();
    final parentScope = context.findAncestorStateOfType<_FocusScopeState>();
    _parentId = parentFocusable?._focusId ?? parentScope?._focusId;
    if (TuiTrace.enabled) {
      TuiTrace.log('focus.scope.resolve parentId=$_parentId');
    }

    if (_parentId != null) {
      _controller?.register(_focusId, parentId: _parentId, focusable: false);
    }

    if (widget.isTrapped) {
      _controller?.setTrap(_focusId);
    } else if (_controller?.trapId == _focusId) {
      _controller?.setTrap(null);
    }
  }

  void _handleControllerChange() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void dispose() {
    if (TuiTrace.enabled) {
      TuiTrace.log(
        'focus.scope.dispose id=$_focusId isTrapped=${widget.isTrapped} trapId=${_controller?.trapId}',
      );
    }
    _controller?.removeListener(_handleControllerChange);
    if (widget.isTrapped && _controller?.trapId != null) {
      _controller?.setTrap(null);
    }
    _controller?.unregister(_focusId);
    super.dispose();
  }

  @override
  Cmd? handleUpdate(Msg msg) {
    // Post-order within this scope: focused controls that wanted the
    // key already consumed it. Only when this scope has no focus at
    // all (e.g. the focused node was disabled, clearing focus) does
    // Tab resume traversal here.
    if (msg is KeyMsg && msg.key.type == KeyType.tab) {
      final controller = _controller;
      if (controller != null &&
          controller.recoverTabTraversal(backwards: msg.key.shift)) {
        return Cmd.none();
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return _FocusScopeProvider(
      key: widget.key,
      controller: _controller!,
      child: widget.child,
    );
  }
}

class _FocusScopeProvider extends InheritedWidget {
  _FocusScopeProvider({
    required this.controller,
    required super.child,
    super.key,
  });

  final FocusController controller;

  @override
  bool updateShouldNotify(covariant _FocusScopeProvider oldWidget) {
    return controller != oldWidget.controller ||
        controller.focusedId != oldWidget.controller.focusedId;
  }
}

/// A widget that responds to keyboard input when focused.
class Focusable extends StatefulWidget {
  Focusable({
    required this.child,
    this.controller,
    this.focusId,
    this.autofocus = false,
    this.onKey,
    this.onFocusChange,
    this.onFocus,
    this.onBlur,
    this.enabled = true,
    super.key,
  });

  /// The widget subtree to render.
  final Widget child;

  /// Optional controller to manage focus across widgets.
  final FocusController? controller;

  /// Optional identifier used by the controller.
  final String? focusId;

  /// Whether to request focus on first build.
  final bool autofocus;

  /// Called when a key message is received while focused.
  final FocusKeyCallback? onKey;

  /// Called when focus changes for this widget.
  final FocusChangedCallback? onFocusChange;

  /// Called when this widget gains focus.
  final VoidCallback? onFocus;

  /// Called when this widget loses focus.
  final VoidCallback? onBlur;

  /// Whether focus and key handling are enabled.
  final bool enabled;

  @override
  State createState() => _FocusableState();
}

class _FocusableState extends State<Focusable> {
  FocusController? _controller;
  FocusController? _localController;
  bool _focused = false;
  bool _autofocusSent = false;
  String? _parentId;
  late final String _fallbackFocusId = widget.id;

  String get _focusId => widget.focusId ?? _fallbackFocusId;

  @override
  void initState() {
    super.initState();
    _resolveController();
  }

  @override
  Cmd? didUpdateWidget(covariant Focusable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _resolveController();
    }
    if (oldWidget.focusId != widget.focusId) {
      final oldFocusId = oldWidget.focusId ?? _fallbackFocusId;
      if (oldFocusId != _focusId) {
        _controller?.unregister(oldFocusId);
        _controller?.register(
          _focusId,
          parentId: _parentId,
          focusable: widget.enabled,
        );
      }
      _syncFocus();
    }
    if (oldWidget.enabled != widget.enabled) {
      // Registration follows enablement so Tab traversal skips disabled
      // nodes instead of stranding focus on them. The ancestry entry is
      // kept (focusable: false) so enabled descendants remain reachable
      // inside trapped scopes; unregistering would orphan them.
      if (widget.enabled) {
        _controller?.register(_focusId, parentId: _parentId);
      } else {
        // Drop navigation membership before clearing focus so a
        // synchronous blur callback (e.g. onBlur: controller.next)
        // cannot re-select this node as the focused disabled control.
        _controller?.register(_focusId, parentId: _parentId, focusable: false);
        if (_controller?.focusedId == _focusId) {
          _controller?.clearFocus();
        }
      }
      _syncFocus();
    }
    return null;
  }

  void _resolveController() {
    _controller?.removeListener(_handleControllerChange);
    final nextController =
        widget.controller ??
        FocusScope.of(context) ??
        (_localController ??= FocusController());
    if (!identical(nextController, _controller)) {
      // Release the previous registration so the old controller does
      // not keep a navigation entry for a node it no longer drives.
      _controller?.unregister(_focusId);
    }
    _controller = nextController;
    _controller?.addListener(_handleControllerChange);

    // Find parent for bubbling
    final parentFocusable = context.findAncestorStateOfType<_FocusableState>();
    final parentScope = context.findAncestorStateOfType<_FocusScopeState>();
    _parentId = parentFocusable?._focusId ?? parentScope?._focusId;

    _controller?.register(
      _focusId,
      parentId: _parentId,
      focusable: widget.enabled,
    );

    _syncFocus();
  }

  void _handleControllerChange() {
    if (!mounted) return;
    _syncFocus();
  }

  void _syncFocus() {
    final controller = _controller;
    // When searching the path, we consider ourselves focused if we are the
    // primary focus OR an ancestor of the primary focus.
    final next =
        controller != null && controller.isFocused(_focusId, searchPath: true);
    if (next == _focused) return;
    setState(() {
      _focused = next;
    });
    widget.onFocusChange?.call(_focused);
    if (_focused) {
      widget.onFocus?.call();
    } else {
      widget.onBlur?.call();
    }
  }

  @override
  void dispose() {
    _controller?.removeListener(_handleControllerChange);
    if (_focused) {
      // Notify the owner so retained focus styling clears when this
      // Focusable leaves the tree (wrapper removed or subtree unmounted)
      // instead of leaving a stale focused appearance behind.
      widget.onFocusChange?.call(false);
      widget.onBlur?.call();
    }
    _controller?.unregister(_focusId);
    super.dispose();
  }

  void _requestFocus() {
    if (!widget.enabled) return;
    _controller?.requestFocus(_focusId);
  }

  @override
  Cmd? handleUpdate(Msg msg) {
    final focused =
        widget.enabled &&
        (_controller?.isFocused(_focusId, searchPath: true) ?? _focused);
    if (!focused) {
      // Explicit-controller recovery: a Focusable driven by an
      // explicit controller that no FocusScope owns has no scope
      // boundary to recover at, so Tab resumes traversal here when
      // that controller holds no focus. Scope-owned controllers are
      // excluded (their FocusScope boundary handles recovery after
      // focused controls decline, avoiding sibling-scope steals).
      final explicit = widget.controller;
      if (widget.enabled &&
          explicit != null &&
          !identical(FocusScope.of(context), explicit) &&
          msg is KeyMsg &&
          msg.key.type == KeyType.tab &&
          explicit.recoverTabTraversal(backwards: msg.key.shift)) {
        return Cmd.none();
      }
      return null;
    }
    if (msg is KeyMsg) {
      final result = widget.onKey?.call(msg);
      if (result != null) return result;
      // Default keyboard traversal: Tab advances focus (Shift+Tab goes
      // back) when the focused widget did not consume the key itself.
      // Components that treat Tab as their own editing/navigation key
      // return a Cmd from onKey (or intercept earlier) and keep it.
      if (msg.key.type == KeyType.tab) {
        if (msg.key.shift) {
          _controller?.previous();
        } else {
          _controller?.next();
        }
        return Cmd.none();
      }
      return null;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.autofocus && !_autofocusSent) {
      _autofocusSent = true;
      _controller?.requestFocus(_focusId);
    }

    return GestureDetector(
      onTapDown: (_) {
        _requestFocus();
        // Deliberately null: this detector is a transparent,
        // non-capturing wrapper. Returning a command here would stop
        // bubbling and starve ancestor GestureDetectors (e.g. the
        // drag detector that wraps every Focusable for keyboard
        // drag) of their pointer-down feed.
        return null;
      },
      captureMouse: false,
      child: widget.child,
    );
  }
}
