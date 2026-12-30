# Changelog

## 0.1.0

- Initial release: `SignalWidget`/`SignalBuilder` hook runtime with
  lifecycle hooks (`useState`, `useEffect`, `useMemoized`,
  `useCallback`, `useRef`, `usePrevious`, `useValueChanged`,
  `useReducer`, `useDisposable`, `useOnDispose`, `useIsMounted`,
  `useContext`), listenable hooks (`useListenable`,
  `useValueListenable`, `useListenableSelector`, `useValueNotifier`,
  `useChangeNotifier`, `useOnListenableChange`), async hooks
  (`useFuture`, `useStream`), Artisanal controller hooks
  (`useTextAreaController`, `useWidgetScrollController`,
  `useListViewController`, `useFocusController`,
  `useAnimationController`), signal hooks (`useSignal`,
  `useComputed`, `useSignalValue`, `useSignalEffect`,
  `SignalValueBuilder`), and re-exported `signals_core` primitives.
