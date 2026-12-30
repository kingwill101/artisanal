import 'dart:async';

import 'framework.dart';

/// Lifecycle state of an [AsyncSnapshot].
enum ConnectionState { none, waiting, active, done }

/// An immutable snapshot of the latest state of a future or
/// stream observation (modeled on Flutter's `AsyncSnapshot`).
final class AsyncSnapshot<T> {
  const AsyncSnapshot._(this.connectionState, this.data, this.error)
      : _stackTrace = null;

  const AsyncSnapshot.nothing() : this._(ConnectionState.none, null, null);

  const AsyncSnapshot.waiting([T? data]) : this._(ConnectionState.waiting, data, null);

  const AsyncSnapshot.withData(ConnectionState state, T this.data)
      : error = null,
        connectionState = state,
        _stackTrace = null;

  const AsyncSnapshot.withError(
    ConnectionState state,
    Object this.error, [
    StackTrace? stackTrace,
  ]) : data = null,
       connectionState = state,
       _stackTrace = stackTrace;

  final ConnectionState connectionState;
  final T? data;
  final Object? error;
  final StackTrace? _stackTrace;

  bool get hasData => data != null;
  bool get hasError => error != null;
  StackTrace? get stackTrace => _stackTrace;

  AsyncSnapshot<T> inState(ConnectionState state) =>
      AsyncSnapshot<T>._(state, data, error);

  @override
  String toString() =>
      'AsyncSnapshot<$T>($connectionState, $data, $error)';
}

/// Observes [future]: rebuilds the host as it progresses.
/// A new future instance on a later build restarts observation;
/// stale completions are ignored. Retain futures with
/// `useMemoized` when creating them is expensive.
AsyncSnapshot<T> useFuture<T>(Future<T> future, {T? initialData}) =>
    use(_FutureHook<T>(future, initialData));

final class _FutureHook<T> extends Hook<AsyncSnapshot<T>> {
  _FutureHook(this.future, this.initialData);

  final Future<T> future;
  final T? initialData;

  @override
  HookState<AsyncSnapshot<T>, _FutureHook<T>> createState() =>
      _FutureHookState<T>();
}

final class _FutureHookState<T>
    extends HookState<AsyncSnapshot<T>, _FutureHook<T>> {
  AsyncSnapshot<T> _snapshot = AsyncSnapshot<T>.nothing();
  Future<T>? _observed;
  var _token = 0;
  var _disposed = false;

  @override
  AsyncSnapshot<T> build(context) {
    if (!identical(_observed, hook.future)) {
      _observed = hook.future;
      final token = ++_token;
      _snapshot = AsyncSnapshot<T>._(
        ConnectionState.waiting,
        hook.initialData,
        null,
      );
      hook.future.then(
        (value) {
          if (_disposed || token != _token) return;
          _snapshot = AsyncSnapshot<T>.withData(ConnectionState.done, value);
          scheduleRebuild();
        },
        onError: (Object error, StackTrace stackTrace) {
          if (_disposed || token != _token) return;
          _snapshot = AsyncSnapshot<T>.withError(
            ConnectionState.done,
            error,
            stackTrace,
          );
          scheduleRebuild();
        },
      );
    }
    return _snapshot;
  }

  @override
  void dispose() {
    _disposed = true;
    _token++;
    super.dispose();
  }
}

/// Observes [stream]: rebuilds the host on each event. The
/// subscription is canceled when the stream instance changes or
/// the host is disposed.
AsyncSnapshot<T> useStream<T>(
  Stream<T> stream, {
  T? initialData,
  bool preserveDataOnReobserve = true,
}) =>
    use(_StreamHook<T>(stream, initialData, preserveDataOnReobserve));

final class _StreamHook<T> extends Hook<AsyncSnapshot<T>> {
  _StreamHook(this.stream, this.initialData, this.preserveDataOnReobserve);

  final Stream<T> stream;
  final T? initialData;
  final bool preserveDataOnReobserve;

  @override
  HookState<AsyncSnapshot<T>, _StreamHook<T>> createState() =>
      _StreamHookState<T>();
}

final class _StreamHookState<T>
    extends HookState<AsyncSnapshot<T>, _StreamHook<T>> {
  AsyncSnapshot<T> _snapshot = AsyncSnapshot<T>.nothing();
  Stream<T>? _observed;
  StreamSubscription<T>? _subscription;

  @override
  AsyncSnapshot<T> build(context) {
    if (!identical(_observed, hook.stream)) {
      _subscription?.cancel();
      _observed = hook.stream;
      final preserved = hook.preserveDataOnReobserve ? _snapshot.data : null;
      _snapshot = AsyncSnapshot<T>._(
        ConnectionState.waiting,
        preserved ?? hook.initialData,
        null,
      );
      _subscription = hook.stream.listen(
        (value) {
          _snapshot = AsyncSnapshot<T>.withData(ConnectionState.active, value);
          scheduleRebuild();
        },
        onError: (Object error, StackTrace stackTrace) {
          _snapshot = AsyncSnapshot<T>.withError(
            ConnectionState.active,
            error,
            stackTrace,
          );
          scheduleRebuild();
        },
        onDone: () {
          _snapshot = _snapshot.inState(ConnectionState.done);
          scheduleRebuild();
        },
      );
    }
    return _snapshot;
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _subscription = null;
    _observed = null;
    super.dispose();
  }
}
