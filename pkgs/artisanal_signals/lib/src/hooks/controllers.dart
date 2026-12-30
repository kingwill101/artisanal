import 'package:artisanal_widgets/widgets.dart'
    show
        AnimationController,
        FocusController,
        ListViewController,
        TextAreaController,
        WidgetScrollController;

import 'primitives.dart' show useDisposable;

/// Owns a [TextAreaController] for the host's lifetime.
TextAreaController useTextAreaController({String? initialText}) =>
    useDisposable<TextAreaController>(
      () => TextAreaController(text: initialText),
    );

/// Owns a [WidgetScrollController] for the host's lifetime.
WidgetScrollController useWidgetScrollController({int initialOffset = 0}) =>
    useDisposable<WidgetScrollController>(
      () => WidgetScrollController(initialOffset: initialOffset),
      [initialOffset],
    );

/// Owns a [ListViewController] for the host's lifetime.
ListViewController useListViewController() =>
    useDisposable<ListViewController>(() => ListViewController());

/// Owns a [FocusController] for the host's lifetime.
FocusController useFocusController() =>
    useDisposable<FocusController>(() => FocusController());

/// Owns an [AnimationController] for the host's lifetime.
/// Callers drive it from effects or input callbacks
/// (`forward()`, `repeat()`, …) and typically pair it with
/// `AnimatedBuilder` or `useListenable`.
AnimationController useAnimationController({
  double? value,
  Duration? duration,
  Duration? reverseDuration,
  double lowerBound = 0.0,
  double upperBound = 1.0,
  int fps = 30,
}) => useDisposable<AnimationController>(
  () => AnimationController(
    value: value,
    duration: duration,
    reverseDuration: reverseDuration,
    lowerBound: lowerBound,
    upperBound: upperBound,
    fps: fps,
  ),
  [value, duration, reverseDuration, lowerBound, upperBound, fps],
);
