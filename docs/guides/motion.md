# Motion and animation

Move things with springs and transitions, draw a spinner or streaming text,
update from timers and sockets, and pace it all with frame ticks that stop
when the motion settles.

On the motion demo below:

1. Balls bounce around the left stage on their own — no input needed.
2. Arrow keys or `W`/`A`/`S`/`D` move the white player square; click a
   spot on the stage to teleport it there.
3. Watch the footer: a measured-fps meter plus a sparkline of recent frame
   times. The model implements `FrameTickModel` and keeps requesting
   ticks; `.fps(60)` sets the rate of those automatic ticks, and the meter
   shows what the terminal actually delivered — at or below 60.
4. `q` or `Ctrl+C` quits.

<ExampleEmbed category="tui" slug="motion" />

From the repo root: `dart run pkgs/artisanal/example/tui/motion_demo.dart`.
While anything moves the model keeps requesting ticks; the rest of this
page is how that contract works, and how to stop asking once it settles.

## Springs and transitions

`SpringMotion` (damped spring; keeps its velocity when retargeted, so it
never jumps) and `TransitionMotion` (fixed duration on an easing curve —
`easeOut` by default, or `easeIn`, `easeInOut`, `linear`, or your own
function) both implement `Motion`: `to(target)` sets the destination,
`update(Duration)` advances the simulation and reports whether it is still
moving, `value` reads the current position. Neither reads a clock; you
supply every delta, typically from `FrameTickMsg`.

```dart run model=PanelModel id=motion_panel
import 'package:artisanal/tui.dart';

class PanelModel implements Model, FrameTickModel {
  PanelModel() : _spring = SpringMotion();

  final SpringMotion _spring;

  @override
  bool get wantsFrameTicks => _spring.moving;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg case FrameTickMsg(:final delta)) {
      _spring.update(delta);
      return (this, null);
    }
    return switch (msg) {
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x71])) => (this, Cmd.quit()),
      KeyMsg() => _toggle(),
      _ => (this, null),
    };
  }

  (Model, Cmd?) _toggle() {
    _spring.to(_spring.target == 0 ? 1 : 0);
    return (this, null);
  }

  @override
  String view() {
    final width = (_spring.value * 30).round().clamp(0, 30);
    return '${'#' * width}\nPress any key to slide, q to quit\n';
  }
}

Future<void> main() async {
  await runProgram(PanelModel(), options: [.fullScreen()]);
}
```

Run it and press any key — the bar slides with spring overshoot, settles,
and the app goes idle: `wantsFrameTicks` returns `false` at rest, the
runtime stops sending ticks, and nothing redraws until the next key. The
runtime rechecks that demand after every update, so a motion that starts
mid-frame begins ticking on the next frame. `MotionTicker` packages the
same loop for a single motion (construct with the motion and an `fps`,
forward its ticks; it stops itself at rest) — the glide demo composes one
ticker per motion:

```sh
dart run pkgs/artisanal/example/tui/frame_glide_demo.dart   # arrows glide the highlight, Enter toggles the panel
```

For one-shot delays or animation chains that stop on their own, `Cmd.tick`
is the lighter tool; see the [TEA guide](tui.md#command-system-cmd).

## A spinner

A spinner is a frame of characters chosen by elapsed time. Bubbles ships
`SpinnerModel` with presets such as `Spinners.dot`: start its tick in
`init()`, forward messages to it, and stop forwarding ticks when the work
finishes so it rests.

```dart
var spinner = SpinnerModel(spinner: Spinners.dot);

@override
Cmd? init() => spinner.tick();

@override
(Model, Cmd?) update(Msg msg) {
  final (next, cmd) = spinner.update(msg);
  spinner = next;
  return (this, cmd);
}
```

## Stream text

Store the whole reply and reveal only the prefix your elapsed time covers:
advance a character count from tick deltas, stop requesting ticks when the
last character shows, and keep a cursor glyph visible while more remains.
Elapsed time is state you accumulate from `FrameTickMsg.delta` — there is
no frame-time field on the view — which keeps the reveal deterministic in
tests.

Then watch a Markdown answer stream in, word by word (whole table rows at
a time), into a stick-to-end viewport. It rests five seconds when finished,
then loops. While it streams: `Space` pauses, `r` restarts, `↑`/`↓` scroll
the viewport, `q` quits.

<ExampleEmbed category="tui" slug="tui-markdown" />

From the repo root: `dart run pkgs/artisanal/example/tui/markdown_demo.dart`.
Swap the reveal source for a socket or process stream and the same loop
becomes a live answer view — render the visible prefix with
`markdownToAnsi` each frame so partial Markdown never breaks the layout.

## Update from a timer

State that changes outside the message loop — a socket, a file watch — is
announced by sending a message. A `Program` you construct exposes
`send(...)`; inside a model, `Cmd.perform` runs async work and reports back
with success/error messages, and `StreamCmd` subscribes to a stream for
continuous events:

```dart
StreamCmd(
  stream: socketMessages,
  onData: (data) => DataReceivedMsg(data),
  onError: (error, _) => StreamErrorMsg(error),
  onDone: () => StreamDoneMsg(),
)
```

Without frame demand, nothing redraws until a message arrives. That is the
default; ask for ticks only while something is actually moving.

## Animation and games

Automatic ticks run only while the model implements `FrameTickModel` and
`wantsFrameTicks` returns `true`; `.fps(n)` then sets their rate (1–120 per
second), and each `FrameTickMsg` carries the `delta` since the previous
tick. `.fps` alone never starts a timer — without tick demand, frames
happen only on messages. For a game that must simulate at a fixed rate
regardless of frame rate, use `FixedStep` — see
[Games](games.md#a-fixed-step). Drop demand when the motion can rest: the
motion demo above requests ticks continuously, so its meter climbs toward
the 60/s tick rate while balls bounce, and the glide demo goes fully idle
at rest.

Held keys have no query on the view. Track them in the model: kitty-protocol
terminals report releases (`Key.isRelease`) so you can set/clear held state
directly; other terminals never report a release, so renew a short hold
window on each press/repeat and expire it on ticks — the pattern in
`game_model.dart` and the [input behavior doc](../behaviors/input.md).
