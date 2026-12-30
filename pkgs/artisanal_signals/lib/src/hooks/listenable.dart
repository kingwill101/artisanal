import 'package:listen/listen.dart'
    show ChangeNotifier, Listenable, ValueListenable, ValueNotifier;

import 'framework.dart';
import 'primitives.dart' show useDisposable;

typedef ValueEquality<T> = bool Function(T previous, T current);

/// Subscribes to [listenable] (which may be null) and rebuilds
/// the host on every notification. Returns the listenable.
/// Re-subscribes when the listenable instance changes.
T useListenable<T extends Listenable?>(T listenable) =>
    use(_ListenableHook<T>(listenable));

final class _ListenableHook<T extends Listenable?> extends Hook<T> {
  _ListenableHook(this.listenable);

  final T listenable;

  @override
  HookState<T, _ListenableHook<T>> createState() => _ListenableHookState<T>();
}

class _ListenableHookState<T extends Listenable?>
    extends HookState<T, _ListenableHook<T>> {
  Listenable? _subscribedTo;

  void _onChange() => scheduleRebuild();

  @override
  T build(context) {
    if (!identical(_subscribedTo, hook.listenable)) {
      _subscribedTo?.removeListener(_onChange);
      _subscribedTo = hook.listenable;
      _subscribedTo?.addListener(_onChange);
    }
    return hook.listenable;
  }

  @override
  void dispose() {
    _subscribedTo?.removeListener(_onChange);
    _subscribedTo = null;
    super.dispose();
  }
}

/// Like [useListenable] for a [ValueListenable]: rebuilds on
/// change and returns the current [ValueListenable.value].
T useValueListenable<T>(ValueListenable<T> valueListenable) =>
    use(_ValueListenableHook<T>(valueListenable));

final class _ValueListenableHook<T> extends Hook<T> {
  _ValueListenableHook(this.valueListenable);

  final ValueListenable<T> valueListenable;

  @override
  HookState<T, _ValueListenableHook<T>> createState() =>
      _ValueListenableHookState<T>();
}

final class _ValueListenableHookState<T>
    extends HookState<T, _ValueListenableHook<T>> {
  ValueListenable<T>? _subscribedTo;

  void _onChange() => scheduleRebuild();

  @override
  T build(context) {
    if (!identical(_subscribedTo, hook.valueListenable)) {
      _subscribedTo?.removeListener(_onChange);
      _subscribedTo = hook.valueListenable;
      _subscribedTo!.addListener(_onChange);
    }
    return hook.valueListenable.value;
  }

  @override
  void dispose() {
    _subscribedTo?.removeListener(_onChange);
    _subscribedTo = null;
    super.dispose();
  }
}

/// Owns a [ValueNotifier] without observing it; pair with
/// [useValueListenable] to rebuild on change.
ValueNotifier<T> useValueNotifier<T>(T initialValue) =>
    use(_OwnedValueNotifierHook<T>(initialValue));

final class _OwnedValueNotifierHook<T> extends Hook<ValueNotifier<T>> {
  _OwnedValueNotifierHook(this.initialValue);

  final T initialValue;

  @override
  HookState<ValueNotifier<T>, _OwnedValueNotifierHook<T>> createState() =>
      _OwnedValueNotifierHookState<T>();
}

final class _OwnedValueNotifierHookState<T>
    extends HookState<ValueNotifier<T>, _OwnedValueNotifierHook<T>> {
  late final ValueNotifier<T> _notifier = ValueNotifier<T>(hook.initialValue);

  @override
  ValueNotifier<T> build(context) => _notifier;

  @override
  void dispose() {
    _notifier.dispose();
    super.dispose();
  }
}

/// Owns a [ChangeNotifier] from [create], disposing it when
/// [keys] change or the host is disposed.
T useChangeNotifier<T extends ChangeNotifier>(
  T Function() create, [
  List<Object?>? keys,
]) => useDisposable<T>(create, keys);

/// Subscribes to [listenable] and rebuilds only when the
/// [selector] result changes (per [equals], default `==`).
T useListenableSelector<L extends Listenable?, T>(
  L listenable,
  T Function(L listenable) selector, {
  ValueEquality<T>? equals,
}) => use(_SelectorHook<L, T>(listenable, selector, equals));

final class _SelectorHook<L extends Listenable?, T> extends Hook<T> {
  _SelectorHook(this.listenable, this.selector, this.equals);

  final L listenable;
  final T Function(L listenable) selector;
  final ValueEquality<T>? equals;

  @override
  HookState<T, _SelectorHook<L, T>> createState() =>
      _SelectorHookState<L, T>();
}

final class _SelectorHookState<L extends Listenable?, T>
    extends HookState<T, _SelectorHook<L, T>> {
  Listenable? _subscribedTo;
  T? _selected;
  var _initialized = false;

  bool _equal(T a, T b) => hook.equals?.call(a, b) ?? a == b;

  void _onChange() {
    if (!_initialized) return;
    final next = hook.selector(hook.listenable);
    if (!_equal(_selected as T, next)) {
      _selected = next;
      scheduleRebuild();
    }
  }

  @override
  T build(context) {
    if (!identical(_subscribedTo, hook.listenable)) {
      _subscribedTo?.removeListener(_onChange);
      _subscribedTo = hook.listenable;
      _subscribedTo?.addListener(_onChange);
      _selected = hook.selector(hook.listenable);
      _initialized = true;
      return _selected as T;
    }
    // The selector closure may capture new build state; refresh
    // silently without scheduling when nothing observable changed.
    final next = hook.selector(hook.listenable);
    if (_initialized && !_equal(_selected as T, next)) {
      _selected = next;
    }
    return _selected as T;
  }

  @override
  void dispose() {
    _subscribedTo?.removeListener(_onChange);
    _subscribedTo = null;
    super.dispose();
  }
}

/// Runs [listener] whenever [listenable] notifies, without
/// rebuilding the host. Re-subscribes when either changes.
void useOnListenableChange(Listenable? listenable, void Function() listener) =>
    use(_OnListenableChangeHook(listenable, listener));

final class _OnListenableChangeHook extends Hook<Object?> {
  _OnListenableChangeHook(this.listenable, this.listener);

  final Listenable? listenable;
  final void Function() listener;

  @override
  HookState<Object?, _OnListenableChangeHook> createState() =>
      _OnListenableChangeHookState();
}

final class _OnListenableChangeHookState
    extends HookState<Object?, _OnListenableChangeHook> {
  Listenable? _subscribedTo;

  void _forward() => hook.listener();

  @override
  Object? build(context) {
    if (!identical(_subscribedTo, hook.listenable)) {
      _subscribedTo?.removeListener(_forward);
      _subscribedTo = hook.listenable;
      _subscribedTo?.addListener(_forward);
    }
    return null;
  }

  @override
  void dispose() {
    _subscribedTo?.removeListener(_forward);
    _subscribedTo = null;
    super.dispose();
  }
}
