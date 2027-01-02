# Test widget apps

Widget tests run through the same message and rendering pipeline as a real app.
You can mount a widget, send keyboard or mouse input, inspect the rendered
terminal, and reproduce tricky resize or flicker bugs without opening an
interactive session.

## Start with WidgetTester

The `WidgetTester` is the primary tool for testing widgets. It is designed to feel familiar to Flutter developers while adapting to the terminal environment.

### What it can do

- **Production Pipeline**: Unlike simple state-to-view tests, `WidgetTester` runs a real `Program` with a mock terminal. Every event follows the full path: `send(msg) -> update(msg) -> view() -> render()`.
- **Deterministic Frames**: Capture snapshots of the rendered view after each message or pump.
- **Input Simulation**: Send keys, paste text, simulate mouse clicks, and drag gestures.
- **Render-Tree Hit Testing**: Interact with widgets using their actual coordinates on the terminal screen.

### Basic Usage

Use the `testWidgets` helper to manage the tester lifecycle:

```dart
void main() {
  testWidgets('increments counter on tap', (tester) async {
    // Mount the widget
    await tester.pumpWidget(MyCounterWidget());

    // Assert on initial state
    expect(tester.find.text('Count: 0'), isTrue);

    // Find and tap a widget by its text content
    tester.tap(tester.find.textLocation('Increment'));

    // Assert on updated state
    expect(tester.find.text('Count: 1'), isTrue);
  });
}
```

### Finding Widgets

The `tester.find` helper provides several ways to locate elements:
- `find.text('hello')`: Check if text is visible.
- `find.textLocation('button')`: Get coordinates for tapping.
- `find.byType<MyWidget>()`: Find by widget class.
- `find.byKey(MyKey)`: Find by explicit widget key.

## Internal stress tooling

Fuzz/storm/gauntlet/flicker/harness-artifact helpers exist in this
repository under `pkgs/artisanal_widgets/lib/src/widgets/testing/` for
internal robustness checks (see `test/harness_test.dart`). They are **not**
exported by `package:artisanal_widgets/testing.dart` in 1.0.0 and carry no
API stability promise; import them via `src/...` paths only if you are
working inside this repository.

## Deterministic Testing Helpers

- **`ManualClock`**: Control time for animation tests. Use `tester.advanceAnimation(controllerId, clock, delta: Duration(...))` to precisely step through frames.
- **`pumpAndSettle`**: Pump until the rendered view stops changing (throws on timeout, e.g. for indefinitely repeating animations unless animations are disabled via `WidgetTester(disableAnimations: true)`).
