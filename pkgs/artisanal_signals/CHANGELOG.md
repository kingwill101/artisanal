# Changelog

## 1.0.0-dev.1 - 2027-01-02

- Coordinated prerelease bump to the 1.0.0-dev.1 line alongside
  `artisanal`, `ultraviolet`, and `artisanal_widgets` for the 1.0 WIP
  release train. No API changes in this package.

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
