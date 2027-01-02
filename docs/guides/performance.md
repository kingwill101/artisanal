# Performance


Honest limit first: the upstream numbers (scriptc vs Node.js start times,
frame costs, resident memory, binary size) do not transfer to Artisanal,
which is a Dart program — there is no scriptc or Node.js column to measure.
What does transfer is the model behind them, and the tools to measure your
own app on your own machine.

## How a frame is paid for

Every frame is produced from scratch by `view()` — a `String`, a `View`, or
a `FrameView` — and, with the Ultraviolet renderer enabled (the default for
real terminals), the completed cell buffer is compared with the previous
frame and only changed cells are written to the terminal, inside
synchronized output so the terminal never shows half a frame. A keystroke
that moves a cursor therefore sends a few bytes; a frame where every row
scrolls sends roughly the screen. The cost you control is frame
*construction*: formatting a million rows costs a million rows, which is why
[Long lists](long-lists.md) formats only the visible window and the million
demo generates rows by index.

`FrameView` positions already-styled strings; each `frame.write` still
parses its string into cells, so positioned regions are not by themselves a
guarantee of lower frame cost. They pay off when they replace manual string
joining and clipping, not as a rendering shortcut.

## Measure your app

- Startup: `dart run tool/startup_benchmark.dart --json=build/benchmarks/demo-startup.json`
  measures time to first frame for the demo kernels.
- Renderer microbenchmarks: `task benchmark-uv` runs the Ultraviolet
  benchmark suite (cell diff, encoding, layout splits).
- Live, in a running app: press **F12** for the diagnostics overlay
  (`ProgramOption.diagnostics`), which shows FPS, frame times, and render
  durations for TEA models and widget apps alike; `RenderMetricsMsg`
  carries the same numbers to a model that wants to react to them.
- Sustained slow frames: opt into budget-aware degradation with
  `.renderBudget(...)`, which steps a `View` through simpler content stages
  while frames stay over budget and recovers when they fit again. See the
  [TEA guide](tui.md#budget-aware-degradation).

```dart
final program = Program(
  const DashboardModel(),
  options: [
    .diagnostics(ProgramDiagnosticsOptions(initiallyVisible: true)),
    .renderBudget(
      RenderBudgetOptions(enabled: true, overBudgetFrames: 3, recoveryFrames: 8),
    ),
  ],
);
```

## Keep the hot path small

The habits that matter are the same ones the upstream numbers reward:

- Format only what is on screen; generate or filter the rest lazily.
- Draw with the built-in parts (`Style`, bubbles, `drawShader` templates
  reused across frames) instead of rebuilding cell-by-cell state per frame.
- Ask for frames only while something moves: `FrameTickModel` demand and
  `MotionTicker` stop at rest, and a model with no demand redraws only on
  messages. A global `.fps(60)` draws whether anything changed or not.
- Filter noisy input you do not consume (for example hover motion) with a
  program filter or interceptor before it reaches `update`.

There are no allocation-count gates in CI for keypress/drag/frame paths to
copy here; if a path regresses, the diagnostics overlay and the Ultraviolet
benchmarks are where the regression shows up first.
