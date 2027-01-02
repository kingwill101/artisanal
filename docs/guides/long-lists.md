# Long lists

Scroll a list as long as memory allows, and filter a million lines as you
type. Two rules make it work: generate rows from their index instead of
storing them, and never format more than the rows on screen.

On the million-row explorer below:

1. `j`/`k` (or the arrow keys) move one row; the footer follows the
   selection and only the visible window redraws.
2. Press `g`, type `999999`, press `Enter`. You land on that row
   immediately — rows are generated from their index, so there is no list
   to search.
3. Roll the mouse wheel over the list; the selection steps with it.
4. Type a non-numeric jump target and press `Enter`: the input reports an
   error and stays open instead of jumping. `q` quits.

<ExampleEmbed category="tui" slug="million" />

The log explorer streams the same way, with filtering, starting instantly
on a seeded backlog:

1. Press `/`, type `error`, press `Enter`. Matches narrow as the scan
   finalizes; typing never waits for the whole backlog.
2. Press `Space` to pause ingestion; new lines stop arriving at the tail.
3. Press `f` to toggle follow-the-end: while on, the view pins to the
   newest line; scroll up (following off) to read history undisturbed.
4. Arrow to a line, press `Enter` to inspect it in an overlay, `Esc` to
   close. `q` quits.

<ExampleEmbed category="tui" slug="logs" />

## Filter incrementally

`IncrementalFilter` tests lines in bounded budgets so typing never waits.
`addAll` appends lines (capturing labels now, testing later), `setQuery`
changes the query — extending the previous query reuses previous candidates
instead of rescanning — and each `step(budget)` finalizes a slice of work:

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

`count` is the matches finalized so far — it grows as steps run, which is
what the logs embed shows — and `at(index)` maps a match position back to
its original line number. `findMatch(index)` returns the highlight ranges
inside a match's label so you can style the matched text in your own draw.
Matching is case-insensitive by default; pass `caseSensitive: true` or a
custom `matcher:` to change the rule. The filter also implements the frame
behavior interface: forward each frame's delta and it spends a per-second
budget on scanning and asks for a rebuild when work ran — that is how the
logs demo filters while streaming.

## Generate by index, format the window

The million demo stores nothing: each row's fields are computed from a
deterministic formula over `(seed, index)`, and the frame formats only the
visible slice. Navigation — arrows, paging, Home/End — runs directly on
that lazy source, so jumping costs the same at row 9 as at row 999,999.
For a finite list that fits in memory, `ListModel`
(`package:artisanal/bubbles.dart`) gives you arrows, paging, and a filter
input in one model, but it holds its items — reach for the lazy pattern
when the count is unbounded or generated. `ViewportModel` is the scrolling
counterpart for plain content: an offset over lines you supply, formatting
only the visible slice.

Wire the pieces together in `update`: a `TextInputModel` owns the query,
keys that change it call `filter.setQuery(...)`, each frame spends a small
`step` budget, and the view draws `filter.at(offset + row)` for the rows on
screen. Typing stays instant because the scan is the only thing that ever
waits — and it waits in the background, a few hundred lines at a time.

## Anchoring while reading history

Follow-the-end (`stickToEnd` on `ViewportModel`, toggled by `f` in the logs
demo) covers the tail case: while the view sits at the bottom, new rows
stay in view; scrolling up stops following until you return to the end.
For rows arriving *above* what you are reading — prepended history — there
is no anchor option on the scroll components; adjust the offset yourself
when you prepend (`newOffset = oldOffset + prependedCount`) in the model
that owns the list. Resizing keeps the current offset, so only content
changes move the view.
