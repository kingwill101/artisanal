# Rendering model


An Artisanal app redraws its whole screen from model state. `Program` calls
`view()` for each frame, routes messages to `update()`, and hands the result
to the renderer. You do not keep a terminal cursor or patch a cell by hand.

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

`view()` may return three shapes, all rendered through the same diffing
renderer:

| Return value     | Choose it when                                                                 |
| ---------------- | ------------------------------------------------------------------------------ |
| `String`         | The screen is one styled document, or vertically composed bubbles              |
| `View`           | One string, plus cursor, title, progress, or terminal-mode metadata            |
| `FrameView`      | Independently placed panes, clipping, or overlays — see [Layout](layout.md)   |

## When frames are drawn

By default the app draws when something changes: a message processed by
`update`, a resize, or a command such as `Cmd.repaint()`. A model that
needs periodic frames implements `FrameTickModel` and returns `true` from
`wantsFrameTicks` while it is animating; the runtime then sends
`FrameTickMsg` (with its `delta`) and rechecks demand after each update, so
an idle app stops drawing on its own. `.fps(n)` instead caps frame
production at `n` per second whether or not anything changed — the right
tool for a game or shader, the wrong one for a form. One-shot delays use
`Cmd.tick`.

A burst of input arriving in one read is delivered as individual messages
in order; the runtime may coalesce rendering between them when a run of
messages only moves a cursor, selection, or viewport, so ten arrow keys
scroll ten rows and draw once. There is no per-frame object carrying
`time`, `delta`, or `fps` fields for a view to read: elapsed time is state
the model accumulates from `FrameTickMsg.delta`, and delivered-FPS metrics
arrive as `RenderMetricsMsg` for models that want them.

## The renderer

With the Ultraviolet renderer enabled (the default on real terminals),
`Program` turns each view into a cell buffer, compares it with the previous
frame, and writes only the changed cells inside synchronized output, so
the terminal never shows half a frame. `FrameView` does not change that
contract: each `frame.write` parses its styled string into cells, and the
diff still runs on the completed buffer.

The lower-level path is Ultraviolet itself: build a `Buffer` or `Canvas`,
paint cells with `setCell`, and present it with a `UvTerminalRenderer` when
you are integrating your own loop. For embedding an Artisanal program in
another host (browser terminal, GUI widget, socket), `ProgramHost.bridge`
wraps a `TerminalBridge` the same way `ProgramHost.stdio` wraps a real
terminal — see the [TEA guide](../guides/tui.md#program-hosts).

Use `runProgram` unless you need to control the terminal loop yourself. It
combines input decoding, focus-friendly widget hosting, rendering, and
cleanup, and returns the final model when the program exits.
