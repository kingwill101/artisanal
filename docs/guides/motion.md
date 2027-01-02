# Motion and animation


`SpringMotion` and `TransitionMotion` move a number toward a target, for
panels that slide, highlights that glide, and numbers that count up. Both
are clock-free: set where they go with `to(target)`, and advance them with
`update(Duration)` — typically from a `FrameTickMsg`. A spring keeps its
velocity when its target changes on the way, so it never jumps; a transition
takes a set time on a curve: `easeOut` by default, or `easeIn`, `easeInOut`,
`linear`, or a function of your own.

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

The model asks for frame ticks only while the spring is moving, so at rest
the app goes completely idle and draws only when something changes — the
same contract as upstream's `frame.animate()`, expressed through
`FrameTickModel.wantsFrameTicks`. The runtime checks that demand again
after each update.

[`frame_glide_demo.dart`](../../pkgs/artisanal/example/tui/frame_glide_demo.dart)
has a highlight that glides between rows, a panel that slides in and out on
a `TransitionMotion`, and both tickers stop scheduling frames as soon as
their motion settles. The motion demo ported alongside this guide lives at
`pkgs/artisanal/example/tui/motion_demo.dart`. For one-shot delays or
animation chains that stop on their own, `Cmd.tick` is the lighter tool;
see the [TEA guide](tui.md#command-system-cmd).

## Ticking a motion for you

`MotionTicker` connects a `Motion` to the frame loop: construct it with the
motion and an `fps` (60 by default), forward the ticks it asks for, and it
stops as soon as the motion settles. The glide demo composes one ticker per
motion; a model with several motions can instead implement
`FrameTickModel` once, as above, and advance each motion itself.

## A spinner

A spinner in a view is a frame of characters chosen by time. Bubbles ships
`SpinnerModel` with presets such as `Spinners.dot` — start its tick in
`init()` and forward messages to it:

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

While work runs, keep ticks coming (the spinner's own tick command does
this); when the work finishes, stop forwarding ticks and the spinner rests.

## Stream text

Store the whole reply and draw the part that elapsed time says is visible.
Drive the reveal with `Cmd.tick` or a `FrameTickModel` that returns `true`
while characters remain, and stop asking for frames when the last character
shows. There is no `frame.time` on the model; elapsed time is state you
accumulate from `FrameTickMsg.delta` (or from `Cmd.tick` timestamps), which
keeps the reveal deterministic in tests. For Markdown replies, reveal by
re-rendering the visible prefix with `markdownToAnsi` each frame.

## Update from a timer

State that changes outside the message loop — a socket, a file watch — is
announced by sending a message. A `Program` you construct yourself exposes
`send(...)`; inside a model, `Cmd.perform` runs async work and reports back
with `onSuccess`/`onError` messages, and `StreamCmd` subscribes to a stream
for continuous events:

```dart
StreamCmd(
  stream: socketMessages,
  onData: (data) => DataReceivedMsg(data),
  onError: (error, _) => StreamErrorMsg(error),
  onDone: () => StreamDoneMsg(),
)
```

Without frame demand, nothing redraws until a message arrives. That is the
default; reach for a ticker only while something is actually moving.

## Animation and games

With `.fps(n)` the runtime caps frame production at `n` frames a second
(1–120); each `FrameTickMsg` carries its `delta` since the previous tick.
For a game that must simulate at a fixed rate regardless of frame rate, use
`FixedStep` — see [Games](games.md#a-fixed-step). The glide and particle
demos run at 60 fps through `FrameTickModel` demand rather than a global
`fps`, so they idle at rest.

A game also needs to know which keys are down. There is no `heldKeys`
query on the frame; honest limit: track it in the model. Terminals with the
kitty keyboard protocol report key releases (`Key.isRelease`), and the game
demos renew a short hold window on key repeat for terminals that never
report a release — see `game_model.dart` in the examples and the
[input concept](../concepts/input.md#held-keys).
