import 'package:signals_core/signals_core.dart'
    show
        Computed,
        ComputedOptions,
        EffectCallback,
        EffectCleanup,
        EffectOptions,
        ReadonlySignal,
        Signal,
        SignalOptions,
        computed,
        effect,
        signal;

import 'framework.dart';

/// Owns a writable [Signal] and rebuilds the host when its value
/// changes. The signal is disposed (unsubscribed) with the host.
///
/// Borrowed signals owned elsewhere should be observed with
/// [useSignalValue] instead.
Signal<T> useSignal<T>(T initialValue, {SignalOptions<T>? options}) =>
    use(_SignalHook<T>(initialValue, options));

final class _SignalHook<T> extends Hook<Signal<T>> {
  _SignalHook(this.initialValue, this.options);

  final T initialValue;
  final SignalOptions<T>? options;

  @override
  HookState<Signal<T>, _SignalHook<T>> createState() => _SignalHookState<T>();
}

final class _SignalHookState<T> extends HookState<Signal<T>, _SignalHook<T>> {
  late final Signal<T> _signal = signal<T>(
    hook.initialValue,
    options: hook.options,
  );
  void Function()? _unsubscribe;

  void _onChange(T _) => scheduleRebuild();

  @override
  Signal<T> build(context) {
    _unsubscribe ??= _signal.subscribe(_onChange);
    return _signal;
  }

  @override
  void dispose() {
    _unsubscribe?.call();
    _unsubscribe = null;
    super.dispose();
  }
}

/// Owns a [Computed] derived from other signals and rebuilds the
/// host when its value changes.
Computed<T> useComputed<T>(
  T Function() compute, {
  ComputedOptions<T>? options,
}) => use(_ComputedHook<T>(compute, options));

final class _ComputedHook<T> extends Hook<Computed<T>> {
  _ComputedHook(this.compute, this.options);

  final T Function() compute;
  final ComputedOptions<T>? options;

  @override
  HookState<Computed<T>, _ComputedHook<T>> createState() =>
      _ComputedHookState<T>();
}

final class _ComputedHookState<T>
    extends HookState<Computed<T>, _ComputedHook<T>> {
  late final Computed<T> _computed = computed<T>(
    () => hook.compute(),
    options: hook.options,
  );
  void Function()? _unsubscribe;

  void _onChange(T _) => scheduleRebuild();

  @override
  Computed<T> build(context) {
    _unsubscribe ??= _computed.subscribe(_onChange);
    return _computed;
  }

  @override
  void dispose() {
    _unsubscribe?.call();
    _unsubscribe = null;
    super.dispose();
  }
}

/// Observes a borrowed [source] signal: rebuilds the host when
/// its value changes and returns the current value. There is no
/// automatic build tracking — a plain `.value` read elsewhere
/// does not subscribe.
T useSignalValue<T>(ReadonlySignal<T> source) => use(_SignalValueHook<T>(source));

final class _SignalValueHook<T> extends Hook<T> {
  _SignalValueHook(this.source);

  final ReadonlySignal<T> source;

  @override
  HookState<T, _SignalValueHook<T>> createState() => _SignalValueHookState<T>();
}

final class _SignalValueHookState<T>
    extends HookState<T, _SignalValueHook<T>> {
  ReadonlySignal<T>? _subscribedTo;
  void Function()? _unsubscribe;

  void _onChange(T _) => scheduleRebuild();

  @override
  T build(context) {
    if (!identical(_subscribedTo, hook.source)) {
      _unsubscribe?.call();
      _subscribedTo = hook.source;
      _unsubscribe = _subscribedTo!.subscribe(_onChange);
    }
    return hook.source.value;
  }

  @override
  void dispose() {
    _unsubscribe?.call();
    _unsubscribe = null;
    _subscribedTo = null;
    super.dispose();
  }
}

/// Runs a signals [effect] owned by this host: it executes
/// immediately, re-runs when tracked signals change, and is
/// disposed with the host. The latest build's callback is used
/// for subsequent runs.
void useSignalEffect(EffectCallback callback, {EffectOptions? options}) =>
    use(_SignalEffectHook(callback, options));

final class _SignalEffectHook extends Hook<Object?> {
  _SignalEffectHook(this.callback, this.options);

  final EffectCallback callback;
  final EffectOptions? options;

  @override
  HookState<Object?, _SignalEffectHook> createState() =>
      _SignalEffectHookState();
}

final class _SignalEffectHookState
    extends HookState<Object?, _SignalEffectHook> {
  EffectCleanup? _dispose;

  @override
  Object? build(context) {
    _dispose ??= effect(() => hook.callback(), options: hook.options);
    return null;
  }

  @override
  void dispose() {
    _dispose?.call();
    _dispose = null;
    super.dispose();
  }
}
