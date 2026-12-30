/// Lifecycle hooks and Signals reactive state for Artisanal Widgets.
///
/// This is the one authoring entrypoint. Import it together with
/// `package:artisanal_widgets/widgets.dart`:
///
/// ```dart
/// import 'package:artisanal_widgets/widgets.dart';
/// import 'package:artisanal_signals/artisanal_signals.dart';
/// ```
///
/// It exports three groups of declarations:
///
/// - the hook runtime and built-in lifecycle/listenable hooks,
///   including Artisanal-specific controller hooks;
/// - the signal hooks and [SignalValueBuilder], which connect
///   Signals to the widget rebuild scheduling;
/// - the upstream `signals_core` primitives an application needs
///   to declare a model — [Signal], [Computed], [signal],
///   [computed], [effect], [batch], and [untracked] among them.
///
/// Application models stay ordinary Signals code. Import
/// `package:signals_core/signals_core.dart` directly when a model
/// needs the wider upstream surface.
library;

export 'package:signals_core/signals_core.dart'
    show
        Computed,
        ComputedOptions,
        EffectCallback,
        EffectCleanup,
        EffectOptions,
        ReadonlySignal,
        ReadonlySignalOptions,
        Signal,
        SignalEffectException,
        SignalOptions,
        SignalsError,
        SignalsReadAfterDisposeError,
        SignalsWriteAfterDisposeError,
        batch,
        computed,
        effect,
        signal,
        untracked;

export 'src/hooks/async.dart' show AsyncSnapshot, ConnectionState, useFuture, useStream;
export 'src/hooks/controllers.dart'
    show
        useAnimationController,
        useFocusController,
        useListViewController,
        useTextAreaController,
        useWidgetScrollController;
export 'src/hooks/framework.dart'
    show Hook, HookState, SignalBuilder, SignalWidget, SignalWidgetBuilder, use, useContext;
export 'src/hooks/listenable.dart'
    show
        ValueEquality,
        useChangeNotifier,
        useListenable,
        useListenableSelector,
        useOnListenableChange,
        useValueListenable,
        useValueNotifier;
export 'src/hooks/primitives.dart'
    show
        Dispose,
        Effect,
        ObjectRef,
        Reducer,
        Store,
        useCallback,
        useDisposable,
        useEffect,
        useIsMounted,
        useMemoized,
        useOnDispose,
        usePrevious,
        useReducer,
        useRef,
        useState,
        useValueChanged;
export 'src/hooks/signals.dart' show useComputed, useSignal, useSignalEffect, useSignalValue;
export 'src/signal_value_builder.dart' show SignalValueBuilder, SignalValueWidgetBuilder;
