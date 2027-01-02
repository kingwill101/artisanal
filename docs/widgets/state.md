# State and builders

Start with the smallest part of the screen that needs to change. A queue
counter needs a new number when a job arrives. Its label and button can
stay where they are.

## Rebuild a single value

Click **Add job** a few times. The button changes a `ValueNotifier<int>`.
`ValueListenableBuilder` listens to it and passes the current count to
the builder, so the button never needs to find the label.

```dart run widget=buildDemo id=job_count
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

ArtisanalApp buildDemo() {
  final jobs = ValueNotifier<int>(0);
  return ArtisanalApp(
    home: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ValueListenableBuilder<int>(
          valueListenable: jobs,
          builder: (context, count, child) => Text('Queued: $count'),
        ),
        Button(label: 'Add job', onPressed: () {
          jobs.value++;
          return null;
        }),
      ],
    ),
  );
}

Future<void> main() async => runWidgetApp(buildDemo());
```

Use `ListenableBuilder` when the source signals a change but you need
to read several fields yourself. For motion, `AnimatedBuilder` listens
to an animation; read the animation's value inside the builder. All three
let you pass a `child` that stays the same between updates.

Keep the notifier outside `build` so it survives rebuilds. If a
`StatefulWidget` owns it, create it in its `State` and dispose it when
the state is removed. A `StatelessWidget` works when its inputs come
entirely from its parent or the surrounding context.

## Wait for a result

Restart the preview to see **Checking queue…** change to **3 jobs ready**.
`FutureBuilder` takes one future and supplies a snapshot as it completes.
Creating the future in `buildDemo` keeps a repaint from starting a new check.

```dart run widget=buildDemo id=check_queue
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

ArtisanalApp buildDemo() {
  final pending = Future<int>.delayed(const Duration(seconds: 2), () => 3);
  return ArtisanalApp(
    home: FutureBuilder<int>(
      future: pending,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return TUIErrorWidget(message: 'Queue unavailable');
        }
        if (!snapshot.hasData) return Text('Checking queue…');
        return Text('${snapshot.data} jobs ready');
      },
    ),
  );
}

Future<void> main() async => runWidgetApp(buildDemo());
```

For a queue that reports every change, pass its stream to `StreamBuilder`
instead. Give it `initialData` only if you know the starting count. A
missing first reading and an empty queue are different states.

## Read the surrounding screen

`ArtisanalApp(home: ...)` sets up a screen with navigation. Use `child:`
instead for a complete tree that already owns its navigation. `WidgetApp`
is the lower-level host if you want to assemble those services yourself.

| Question | Where to look |
| --- | --- |
| Which colors should this label use? | `ThemeScope.of(context)` reads the nearest theme. Use `Builder` inside a new scope to get a context below it. |
| How wide is the terminal? | `MediaQuery.of(context).width` gives the viewport width in cells. |
| How much space does this pane have? | `LayoutBuilder` receives the parent's constraints. A narrow sidebar can live in a wide terminal. |
| Should this transition run? | Check `MediaQuery.disableAnimationsOf(context)`. Wrap a subtree in `MotionScope(enabled: false, child: ...)` to request reduced motion there. |

To share your own data, extend `InheritedWidget` and implement
`updateShouldNotify` for changes descendants care about. For fixed,
already-rendered content, `StaticWidget` wraps a string or view directly.

## Inspect a running app

Press **Space** to increment the counter and log its value. Press **w**
to add a warning, then **c** to clear the log.

<ExampleEmbed category="widgets" slug="debug_console" />

Pass a `DebugConsoleController` to `ArtisanalApp` and use
`DebugConsoleScope.of(context)` to write to it from a descendant.
`DebugConsole` displays the log in a pane; `DebugConsoleHost` adds a
toggleable console over a subtree.

- **Slow frames:** `PerformanceOverlay` shows timing. Use `DebugOverlay`
  for more detail. Both can read runtime measurements from
  `RenderMetricsProvider`. `Budgeted` marks the priority of a subtree
  so decorative content can yield before essential controls.
- **Error handling:** `TUIErrorWidget` displays a failure. In a test,
  `ErrorThrowingWidget` deliberately throws during build so you can
  exercise the fallback.
- **Development reloads:** `ReloadHost` runs its builder again when its
  controller reloads. Get that controller through `ReloadScope.of(context)`.
  Use `reload()` to preserve compatible state or `restart()` to remount.

Next: [size a pane](layout.md) or [wire up a control](controls.md).
