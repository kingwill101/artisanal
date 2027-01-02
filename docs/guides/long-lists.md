# Long lists


A list can be as long as memory allows if you only ever format the rows in
view. Artisanal has two pieces for this: a lazy row source that computes
each row from its index on demand (the pattern in
[million_demo.dart](../../pkgs/artisanal/example/tui/million_demo.dart),
which explores a million generated rows without materializing any of them),
and `IncrementalFilter`, which finds the lines that match a query without
making typing wait.

```dart run main id=long_filter
import 'package:artisanal/tui.dart';

void main() {
  final filter = IncrementalFilter<String>();
  filter.addAll(List.generate(100000, (i) => 'line $i'));
  filter.setQuery('42');
  while (!filter.done) {
    filter.step(512);
  }
  print('${filter.count} matches; first is line ${filter.at(0)}');
}
```

Each `step(budget)` tests a bounded number of lines and keeps the matches
found so far; `count` and `at(index)` say what they are, and `findMatch`
returns the highlight ranges inside a match's label so you can style the
matched text. The filter reads the list as one that only grows, like a log:
`addAll` appends new lines to test, and a query that extends the last one
reuses previous candidates instead of rescanning everything. It is
case-insensitive by default (`caseSensitive: false`); pass a custom
`matcher` to change the rule. As a `FrameAware` behavior it can also spend a
frame's budget for you (`itemsPerSecond`, 2000 by default) and request a
rebuild when work ran.

## Draw only the window

The million demo generates each row from a deterministic formula over
`(seed, index)` and formats only the visible window per frame. Navigation
(arrows, paging, home, end) works directly on that lazy source through
`ListNavigationBehavior`, and printable keys bubble up for commands instead
of scanning or generating rows. Pressing `g`, typing a 1-based row number,
and pressing Enter jumps anywhere in the million rows. The mouse wheel
moves the selection when mouse reporting is enabled.

Run it with:

```sh
dart run example/tui/million_demo.dart
```

For a finite list that fits in memory, `ListModel` from
`package:artisanal/bubbles.dart` gives you arrows, paging, filtering, and a
help line in one model — but it holds its items, so reach for the lazy
pattern above when the row count is unbounded. `ViewportModel` is the
scrolling counterpart for plain content: it keeps an offset over lines you
supply and formats only the visible slice.

## Filtering as you type

Wire the pieces together in `update`: a `TextInputModel` owns the query,
each key that changes it calls `filter.setQuery(...)`, and each frame spends
a small `step` budget (or forwards frames to the behavior) before drawing
`filter.count` rows from `filter.at(offset + row)`. Typing never waits for
the whole scan, and the count grows as matches finalize — exactly the
million-lines behavior, with matches highlighted via `findMatch` ranges
instead of a draw-matches helper.

## Anchoring while reading history

`ViewportModel` can follow the tail: while the view is at the bottom, new
rows stay in view, and scrolling up stops following until you return to the
end. That is the `stickToEnd` behavior. For the opposite case — rows
arriving *above* what you are reading, such as prepended history — there is
no `anchor: 'end'` option on the scroll components; honest limit: keep the
first visible row stable yourself by adjusting the offset when you prepend
(`newOffset = oldOffset + prependedCount`), which is a few lines in the
model that owns the list. Resizing keeps the current offset, so only
content changes move the view.
