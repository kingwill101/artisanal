# Arrange terminal content

The layout helpers place text blocks beside or above one another while
respecting ANSI styles and terminal width. Use them when a full widget tree
would be unnecessary but string concatenation is no longer enough.

## Quick Start

```dart run main
import 'package:artisanal/style.dart';

void main() {
  final left = 'CPU\n72%';
  final right = 'RAM\n5.2G';
  final row = Layout.joinHorizontal(
    VerticalAlign.top,
    [left, right],
    gap: 3,
  );

  final page = Layout.place(
    width: 20,
    height: 6,
    horizontal: HorizontalAlign.center,
    vertical: VerticalAlign.center,
    content: row,
  );

  print(page);
}
```

## Stack rows and align blocks

`joinHorizontal` takes a vertical alignment because neighboring blocks can
have different heights. `joinVertical` takes a horizontal alignment because
stacked blocks can have different widths. A vertical gap adds blank rows.

```dart
final page = Layout.joinVertical(
  HorizontalAlign.left,
  ['Resources', 'CPU  72%    RAM  5.2G'],
  gap: 1,
);
```

| Task | Helper |
| --- | --- |
| Measure a block in cells | `Layout.getSize(text)` returns a record with `width` and `height`. |
| Center a block in a fixed area | Use `Layout.place` as above. Pass `whitespace: WhitespaceOptions(chars: '.')` to fill unused space with dots. |
| Overlay text on a background | `Layout.stack([background, foreground])` treats literal spaces as transparent and styled spaces as opaque. |
| Wrap each line separately | `Layout.wrapLines(text, width)` |
| Remove ANSI codes | `Layout.stripAnsi(text)` |

## Truncate to a cell budget

The ellipsis counts toward the width. Truncating a styled string can insert
a reset before the ellipsis, so apply the style after clipping when the
ellipsis should match the text.

```dart run main
import 'package:artisanal/artisanal.dart';

void main() {
  final long = 'This is a very long line of text';
  final clipped = Layout.truncate(long, 12);
  print(clipped);
}
```

## Related guides

- [Style terminal output](style.md)
- [Measure terminal text correctly](../reference/unicode.md)
