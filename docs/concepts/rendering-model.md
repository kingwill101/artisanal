# Rendering model

Your model describes the whole screen in `view()`. The renderer compares
that screen with the previous frame and decides what to write to the
terminal. A change to one number can take just a few bytes.

Click the preview and press **Space** to pause. Bright cells show recent
changes in a 32 × 6 buffer. The byte count shows how much output the
renderer produced for its latest update, and the chart shows recent
counts. Press **Space** again to watch the trails advance.

<ExampleEmbed category="tui" slug="rendering" />

The demo sends the buffer to a second renderer that writes to a
`StringBuffer`. It counts the UTF-8 bytes of that output, including
terminal control sequences. The count excludes the chart and labels
you see around the buffer.

## From a key to a frame

Press **↑** in this counter. `update` returns a new model with a larger
count. `view()` builds both lines again, even though only the number
changed. Press **q** to quit.

```dart run model=RenderModel id=render_loop
import 'package:artisanal/tui.dart';

class RenderModel implements Model {
  const RenderModel({this.count = 0});

  final int count;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    return switch (msg) {
      KeyMsg(key: Key(isRelease: true)) => (this, null),
      KeyMsg(key: Key(type: KeyType.up)) =>
        (RenderModel(count: count + 1), null),
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x71])) =>
        (this, Cmd.quit()),
      _ => (this, null),
    };
  }

  @override
  String view() => 'Count: $count\nPress up to count, q to quit\n';
}

Future<void> main() async {
  await runProgram(const RenderModel());
}
```

Choose the simplest return value that describes your screen:

| Return value | Use it for |
| --- | --- |
| `String` | Styled text or [bubbles](components.md#bubbles) arranged in lines |
| `View` | Text with cursor position, window title or terminal modes |
| `FrameView` | [Positioned panes](layout.md#frame-areas), clipping and overlays |

## When frames are drawn

The counter needs no timer. Input and resize messages drive updates.
When several keys arrive together, the runtime can process them in order
before drawing a single frame. Change state in `update` so every key
counts even when the user sees only the final result.

For animation, implement `FrameTickModel` and return `true` from
`wantsFrameTicks` while the animation runs. Use `FrameTickMsg.delta` to
advance by elapsed time. The demo accumulates about 100 ms between
buffer updates and returns `false` from `wantsFrameTicks` while paused.
For a single delay, such as clearing a status message, use `Cmd.tick`.

## The renderer

Ultraviolet converts the view into cells and compares the completed
buffer with the last frame. Each `frame.write` paints into that buffer,
so you can draw a pane and then overlay a dialog before the renderer
sends any output. On terminals that support synchronized output, the
terminal can present the changes together.

Use `runProgram` for a terminal app. To embed the same model in a browser
or GUI, connect a `TerminalBridge` through `ProgramHost.bridge`. See
[Program Hosts](../guides/tui.md#program-hosts) for the host setup.
