# artisanal_signals

Lifecycle hooks and Signals reactive state for
[Artisanal Widgets](https://pub.dev/packages/artisanal_widgets), the
Flutter-inspired terminal UI framework for Dart.

This package is optional. Installing `artisanal_widgets` alone does
not pull it in.

## Install

```yaml
dependencies:
  artisanal_widgets: ^0.5.0
  artisanal_signals: ^0.1.0
```

## Import

One entrypoint carries the whole surface:

```dart
import 'package:artisanal_widgets/widgets.dart';
import 'package:artisanal_signals/artisanal_signals.dart';
```

## Use SignalWidget

Extend `SignalWidget` to retain lifecycle hooks and reactive state
across builds. Use `SignalBuilder` when a small inline subtree
needs hooks.

```dart
class Counter extends SignalWidget {
  Counter({super.key});

  @override
  Widget build(BuildContext context) {
    final count = useSignal(0);
    return Button(label: '${count.value}', onPressed: () => count.value++);
  }
}
```

`useSignal` owns and observes the value. Use `useState` for a simple
local `ValueNotifier`, or `useComputed` for a value derived from
other signals. Hooks must be called in the same order on every
build.

There is no automatic whole-build tracking. Observe borrowed signals
with `useSignalValue` or `SignalValueBuilder`; a plain `.value` read
does not subscribe the widget. The package also re-exports the
public `signals_core` primitives needed to define a model.

## Hooks

Core lifecycle: `useState`, `useEffect`, `useMemoized`,
`useCallback`, `useRef`, `usePrevious`, `useValueChanged`,
`useReducer`, `useDisposable`, `useOnDispose`, `useIsMounted`,
`useContext`.

Observable values: `useListenable`, `useValueListenable`,
`useListenableSelector`, `useValueNotifier`, `useChangeNotifier`,
`useOnListenableChange`.

Async values: `useFuture`, `useStream` (returning `AsyncSnapshot`).

Artisanal integrations: `useTextAreaController`,
`useWidgetScrollController`, `useListViewController`,
`useFocusController`, `useAnimationController`.

Effects are synchronous after build. Scheduling a rebuild from
inside an effect or cleanup throws a `StateError` (isolate-wide
guard) instead of looping the build queue; state changes from
input callbacks, timers, futures, and streams are unaffected.

## Example

```sh
dart run example/counter.dart
```

## License

BSD 3-Clause. See [LICENSE](LICENSE).
