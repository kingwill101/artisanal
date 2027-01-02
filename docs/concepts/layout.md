# Layout

Terminal layouts use cells: width counts columns and height counts rows.
To build a dashboard, split the screen into a sidebar and a main pane,
then split the main pane into content and details.

Click the preview and press **→** to widen the sidebar. Press **2**,
then **→** twice. The lower detail panes get taller while the sidebar
keeps its width. Toggle **g** to remove the gaps between panes and **i**
to remove the outer margin. Press **r** to reset.

<ExampleEmbed category="tui" slug="layout-splits" />

## Frame areas

`FrameLayout.horizontal` divides a `FrameArea` into columns.
`FrameLayout.vertical` divides it into rows. Each returns a list of areas
in the order you specified. Pass any of them into another split to nest
panes, as the demo does with the main pane.

| Constraint | Use it for |
| --- | --- |
| `FrameLength(1)` | A header or footer that needs one row |
| `FramePercentage(30, min: 16, max: 48)` | A sidebar that scales within limits |
| `FrameFill()` | The space left after lengths and percentages |
| `FrameFill(2)` | Twice the share of a neighboring `FrameFill()` |

Insets reserve space around the outside. Gaps reserve space between
children. Percentages use the remaining space on that axis. For example,
an 83-column screen with a one-cell inset on each side and one gap leaves
80 columns. A 30% sidebar gets 24 columns and the main pane gets 56.

### Keep a footer at the bottom

This example splits the height into three rows of content. Resize the
terminal: the body reports its new dimensions while the header and footer
each keep one row. Press **q** to quit.

```dart run model=LayoutModel id=frame_layout
import 'package:artisanal/tui.dart';

class LayoutModel implements Model {
  const LayoutModel();

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    return switch (msg) {
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x71])) =>
        (this, Cmd.quit()),
      _ => (this, null),
    };
  }

  @override
  Object view() => FrameView(
    content: '',
    paint: (frame) {
      final rows = FrameLayout.vertical(
        frame.area,
        const [FrameLength(1), FrameFill(), FrameLength(1)],
        gap: 1,
        insets: const FrameInsets.all(1),
      );
      final body = rows[1];
      frame.write('Header', target: rows[0]);
      frame.write('Body: ${body.width} × ${body.height}', target: body);
      frame.write('Footer · q quits', target: rows[2]);
    },
  );
}

Future<void> main() async {
  await runProgram(const LayoutModel(), options: [.fullScreen()]);
}
```

At 24 rows, the two insets, two gaps, header and footer leave 18 rows
for the body. On a very small screen, drop gaps or hide a pane before
the content gets clipped. Use `frame.area.width` and `frame.area.height`
to make that decision inside `paint`.

For a dialog, use `area.centered(width: ..., height: ...)` to place it
within the available space. `area.inset(...)` gives you the inner area
for its contents.

## Widget layout

In a widget tree, parents pass size constraints to their children.
For the same header, body and footer, use a `Column` and put the body
inside `Expanded` so it gets the remaining height. See
[Predictable widget layout](widget_layout.md) for sizing rules and
[Layout Widgets](../guides/widgets.md#layout-widgets) for examples.

## Text in a box

`frame.write` clips text at the target's edge. If text should wrap,
set the width on a `Style` before rendering it. Allow for the border and
padding when sizing the box, then write the styled string to the pane.
