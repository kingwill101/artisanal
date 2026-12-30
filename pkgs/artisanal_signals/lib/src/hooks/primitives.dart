import 'package:listen/listen.dart' show ChangeNotifier, ValueNotifier;

import 'framework.dart';

/// Cleanup callback returned by an [Effect].
typedef Dispose = void Function();

/// An effect body: runs synchronously after build and may return
/// a cleanup that runs before the next run and on disposal.
typedef Effect = Dispose? Function();

/// A mutable reference holder that does not trigger rebuilds.
final class ObjectRef<T> {
  ObjectRef(this.value);

  T value;
}

/// A reducer store: [state] plus [dispatch] for actions.
abstract interface class Store<S, A> {
  S get state;
  void dispatch(A action);
}

typedef Reducer<S, A> = S Function(S state, A action);

/// Owns a [ValueNotifier] and rebuilds the host when it changes.
ValueNotifier<T> useState<T>(T initialValue) =>
    use(_StateHook<T>(initialValue));

final class _StateHook<T> extends Hook<ValueNotifier<T>> {
  _StateHook(this.initialValue);

  final T initialValue;

  @override
  HookState<ValueNotifier<T>, _StateHook<T>> createState() =>
      _StateHookState<T>();
}

final class _StateHookState<T>
    extends HookState<ValueNotifier<T>, _StateHook<T>> {
  late final ValueNotifier<T> _notifier = ValueNotifier<T>(hook.initialValue);
  var _subscribed = false;

  void _onChange() => scheduleRebuild();

  @override
  ValueNotifier<T> build(context) {
    if (!_subscribed) {
      _subscribed = true;
      _notifier.addListener(_onChange);
    }
    return _notifier;
  }

  @override
  void dispose() {
    _notifier.removeListener(_onChange);
    _notifier.dispose();
    super.dispose();
  }
}

/// Owns a [ValueNotifier] without observing it. Pair with
/// `useValueListenable` (listenable.dart) to rebuild on change.
ValueNotifier<T> useValueNotifier<T>(T initialValue) =>
    use(_ValueNotifierHook<T>(initialValue));

final class _ValueNotifierHook<T> extends Hook<ValueNotifier<T>> {
  _ValueNotifierHook(this.initialValue);

  final T initialValue;

  @override
  HookState<ValueNotifier<T>, _ValueNotifierHook<T>> createState() =>
      _ValueNotifierHookState<T>();
}

final class _ValueNotifierHookState<T>
    extends HookState<ValueNotifier<T>, _ValueNotifierHook<T>> {
  late final ValueNotifier<T> _notifier = ValueNotifier<T>(hook.initialValue);

  @override
  ValueNotifier<T> build(context) => _notifier;

  @override
  void dispose() {
    _notifier.dispose();
    super.dispose();
  }
}

/// Memoizes [valueBuilder]'s result until [keys] change
/// (element-wise `==`; a null key list recomputes every build).
T useMemoized<T>(T Function() valueBuilder, [List<Object?>? keys]) =>
    use(_MemoizedHook<T>(valueBuilder, snapshotKeys(keys)));

final class _MemoizedHook<T> extends Hook<T> {
  _MemoizedHook(this.valueBuilder, this.keys);

  final T Function() valueBuilder;
  final List<Object?>? keys;

  @override
  HookState<T, _MemoizedHook<T>> createState() => _MemoizedHookState<T>();
}

final class _MemoizedHookState<T> extends HookState<T, _MemoizedHook<T>> {
  T? _value;
  List<Object?>? _keys;
  var _initialized = false;

  @override
  T build(context) {
    if (!_initialized ||
        hook.keys == null ||
        !keysEqual(_keys, hook.keys)) {
      _value = hook.valueBuilder();
      _keys = hook.keys;
      _initialized = true;
    }
    return _value as T;
  }
}

/// Returns a stable callback while [keys] are unchanged; a new
/// callback (closing over the latest build's captures) when they
/// change.
T useCallback<T extends Function>(T callback, [List<Object?>? keys]) =>
    use(_CallbackHook<T>(callback, snapshotKeys(keys)));

final class _CallbackHook<T extends Function> extends Hook<T> {
  _CallbackHook(this.callback, this.keys);

  final T callback;
  final List<Object?>? keys;

  @override
  HookState<T, _CallbackHook<T>> createState() => _CallbackHookState<T>();
}

final class _CallbackHookState<T extends Function>
    extends HookState<T, _CallbackHook<T>> {
  T? _callback;
  List<Object?>? _keys;

  @override
  T build(context) {
    if (_callback == null ||
        hook.keys == null ||
        !keysEqual(_keys, hook.keys)) {
      _callback = hook.callback;
      _keys = hook.keys;
    }
    return _callback!;
  }
}

/// A stable mutable reference. Writing [ObjectRef.value] never
/// schedules a rebuild.
ObjectRef<T> useRef<T>(T initialValue) => use(_RefHook<T>(initialValue));

final class _RefHook<T> extends Hook<ObjectRef<T>> {
  _RefHook(this.initialValue);

  final T initialValue;

  @override
  HookState<ObjectRef<T>, _RefHook<T>> createState() => _RefHookState<T>();
}

final class _RefHookState<T> extends HookState<ObjectRef<T>, _RefHook<T>> {
  late final ObjectRef<T> _ref = ObjectRef<T>(hook.initialValue);

  @override
  ObjectRef<T> build(context) => _ref;
}

/// Runs [effect] synchronously after build. Without [keys], the
/// cleanup and effect run on every build. With keys, they re-run
/// only when the key list changes. Cleanup also runs when the
/// hook slot is replaced or the host is disposed.
///
/// Effects must not synchronously schedule rebuilds (see
/// [HookState.scheduleRebuild]); state changes from timers,
/// futures, streams, or input callbacks are fine.
void useEffect(Effect effect, [List<Object?>? keys]) =>
    use(_EffectHook(effect, snapshotKeys(keys)));

final class _EffectHook extends Hook<Object?> {
  _EffectHook(this.effect, this.keys);

  final Effect effect;
  final List<Object?>? keys;

  @override
  HookState<Object?, _EffectHook> createState() => _EffectHookState();
}

final class _EffectHookState extends HookState<Object?, _EffectHook> {
  Dispose? _cleanup;
  List<Object?>? _keys;
  var _initialized = false;

  @override
  Object? build(context) {
    final shouldRun =
        !_initialized ||
        hook.keys == null ||
        !keysEqual(_keys, hook.keys);
    if (shouldRun) {
      _initialized = true;
      _keys = hook.keys;
      final effect = hook.effect;
      queueEffect(() {
        _cleanup?.call();
        _cleanup = effect();
      });
    }
    return null;
  }

  @override
  void dispose() {
    _cleanup?.call();
    _cleanup = null;
    super.dispose();
  }
}

/// Owns a [T] created by [create], disposing it when [keys]
/// change or the host is disposed. Disposal uses [onDispose]
/// when given, else `ChangeNotifier.dispose` when [T] is one,
/// else a `dispose()` method when present.
T useDisposable<T>(
  T Function() create, [
  List<Object?>? keys,
  void Function(T value)? onDispose,
]) => use(_DisposableHook<T>(create, snapshotKeys(keys), onDispose));

final class _DisposableHook<T> extends Hook<T> {
  _DisposableHook(this.create, this.keys, this.onDispose);

  final T Function() create;
  final List<Object?>? keys;
  final void Function(T value)? onDispose;

  @override
  HookState<T, _DisposableHook<T>> createState() => _DisposableHookState<T>();
}

final class _DisposableHookState<T> extends HookState<T, _DisposableHook<T>> {
  T? _value;
  List<Object?>? _keys;

  void _disposeValue(T value) {
    final onDispose = hook.onDispose;
    if (onDispose != null) {
      onDispose(value);
    } else if (value is ChangeNotifier) {
      value.dispose();
    } else {
      try {
        (value as dynamic).dispose();
      } on NoSuchMethodError {
        // Nothing to release.
      }
    }
  }

  @override
  T build(context) {
    if (_value == null ||
        hook.keys == null ||
        !keysEqual(_keys, hook.keys)) {
      final previous = _value;
      _value = hook.create();
      _keys = hook.keys;
      if (previous != null) {
        final retired = previous;
        // Disposed after this build completes (see framework
        // _endBuild): later slots detach first.
        queueDispose(() => _disposeValue(retired));
      }
    }
    return _value as T;
  }

  @override
  void dispose() {
    final value = _value;
    if (value != null) _disposeValue(value);
    _value = null;
    super.dispose();
  }
}

/// Registers [callback] to run when the host is disposed. The
/// latest build's callback wins.
void useOnDispose(Dispose callback) => use(_OnDisposeHook(callback));

final class _OnDisposeHook extends Hook<Object?> {
  _OnDisposeHook(this.callback);

  final Dispose callback;

  @override
  HookState<Object?, _OnDisposeHook> createState() => _OnDisposeHookState();
}

final class _OnDisposeHookState extends HookState<Object?, _OnDisposeHook> {
  @override
  Object? build(context) => null;

  @override
  void dispose() {
    hook.callback();
    super.dispose();
  }
}

/// Returns a function reporting whether the host is still mounted.
bool Function() useIsMounted() => use(_IsMountedHook());

final class _IsMountedHook extends Hook<bool Function()> {
  _IsMountedHook();

  @override
  HookState<bool Function(), _IsMountedHook> createState() =>
      _IsMountedHookState();
}

final class _IsMountedHookState
    extends HookState<bool Function(), _IsMountedHook> {
  var _mounted = true;

  @override
  bool Function() build(context) => () => _mounted;

  @override
  void dispose() {
    _mounted = false;
    super.dispose();
  }
}

/// Returns the value from the previous build (null on the first).
T? usePrevious<T>(T value) => use(_PreviousHook<T>(value));

final class _PreviousHook<T> extends Hook<T?> {
  _PreviousHook(this.value);

  final T value;

  @override
  HookState<T?, _PreviousHook<T>> createState() => _PreviousHookState<T>();
}

final class _PreviousHookState<T> extends HookState<T?, _PreviousHook<T>> {
  T? _previous;
  var _initialized = false;

  @override
  T? build(context) {
    final result = _initialized ? _previous : null;
    _previous = hook.value;
    _initialized = true;
    return result;
  }
}

/// When [value] changes from the previous build, invokes
/// [valueChange] with the previous value and its previous
/// result, returning the new result. First build returns null
/// without invoking the callback.
R? useValueChanged<T, R>(
  T value,
  R? Function(T oldValue, R? oldResult) valueChange,
) => use(_ValueChangedHook<T, R>(value, valueChange));

final class _ValueChangedHook<T, R> extends Hook<R?> {
  _ValueChangedHook(this.value, this.valueChange);

  final T value;
  final R? Function(T oldValue, R? oldResult) valueChange;

  @override
  HookState<R?, _ValueChangedHook<T, R>> createState() =>
      _ValueChangedHookState<T, R>();
}

final class _ValueChangedHookState<T, R>
    extends HookState<R?, _ValueChangedHook<T, R>> {
  T? _previousValue;
  R? _result;
  var _initialized = false;

  @override
  R? build(context) {
    if (!_initialized) {
      _initialized = true;
      _previousValue = hook.value;
      return null;
    }
    if (hook.value != _previousValue) {
      _result = hook.valueChange(_previousValue as T, _result);
      _previousValue = hook.value;
    }
    return _result;
  }
}

/// A [Store] backed by a [ValueNotifier]: dispatching reduces
/// state and rebuilds the host.
Store<S, A> useReducer<S, A>(Reducer<S, A> reducer, S initialState) =>
    use(_ReducerHook<S, A>(reducer, initialState));

final class _ReducerHook<S, A> extends Hook<Store<S, A>> {
  _ReducerHook(this.reducer, this.initialState);

  final Reducer<S, A> reducer;
  final S initialState;

  @override
  HookState<Store<S, A>, _ReducerHook<S, A>> createState() =>
      _ReducerHookState<S, A>();
}

final class _ReducerHookState<S, A>
    extends HookState<Store<S, A>, _ReducerHook<S, A>> {
  late final _ReducerStore<S, A> _store = _ReducerStore<S, A>(
    hook.reducer,
    hook.initialState,
  );
  var _subscribed = false;

  void _onChange() => scheduleRebuild();

  @override
  Store<S, A> build(context) {
    if (!_subscribed) {
      _subscribed = true;
      _store.addListener(_onChange);
    }
    return _store;
  }

  @override
  void dispose() {
    _store.removeListener(_onChange);
    _store.dispose();
    super.dispose();
  }
}

final class _ReducerStore<S, A> extends ValueNotifier<S>
    implements Store<S, A> {
  _ReducerStore(this._reducer, S initialState) : super(initialState);

  final Reducer<S, A> _reducer;

  @override
  S get state => value;

  @override
  void dispatch(A action) {
    value = _reducer(value, action);
  }
}
