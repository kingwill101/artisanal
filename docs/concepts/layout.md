# Layout


Every drawing surface in Artisanal is measured in terminal cells. A TEA
`view()` that returns a `FrameView` paints into positioned areas; a widget
screen lays out `Row`/`Column` children under constraints. This page covers
the frame-area arithmetic both share, and points at the widget layout rules
in [Predictable widget layout](widget_layout.md).

## Frame areas

`FrameLayout.horizontal` and `FrameLayout.vertical` are pure functions from
one `FrameArea` to child areas. They create no retained tree and own no
state. Each part is a constraint:

- `FrameLength(cells, {grow, min, max})` — a fixed size;
- `FramePercentage(percent, {grow, min, max})` — a percentage of the
  gap-adjusted space;
- `FrameFill(flex)` or `FrameFill.bounded(flex:, min:, max:)` — a weighted
  share of what remains.

Gaps are removed first, then fixed lengths and percentages resolve against
that axis and fills divide what remains. `grow` adds a weighted share on
top of a length or percentage, and `min`/`max` clamp each part. If parts
overflow the viewport, the last parts shrink first, clamped to their minima
and to the viewport. Ultraviolet's `splitRect` and `SplitSize` expose the
same allocation directly on `Rectangle` geometry.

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
      frame.write('Header', target: rows[0]);
      frame.write('Body', target: rows[1]);
      frame.write('Footer', target: rows[2]);
    },
  );
}

Future<void> main() async {
  await runProgram(const LayoutModel(), options: [.fullScreen()]);
}
```

`area.inset(...)` derives an inner content region and `area.centered(width:,
height:)` returns a bounded rect in the middle — where a dialog goes. Both
clamp to the source area. Select a responsive arrangement in the view by
branching on `frame.area.width`, and remember that `frame.write` clips at
the target's edge and never splits a wide character.

## Widget layout

Widgets follow the Flutter-shaped rules instead: a child requests a size,
the parent's constraints clamp it, and the allocated size is what children
are laid out and painted in. `Row`, `Column`, `Expanded`/`Flexible`,
`Container`, `Stack` with `Positioned`, and `Wrap` are the layout
primitives; the full rules — including why a 40-cell request under a
28-cell maximum leaves 24 cells for the child once padding and border are
counted — are in [Predictable widget layout](widget_layout.md) and the
[widget guide](../guides/widgets.md#layout-widgets).

## Text in a box

`Style` is the box model for a single styled string: padding, borders,
width, and alignment compose before the text is measured, and soft-wrapping
happens inside the border and padding so the box stays rectangular. That is
the equivalent of drawing a border around a rect and writing inside the
returned inner rect: build the panel as one styled string and place it with
`frame.write(..., target: pane)`.
