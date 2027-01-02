# Layout and panels

Measure width in terminal columns and height in rows. Start with the space
the parent offers, then decide which children need a fixed size and which
can give up space. For the rules at the root of the screen, see
[Predictable widget layout](../concepts/widget_layout.md).

## Rows, columns and flexible space

`Row` lays children left to right. `Column` lays them top to bottom. Both
are versions of `Flex`; use `Flex(direction: ...)` when the direction can
change. `gap` separates siblings without adding space at the edges.

In this build summary, the job name gets the space left after the status
and gap. In a local copy, change both widths from `32` to `22`. The name
should shorten while the status stays visible.

```dart run widget=buildDemo id=layout_build_summary
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

ArtisanalApp buildDemo() => ArtisanalApp(
  title: 'Build summary',
  home: Column(
    children: [
      SizedBox(height: 3),
      Row(
        width: 32,
        gap: 1,
        children: [
          Expanded(
            child: Text(
              'Run integration tests on Linux',
              softWrap: false,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text('Passed'),
        ],
      ),
      Divider(width: 32),
      Text('3 jobs completed'),
    ],
  ),
);

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

Put `Expanded` and `Flexible` directly in the flex children. Both divide
the remaining space by `flex` weight. `Expanded` fills its share;
`Flexible` lets a short child use less. Give the flex a finite width
or height on its main axis so there's space to divide.

- `mainAxisSize` defaults to `MainAxisSize.min`. Use `max` to take the
  available extent. `mainAxisAlignment` distributes spare space along the
  row or column; `crossAxisAlignment` lines up children across it.
- `HBox` and `VBox` are shortcuts with an `align` argument. `HBox` starts
  with a one-column gap; `VBox` has no gap by default.
- `Spacer(size: 4, fill: '.')` prints four dots. `Spacer(flex: 1)` takes
  a share of free space instead. For a fixed vertical gap use `SizedBox(height: 1)`.

## Wrapping and dividers

Use `Wrap` for tags that should move intact to the next line. `spacing`
separates items in a run; `runSpacing` separates runs. Give a horizontal
wrap a bounded width so it knows when to break. With `Axis.vertical`,
the height determines when to start a new column.

Use `Divider(width: 24)` between rows and `VerticalDivider(height: 1)`
between short labels in a row. Both accept `char` and `style`. Their
defaults are 40 columns and 3 rows, so set the length to suit the content.

Compare the gaps between wrapped items with the repeated fill characters
in the spacer example. Press **q** to quit.

<ExampleEmbed category="widgets" slug="wrap_divider" />

## Sizing and alignment

| When you need… | Use |
| --- | --- |
| A specific footprint | `SizedBox(width: 20, height: 3)`, subject to the parent's constraints. Omit `child` to reserve space. `SizedBox.square` sets both dimensions; `SizedBox.shrink` requests zero. |
| A range of acceptable sizes | `ConstrainedBox(constraints: BoxConstraints(minWidth: 12, maxWidth: 32), child: ...)`. |
| A fallback limit in an unbounded direction | `LimitedBox`. Its maximum on an axis only applies when the parent supplies no finite maximum there. |
| A child with no extra sizing rules | `ShrinkWrap` passes the child through. It doesn't undo tight constraints from an ancestor. |
| Space around content | `Padding` with `EdgeInsets.all`, `EdgeInsets.symmetric` or `EdgeInsets.only`. |
| Placement inside spare space | `Align(alignment: Alignment.centerRight, child: ...)` or `Center` for both axes. Give the box more room than the child for alignment to be visible. |

`OverflowBox` changes the constraints seen by its child without asking the
parent for the same space. `SizedOverflowBox` instead requests a specific
`requestedSize` for itself while passing the parent constraints to the
child. To show only part of the result, use `ClipRect`: `top: 2, height: 3`
skips the first two rows and shows the next three.

## Stacks and visibility

`Stack` paints later children over earlier ones. Use `alignment` for
unpositioned children and `Positioned` for offsets from particular edges.
Give a stack explicit dimensions if all its children are positioned.

Here the time stays against the right edge even when the label changes.
In a local copy, increase the stack's `width` to move the time without
changing its inset.

```dart run widget=buildDemo id=layout_stack_time
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

ArtisanalApp buildDemo() => ArtisanalApp(
  title: 'Last sync',
  home: Center(
    child: Card(
      child: Stack(
        width: 28,
        height: 2,
        children: [
          Text('Last sync'),
          Positioned(right: 0, top: 0, child: Text('09:42')),
          Positioned(left: 0, bottom: 0, child: Text('All files saved')),
        ],
      ),
    ),
  ),
);

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

`Stack` only supports `Overflow.clip`. Use an `Overlay` for a menu that
must extend beyond the stack. Wrap a decorative layer in `IgnorePointer`
to let pointer hits reach the content below it. `Zone` wraps a child with
an optional `zoneId` without adding a visible border.

`Visibility(visible: false, ...)` substitutes `replacement` or removes
the child from layout. Supply a `SizedBox` as the replacement to keep a
slot open. `Opacity` changes the rendered text: zero produces empty output,
values between zero and one use terminal dimming, and one leaves it alone.

Press **v** to toggle visibility and **o** to cycle opacity. Compare what
happens to the layers underneath. Press **q** to quit.

<ExampleEmbed category="widgets" slug="stack" />

## Containers and panels

Use `ColoredBox` for a solid background. `DecoratedBox` paints a
`BoxDecoration` behind or in front of a child. Choose `Container` when
you also need sizing, alignment or spacing: `padding` sits inside the
decoration, `margin` outside it.

- `Frame` groups a child with optional border, colors and spacing. Explicit
  properties override the corresponding settings from `style`.
- `Card` starts with a rounded border, the theme's surface color and one
  cell of padding on every side.
- `PanelBox` adds a header when you supply a `title` or `actions`. Use
  `titleStyle` and `bodyStyle` to distinguish the two.
- `AccentPanel` marks a callout with a stripe on the left or right. Use
  `side`, `accentColor` and `accentChar` to distinguish it from a full
  frame. Include a text label so color isn't the only cue.

Compare the borders, padding and headers around the same kinds of content.
Press **q** to quit.

<ExampleEmbed category="widgets" slug="card_panel_frame" />

## Effects

`Shadow` draws a cell-based shadow with `offsetX` and `offsetY`.
`Transform.translate` rounds an `Offset` to cells; `Transform.flipHorizontal`
and `Transform.flipVertical` mirror content. Try flips on diagrams rather
than labels.

Use `Tint` to recolor a subtree at a fixed strength. `AnimatedTint` moves
from `begin` to `end` over a `duration`; `FadeTint` fades a single `color`
in or out. For effects that need the rendered cells, `CellFilter` applies
its `filters` in order. Supply `deltaTime` for filters that advance with time.
