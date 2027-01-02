# Performance

Each frame is rebuilt from scratch by `view()`, then diffed against the
last one — so cost lives in what you format, not what you draw. The demo
below shows the diff's byte count live; the benchmarks after it measure
your own app.

Watch the first line of the demo below, `Terminal diff N bytes` — how many
terminal bytes each tick's frame actually wrote:

1. Leave it alone. Bright cells (`█`) spread and decay each tick; the byte
   count jumps while the pattern changes, and the sparkline under the grid
   records the last 32 frames.
2. Press any key. The footer flips to `Press a key to resume` and the
   count and sparkline freeze: no frames are drawn and no bytes written
   while the model is not asking for ticks.
3. Press a key again to resume ticking.

<ExampleEmbed category="tui" slug="rendering" />

From the repo root: `dart run pkgs/artisanal/example/tui/rendering_demo.dart`.

## What a frame costs

With the Ultraviolet renderer (the default on real terminals), the
completed buffer is compared with the previous frame and only changed
cells are written, inside synchronized output so the terminal never shows
half a frame. A keystroke that moves a cursor sends a few bytes; a frame
where every row scrolls sends roughly the screen. So:

- Format only what is on screen. A million-row list that formats a million
  rows per frame is slow for a reason that has nothing to do with the
  renderer — see [Long lists](long-lists.md), which formats only the
  visible window.
- `FrameView` positions already-styled strings; each `frame.write` still
  parses its string into cells. Positioned panes replace manual joining
  and clipping — they are not by themselves a cheaper frame.
- Draw with the built-in parts (`Style`, bubbles, reused `drawShader`
  cell templates) instead of rebuilding cell state per frame.

## Ask for frames only while something moves

A model with no tick demand redraws only on messages. `FrameTickModel`
demand stops at rest (see [Motion](motion.md)), and `MotionTicker` stops
itself when its motion settles. `.fps(n)` by itself starts nothing: the
automatic tick timer runs only while a `FrameTickModel` returns `true`
from `wantsFrameTicks`, and `.fps` then sets that timer's rate — which is
why a continuously animating shader keeps demand on, and a form never
asks. Filter input you do not consume (hover motion, say)
with a program filter before it reaches `update`.

## Measure it

Run the renderer-diff benchmark for the numbers behind the embed above:

```sh
dart run pkgs/ultraviolet/benchmark/renderer_diff.dart
```

It prints one line per phase over a 200×80 buffer — full-buffer writes
(worst case), incremental patches (the common case), style-heavy updates,
and scroll patterns — and finishes with `Total rendered: N bytes`.

For reference-grade numbers across renderer, buffer writes, Unicode width,
and input decoding, run the full Ultraviolet baseline from the repo root:

```sh
task benchmark-uv
```

It compiles an AOT harness and reports medians with p95, spread, and
machine/git metadata in JSON, so runs compare across machines and commits.

Live, in a running app, turn on the diagnostics overlay and watch frame
times while you use it:

```dart
final program = Program(
  const DashboardModel(),
  options: [
    .diagnostics(ProgramDiagnosticsOptions(initiallyVisible: true)),
  ],
);
```

Press **F12** to toggle the overlay at runtime; it shows FPS and render
durations for TEA models and widget apps alike. If frames stay over budget,
opt into degradation instead of dropping work silently:

```dart
final program = Program(
  const DashboardModel(),
  options: [
    .renderBudget(
      RenderBudgetOptions(
        enabled: true,
        overBudgetFrames: 3,
        recoveryFrames: 8,
        maxLevel: DegradationLevel.essentialOnly,
      ),
    ),
  ],
);
```

After three consecutive over-budget frames the runtime swaps a `View`'s
content to its simpler degradation stages and recovers toward full fidelity
after eight frames back within budget — see the
[TEA guide](tui.md#budget-aware-degradation).

## A working checklist

1. Idle test: leave the app alone. If it keeps redrawing, something is
   requesting ticks it does not need.
2. Keystroke test: type one character in the worst screen. The bytes sent
   should be closer to the cursor move than to the full screen — the
   rendering embed above shows the diff doing exactly this.
3. Big-input test: jump to the last row of your longest list. If the frame
   hitches, you are formatting or scanning more than the window.
4. Sustained test: run a showcase that animates continuously (shader,
   fluid) ticking at its `.fps(60)` rate and confirm the diagnostics
   overlay stays flat.
