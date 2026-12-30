import 'dart:async';

import 'package:artisanal_widgets/widgets.dart'
    show
        BuildContext,
        State,
        StatefulWidget,
        StatelessWidget,
        Widget;

/// A reusable lifecycle hook: a small piece of stateful logic that
/// a [SignalWidget] (or [SignalBuilder]) can call from its build.
///
/// Hooks are identified by call order. Call them unconditionally
/// in the same order on every build, at the top level of `build`
/// or inside other hooks (custom hooks are top-level functions
/// whose names start with `use`).
abstract class Hook<R> {
  HookState<R, Hook<R>> createState();
}

/// State for a [Hook]. [build] runs on every host build;
/// [dispose] runs when the hook slot is removed or the host is
/// disposed.
abstract class HookState<R, H extends Hook<R>> {
  late H hook;

  _HookHost? _host;

  /// The build context of the owning host widget.
  BuildContext get context => _host!.context;

  /// Requests a rebuild of the owning host. Throws [StateError]
  /// when called synchronously from an effect or cleanup.
  void scheduleRebuild() => _host?._scheduleRebuild();

  /// Queues [effect] to run after the current build completes
  /// (used by `useEffect`).
  void queueEffect(void Function() effect) => _host?._queueEffect(effect);

  /// Defers [dispose] until after the current build completes.
  void queueDispose(void Function() dispose) => _host?._queueDispose(dispose);

  R build(BuildContext context);

  void dispose() {}
}

typedef SignalWidgetBuilder = Widget Function(BuildContext context);

/// A [StatefulWidget] that retains hook slots across builds:
///
/// ```dart
/// class Counter extends SignalWidget {
///   const Counter({super.key});
///
///   @override
///   Widget build(BuildContext context) {
///     final count = useSignal(0);
///     return Text('${count.value}');
///   }
/// }
/// ```
abstract class SignalWidget extends StatefulWidget {
  SignalWidget({super.key});

  Widget build(BuildContext context);

  @override
  State<SignalWidget> createState() => _SignalWidgetState();
}

class _SignalWidgetState extends State<SignalWidget> {
  late final _host = _HookHost(this);

  @override
  Widget build(BuildContext context) {
    _host._beginBuild(context);
    try {
      return widget.build(context);
    } finally {
      _host._endBuild();
    }
  }

  @override
  void dispose() {
    _host._disposeAll();
    super.dispose();
  }

}

/// A [StatelessWidget]-shaped host that owns hook slots at a
/// stable position in another widget's build:
///
/// ```dart
/// final widget = SignalBuilder(
///   builder: (context) {
///     final enabled = useState(false);
///     return Text(enabled.value ? 'enabled' : 'disabled');
///   },
/// );
/// ```
class SignalBuilder extends StatefulWidget {
  SignalBuilder({required this.builder, super.key});

  final SignalWidgetBuilder builder;

  @override
  State<SignalBuilder> createState() => _SignalBuilderState();
}

class _SignalBuilderState extends State<SignalBuilder> {
  late final _host = _HookHost(this);

  @override
  Widget build(BuildContext context) {
    _host._beginBuild(context);
    try {
      return widget.builder(context);
    } finally {
      _host._endBuild();
    }
  }

  @override
  void dispose() {
    _host._disposeAll();
    super.dispose();
  }

}

/// Runs [hook] in the nearest enclosing hook host and returns its
/// built value. Hooks of the same runtime type at the same call
/// position retain their state across builds.
R use<R>(Hook<R> hook) {
  final host = _requireHookBuild('use');
  return host._useHook(hook);
}

/// The build context of the enclosing hook host. Build-only
/// lookup; does not consume a hook slot.
BuildContext useContext() => _requireHookBuild('useContext').context;

_HookHost _requireHookBuild(String functionName) {
  final host = _HookHost._current;
  if (host == null || !host._building) {
    throw StateError(
      '$functionName must be called synchronously during a '
      'SignalWidget/SignalBuilder build, at the top level or from '
      'a custom hook it calls.',
    );
  }
  return host;
}

/// Snapshots a hook key list so later caller-side mutation cannot
/// change stored hook identity.
List<Object?>? snapshotKeys(List<Object?>? keys) =>
    keys == null ? null : List<Object?>.unmodifiable(keys);

bool keysEqual(List<Object?>? left, List<Object?>? right) {
  if (identical(left, right)) return true;
  if (left == null || right == null || left.length != right.length) {
    return false;
  }
  for (var i = 0; i < left.length; i++) {
    if (left[i] != right[i]) return false;
  }
  return true;
}

/// Owns the hook slots for one host widget and drives build,
/// effect, and disposal lifecycles.
final class _HookHost {
  _HookHost(this._state);

  final State<dynamic> _state;

  static _HookHost? _current;

  /// Isolate-wide effect guard: while any synchronous effect or
  /// cleanup runs anywhere, hook rebuild requests are rejected
  /// (they could otherwise loop the build queue).
  static bool _effectRunning = false;

  final List<HookState<dynamic, dynamic>> _slots = [];
  final List<HookState<dynamic, dynamic>> _pendingDispose = [];
  final List<void Function()> _pendingEffects = [];

  late BuildContext context;
  var _cursor = 0;
  var _building = false;
  var _disposed = false;
  var _rebuildScheduled = false;

  void _beginBuild(BuildContext buildContext) {
    context = buildContext;
    _cursor = 0;
    _building = true;
    _HookHost._current = this;
  }

  void _endBuild() {
    _building = false;
    if (identical(_HookHost._current, this)) {
      _HookHost._current = null;
    }
    // Slots beyond the cursor were not called this build (a hook
    // was conditionally removed): retire them.
    if (_slots.length > _cursor) {
      _pendingDispose.addAll(_slots.sublist(_cursor));
      _slots.removeRange(_cursor, _slots.length);
    }
    // Effects run synchronously after the host subtree's own
    // build function returns, still inside the host build call.
    final effects = List<void Function()>.of(_pendingEffects);
    _pendingEffects.clear();
    for (final effect in effects) {
      _runGuarded(effect);
    }
    _disposePending();
    _disposePendingNotifiers();
    if (_rebuildScheduled) {
      scheduleMicrotask(_flushScheduledRebuild);
    }
  }

  R _useHook<R>(Hook<R> hook) {
    final index = _cursor++;
    HookState<dynamic, dynamic> state;
    if (index < _slots.length &&
        _slots[index].hook.runtimeType == hook.runtimeType) {
      state = _slots[index];
      state.hook = hook;
    } else {
      final created = hook.createState();
      created._host = this;
      (created as HookState<dynamic, dynamic>).hook = hook;
      if (index < _slots.length) {
        _pendingDispose.add(_slots[index]);
        _slots[index] = created;
      } else {
        _slots.add(created);
      }
      state = created;
    }
    return state.build(context) as R;
  }

  void _queueEffect(void Function() effect) {
    _pendingEffects.add(effect);
  }

  /// Defers disposal of a retired resource until after the
  /// current build completes (later hook slots detach first).
  final List<void Function()> _pendingNotifiers = [];

  void _queueDispose(void Function() dispose) {
    _pendingNotifiers.add(dispose);
  }

  void _disposePendingNotifiers() {
    if (_pendingNotifiers.isEmpty) return;
    final pending = List<void Function()>.of(_pendingNotifiers);
    _pendingNotifiers.clear();
    for (final dispose in pending) {
      dispose();
    }
  }

  void _runGuarded(void Function() body) {
    final previous = _effectRunning;
    _effectRunning = true;
    try {
      body();
    } finally {
      _effectRunning = previous;
    }
  }

  void _scheduleRebuild() {
    if (_disposed) return;
    if (_effectRunning) {
      throw StateError(
        'Cannot schedule a hook rebuild from an effect or cleanup. '
        'Move the state change to an input callback, timer, or '
        'future that completes after the effect returns.',
      );
    }
    if (_rebuildScheduled) return;
    _rebuildScheduled = true;
    if (_building) {
      // Defer to the end of the current build.
      return;
    }
    scheduleMicrotask(_flushScheduledRebuild);
  }

  void _flushScheduledRebuild() {
    if (!_rebuildScheduled || _disposed) return;
    _rebuildScheduled = false;
    if (_state.mounted) {
      _state.setState(() {});
    }
  }

  void _disposePending() {
    if (_pendingDispose.isEmpty) return;
    final pending = List<HookState<dynamic, dynamic>>.of(_pendingDispose);
    _pendingDispose.clear();
    for (final state in pending) {
      _runGuarded(state.dispose);
    }
  }

  void _disposeAll() {
    _disposed = true;
    final all = [..._slots, ..._pendingDispose];
    _slots.clear();
    _pendingDispose.clear();
    _pendingEffects.clear();
    _disposePendingNotifiers();
    for (final state in all) {
      _runGuarded(state.dispose);
    }
  }
}
